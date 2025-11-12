#!/usr/bin/env bash
set -Eeuo pipefail
export LC_ALL=C

APP="smartfrind"
ROOT="/opt/$APP"
ENVF="$ROOT/.env"
API_URL="${API_URL:-http://127.0.0.1:8000}"
RUNNER_URL="${RUNNER_URL:-http://127.0.0.1:8001}"
DATAD="${ROOT}/data"
STAMP="$(date +%Y%m%d_%H%M%S)"

ok(){ echo -e "✅ $*"; }
bad(){ echo -e "❌ $*" >&2; }
warn(){ echo -e "⚠️  $*" >&2; }
info(){ echo -e "📝 $*"; }

have(){ command -v "$1" >/dev/null 2>&1; }

load_env(){
  if [[ -f "$ENVF" ]]; then
    set -a; source "$ENVF"; set +a
    ok "Loaded env: $ENVF"
  else
    warn "No .env at $ENVF"
  fi
}

check_service(){
  local unit="$1"
  if systemctl is-active --quiet "$unit"; then ok "service $unit is active"
  else bad "service $unit is NOT active"; fi
}

curl_ok(){
  local url="$1"; shift
  local out; out="$(curl -fsS --max-time 5 "$url" || true)"
  if [[ -n "$out" ]]; then ok "HTTP 200: $url"; echo "$out"
  else bad "HTTP fail: $url"; echo ""; fi
}

sqlite_table_exists(){
  local db="$1" tbl="$2"
  [[ -f "$db" ]] || return 2
  have sqlite3 || return 3
  local c; c=$(sqlite3 "$db" "SELECT count(*) FROM sqlite_master WHERE type='table' AND name='$tbl';" || echo 0)
  [[ "$c" == "1" ]]
}

telegram_getme(){
  local token="${TELEGRAM_BOT_TOKEN:-}"
  [[ -n "$token" ]] || { warn "TELEGRAM_BOT_TOKEN not set"; return 2; }
  local out; out="$(curl -fsS "https://api.telegram.org/bot${token}/getMe" || true)"
  [[ "$out" =~ "\"ok\":true" ]] && ok "Telegram getMe OK" || bad "Telegram getMe failed"
}

telegram_send_test(){
  local token="${TELEGRAM_BOT_TOKEN:-}" chat="${TELEGRAM_CHAT_ID:-}"
  [[ -n "$token" && -n "$chat" ]] || { warn "Chat test skipped (need TELEGRAM_BOT_TOKEN & TELEGRAM_CHAT_ID)"; return 0; }
  local msg="[#SF-GATE ${STAMP}] readiness ping"
  local out; out="$(curl -fsS -H 'Content-Type: application/json' -d "{\"chat_id\":\"${chat}\",\"text\":\"${msg}\"}" \
     "https://api.telegram.org/bot${token}/sendMessage" || true)"
  [[ "$out" =~ "\"ok\":true" ]] && ok "Telegram test message sent" || bad "Telegram sendMessage failed"
}

check_env_perms(){
  if [[ -f "$ENVF" ]]; then
    local perm; perm="$(stat -c '%a' "$ENVF" 2>/dev/null || echo '?')"
    echo "$perm" | grep -Eq '640|600' && ok ".env perms $perm" || { warn ".env perms $perm -> tightening to 640"; chmod 640 "$ENVF" || true; }
  fi
}

detect_db(){
  # من إعداداتك المحتملة: SF_DB أو SQLite افتراضي
  local db="${SF_DB:-$ROOT/smartfriend_ultimate.db}"
  [[ -f "$db" ]] || db="${DB_URL:-$ROOT/data/smartfrind.db}"
  echo "$db"
}

check_vector_backend(){
  local prov="${SF_VECTOR_PROVIDER:-faiss}"
  local index="${SF_VECTOR_INDEX:-sf_kb_v1}"
  if [[ "$prov" == "faiss" ]]; then
    local f1="$DATAD/${index}.faiss"; local f2="$DATAD/${index}.index"
    [[ -f "$f1" || -f "$f2" ]] && ok "FAISS index present (${index})" || warn "FAISS index not found (${index})"
  else
    local url="${QDRANT_URL:-}"
    [[ -n "$url" ]] || { bad "Qdrant selected but QDRANT_URL empty"; return; }
    curl -fsS --max-time 3 "${url%/}/healthz" >/dev/null 2>&1 && ok "Qdrant healthz OK" || bad "Qdrant healthz failed"
  fi
}

bench_latency(){
  local N="${1:-10}"; local sum=0 okc=0
  have jq || warn "jq not found; latency check will be basic"
  for i in $(seq 1 "$N"); do
    local t0 t1 dt
    t0=$(date +%s%3N)
    curl -s -X POST "$API_URL/ask" -H 'Content-Type: application/json' -d '{"question":"ping"}' >/dev/null || true
    t1=$(date +%s%3N); dt=$((t1 - t0)); sum=$((sum + dt)); okc=$((okc + 1))
  done
  local avg=$((sum / (okc>0?okc:1)))
  info "Latency avg over ${okc} calls: ${avg} ms"
  [[ "$avg" -le 1500 ]] && ok "Latency p~avg OK (<=1500ms)" || warn "Latency high (~${avg}ms)"
}

check_logs(){
  local unit="$1"
  local n; n=$(journalctl -u "$unit" -n 300 --no-pager 2>/dev/null | grep -E "ERROR|Exception|Traceback" | wc -l || echo 0)
  [[ "$n" -eq 0 ]] && ok "Logs: $unit clean (no recent errors)" || warn "Logs: $unit has $n error lines (last 300)"
}

main(){
  echo "=== SF GO-LIVE GATE ==="
  load_env
  check_env_perms

  # خدمات
  check_service "${APP}-api"
  check_service "${APP}-runner"
  check_service "${APP}-bot"

  # API
  curl_ok "$API_URL/health" >/dev/null
  curl_ok "$API_URL" >/dev/null
  local ask; ask="$(curl -s -X POST "$API_URL/ask" -H 'Content-Type: application/json' -d '{"question":"اختبار جاهزية"}' || true)"
  [[ "$ask" =~ "answer" ]] && ok "/ask returns answer" || bad "/ask failed"

  # Runner
  local run; run="$(curl -s -X POST "$RUNNER_URL/run" -H 'Content-Type: application/json' -d '{"code":"print(1+1)","timeout":5}' || true)"
  [[ "$run" =~ "stdout" && "$run" =~ "2" ]] && ok "Runner executes code" || warn "Runner test failed"

  # قاعدة البيانات + جدول المعرفة
  local DBP; DBP="$(detect_db)"
  if [[ -f "$DBP" ]]; then
    ok "DB exists: $DBP"
    if have sqlite3; then
      sqlite_table_exists "$DBP" "knowledge_base" && ok "Table knowledge_base exists" || \
      { sqlite_table_exists "$DBP" "knowledge" && ok "Table knowledge exists" || warn "Knowledge table not found"; }
      # حجم الوعي بالموارد (2GB عتبة إرشادية)
      local sz; sz=$(stat -c%s "$DBP" 2>/dev/null || echo 0)
      local gb=$(( sz / 1024 / 1024 / 1024 ))
      info "DB size ≈ ${gb} GB"
      if [[ "$gb" -ge 2 ]]; then warn "DB exceeded 2GB threshold (consider cleanup & alert)"; fi
    else
      warn "sqlite3 not installed; skipping schema checks"
    fi
  else
    warn "DB not found ($DBP)"
  fi

  # متجهات
  check_vector_backend

  # تيليجرام
  telegram_getme
  telegram_send_test

  # السجلات
  check_logs "${APP}-api"
  check_logs "${APP}-runner"
  check_logs "${APP}-bot"

  # بنش بسيط
  bench_latency 10

  echo "=== DONE ==="
}

main
