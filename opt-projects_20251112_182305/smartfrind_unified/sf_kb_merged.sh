#!/bin/bash
# 🧠 SmartFrind KB - ملف مدمج
# 📅 تم الإنشاء: Sat Nov  8 05:25:46 +03 2025
# 🔄 دمج تلقائي من مصادر متعددة

echo "🚀 تشغيل kb المدمج..."

# ===================================================
# 📄 المصدر: /root/sf_kb_diag.sh
# ===================================================
#!/usr/bin/env bash
set -Eeuo pipefail
umask 027

CORE="${CORE:-http://127.0.0.1:8213}"
GW="${GW:-http://127.0.0.1:8210}"
NS="${NS:-compat}"
TO=8

is_json(){ python3 - <<'PY' 2>/dev/null || exit 1
import sys,json
try:
    json.load(sys.stdin); print("yes")
except: pass
PY
}

say(){ printf "[%s] %s\n" "$(date '+%F %T')" "$*"; }

say "OpenAPI paths (Core):"
curl -sS "$CORE/openapi.json" | jq -r '.paths | keys[]' | sed 's/^/ - /' || true

say "Status (Core):"
curl -sS "$CORE/status" | jq . || true

TOKEN="KB_DIAG_$(date +%s)_$(openssl rand -hex 3)"
DOC='{
  "id": "'$TOKEN'",
  "title": "مرجع اختبار تشخيصي '$TOKEN'",
  "text": "هذا مرجع عربي تشغيلي طويل يتجاوز 800 حرفًا للتحقق من جودة الإدخال وبناء الفهرس المتجهي. يحتوي على خطوات واضحة، سياق، وعناوين فرعية، ويضم التوكن '$TOKEN' لقياس الاسترجاع. كما يراجع الفروقات بين /kb/upsert و /ingest ويشرح سبب ظهور نتائج صفرية عند غياب طبقة الـembeddings أو تعطّل المدرب. كذلك يختبر fallback النصّي إن كان متوفرًا عبر معاملات مثل lex=1 أو mode=lexical. الهدف: إثبات أن الوثيقة طويلة وذات قيمة تشغيلية وتمرير بوابة الجودة، ثم التأكد من أن البحث يعيد نتائج مطابقة بالـnamespace نفسه.",
  "tags": "kb,smoke,ar,diag",
  "namespace": "'$NS'",
  "source_link": "test://kb/diag/'$TOKEN'"
}'

say "UPSERT → $CORE/kb/upsert (NS=$NS, TOKEN=$TOKEN)"
UP=$(curl -sS -m $TO -X POST "$CORE/kb/upsert" -H 'content-type: application/json' -d "$DOC") || true
echo "$UP" | (is_json && jq . || (echo "$UP"))

sleep 1

say "SEARCH (vector mode) → $CORE/kb/search"
curl -sS -G "$CORE/kb/search" --data-urlencode "q=$TOKEN" --data-urlencode "k=3" --data-urlencode "namespace=$NS" -H 'accept: application/json' | jq .

say "SEARCH (lexical fallback, if supported) → $CORE/kb/search?lex=1"
curl -sS -G "$CORE/kb/search" --data-urlencode "q=$TOKEN" --data-urlencode "k=3" --data-urlencode "namespace=$NS" --data-urlencode "lex=1" -H 'accept: application/json' | jq . || true

say "Gateway search_refs:"
curl -sS -G "$GW/search_refs" --data-urlencode "q=$TOKEN" --data-urlencode "k=3" -H 'accept: application/json' | jq . || true

say "Done."

# ===================================================
# 📄 المصدر: /root/sf_kb_file_ingest.sh
# ===================================================
#!/usr/bin/env bash
set -Eeuo pipefail
KB_DIR="/var/lib/smartfrind/kb"
FILE="${1:-/dev/stdin}"
install -d -m 0755 "$KB_DIR"

# يقبل: سطر/سطرين JSONL من stdin أو من ملف
if [[ "$FILE" == "-" || "$FILE" == "/dev/stdin" ]]; then
  TMP="$(mktemp)"
  cat > "$TMP"
  FILE="$TMP"
fi

OUT="$KB_DIR/manual_$(date +%Y%m%d_%H%M%S).jsonl"
cat "$FILE" >> "$OUT"
chmod 0644 "$OUT"

COUNT=$(wc -l "$OUT" | awk '{print $1}')
TOTAL=$(find "$KB_DIR" -maxdepth 1 -type f -name '*.jsonl' -print0 | xargs -0 cat 2>/dev/null | wc -l)
echo "✅ Added $COUNT lines → $OUT"
echo "📚 Total KB lines: $TOTAL"

# ===================================================
# 📄 المصدر: /root/sf_kb_fix_reembed.sh
# ===================================================
#!/usr/bin/env bash
set -Eeuo pipefail
umask 027

CORE="${CORE:-http://127.0.0.1:8213}"
NS="${NS:-compat}"
TO=15

say(){ printf "[%s] %s\n" "$(date '+%F %T')" "$*"; }

# A) حاول واجهة /ingest بإعادة بناء كاملة للـnamespace
PAY='{"namespace":"'"$NS"'","action":"rebuild"}'
say "Try A: POST /ingest action=rebuild (NS=$NS)"
A=$(curl -sS -m $TO -w "\n%{http_code}" -X POST "$CORE/ingest" -H 'content-type: application/json' -d "$PAY" || true)
echo "$A"

CODE=$(echo "$A" | tail -n1 | tr -dc '0-9' || true)
if [ "$CODE" != "200" ] && [ "$CODE" != "202" ]; then
  # B) جرّب /exec لاستدعاء عملية داخلية (قد تختلف الأسماء من إصدارة لأخرى)
  say "Try B: POST /exec op=kb.reembed"
  B=$(curl -sS -m $TO -w "\n%{http_code}" -X POST "$CORE/exec" -H 'content-type: application/json' \
     -d '{"op":"kb.reembed","args":{"namespace":"'"$NS"'"}}' || true)
  echo "$B"
  CODE=$(echo "$B" | tail -n1 | tr -dc '0-9' || true)
fi

if [ "$CODE" != "200" ] && [ "$CODE" != "202" ]; then
  # C) PostgreSQL fallback: تصفير embed_ts لدفع الـtrainer لإعادة التضمين
  say "Try C: PostgreSQL fallback (reset embed_ts) — requires psql"
  if command -v psql >/dev/null 2>&1; then
    sudo -u postgres psql -v ON_ERROR_STOP=1 <<SQL
DO \$\$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_database WHERE datname='smartfrind') THEN
    PERFORM 1;
  ELSE
    RAISE NOTICE 'DB smartfrind not found; skip.';
    RETURN;
  END IF;
END\$\$;
\c smartfrind
-- عدّل أسماء الجداول إن لزم:
UPDATE kb_docs SET embed_ts = NULL WHERE namespace = '$NS';
INSERT INTO kb_jobs(kind, payload, created_at) VALUES ('reembed', json_build_object('namespace','$NS'), NOW());
SELECT namespace, COUNT(*) AS docs FROM kb_docs GROUP BY 1 ORDER BY 2 DESC;
SQL
  else
    say "psql not found — skip C."
  fi
fi

say "Kick trainer (if supervised by systemd)"
systemctl try-restart smartfrind-trainer.service 2>/dev/null || true

say "Sanity search after 5s…"
sleep 5
TOKEN="REEMBED_SMOKE_$(date +%s)"
DOC='{"id":"'$TOKEN'","title":"Doc '$TOKEN'","text":"نص طويل للاختبار بعد إعادة بناء المتجهات. يحتوي على التوكن '$TOKEN' ويكفي لتجاوز الجودة.","tags":"kb,ar,postreembed","namespace":"'$NS'","source_link":"test://kb/reembed/'$TOKEN'"}'
curl -sS -X POST "$CORE/kb/upsert" -H 'content-type: application/json' -d "$DOC" | jq . || true
sleep 1
curl -sS -G "$CORE/kb/search" --data-urlencode "q=$TOKEN" --data-urlencode "k=3" --data-urlencode "namespace=$NS" -H 'accept: application/json' | jq .

# ===================================================
# 📄 المصدر: /root/sf_kb_probe.sh
# ===================================================
#!/usr/bin/env bash
set -Eeuo pipefail
umask 027

CORE="${CORE:-http://127.0.0.1:8213}"
NS="${NS:-compat}"
K=5
TO=12

say(){ printf "[%s] %s\n" "$(date '+%F %T')" "$*"; }

TOKEN="KB_PROBE_$(date +%s)_$(openssl rand -hex 3)"
# نص طويل (> 900 حرف) + title/tags/source_link/namespace لتجاوز Quality Gate
LONG_TXT="$(python3 - <<'PY'
t = ("هذا نص عربي تشغيلي طويل جداً لاختبار جودة الإدخال والفهرسة. " * 80)
print(t)
PY
)"

REQ_JSON=$(python3 - <<PY
import json,os,sys
print(json.dumps({
  "id": os.environ["TOKEN"],
  "title": "KB Probe "+os.environ["TOKEN"],
  "text": """%s""" % """$LONG_TXT""",
  "tags": "probe,ar,quality,vector,lex",
  "namespace": os.environ.get("NS","compat"),
  "source_link": "test://kb/probe/"+os.environ["TOKEN"]
}))
PY
)

say "Status (قبل):"
curl -sS "$CORE/status" | jq . || true

say "UPSERT → $CORE/kb/upsert (NS=$NS, TOKEN=$TOKEN)"
# نطبع كود الحالة وContent-Type لتفادي أخطاء jq إن لم تكن JSON
curl -sS -m $TO -w "\nHTTP_CODE:%{http_code}\nCT:%{content_type}\n" \
  -X POST "$CORE/kb/upsert" -H 'content-type: application/json' \
  --data "$REQ_JSON" | tee /tmp/kb_upsert.out

echo
sleep 2

say "SEARCH (vector) q=TOKEN, ns=$NS:"
curl -sS -m $TO -G "$CORE/kb/search" \
  --data-urlencode "q=$TOKEN" \
  --data-urlencode "k=$K" \
  --data-urlencode "namespace=$NS" \
  -H 'accept: application/json' | jq .

say "SEARCH (lex fallback) q=TOKEN, ns=$NS:"
curl -sS -m $TO -G "$CORE/kb/search" \
  --data-urlencode "q=$TOKEN" \
  --data-urlencode "k=$K" \
  --data-urlencode "namespace=$NS" \
  --data-urlencode "lex=1" \
  -H 'accept: application/json' | jq .

say "Status (بعد):"
curl -sS "$CORE/status" | jq . || true

say "Logs (embed/index hints):"
journalctl -u smartfrind-core.service -n 120 --no-pager | egrep -i 'embed|vector|faiss|index|ingest|kb' || true

# ===================================================
# 📄 المصدر: /root/sf_kb_smoke.sh
# ===================================================
#!/usr/bin/env bash
set -Eeuo pipefail
umask 027

BASE_CORE="${1:-http://127.0.0.1:8213}"
NS="${SF_KB_NS:-compat}"
TMP="/tmp/sf_kb_smoke"
LOG="$TMP/run.log"
mkdir -p "$TMP"

log(){ echo "[$(date '+%Y-%m-%d %H:%M:%S')] $*" | tee -a "$LOG"; }

# 0) جلب OpenAPI لاكتشاف المسارات سريعاً (اختياري)
OA="$TMP/openapi.json"
curl -fsS "$BASE_CORE/openapi.json" -o "$OA" || echo '{"paths":{"/kb/search":{"get":{"parameters":[{"name":"q"},{"name":"k"},{"name":"namespace"}]}},"/kb/upsert":{"post":{}}}}' > "$OA"

SEARCH_PATH="$(jq -r '.paths | keys[] | select(test("/kb/search$|/search$"))' "$OA" 2>/dev/null | head -n1 || true)"
[[ -z "$SEARCH_PATH" ]] && SEARCH_PATH="/kb/search"
UPSERT_PATH="$(jq -r '.paths | keys[] | select(test("/kb/upsert$|/upsert$"))' "$OA" 2>/dev/null | head -n1 || true)"
[[ -z "$UPSERT_PATH" ]] && UPSERT_PATH="/kb/upsert"

log "search path: $SEARCH_PATH"
log "upsert path: $UPSERT_PATH"
log "namespace: $NS"

# 1) Upsert بمصدر ومعرّف فريد
TOKEN="KB$(date +%s)"
TEXT_AR="نص فحص دخاني طويل للتأكد من عمل الإدخال والفهرسة والبحث داخل الـKB. التوكن: ${TOKEN}. هذا النص كافٍ لتجاوز عتبة الجودة."
cat > "$TMP/upsert.json" <<JSON
{
  "id": "kb-smoke-${TOKEN}",
  "title": "Smoke KB Test ${TOKEN}",
  "source_link": "local://kb/smoke/${TOKEN}",
  "text": "$(printf '%s' "$TEXT_AR" | sed 's/"/\\"/g')",
  "tags": "kb,smoke,ar",
  "namespace": "${NS}"
}
JSON

log "UPSERT → $BASE_CORE$UPSERT_PATH"
HTTP=$(curl -sS -w "%{http_code}" -o "$TMP/upsert.out" \
  -X POST "$BASE_CORE$UPSERT_PATH" -H 'content-type: application/json' \
  --data @"$TMP/upsert.json" || true)
log "UPSERT HTTP=$HTTP"
sed -n '1,200p' "$TMP/upsert.out"

# 2) Search بنفس الـnamespace وبالتوكن
log "SEARCH → $BASE_CORE$SEARCH_PATH"
curl -sS -G "$BASE_CORE$SEARCH_PATH" \
  --data-urlencode "q=$TOKEN" \
  --data-urlencode "k=3" \
  --data-urlencode "namespace=$NS" \
  -H 'accept: application/json' | tee "$TMP/search.out" \
  | jq . 2>/dev/null || sed -n '1,200p' "$TMP/search.out"

log "تم."
echo "$TOKEN" > "$TMP/last_token"

# ===================================================
# 📄 المصدر: /root/sf_fix_lock_kb.sh
# ===================================================
#!/usr/bin/env bash
set -Eeuo pipefail
umask 027

APP=smartfrind
LO=127.0.0.1
PORT_GW=8210
PORT_CORE=8213
PORT_API=8220
PORT_QA=8212
PORT_H=9191
CORE_URL="http://${LO}:${PORT_CORE}"

log(){ printf "[%(%F %T)T] %s\n" -1 "$*"; }
need(){ command -v "$1" >/dev/null 2>&1 || { echo "tool missing: $1" >&2; exit 1; }; }
need curl; need jq; need ss; need systemctl

# 0) تشخيص سريع: من يفتح 9191؟
log "diag: current 9191 bind"
ss -ltnp | awk '$4 ~ /:9191$/'

# 1) قفل healthd على loopback (drop-in مضمون)
if systemctl cat ff-healthd.service >/dev/null 2>&1; then
  log "apply override for ff-healthd.service → ${LO}:${PORT_H}"
  mkdir -p /etc/systemd/system/ff-healthd.service.d
  cat > /etc/systemd/system/ff-healthd.service.d/override.conf <<OVR
[Service]
ExecStart=
ExecStart=/usr/bin/python3 /opt/ffactory/scripts/ff_healthd.py --host ${LO} --port ${PORT_H}
OVR
  systemctl daemon-reload
  systemctl restart ff-healthd.service || true
  # تحقق من سطر الأوامر الفعلي
  PID=$(ss -ltnp | awk '$4 ~ /:9191$/ {print $7}' | sed 's/.*pid=\([0-9]\+\).*/\1/;q')
  if [ -n "$PID" ] && [ -r "/proc/$PID/cmdline" ]; then
    log "ff-healthd cmdline:"; tr '\0' ' ' < /proc/$PID/cmdline; echo
  fi
else
  log "ff-healthd.service غير موجود؛ سنعتمد الجدار فقط."
fi

# 2) تقسية nftables — loopback-only للمنافذ المعتمدة
log "nft bootstrap + loopback-only rules"
nft list tables 2>/dev/null | grep -q '^table inet filter$' || nft add table inet filter
nft list chains inet filter 2>/dev/null | grep -q '^chain input ' || nft add chain inet filter input { type filter hook input priority 0\; }

# قواعد أساس
nft list ruleset | grep -q 'iif "lo" accept' || nft add rule inet filter input iif "lo" accept
nft list ruleset | grep -q 'ct state established,related accept' || nft add rule inet filter input ct state established,related accept

# مجموعة المنافذ الحساسة
if ! nft list ruleset | grep -q 'set loop_ports'; then
  nft add set inet filter loop_ports { type inet_service\; flags interval\; }
fi
for p in $PORT_GW $PORT_CORE $PORT_API $PORT_QA $PORT_H; do
  nft add element inet filter loop_ports { $p } 2>/dev/null || true
done

# إسقاط أي اتصال لهذه المنافذ من خارج loopback (v4/v6)
nft list ruleset | grep -q 'tcp dport @loop_ports iif != "lo" drop' || \
nft add rule inet filter input tcp dport @loop_ports iif != "lo" drop

# 3) إعادة ترتيب المكدس بأمان (بدون نافذة تعطل طويلة)
log "restart stack orderly: Core → API → QA → Gateway"
systemctl restart ${APP}-core.service || true
sleep 1
systemctl restart ${APP}-api.service || true
sleep 1
systemctl restart ${APP}-qa.service || true
sleep 1
systemctl restart ${APP}-gateway.service || true

# 4) فحص صحة HTTP + الربط الفعلي للمنافذ
log "health check"
for url in \
  "http://${LO}:${PORT_GW}/health" \
  "http://${LO}:${PORT_GW}/compat/health" \
  "http://${LO}:${PORT_CORE}/health"
do
  code=$(curl -sS -m 8 -w ' HTTP_CODE:%{http_code}\n' "$url" -o /tmp/h.$$ | sed -n 's/.*HTTP_CODE://p')
  printf " - %s => %s\n" "$url" "$code"
done

log "bind snapshot (ss)"
ss -ltnp | sed -n '1,200p'

# 5) إعداد التضمين عبر OLLAMA (إن وُجدت)
if ss -ltn '( sport = :11434 )' | grep -q 11434; then
  log "embedding backend detected on 11434 → export env via drop-in"
  mkdir -p /etc/systemd/system/${APP}-core.service.d
  cat > /etc/systemd/system/${APP}-core.service.d/override.conf <<ENVOVR
[Service]
Environment=EMBED_BACKEND=ollama
Environment=EMBED_MODEL=nomic-embed-text
Environment=OLLAMA_BASE_URL=http://127.0.0.1:11434
ENVOVR
  systemctl daemon-reload
  systemctl restart ${APP}-core.service
  # انتظر readiness البسيط
  for i in {1..10}; do
    sleep 1
    c=$(curl -sS -m 6 -w ' %{http_code}\n' "${CORE_URL}/health" -o /dev/null || true)
    [ "$c" = "200" ] && break
  done
else
  log "no OLLAMA on 11434؛ سنُكمل بدون تضمين خارجي."
fi

# 6) إدخال KB بجودة عالية + بحث (vector ثم lex)
TOKEN="KB_OK_$(date +%s)_$(openssl rand -hex 3)"
log "compose quality payload with token=${TOKEN}"
python3 - <<PY >/tmp/kb_text.txt
import random, textwrap, string
parts=[]
parts.append("مستند تشغيل عربي غني بالمعلومات العملية (بناء، نشر، مراقبة، استرجاع).")
parts.append("يشمل خرائط منافذ: Gateway=8210, Core=8213, API=8220, QA=8212, Healthd=9191 (loopback).")
parts.append("سياسات أمن: nftables loopback-only، override للخدمات، صحة HTTP، تحقق من التضمين.")
parts.append("سيناريوهات فشل واقعية، وخطوات تعافٍ موثقة.")
# فقرة متنوعة تمنع تكرار نمطي
alphabet = string.ascii_letters+string.digits
noise = ' '.join('SN'+''.join(random.choice(alphabet) for _ in range(6)) for _ in range(80))
parts.append(noise)
parts.append(f"TOKEN={"""+"\"\"\""+"""}")  # placeholder
txt='\\n'.join(parts)
print(txt)
PY
sed -i "s/TOKEN=/TOKEN=${TOKEN}/" /tmp/kb_text.txt

cat > /tmp/kb_upsert.json <<JSON
{
  "id": "${TOKEN}",
  "title": "دليل تشغيلي موحّد — ${TOKEN}",
  "text": "$(python3 - <<'PY'
import json; print(json.dumps(open("/tmp/kb_text.txt","r",encoding="utf-8").read())[1:-1])
PY
)",
  "tags": "kb,operations,ar,security,ports",
  "namespace": "compat",
  "source_link": "local://kb/ops/${TOKEN}"
}
JSON

log "POST /kb/upsert"
UPS=$(curl -sS -m 12 -H 'content-type: application/json' -X POST "${CORE_URL}/kb/upsert" --data @/tmp/kb_upsert.json || true)
echo "$UPS"

# محاولة re-embed (إن كان /exec يمرر الأمر)
log "try /exec kb.reembed(namespace=compat)"
REMB=$(curl -sS -m 15 -H 'content-type: application/json' -X POST "${CORE_URL}/exec" \
  -d '{"user_id":"ops","command":"kb.reembed","args":{"namespace":"compat"}}' || true)
echo "$REMB"

# بحث متكرر حتى يظهر
HIT_V=0; HIT_L=0
for i in {1..10}; do
  sleep 1
  V=$(curl -sS -m 8 -G "${CORE_URL}/kb/search" --data-urlencode "q=${TOKEN}" --data-urlencode "k=3" --data-urlencode "namespace=compat" | jq '.items|length' 2>/dev/null || echo 0)
  L=$(curl -sS -m 8 -G "${CORE_URL}/kb/search" --data-urlencode "q=${TOKEN}" --data-urlencode "k=3" --data-urlencode "namespace=compat" --data-urlencode "lex=1" | jq '.items|length' 2>/dev/null || echo 0)
  log "search attempt $i → vector=$V lex=$L"
  if [ "$V" -gt 0 ] || [ "$L" -gt 0 ]; then HIT_V=$V; HIT_L=$L; break; fi
done

# 7) تقرير نهائي
jq -n --arg token "$TOKEN" \
      --arg upsert "$UPS" \
      --arg reembed "$REMB" \
      --arg binds "$(ss -ltnp | sed -n '1,200p')" \
      --arg nft "$(nft list ruleset | sed -n '1,120p')" \
      --argjson hit_v ${HIT_V:-0} \
      --argjson hit_l ${HIT_L:-0} \
      --arg gw "http://${LO}:${PORT_GW}" \
      --arg core "http://${LO}:${PORT_CORE}" \
      '{
        plan:{ports:{gateway:8210,core:8213,api:8220,qa:8212,healthd:9191},policy:"loopback-only via nft + override healthd"},
        kb:{token:$token, upsert:$upsert, reembed:$reembed, hits:{vector:$hit_v, lex:$hit_l}},
        health:{gw:$gw, core:$core},
        bind_snapshot:$binds,
        nft_first_lines:$nft
      }' | tee /var/log/sf_fix_lock_kb.report.json >/dev/null

log "done → /var/log/sf_fix_lock_kb.report.json"

# ===================================================
# 📄 المصدر: /root/sf_kb_diag.sh
# ===================================================
#!/usr/bin/env bash
set -Eeuo pipefail
umask 027

CORE="${CORE:-http://127.0.0.1:8213}"
GW="${GW:-http://127.0.0.1:8210}"
NS="${NS:-compat}"
TO=8

is_json(){ python3 - <<'PY' 2>/dev/null || exit 1
import sys,json
try:
    json.load(sys.stdin); print("yes")
except: pass
PY
}

say(){ printf "[%s] %s\n" "$(date '+%F %T')" "$*"; }

say "OpenAPI paths (Core):"
curl -sS "$CORE/openapi.json" | jq -r '.paths | keys[]' | sed 's/^/ - /' || true

say "Status (Core):"
curl -sS "$CORE/status" | jq . || true

TOKEN="KB_DIAG_$(date +%s)_$(openssl rand -hex 3)"
DOC='{
  "id": "'$TOKEN'",
  "title": "مرجع اختبار تشخيصي '$TOKEN'",
  "text": "هذا مرجع عربي تشغيلي طويل يتجاوز 800 حرفًا للتحقق من جودة الإدخال وبناء الفهرس المتجهي. يحتوي على خطوات واضحة، سياق، وعناوين فرعية، ويضم التوكن '$TOKEN' لقياس الاسترجاع. كما يراجع الفروقات بين /kb/upsert و /ingest ويشرح سبب ظهور نتائج صفرية عند غياب طبقة الـembeddings أو تعطّل المدرب. كذلك يختبر fallback النصّي إن كان متوفرًا عبر معاملات مثل lex=1 أو mode=lexical. الهدف: إثبات أن الوثيقة طويلة وذات قيمة تشغيلية وتمرير بوابة الجودة، ثم التأكد من أن البحث يعيد نتائج مطابقة بالـnamespace نفسه.",
  "tags": "kb,smoke,ar,diag",
  "namespace": "'$NS'",
  "source_link": "test://kb/diag/'$TOKEN'"
}'

say "UPSERT → $CORE/kb/upsert (NS=$NS, TOKEN=$TOKEN)"
UP=$(curl -sS -m $TO -X POST "$CORE/kb/upsert" -H 'content-type: application/json' -d "$DOC") || true
echo "$UP" | (is_json && jq . || (echo "$UP"))

sleep 1

say "SEARCH (vector mode) → $CORE/kb/search"
curl -sS -G "$CORE/kb/search" --data-urlencode "q=$TOKEN" --data-urlencode "k=3" --data-urlencode "namespace=$NS" -H 'accept: application/json' | jq .

say "SEARCH (lexical fallback, if supported) → $CORE/kb/search?lex=1"
curl -sS -G "$CORE/kb/search" --data-urlencode "q=$TOKEN" --data-urlencode "k=3" --data-urlencode "namespace=$NS" --data-urlencode "lex=1" -H 'accept: application/json' | jq . || true

say "Gateway search_refs:"
curl -sS -G "$GW/search_refs" --data-urlencode "q=$TOKEN" --data-urlencode "k=3" -H 'accept: application/json' | jq . || true

say "Done."

# ===================================================
# 📄 المصدر: /root/sf_kb_file_ingest.sh
# ===================================================
#!/usr/bin/env bash
set -Eeuo pipefail
KB_DIR="/var/lib/smartfrind/kb"
FILE="${1:-/dev/stdin}"
install -d -m 0755 "$KB_DIR"

# يقبل: سطر/سطرين JSONL من stdin أو من ملف
if [[ "$FILE" == "-" || "$FILE" == "/dev/stdin" ]]; then
  TMP="$(mktemp)"
  cat > "$TMP"
  FILE="$TMP"
fi

OUT="$KB_DIR/manual_$(date +%Y%m%d_%H%M%S).jsonl"
cat "$FILE" >> "$OUT"
chmod 0644 "$OUT"

COUNT=$(wc -l "$OUT" | awk '{print $1}')
TOTAL=$(find "$KB_DIR" -maxdepth 1 -type f -name '*.jsonl' -print0 | xargs -0 cat 2>/dev/null | wc -l)
echo "✅ Added $COUNT lines → $OUT"
echo "📚 Total KB lines: $TOTAL"

# ===================================================
# 📄 المصدر: /root/sf_kb_fix_reembed.sh
# ===================================================
#!/usr/bin/env bash
set -Eeuo pipefail
umask 027

CORE="${CORE:-http://127.0.0.1:8213}"
NS="${NS:-compat}"
TO=15

say(){ printf "[%s] %s\n" "$(date '+%F %T')" "$*"; }

# A) حاول واجهة /ingest بإعادة بناء كاملة للـnamespace
PAY='{"namespace":"'"$NS"'","action":"rebuild"}'
say "Try A: POST /ingest action=rebuild (NS=$NS)"
A=$(curl -sS -m $TO -w "\n%{http_code}" -X POST "$CORE/ingest" -H 'content-type: application/json' -d "$PAY" || true)
echo "$A"

CODE=$(echo "$A" | tail -n1 | tr -dc '0-9' || true)
if [ "$CODE" != "200" ] && [ "$CODE" != "202" ]; then
  # B) جرّب /exec لاستدعاء عملية داخلية (قد تختلف الأسماء من إصدارة لأخرى)
  say "Try B: POST /exec op=kb.reembed"
  B=$(curl -sS -m $TO -w "\n%{http_code}" -X POST "$CORE/exec" -H 'content-type: application/json' \
     -d '{"op":"kb.reembed","args":{"namespace":"'"$NS"'"}}' || true)
  echo "$B"
  CODE=$(echo "$B" | tail -n1 | tr -dc '0-9' || true)
fi

if [ "$CODE" != "200" ] && [ "$CODE" != "202" ]; then
  # C) PostgreSQL fallback: تصفير embed_ts لدفع الـtrainer لإعادة التضمين
  say "Try C: PostgreSQL fallback (reset embed_ts) — requires psql"
  if command -v psql >/dev/null 2>&1; then
    sudo -u postgres psql -v ON_ERROR_STOP=1 <<SQL
DO \$\$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_database WHERE datname='smartfrind') THEN
    PERFORM 1;
  ELSE
    RAISE NOTICE 'DB smartfrind not found; skip.';
    RETURN;
  END IF;
END\$\$;
\c smartfrind
-- عدّل أسماء الجداول إن لزم:
UPDATE kb_docs SET embed_ts = NULL WHERE namespace = '$NS';
INSERT INTO kb_jobs(kind, payload, created_at) VALUES ('reembed', json_build_object('namespace','$NS'), NOW());
SELECT namespace, COUNT(*) AS docs FROM kb_docs GROUP BY 1 ORDER BY 2 DESC;
SQL
  else
    say "psql not found — skip C."
  fi
fi

say "Kick trainer (if supervised by systemd)"
systemctl try-restart smartfrind-trainer.service 2>/dev/null || true

say "Sanity search after 5s…"
sleep 5
TOKEN="REEMBED_SMOKE_$(date +%s)"
DOC='{"id":"'$TOKEN'","title":"Doc '$TOKEN'","text":"نص طويل للاختبار بعد إعادة بناء المتجهات. يحتوي على التوكن '$TOKEN' ويكفي لتجاوز الجودة.","tags":"kb,ar,postreembed","namespace":"'$NS'","source_link":"test://kb/reembed/'$TOKEN'"}'
curl -sS -X POST "$CORE/kb/upsert" -H 'content-type: application/json' -d "$DOC" | jq . || true
sleep 1
curl -sS -G "$CORE/kb/search" --data-urlencode "q=$TOKEN" --data-urlencode "k=3" --data-urlencode "namespace=$NS" -H 'accept: application/json' | jq .

# ===================================================
# 📄 المصدر: /root/sf_kb_probe.sh
# ===================================================
#!/usr/bin/env bash
set -Eeuo pipefail
umask 027

CORE="${CORE:-http://127.0.0.1:8213}"
NS="${NS:-compat}"
K=5
TO=12

say(){ printf "[%s] %s\n" "$(date '+%F %T')" "$*"; }

TOKEN="KB_PROBE_$(date +%s)_$(openssl rand -hex 3)"
# نص طويل (> 900 حرف) + title/tags/source_link/namespace لتجاوز Quality Gate
LONG_TXT="$(python3 - <<'PY'
t = ("هذا نص عربي تشغيلي طويل جداً لاختبار جودة الإدخال والفهرسة. " * 80)
print(t)
PY
)"

REQ_JSON=$(python3 - <<PY
import json,os,sys
print(json.dumps({
  "id": os.environ["TOKEN"],
  "title": "KB Probe "+os.environ["TOKEN"],
  "text": """%s""" % """$LONG_TXT""",
  "tags": "probe,ar,quality,vector,lex",
  "namespace": os.environ.get("NS","compat"),
  "source_link": "test://kb/probe/"+os.environ["TOKEN"]
}))
PY
)

say "Status (قبل):"
curl -sS "$CORE/status" | jq . || true

say "UPSERT → $CORE/kb/upsert (NS=$NS, TOKEN=$TOKEN)"
# نطبع كود الحالة وContent-Type لتفادي أخطاء jq إن لم تكن JSON
curl -sS -m $TO -w "\nHTTP_CODE:%{http_code}\nCT:%{content_type}\n" \
  -X POST "$CORE/kb/upsert" -H 'content-type: application/json' \
  --data "$REQ_JSON" | tee /tmp/kb_upsert.out

echo
sleep 2

say "SEARCH (vector) q=TOKEN, ns=$NS:"
curl -sS -m $TO -G "$CORE/kb/search" \
  --data-urlencode "q=$TOKEN" \
  --data-urlencode "k=$K" \
  --data-urlencode "namespace=$NS" \
  -H 'accept: application/json' | jq .

say "SEARCH (lex fallback) q=TOKEN, ns=$NS:"
curl -sS -m $TO -G "$CORE/kb/search" \
  --data-urlencode "q=$TOKEN" \
  --data-urlencode "k=$K" \
  --data-urlencode "namespace=$NS" \
  --data-urlencode "lex=1" \
  -H 'accept: application/json' | jq .

say "Status (بعد):"
curl -sS "$CORE/status" | jq . || true

say "Logs (embed/index hints):"
journalctl -u smartfrind-core.service -n 120 --no-pager | egrep -i 'embed|vector|faiss|index|ingest|kb' || true

# ===================================================
# 📄 المصدر: /root/sf_kb_smoke.sh
# ===================================================
#!/usr/bin/env bash
set -Eeuo pipefail
umask 027

BASE_CORE="${1:-http://127.0.0.1:8213}"
NS="${SF_KB_NS:-compat}"
TMP="/tmp/sf_kb_smoke"
LOG="$TMP/run.log"
mkdir -p "$TMP"

log(){ echo "[$(date '+%Y-%m-%d %H:%M:%S')] $*" | tee -a "$LOG"; }

# 0) جلب OpenAPI لاكتشاف المسارات سريعاً (اختياري)
OA="$TMP/openapi.json"
curl -fsS "$BASE_CORE/openapi.json" -o "$OA" || echo '{"paths":{"/kb/search":{"get":{"parameters":[{"name":"q"},{"name":"k"},{"name":"namespace"}]}},"/kb/upsert":{"post":{}}}}' > "$OA"

SEARCH_PATH="$(jq -r '.paths | keys[] | select(test("/kb/search$|/search$"))' "$OA" 2>/dev/null | head -n1 || true)"
[[ -z "$SEARCH_PATH" ]] && SEARCH_PATH="/kb/search"
UPSERT_PATH="$(jq -r '.paths | keys[] | select(test("/kb/upsert$|/upsert$"))' "$OA" 2>/dev/null | head -n1 || true)"
[[ -z "$UPSERT_PATH" ]] && UPSERT_PATH="/kb/upsert"

log "search path: $SEARCH_PATH"
log "upsert path: $UPSERT_PATH"
log "namespace: $NS"

# 1) Upsert بمصدر ومعرّف فريد
TOKEN="KB$(date +%s)"
TEXT_AR="نص فحص دخاني طويل للتأكد من عمل الإدخال والفهرسة والبحث داخل الـKB. التوكن: ${TOKEN}. هذا النص كافٍ لتجاوز عتبة الجودة."
cat > "$TMP/upsert.json" <<JSON
{
  "id": "kb-smoke-${TOKEN}",
  "title": "Smoke KB Test ${TOKEN}",
  "source_link": "local://kb/smoke/${TOKEN}",
  "text": "$(printf '%s' "$TEXT_AR" | sed 's/"/\\"/g')",
  "tags": "kb,smoke,ar",
  "namespace": "${NS}"
}
JSON

log "UPSERT → $BASE_CORE$UPSERT_PATH"
HTTP=$(curl -sS -w "%{http_code}" -o "$TMP/upsert.out" \
  -X POST "$BASE_CORE$UPSERT_PATH" -H 'content-type: application/json' \
  --data @"$TMP/upsert.json" || true)
log "UPSERT HTTP=$HTTP"
sed -n '1,200p' "$TMP/upsert.out"

# 2) Search بنفس الـnamespace وبالتوكن
log "SEARCH → $BASE_CORE$SEARCH_PATH"
curl -sS -G "$BASE_CORE$SEARCH_PATH" \
  --data-urlencode "q=$TOKEN" \
  --data-urlencode "k=3" \
  --data-urlencode "namespace=$NS" \
  -H 'accept: application/json' | tee "$TMP/search.out" \
  | jq . 2>/dev/null || sed -n '1,200p' "$TMP/search.out"

log "تم."
echo "$TOKEN" > "$TMP/last_token"

# ===================================================
# 📄 المصدر: /root/sf_migrate_kb_smart.sh
# ===================================================
#!/usr/bin/env bash
set -Eeuo pipefail
umask 022

SRC="/var/lib/smartfrind/smart_memory.db"
DST="/var/lib/smartfrind/smartfrind.db"
BK="/opt/smartfrind/backups/migrate_$(date +%Y%m%d_%H%M%S)"
mkdir -p "$BK"

[ -f "$SRC" ] || { echo "[!] المصدر غير موجود: $SRC"; exit 1; }

# نسخ احتياطي
cp -a "$SRC" "$BK/smart_memory.db.bak"
[ -f "$DST" ] && cp -a "$DST" "$BK/smartfrind.db.bak" || true

# تحقّق جدول ai_memory في المصدر
HAS_SRC_TABLE=$(sqlite3 "$SRC" "SELECT COUNT(*) FROM sqlite_master WHERE type='table' AND name='ai_memory';")
[ "$HAS_SRC_TABLE" = "1" ] || { echo "[!] لا يوجد جدول ai_memory في المصدر"; exit 1; }

# اكتشاف الأعمدة
has_col(){ sqlite3 "$SRC" "PRAGMA table_info(ai_memory);" | awk -F'|' '{print $2}' | grep -qx "$1"; }

Q="category"; has_col question && Q="question"
A=""; has_col answer && A="answer"; if [ -z "$A" ] && has_col content; then A="content"; fi
C="misc"; has_col category && C="category"
U="NULL"; has_col url && U="url"
S="'legacy'"; has_col source && S="source"
CR="datetime('now')"; has_col created_at && CR="created_at"
IDSEL="NULL"; has_col id && IDSEL="id"

# إنشاء مخطط الوجهة
sqlite3 "$DST" <<SQL
PRAGMA journal_mode=WAL;
CREATE TABLE IF NOT EXISTS ai_memory(
  id INTEGER PRIMARY KEY,
  created_at TEXT,
  category   TEXT,
  question   TEXT,
  answer     TEXT,
  url        TEXT,
  source     TEXT
);
CREATE INDEX IF NOT EXISTS idx_ai_memory_cat ON ai_memory(category);
SQL

# إدخال البيانات مع التطبيع
sqlite3 "$DST" <<SQL
ATTACH DATABASE '$SRC' AS src;
INSERT INTO main.ai_memory(id, created_at, category, question, answer, url, source)
SELECT
  $IDSEL,
  $CR,
  COALESCE($C, 'misc'),
  COALESCE($Q, COALESCE($C,'misc')),
  COALESCE($A, ''),
  $U,
  $S
FROM src.ai_memory;
DETACH DATABASE src;
SQL

# صلاحيات صحيحة
chown -R smartfrind:smartfrind /var/lib/smartfrind
chmod 750 /var/lib/smartfrind
chmod 660 /var/lib/smartfrind/*.db* 2>/dev/null || true

# تحويل الخدمة إلى القاعدة الجديدة
mkdir -p /etc/systemd/system/smartfrind-gateway.service.d
cat > /etc/systemd/system/smartfrind-gateway.service.d/10-db.conf <<EOC
[Service]
Environment=SF_DB=$DST
EOC

systemctl daemon-reload
systemctl restart smartfrind-gateway.service

# تحقق
sleep 2
echo "# /health:"
curl -s http://127.0.0.1:8210/health || true
echo
echo "# /memory/stats:"
curl -s http://127.0.0.1:8210/memory/stats || true
echo
