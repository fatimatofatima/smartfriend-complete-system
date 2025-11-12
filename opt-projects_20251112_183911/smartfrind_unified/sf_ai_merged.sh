#!/bin/bash
# 🧠 SmartFrind AI - ملف مدمج
# 📅 تم الإنشاء: Sat Nov  8 05:25:36 +03 2025
# 🔄 دمج تلقائي من مصادر متعددة

echo "🚀 تشغيل ai المدمج..."

# ===================================================
# 📄 المصدر: /root/sf_ai_monitor.sh
# ===================================================
#!/bin/bash
echo "=== 🧠 مراقب النظام الذكي ==="
echo ""

# حالة الخدمات
echo "🔧 حالة الخدمات:"
systemctl is-active smartfrind-ai-gateway.service >/dev/null && echo "✅ AI Gateway: نشط" || echo "❌ AI Gateway: متوقف"
systemctl is-active smartfrind-gateway.service >/dev/null && echo "✅ Legacy Gateway: نشط" || echo "❌ Legacy Gateway: متوقف"

# حالة الـ APIs
echo ""
echo "🌐 حالة الـ APIs:"
curl -s http://127.0.0.1:8211/ping >/dev/null && echo "✅ API الذكي (8211): يعمل" || echo "❌ API الذكي (8211): لا يعمل"
curl -s http://127.0.0.1:8210/ping >/dev/null && echo "✅ API التقليدي (8210): يعمل" || echo "❌ API التقليدي (8210): لا يعمل"

# إحصائيات
echo ""
echo "📊 الإحصائيات:"
if curl -s http://127.0.0.1:8211/health >/dev/null; then
    stats=$(curl -s http://127.0.0.1:8211/health)
    echo "   الذكريات: $(echo $stats | python3 -c "import json,sys; d=json.load(sys.stdin); print(d.get('stats',{}).get('total_memories',0))")"
    echo "   المعرفة: $(echo $stats | python3 -c "import json,sys; d=json.load(sys.stdin); print(d.get('stats',{}).get('knowledge_items',0))")"
    echo "   التصنيفات: $(echo $stats | python3 -c "import json,sys; d=json.load(sys.stdin); print(d.get('stats',{}).get('categories_count',0))")"
fi

echo ""
echo "🔗 الروابط:"
echo "   API الذكي: http://127.0.0.1:8211"
echo "   API التقليدي: http://127.0.0.1:8210"

# ===================================================
# 📄 المصدر: /root/sf_ai_unifier.sh
# ===================================================
#!/usr/bin/env bash
set -Eeuo pipefail
umask 027

# =========[ ثابت ]=========
APP=smartfrind
ROOT=/opt/$APP
APPD="$ROOT/app"
PKG="$APPD/smartfrind"
VENV="$ROOT/venv"
UNIT="/etc/systemd/system/${APP}-gateway.service"
DROPIN_DIR="/etc/systemd/system/${APP}-gateway.service.d"
LOGD="/var/log/$APP"
VARD="/var/lib/$APP"
CONFD="/etc/$APP"
CONFF="$CONFD/config.env"
BACKUP="/var/backups/${APP}_$(date +%Y%m%d_%H%M%S)"
GATE_HOST=127.0.0.1
GATE_PORT=8210
CORE_PORT=8213

log(){ printf '[%(%F %T)T] %s\n' -1 "$*"; }
die(){ echo "ERR: $*" >&2; exit 1; }
need(){ command -v "$1" >/dev/null 2>&1 || die "missing: $1"; }

usage(){
  cat <<USG
sf_ai_unifier.sh --plan | --apply | --enable-memory | --disable-memory
  --plan            عرض ما سينفّذ وفحوص البيئة
  --apply           إصلاح التشغيل + watchdog + cron + اختبارات صحة
  --enable-memory   تفعيل ذاكرة دائمة اختيارية (SQLite) عبر drop-in
  --disable-memory  تعطيل الذاكرة وإرجاع ExecStart لوضعه الأصلي
USG
}

backup(){
  log "snapshot -> $BACKUP"
  mkdir -p "$BACKUP" "$LOGD" "$VARD"
  cp -a "$UNIT" "$BACKUP/" 2>/dev/null || true
  [ -d "$DROPIN_DIR" ] && cp -a "$DROPIN_DIR" "$BACKUP/" || true
  [ -d "$CONFD" ] && cp -a "$CONFD" "$BACKUP/" || true
  tar czf "$BACKUP/app.tgz" -C "$ROOT" app 2>/dev/null || true
  log "backup done"
}

fix_exec_chain(){
  log "fix exec chain"
  need findmnt
  if findmnt -no OPTIONS /opt | grep -q noexec; then
    log "remount /opt with exec"
    mount -o remount,exec /opt || true
  fi
  # إصلاح مفسر النظام لو كان 750
  [ -f /usr/bin/python3.10 ] && chmod 755 /usr/bin/python3.10 || true
  # venv/bin/python يجب أن يكون قابلًا للتنفيذ لمالك الخدمة
  if [ -L "$VENV/bin/python" ] || [ -f "$VENV/bin/python" ]; then
    chown smartfrind:smartfrind "$VENV/bin/python" 2>/dev/null || true
    chmod 750 "$VENV/bin/python" 2>/dev/null || true
  fi
}

normalize_service(){
  log "normalize gateway unit"
  need sed
  # إزالة أي drop-in PlanB سابق
  rm -f "$DROPIN_DIR"/10-planB.conf 2>/dev/null || true
  mkdir -p "$DROPIN_DIR"
  # تأكيد ExecStart على gateway_secure الافتراضي
  if grep -q 'uvicorn .*asgi_main:app' "$UNIT"; then
    sed -i 's#asgi_main:app#smartfrind.gateway_secure:app#g' "$UNIT"
  fi
  if ! grep -q 'smartfrind.gateway_secure:app' "$UNIT"; then
    sed -i 's#uvicorn .*:#uvicorn smartfrind.gateway_secure:app#g' "$UNIT" || true
  fi
  systemctl daemon-reload
}

install_ops(){
  log "install watchdog + cron"
  mkdir -p /usr/local/lib/$APP

  cat > /usr/local/lib/$APP/watchdog.sh <<'WCH'
#!/usr/bin/env bash
set -Eeuo pipefail
APP=smartfrind
URL="http://127.0.0.1:8210/ping"
LOG="/var/log/smartfrind/watchdog.log"
MAX_RETRIES=4
RETRY_DELAY=5
log(){ echo "[$(date '+%F %T')]" "$@" >> "$LOG"; }

if ! systemctl is-active --quiet ${APP}-gateway.service; then
  log "gateway inactive -> start"
  systemctl start ${APP}-gateway.service || true
  sleep 8
fi

ok=0
for i in $(seq 1 $MAX_RETRIES); do
  if curl -fsS --max-time 4 "$URL" >/dev/null 2>&1; then ok=1; break; fi
  sleep "$RETRY_DELAY"
done

if [ "$ok" -ne 1 ]; then
  log "ping failed -> restarting ${APP}-gateway.service"
  journalctl -u ${APP}-gateway.service -n 40 --no-pager >> "$LOG" 2>&1 || true
  systemctl restart ${APP}-gateway.service || true
fi
WCH
  chmod 750 /usr/local/lib/$APP/watchdog.sh
  chown smartfrind:smartfrind /usr/local/lib/$APP/watchdog.sh 2>/dev/null || true

  cat > /etc/systemd/system/${APP}-watchdog.service <<'UWS'
[Unit]
Description=SmartFrind Gateway watchdog (uses /ping)
After=network-online.target
Wants=network-online.target

[Service]
Type=oneshot
ExecStart=/usr/local/lib/smartfrind/watchdog.sh
UWS

  cat > /etc/systemd/system/${APP}-watchdog.timer <<'UWT'
[Unit]
Description=Run SmartFrind watchdog every minute

[Timer]
OnBootSec=90s
OnUnitActiveSec=60s
AccuracySec=10s
Unit=smartfrind-watchdog.service

[Install]
WantedBy=timers.target
UWT

  # Cron موحد
  cat > /etc/cron.d/${APP} <<'CRN'
*/5 * * * * root /usr/local/lib/smartfrind/alert-monitor.sh >/dev/null 2>&1
30 3 * * * root /usr/local/lib/smartfrind/backup.sh >/dev/null 2>&1
CRN
  chmod 644 /etc/cron.d/${APP}

  systemctl daemon-reload
  systemctl enable --now ${APP}-watchdog.timer
}

test_stack(){
  log "restart gateway"
  systemctl restart ${APP}-gateway.service
  sleep 3
  code=$(curl -s -o /dev/null -w '%{http_code}' http://$GATE_HOST:$GATE_PORT/ping || true)
  echo "[/ping] $code"
  if [ "$code" != "200" ]; then
    journalctl -u ${APP}-gateway.service -n 60 --no-pager | tail -n 40
    die "/ping failed"
  fi

  # اختبار health/extended عند توفر مفتاح API
  if [ -f "$CONFF" ]; then
    API_KEY=$(grep -m1 ^SMARTFRIND_API_KEY= "$CONFF" | cut -d= -f2 || true)
    if [ -n "$API_KEY" ]; then
      TOKEN=$(curl -s http://$GATE_HOST:$GATE_PORT/auth/token -H "X-API-Key: $API_KEY" -H 'Content-Type: application/json' -d '{"role":"operator","ttl_min":2}' | sed -n 's/.*"token":"\([^"]*\)".*/\1/p')
      [ -n "$TOKEN" ] && curl -s http://$GATE_HOST:$GATE_PORT/health/extended -H "X-API-Key: $API_KEY" -H "Authorization: Bearer $TOKEN" >/dev/null || true
      echo "[token] len=${#TOKEN}"
    fi
  fi
}

enable_memory(){
  log "enable persistent memory (optional)"
  mkdir -p "$PKG" "$DROPIN_DIR" "$VARD"
  # مخزن SQLite + راوتر
  cat > "$PKG/memory_store.py" <<'PY'
import sqlite3, time, os
DB_PATH = os.getenv("SMARTFRIND_MEMORY_DB", "/var/lib/smartfrind/memory.db")
os.makedirs(os.path.dirname(DB_PATH), exist_ok=True)
with sqlite3.connect(DB_PATH) as c:
    c.execute("CREATE TABLE IF NOT EXISTS kv (key TEXT PRIMARY KEY, value TEXT, ts INTEGER)")
def put(key: str, value: str):
    with sqlite3.connect(DB_PATH) as c:
        c.execute("INSERT INTO kv(key,value,ts) VALUES(?,?,?) ON CONFLICT(key) DO UPDATE SET value=excluded.value, ts=excluded.ts", (key, value, int(time.time())))
def get(key: str):
    with sqlite3.connect(DB_PATH) as c:
        cur = c.execute("SELECT value, ts FROM kv WHERE key=?", (key,))
        row = cur.fetchone()
        return None if row is None else {"value": row[0], "ts": row[1]}
def keys():
    with sqlite3.connect(DB_PATH) as c:
        return [r[0] for r in c.execute("SELECT key FROM kv ORDER BY ts DESC")]
PY

  cat > "$PKG/memory_api.py" <<'PY'
from fastapi import APIRouter, HTTPException
from pydantic import BaseModel
from . import memory_store as store

router = APIRouter()
class Item(BaseModel):
    key: str
    value: str

@router.post("/put")
def put_item(item: Item):
    store.put(item.key, item.value)
    return {"ok": True}

@router.get("/get")
def get_item(key: str):
    r = store.get(key)
    if r is None:
        raise HTTPException(status_code=404, detail="not found")
    return r

@router.get("/keys")
def list_keys():
    return {"keys": store.keys()}
PY

  # asgi_main يحمّل تطبيقك الأصلي ويضيف الراوتر عند تفعيل المتغير
  cat > "$APPD/asgi_main.py" <<'PY'
import os
from smartfrind.gateway_secure import app as base_app
if os.getenv("SMARTFRIND_MEMORY_ENABLED", "0") == "1":
    try:
        from smartfrind.memory_api import router as memory_router
        base_app.include_router(memory_router, prefix="/memory", tags=["memory"])
    except Exception as e:
        # لا نكسر الخدمة لو فشل الاستيراد
        pass
app = base_app
PY
  chown -R smartfrind:smartfrind "$APPD" "$PKG" 2>/dev/null || true
  chmod 640 "$PKG"/memory_*.py "$APPD/asgi_main.py" 2>/dev/null || true

  # Drop-in لتبديل ExecStart إلى asgi_main + تفعيل المتغيرات
  cat > "$DROPIN_DIR/20-asgi_main.conf" <<'DPN'
[Service]
Environment=SMARTFRIND_MEMORY_ENABLED=1
Environment=SMARTFRIND_MEMORY_DB=/var/lib/smartfrind/memory.db
ExecStart=
ExecStart=/opt/smartfrind/venv/bin/python -m uvicorn asgi_main:app --host 127.0.0.1 --port 8210 --workers 2 --proxy-headers --timeout-keep-alive 5 --limit-max-requests 1000
WorkingDirectory=/opt/smartfrind/app
User=smartfrind
Group=smartfrind
DPN

  systemctl daemon-reload
  systemctl restart ${APP}-gateway.service
  sleep 2
  code=$(curl -s -o /dev/null -w '%{http_code}' http://$GATE_HOST:$GATE_PORT/ping || true)
  echo "[/ping] $code"
  if [ "$code" != "200" ]; then
    journalctl -u ${APP}-gateway.service -n 80 --no-pager | tail -n 50
    die "memory enable failed"
  fi
  log "memory enabled"
}

disable_memory(){
  log "disable persistent memory"
  rm -f "$DROPIN_DIR/20-asgi_main.conf"
  systemctl daemon-reload
  systemctl restart ${APP}-gateway.service
  log "memory disabled"
}

fix_env_permissions(){
  # معالجة .env إن وُجدت ورفضت chown
  local envf="$ROOT/.env"
  [ -f "$envf" ] || return 0
  if ! chown root:root "$envf" 2>/dev/null; then
    command -v lsattr >/dev/null 2>&1 && lsattr "$envf" 2>/dev/null | grep -q ' i ' && chattr -i "$envf" || true
    chown root:root "$envf" 2>/dev/null || log "WARN: chown(.env) still blocked; تحقق من خصائص الملف أو ACL"
  fi
  chmod 600 "$envf" 2>/dev/null || true
}

main(){
  [ "$(id -u)" -eq 0 ] || die "run as root"
  case "${1:-}" in
    --plan)
      echo "mode=plan"
      echo "unit=$UNIT"
      echo "dropin=$DROPIN_DIR"
      echo "root=$ROOT"
      echo "venv_py=$(readlink -f "$VENV/bin/python" 2>/dev/null || echo 'n/a')"
      exit 0
      ;;
    --apply)
      need systemctl; need curl
      backup
      fix_exec_chain
      normalize_service
      fix_env_permissions
      install_ops
      test_stack
      echo "OK: apply done"
      ;;
    --enable-memory)
      enable_memory
      ;;
    --disable-memory)
      disable_memory
      ;;
    *)
      usage; exit 1;;
  esac
}
main "$@"

# ===================================================
# 📄 المصدر: /root/sf_ai_monitor.sh
# ===================================================
#!/bin/bash
echo "=== 🧠 مراقب النظام الذكي ==="
echo ""

# حالة الخدمات
echo "🔧 حالة الخدمات:"
systemctl is-active smartfrind-ai-gateway.service >/dev/null && echo "✅ AI Gateway: نشط" || echo "❌ AI Gateway: متوقف"
systemctl is-active smartfrind-gateway.service >/dev/null && echo "✅ Legacy Gateway: نشط" || echo "❌ Legacy Gateway: متوقف"

# حالة الـ APIs
echo ""
echo "🌐 حالة الـ APIs:"
curl -s http://127.0.0.1:8211/ping >/dev/null && echo "✅ API الذكي (8211): يعمل" || echo "❌ API الذكي (8211): لا يعمل"
curl -s http://127.0.0.1:8210/ping >/dev/null && echo "✅ API التقليدي (8210): يعمل" || echo "❌ API التقليدي (8210): لا يعمل"

# إحصائيات
echo ""
echo "📊 الإحصائيات:"
if curl -s http://127.0.0.1:8211/health >/dev/null; then
    stats=$(curl -s http://127.0.0.1:8211/health)
    echo "   الذكريات: $(echo $stats | python3 -c "import json,sys; d=json.load(sys.stdin); print(d.get('stats',{}).get('total_memories',0))")"
    echo "   المعرفة: $(echo $stats | python3 -c "import json,sys; d=json.load(sys.stdin); print(d.get('stats',{}).get('knowledge_items',0))")"
    echo "   التصنيفات: $(echo $stats | python3 -c "import json,sys; d=json.load(sys.stdin); print(d.get('stats',{}).get('categories_count',0))")"
fi

echo ""
echo "🔗 الروابط:"
echo "   API الذكي: http://127.0.0.1:8211"
echo "   API التقليدي: http://127.0.0.1:8210"

# ===================================================
# 📄 المصدر: /root/sf_ai_unifier.sh
# ===================================================
#!/usr/bin/env bash
set -Eeuo pipefail
umask 027

# =========[ ثابت ]=========
APP=smartfrind
ROOT=/opt/$APP
APPD="$ROOT/app"
PKG="$APPD/smartfrind"
VENV="$ROOT/venv"
UNIT="/etc/systemd/system/${APP}-gateway.service"
DROPIN_DIR="/etc/systemd/system/${APP}-gateway.service.d"
LOGD="/var/log/$APP"
VARD="/var/lib/$APP"
CONFD="/etc/$APP"
CONFF="$CONFD/config.env"
BACKUP="/var/backups/${APP}_$(date +%Y%m%d_%H%M%S)"
GATE_HOST=127.0.0.1
GATE_PORT=8210
CORE_PORT=8213

log(){ printf '[%(%F %T)T] %s\n' -1 "$*"; }
die(){ echo "ERR: $*" >&2; exit 1; }
need(){ command -v "$1" >/dev/null 2>&1 || die "missing: $1"; }

usage(){
  cat <<USG
sf_ai_unifier.sh --plan | --apply | --enable-memory | --disable-memory
  --plan            عرض ما سينفّذ وفحوص البيئة
  --apply           إصلاح التشغيل + watchdog + cron + اختبارات صحة
  --enable-memory   تفعيل ذاكرة دائمة اختيارية (SQLite) عبر drop-in
  --disable-memory  تعطيل الذاكرة وإرجاع ExecStart لوضعه الأصلي
USG
}

backup(){
  log "snapshot -> $BACKUP"
  mkdir -p "$BACKUP" "$LOGD" "$VARD"
  cp -a "$UNIT" "$BACKUP/" 2>/dev/null || true
  [ -d "$DROPIN_DIR" ] && cp -a "$DROPIN_DIR" "$BACKUP/" || true
  [ -d "$CONFD" ] && cp -a "$CONFD" "$BACKUP/" || true
  tar czf "$BACKUP/app.tgz" -C "$ROOT" app 2>/dev/null || true
  log "backup done"
}

fix_exec_chain(){
  log "fix exec chain"
  need findmnt
  if findmnt -no OPTIONS /opt | grep -q noexec; then
    log "remount /opt with exec"
    mount -o remount,exec /opt || true
  fi
  # إصلاح مفسر النظام لو كان 750
  [ -f /usr/bin/python3.10 ] && chmod 755 /usr/bin/python3.10 || true
  # venv/bin/python يجب أن يكون قابلًا للتنفيذ لمالك الخدمة
  if [ -L "$VENV/bin/python" ] || [ -f "$VENV/bin/python" ]; then
    chown smartfrind:smartfrind "$VENV/bin/python" 2>/dev/null || true
    chmod 750 "$VENV/bin/python" 2>/dev/null || true
  fi
}

normalize_service(){
  log "normalize gateway unit"
  need sed
  # إزالة أي drop-in PlanB سابق
  rm -f "$DROPIN_DIR"/10-planB.conf 2>/dev/null || true
  mkdir -p "$DROPIN_DIR"
  # تأكيد ExecStart على gateway_secure الافتراضي
  if grep -q 'uvicorn .*asgi_main:app' "$UNIT"; then
    sed -i 's#asgi_main:app#smartfrind.gateway_secure:app#g' "$UNIT"
  fi
  if ! grep -q 'smartfrind.gateway_secure:app' "$UNIT"; then
    sed -i 's#uvicorn .*:#uvicorn smartfrind.gateway_secure:app#g' "$UNIT" || true
  fi
  systemctl daemon-reload
}

install_ops(){
  log "install watchdog + cron"
  mkdir -p /usr/local/lib/$APP

  cat > /usr/local/lib/$APP/watchdog.sh <<'WCH'
#!/usr/bin/env bash
set -Eeuo pipefail
APP=smartfrind
URL="http://127.0.0.1:8210/ping"
LOG="/var/log/smartfrind/watchdog.log"
MAX_RETRIES=4
RETRY_DELAY=5
log(){ echo "[$(date '+%F %T')]" "$@" >> "$LOG"; }

if ! systemctl is-active --quiet ${APP}-gateway.service; then
  log "gateway inactive -> start"
  systemctl start ${APP}-gateway.service || true
  sleep 8
fi

ok=0
for i in $(seq 1 $MAX_RETRIES); do
  if curl -fsS --max-time 4 "$URL" >/dev/null 2>&1; then ok=1; break; fi
  sleep "$RETRY_DELAY"
done

if [ "$ok" -ne 1 ]; then
  log "ping failed -> restarting ${APP}-gateway.service"
  journalctl -u ${APP}-gateway.service -n 40 --no-pager >> "$LOG" 2>&1 || true
  systemctl restart ${APP}-gateway.service || true
fi
WCH
  chmod 750 /usr/local/lib/$APP/watchdog.sh
  chown smartfrind:smartfrind /usr/local/lib/$APP/watchdog.sh 2>/dev/null || true

  cat > /etc/systemd/system/${APP}-watchdog.service <<'UWS'
[Unit]
Description=SmartFrind Gateway watchdog (uses /ping)
After=network-online.target
Wants=network-online.target

[Service]
Type=oneshot
ExecStart=/usr/local/lib/smartfrind/watchdog.sh
UWS

  cat > /etc/systemd/system/${APP}-watchdog.timer <<'UWT'
[Unit]
Description=Run SmartFrind watchdog every minute

[Timer]
OnBootSec=90s
OnUnitActiveSec=60s
AccuracySec=10s
Unit=smartfrind-watchdog.service

[Install]
WantedBy=timers.target
UWT

  # Cron موحد
  cat > /etc/cron.d/${APP} <<'CRN'
*/5 * * * * root /usr/local/lib/smartfrind/alert-monitor.sh >/dev/null 2>&1
30 3 * * * root /usr/local/lib/smartfrind/backup.sh >/dev/null 2>&1
CRN
  chmod 644 /etc/cron.d/${APP}

  systemctl daemon-reload
  systemctl enable --now ${APP}-watchdog.timer
}

test_stack(){
  log "restart gateway"
  systemctl restart ${APP}-gateway.service
  sleep 3
  code=$(curl -s -o /dev/null -w '%{http_code}' http://$GATE_HOST:$GATE_PORT/ping || true)
  echo "[/ping] $code"
  if [ "$code" != "200" ]; then
    journalctl -u ${APP}-gateway.service -n 60 --no-pager | tail -n 40
    die "/ping failed"
  fi

  # اختبار health/extended عند توفر مفتاح API
  if [ -f "$CONFF" ]; then
    API_KEY=$(grep -m1 ^SMARTFRIND_API_KEY= "$CONFF" | cut -d= -f2 || true)
    if [ -n "$API_KEY" ]; then
      TOKEN=$(curl -s http://$GATE_HOST:$GATE_PORT/auth/token -H "X-API-Key: $API_KEY" -H 'Content-Type: application/json' -d '{"role":"operator","ttl_min":2}' | sed -n 's/.*"token":"\([^"]*\)".*/\1/p')
      [ -n "$TOKEN" ] && curl -s http://$GATE_HOST:$GATE_PORT/health/extended -H "X-API-Key: $API_KEY" -H "Authorization: Bearer $TOKEN" >/dev/null || true
      echo "[token] len=${#TOKEN}"
    fi
  fi
}

enable_memory(){
  log "enable persistent memory (optional)"
  mkdir -p "$PKG" "$DROPIN_DIR" "$VARD"
  # مخزن SQLite + راوتر
  cat > "$PKG/memory_store.py" <<'PY'
import sqlite3, time, os
DB_PATH = os.getenv("SMARTFRIND_MEMORY_DB", "/var/lib/smartfrind/memory.db")
os.makedirs(os.path.dirname(DB_PATH), exist_ok=True)
with sqlite3.connect(DB_PATH) as c:
    c.execute("CREATE TABLE IF NOT EXISTS kv (key TEXT PRIMARY KEY, value TEXT, ts INTEGER)")
def put(key: str, value: str):
    with sqlite3.connect(DB_PATH) as c:
        c.execute("INSERT INTO kv(key,value,ts) VALUES(?,?,?) ON CONFLICT(key) DO UPDATE SET value=excluded.value, ts=excluded.ts", (key, value, int(time.time())))
def get(key: str):
    with sqlite3.connect(DB_PATH) as c:
        cur = c.execute("SELECT value, ts FROM kv WHERE key=?", (key,))
        row = cur.fetchone()
        return None if row is None else {"value": row[0], "ts": row[1]}
def keys():
    with sqlite3.connect(DB_PATH) as c:
        return [r[0] for r in c.execute("SELECT key FROM kv ORDER BY ts DESC")]
PY

  cat > "$PKG/memory_api.py" <<'PY'
from fastapi import APIRouter, HTTPException
from pydantic import BaseModel
from . import memory_store as store

router = APIRouter()
class Item(BaseModel):
    key: str
    value: str

@router.post("/put")
def put_item(item: Item):
    store.put(item.key, item.value)
    return {"ok": True}

@router.get("/get")
def get_item(key: str):
    r = store.get(key)
    if r is None:
        raise HTTPException(status_code=404, detail="not found")
    return r

@router.get("/keys")
def list_keys():
    return {"keys": store.keys()}
PY

  # asgi_main يحمّل تطبيقك الأصلي ويضيف الراوتر عند تفعيل المتغير
  cat > "$APPD/asgi_main.py" <<'PY'
import os
from smartfrind.gateway_secure import app as base_app
if os.getenv("SMARTFRIND_MEMORY_ENABLED", "0") == "1":
    try:
        from smartfrind.memory_api import router as memory_router
        base_app.include_router(memory_router, prefix="/memory", tags=["memory"])
    except Exception as e:
        # لا نكسر الخدمة لو فشل الاستيراد
        pass
app = base_app
PY
  chown -R smartfrind:smartfrind "$APPD" "$PKG" 2>/dev/null || true
  chmod 640 "$PKG"/memory_*.py "$APPD/asgi_main.py" 2>/dev/null || true

  # Drop-in لتبديل ExecStart إلى asgi_main + تفعيل المتغيرات
  cat > "$DROPIN_DIR/20-asgi_main.conf" <<'DPN'
[Service]
Environment=SMARTFRIND_MEMORY_ENABLED=1
Environment=SMARTFRIND_MEMORY_DB=/var/lib/smartfrind/memory.db
ExecStart=
ExecStart=/opt/smartfrind/venv/bin/python -m uvicorn asgi_main:app --host 127.0.0.1 --port 8210 --workers 2 --proxy-headers --timeout-keep-alive 5 --limit-max-requests 1000
WorkingDirectory=/opt/smartfrind/app
User=smartfrind
Group=smartfrind
DPN

  systemctl daemon-reload
  systemctl restart ${APP}-gateway.service
  sleep 2
  code=$(curl -s -o /dev/null -w '%{http_code}' http://$GATE_HOST:$GATE_PORT/ping || true)
  echo "[/ping] $code"
  if [ "$code" != "200" ]; then
    journalctl -u ${APP}-gateway.service -n 80 --no-pager | tail -n 50
    die "memory enable failed"
  fi
  log "memory enabled"
}

disable_memory(){
  log "disable persistent memory"
  rm -f "$DROPIN_DIR/20-asgi_main.conf"
  systemctl daemon-reload
  systemctl restart ${APP}-gateway.service
  log "memory disabled"
}

fix_env_permissions(){
  # معالجة .env إن وُجدت ورفضت chown
  local envf="$ROOT/.env"
  [ -f "$envf" ] || return 0
  if ! chown root:root "$envf" 2>/dev/null; then
    command -v lsattr >/dev/null 2>&1 && lsattr "$envf" 2>/dev/null | grep -q ' i ' && chattr -i "$envf" || true
    chown root:root "$envf" 2>/dev/null || log "WARN: chown(.env) still blocked; تحقق من خصائص الملف أو ACL"
  fi
  chmod 600 "$envf" 2>/dev/null || true
}

main(){
  [ "$(id -u)" -eq 0 ] || die "run as root"
  case "${1:-}" in
    --plan)
      echo "mode=plan"
      echo "unit=$UNIT"
      echo "dropin=$DROPIN_DIR"
      echo "root=$ROOT"
      echo "venv_py=$(readlink -f "$VENV/bin/python" 2>/dev/null || echo 'n/a')"
      exit 0
      ;;
    --apply)
      need systemctl; need curl
      backup
      fix_exec_chain
      normalize_service
      fix_env_permissions
      install_ops
      test_stack
      echo "OK: apply done"
      ;;
    --enable-memory)
      enable_memory
      ;;
    --disable-memory)
      disable_memory
      ;;
    *)
      usage; exit 1;;
  esac
}
main "$@"

# ===================================================
# 📄 المصدر: /root/smartfrind_ai_doctor.sh
# ===================================================
#!/bin/bash
set -Eeuo pipefail
export LC_ALL=C

# ألوان ومؤثرات
RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'; BLUE='\033[0;34m'; NC='\033[0m'
log() { echo -e "${BLUE}[AI-DOCTOR]${NC} $*"; }
ok() { echo -e "${GREEN}✅${NC} $*"; }
warn() { echo -e "${YELLOW}⚠️${NC} $*"; }
die() { echo -e "${RED}❌${NC} $*" >&2; exit 1; }

# المتغيرات الأساسية
APP="smartfrind"
ROOT="/opt/$APP"
APPD="$ROOT/app"
PKG="$APPD/$APP"
VENV="$ROOT/venv"
DATAD="$ROOT/data"
LOGD="/var/log/$APP"
SYSD="/etc/systemd/system"
ENVF="$ROOT/.env"
DB="$DATAD/memory.sqlite"
PORT="8210"

# ---------- الفحص الذكي للنظام ----------
check_system() {
    log "بدء الفحص الذكي الشامل للنظام..."
    
    # فحص المسارات
    local missing_dirs=()
    for dir in "$ROOT" "$APPD" "$PKG" "$DATAD" "$LOGD"; do
        [ -d "$dir" ] || missing_dirs+=("$dir")
    done
    
    if [ ${#missing_dirs[@]} -gt 0 ]; then
        warn "المسارات الناقصة: ${missing_dirs[*]}"
        mkdir -p "${missing_dirs[@]}"
        ok "تم إنشاء المسارات الناقصة"
    fi
    
    # فحص الاعتمادات
    local missing_deps=()
    for cmd in python3 sqlite3 curl jq systemctl; do
        command -v "$cmd" >/dev/null || missing_deps+=("$cmd")
    done
    
    if [ ${#missing_deps[@]} -gt 0 ]; then
        die "الاعتمادات الناقصة: ${missing_deps[*]} - الرجاء تثبيتها أولاً"
    fi
    
    # فحص البيئة الافتراضية
    if [ ! -f "$VENV/bin/python" ]; then
        warn "البيئة الافتراضية غير موجودة - جاري الإنشاء..."
        python3 -m venv "$VENV" || die "فشل إنشاء البيئة الافتراضية"
        ok "تم إنشاء البيئة الافتراضية"
    fi
    
    # فحص تبعات Python
    local required_packages=("fastapi" "uvicorn" "requests" "bs4" "lxml" "numpy")
    for pkg in "${required_packages[@]}"; do
        if ! "$VENV/bin/python" -c "import $pkg" 2>/dev/null; then
            warn "حزمة $pkg غير مثبتة - جاري التثبيت..."
            "$VENV/bin/pip" install -q "$pkg" || warn "فشل تثبيت $pkg"
        fi
    done
    
    ok "الفحص النظامي مكتمل"
}

# ---------- إنشاء/تحديث قاعدة البيانات ----------
setup_database() {
    log "تهيئة قاعدة البيانات الذكية..."
    
    # إنشاء مخطط متكامل
    cat > /tmp/smartfrind_schema_v4.3.sql <<'SQL'
PRAGMA foreign_keys=ON;
PRAGMA journal_mode=WAL;
PRAGMA wal_autocheckpoint=1000;
PRAGMA synchronous=NORMAL;

-- الجداول الأساسية
CREATE TABLE IF NOT EXISTS knowledge_base(
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  title TEXT, raw_data TEXT NOT NULL, category TEXT NOT NULL,
  analysis_summary TEXT,
  confidence_score REAL DEFAULT 0.7,
  importance_score REAL DEFAULT 0.5,
  source_link TEXT, tags TEXT, page_title TEXT,
  checksum TEXT UNIQUE,
  date_learned DATETIME DEFAULT CURRENT_TIMESTAMP,
  deleted_at DATETIME
);

CREATE VIRTUAL TABLE IF NOT EXISTS kb_fts USING fts5(
  title, raw_data, category, tags,
  content='knowledge_base', content_rowid='id',
  tokenize='unicode61'
);

-- التفاعلات والقياسات
CREATE TABLE IF NOT EXISTS interactions(
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  session_id TEXT, user_id TEXT,
  user_input TEXT NOT NULL, ai_response TEXT,
  intent_type TEXT, latency_ms INTEGER, error_code TEXT,
  timestamp DATETIME DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE IF NOT EXISTS system_metrics(
  metric_name TEXT PRIMARY KEY, metric_value INTEGER DEFAULT 0,
  last_updated DATETIME DEFAULT CURRENT_TIMESTAMP
);

-- الذاكرة والتفويض
CREATE TABLE IF NOT EXISTS memories(
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  user_id TEXT NOT NULL, mem_type TEXT NOT NULL, content TEXT NOT NULL,
  importance REAL NOT NULL DEFAULT 0.5,
  created_at INTEGER NOT NULL DEFAULT (strftime('%s','now')),
  content_hash TEXT NOT NULL,
  UNIQUE(user_id, content_hash) ON CONFLICT IGNORE
);

CREATE TABLE IF NOT EXISTS executive_decisions(
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  user_id TEXT, command TEXT NOT NULL,
  intent_classified TEXT, risk_assessment TEXT,
  decision_taken TEXT, reasoning TEXT,
  timestamp DATETIME DEFAULT CURRENT_TIMESTAMP
);

-- جداول الاستيراد والكاش
CREATE TABLE IF NOT EXISTS bot_commands(
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  name TEXT UNIQUE, description TEXT, intent TEXT,
  created_at DATETIME DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE IF NOT EXISTS api_catalog(
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  method TEXT, path TEXT, summary TEXT, auth TEXT,
  created_at DATETIME DEFAULT CURRENT_TIMESTAMP,
  UNIQUE(method, path)
);

CREATE TABLE IF NOT EXISTS web_cache(
  url TEXT PRIMARY KEY, title TEXT, content TEXT, 
  fetched_at DATETIME DEFAULT CURRENT_TIMESTAMP
);

-- حالة النظام
CREATE TABLE IF NOT EXISTS system_state(
  id INTEGER PRIMARY KEY CHECK (id=1), 
  version TEXT DEFAULT 'v4.3',
  last_health_check DATETIME,
  total_knowledge_items INTEGER DEFAULT 0,
  total_interactions INTEGER DEFAULT 0,
  auto_learn_enabled INTEGER DEFAULT 1
);
INSERT OR IGNORE INTO system_state(id) VALUES(1);

-- Triggers للـ FTS
CREATE TRIGGER IF NOT EXISTS kb_ai AFTER INSERT ON knowledge_base BEGIN
  INSERT INTO kb_fts(rowid,title,raw_data,category,tags)
  VALUES (new.id,new.title,new.raw_data,new.category,new.tags);
END;

CREATE TRIGGER IF NOT EXISTS kb_au AFTER UPDATE ON knowledge_base BEGIN
  UPDATE kb_fts SET title=new.title, raw_data=new.raw_data, category=new.category, tags=new.tags
  WHERE rowid=new.id;
END;

CREATE TRIGGER IF NOT EXISTS kb_ad AFTER DELETE ON knowledge_base BEGIN
  DELETE FROM kb_fts WHERE rowid=old.id;
END;
SQL

    # تطبيق المخطط
    if [ -f "$DB" ]; then
        warn "قاعدة البيانات موجودة - جاري التحديث الآمن..."
        sqlite3 "$DB" ".schema" > /tmp/old_schema.txt
    fi
    
    sqlite3 "$DB" < /tmp/smartfrind_schema_v4.3.sql
    ok "قاعدة البيانات مهيأة ومحدثة"
}

# ---------- إنشاء حزمة Python المتكاملة ----------
create_python_package() {
    log "إنشاء الحزمة البرمجية المتكاملة..."
    
    # هيكل الحزمة
    mkdir -p "$PKG"
    
    # __init__.py
    cat > "$PKG/__init__.py" <<'PY'
"""
SmartFrind v4.3 - الذكاء الاصطناعي المتكامل
نظام معرفي متكامل مع ذاكرة مستمرة وتعلم تلقائي
"""
__version__ = "4.3.0"
__author__ = "SmartFrind AI System"
PY

    # config.py محسن
    cat > "$PKG/config.py" <<'PY'
import os
from typing import Dict, Any

class Config:
    """إعدادات ذكية للنظام"""
    
    # المسارات
    DB_PATH = os.getenv("SF_DB", "/opt/smartfrind/data/memory.sqlite")
    LOG_DIR = "/var/log/smartfrind"
    
    # إعدادات LLM
    LLM_API_KEY = os.getenv("LLM_API_KEY", "")
    LLM_ENDPOINT = os.getenv("LLM_ENDPOINT", "https://api.openai.com/v1")
    LLM_MODEL = os.getenv("LLM_MODEL", "gpt-4o-mini")
    
    # التليجرام (اختياري)
    TELEGRAM_BOT_TOKEN = os.getenv("TELEGRAM_BOT_TOKEN", "")
    TELEGRAM_CHAT_ID = os.getenv("TELEGRAM_CHAT_ID", "")
    
    # إعدادات الأداء
    MAX_DB_SIZE_MB = 500
    FTS_OPTIMIZE_INTERVAL = 1000
    
    @classmethod
    def validate(cls) -> Dict[str, Any]:
        """التحقق من صحة الإعدادات"""
        issues = []
        
        if not cls.LLM_API_KEY:
            issues.append("LLM_API_KEY غير مضبوط - الإجابات ستكون محدودة")
        
        if not os.path.exists(os.path.dirname(cls.DB_PATH)):
            issues.append(f"مسار قاعدة البيانات غير موجود: {cls.DB_PATH}")
        
        return {
            "valid": len(issues) == 0,
            "issues": issues,
            "llm_configured": bool(cls.LLM_API_KEY)
        }

# نسخة مبسطة للاستيراد
DB = Config.DB_PATH
LLM_API_KEY = Config.LLM_API_KEY
LLM_ENDPOINT = Config.LLM_ENDPOINT
LLM_MODEL = Config.LLM_MODEL
TELEGRAM_BOT_TOKEN = Config.TELEGRAM_BOT_TOKEN
TELEGRAM_CHAT_ID = Config.TELEGRAM_CHAT_ID
PY

    # db.py متقدم
    cat > "$PKG/db.py" <<'PY'
import os, sqlite3, time, logging
from typing import Optional, List, Dict, Any
from .config import Config

logger = logging.getLogger(__name__)

class DatabaseManager:
    """مدير قاعدة البيانات الذكي"""
    
    def __init__(self):
        self.db_path = Config.DB_PATH
        self._ensure_db_dir()
    
    def _ensure_db_dir(self):
        """التأكد من وجود مجلد قاعدة البيانات"""
        os.makedirs(os.path.dirname(self.db_path), exist_ok=True)
    
    def connect(self) -> sqlite3.Connection:
        """إنشاء اتصال بقاعدة البيانات"""
        conn = sqlite3.connect(self.db_path, check_same_thread=False)
        conn.row_factory = sqlite3.Row
        conn.execute("PRAGMA foreign_keys=ON")
        conn.execute("PRAGMA journal_mode=WAL")
        return conn
    
    def health_check(self) -> Dict[str, Any]:
        """فحص صحة قاعدة البيانات"""
        try:
            with self.connect() as conn:
                # فحص الجداول الأساسية
                tables = conn.execute("""
                    SELECT name FROM sqlite_master 
                    WHERE type='table' AND name IN ('knowledge_base', 'interactions', 'memories')
                """).fetchall()
                
                # إحصائيات سريعة
                kb_count = conn.execute("SELECT COUNT(*) FROM knowledge_base").fetchone()[0]
                int_count = conn.execute("SELECT COUNT(*) FROM interactions").fetchone()[0]
                mem_count = conn.execute("SELECT COUNT(*) FROM memories").fetchone()[0]
                
                return {
                    "status": "healthy",
                    "tables_found": len(tables),
                    "knowledge_items": kb_count,
                    "interactions": int_count,
                    "memories": mem_count,
                    "db_size_mb": os.path.getsize(self.db_path) / (1024 * 1024) if os.path.exists(self.db_path) else 0
                }
        except Exception as e:
            return {"status": "unhealthy", "error": str(e)}
    
    def optimize(self):
        """تحسين أداء قاعدة البيانات"""
        try:
            with self.connect() as conn:
                conn.execute("PRAGMA optimize")
                conn.execute("VACUUM")
                logger.info("تم تحسين قاعدة البيانات")
        except Exception as e:
            logger.error(f"فشل تحسين قاعدة البيانات: {e}")

# وظائف مساعدة للتوافق
def connect():
    return DatabaseManager().connect()

def scalar(query: str, args: tuple = ()) -> Optional[Any]:
    """تنفيذ استعلام وإرجاع قيمة مفردة"""
    with connect() as conn:
        result = conn.execute(query, args).fetchone()
        return result[0] if result else None

def size_mb() -> float:
    """حجم قاعدة البيانات بالميجابايت"""
    try:
        return os.path.getsize(Config.DB_PATH) / (1024 * 1024)
    except:
        return 0.0

def incr_metric(name: str):
    """زيادة عداد المقياس"""
    try:
        with connect() as conn:
            conn.execute("""
                INSERT INTO system_metrics(metric_name, metric_value) 
                VALUES(?, 1)
                ON CONFLICT(metric_name) DO UPDATE SET 
                metric_value = metric_value + 1,
                last_updated = CURRENT_TIMESTAMP
            """, (name,))
            conn.commit()
    except Exception as e:
        logger.error(f"فشل تحديث المقياس {name}: {e}")
PY

    # ivs.py محسن
    cat > "$PKG/ivs.py" <<'PY'
import re, math, hashlib
from typing import Dict, List
from .db import DatabaseManager

class IVSAnalyzer:
    """محلل جودة المعلومات (Information Value Score)"""
    
    # مصارد موثوقة مع أوزان
    TRUSTED_SOURCES = {
        "lilianweng.github.io": 0.9,
        "huggingface.co": 0.85,
        "openai.com": 0.88,
        "arxiv.org": 0.82,
        "github.com": 0.75,
        "stackoverflow.com": 0.7,
        "towardsdatascience.com": 0.72,
        "medium.com": 0.65,
        "wikipedia.org": 0.8
    }
    
    def __init__(self):
        self.db = DatabaseManager()
    
    def calculate_ivs(self, title: str, content: str, source: str, category: str) -> Dict[str, float]:
        """حساب درجة جودة المعلومات"""
        
        # 1. موثوقية المصدر (35%)
        authority = self._calculate_authority(source)
        
        # 2. الحداثة (25%) - نفترض أن كل شيء جديد في البداية
        recency = 0.9
        
        # 3. الجدة (20%)
        novelty = self._calculate_novelty(content)
        
        # 4. الاتساق (10%)
        consistency = self._calculate_consistency(content, category)
        
        # 5. الطلب (10%)
        demand = self._calculate_demand(content)
        
        # الحساب النهائي
        final_score = (
            0.35 * authority +
            0.25 * recency + 
            0.20 * novelty +
            0.10 * consistency +
            0.10 * demand
        )
        
        return {
            "ivs_score": round(final_score, 3),
            "authority": authority,
            "novelty": novelty,
            "components": {
                "authority": authority,
                "recency": recency,
                "novelty": novelty,
                "consistency": consistency,
                "demand": demand
            }
        }
    
    def _calculate_authority(self, source: str) -> float:
        """حساب موثوقية المصدر"""
        if not source:
            return 0.3
        
        domain = self._extract_domain(source)
        return self.TRUSTED_SOURCES.get(domain, 0.5)
    
    def _extract_domain(self, url: str) -> str:
        """استخراج النطاق من الرابط"""
        if not url:
            return ""
        match = re.search(r"https?://([^/]+)/?", url)
        return match.group(1).lower() if match else ""
    
    def _calculate_novelty(self, content: str) -> float:
        """حساب درجة الجدة"""
        if len(content) < 100:
            return 0.8  # المحتوى القصير يعتبر جديد
        
        # تحليل بسيط للتميز (يمكن تطويره لاحقاً)
        unique_ratio = len(set(content.split())) / max(1, len(content.split()))
        return min(0.95, 0.3 + unique_ratio * 0.65)
    
    def _calculate_consistency(self, content: str, category: str) -> float:
        """حساب درجة الاتساق"""
        # تحقق بسيط من الاتساق الداخلي
        sentences = re.split(r'[.!?]+', content)
        if len(sentences) < 2:
            return 0.6
        
        # نسبة الجمل المتماسكة (تحقق بسيط)
        coherent_sentences = sum(1 for s in sentences if len(s.split()) >= 3)
        coherence_ratio = coherent_sentences / len(sentences)
        
        return 0.4 + coherence_ratio * 0.6
    
    def _calculate_demand(self, content: str) -> float:
        """تقدير الطلب على هذا النوع من المحتوى"""
        # كلمات مفتاحية مطلوبة
        high_demand_keywords = [
            'ai', 'machine learning', 'deep learning', 'python', 'tensorflow',
            'pytorch', 'transformer', 'gpt', 'llm', 'rag', 'nlp',
            'الذكاء', 'تعلم', 'آلي', 'برمجة', 'شبكة', 'عصبية'
        ]
        
        content_lower = content.lower()
        matches = sum(1 for keyword in high_demand_keywords if keyword in content_lower)
        
        return min(1.0, matches * 0.1)

# وظائف التوافق
def calculate_ivs(title: str, content: str, source: str, category: str) -> Dict[str, float]:
    return IVSAnalyzer().calculate_ivs(title, content, source, category)

def accept_record(text: str, source: str) -> bool:
    """قبول أو رفض السجل بناء على معايير الجودة"""
    if len(text.strip()) < 150:
        return False
    if not source:
        return False
    
    ivs_result = calculate_ivs("", text, source, "")
    return ivs_result["ivs_score"] >= 0.6
PY

    # api.py رئيسي متكامل
    cat > "$PKG/api.py" <<'PY'
from fastapi import FastAPI, HTTPException
from pydantic import BaseModel
from typing import List, Dict, Any, Optional
import time, logging

from .config import Config
from .db import DatabaseManager, scalar, incr_metric
from .ivs import IVSAnalyzer, accept_record

# إعداد التسجيل
logging.basicConfig(level=logging.INFO)
logger = logging.getLogger(__name__)

app = FastAPI(
    title="SmartFrind AI System",
    description="نظام ذكاء اصطناعي متكامل مع ذاكرة مستمرة وتعلم تلقائي",
    version="4.3.0",
    docs_url="/docs",
    redoc_url="/redoc"
)

# نماذج البيانات
class HealthResponse(BaseModel):
    status: str
    version: str
    kb_items: int
    interactions: int
    db_size_mb: float
    llm_configured: bool

class AskRequest(BaseModel):
    question: str
    user_id: str = "user"

class AskResponse(BaseModel):
    answer: str
    citations: List[Dict[str, Any]]
    latency_ms: int

class IngestRequest(BaseModel):
    title: str
    text: str
    category: str = "General"
    tags: str = ""
    source_link: str

class IngestResponse(BaseModel):
    ok: bool
    ivs_score: Optional[float] = None
    reason: Optional[str] = None

# routes الأساسية
@app.get("/", include_in_schema=False)
async def root():
    return {
        "message": "مرحباً بكم في SmartFrind AI System",
        "version": "4.3.0",
        "status": "نشط",
        "docs": "/docs"
    }

@app.get("/health", response_model=HealthResponse)
async def health_check():
    """فحص صحة النظام الشامل"""
    db_manager = DatabaseManager()
    health_info = db_manager.health_check()
    
    config_status = Config.validate()
    
    return HealthResponse(
        status=health_info.get("status", "unknown"),
        version="4.3.0",
        kb_items=health_info.get("knowledge_items", 0),
        interactions=health_info.get("interactions", 0),
        db_size_mb=health_info.get("db_size_mb", 0),
        llm_configured=config_status["llm_configured"]
    )

@app.post("/ask", response_model=AskResponse)
async def ask_question(request: AskRequest):
    """طرح سؤال على النظام"""
    start_time = time.time()
    
    # محاكاة الإجابة (سيتم تطويرها لاحقاً)
    answer = "هذا نظام SmartFrind الإصدار 4.3. أنا هنا لمساعدتك في المواضيع التقنية والمعرفية."
    citations = [{"id": 1, "source": "system", "confidence": 0.9}]
    
    # تسجيل التفاعل
    try:
        with DatabaseManager().connect() as conn:
            conn.execute("""
                INSERT INTO interactions 
                (session_id, user_id, user_input, ai_response, intent_type, latency_ms)
                VALUES (?, ?, ?, ?, ?, ?)
            """, ("auto", request.user_id, request.question, answer, "query", int((time.time() - start_time) * 1000)))
            conn.commit()
    except Exception as e:
        logger.error(f"فشل تسجيل التفاعل: {e}")
    
    incr_metric("questions_asked")
    
    return AskResponse(
        answer=answer,
        citations=citations,
        latency_ms=int((time.time() - start_time) * 1000)
    )

@app.post("/ingest", response_model=IngestResponse)
async def ingest_knowledge(request: IngestRequest):
    """إدخال معرفة جديدة إلى النظام"""
    
    # فحص الجودة
    if not accept_record(request.text, request.source_link):
        return IngestResponse(ok=False, reason="REJECTED_QUALITY")
    
    # حساب IVS
    ivs_analyzer = IVSAnalyzer()
    ivs_result = ivs_analyzer.calculate_ivs(
        request.title, request.text, request.source_link, request.category
    )
    
    if ivs_result["ivs_score"] < 0.6:
        return IngestResponse(ok=False, reason="REJECTED_LOW_IVS", ivs_score=ivs_result["ivs_score"])
    
    # حفظ في قاعدة البيانات
    try:
        with DatabaseManager().connect() as conn:
            conn.execute("""
                INSERT INTO knowledge_base 
                (title, raw_data, category, confidence_score, importance_score, source_link, tags, page_title, checksum)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
            """, (
                request.title, request.text, request.category, 0.7, 
                ivs_result["ivs_score"], request.source_link, request.tags,
                request.title, f"hash_{hash(request.text) & 0xFFFFFFFF}"
            ))
            conn.commit()
    except Exception as e:
        logger.error(f"فشل إدخال المعرفة: {e}")
        return IngestResponse(ok=False, reason="DATABASE_ERROR")
    
    incr_metric("knowledge_ingested")
    return IngestResponse(ok=True, ivs_score=ivs_result["ivs_score"])

@app.get("/system/stats")
async def system_statistics():
    """إحصائيات النظام"""
    with DatabaseManager().connect() as conn:
        stats = conn.execute("""
            SELECT 
                (SELECT COUNT(*) FROM knowledge_base) as total_knowledge,
                (SELECT COUNT(*) FROM interactions) as total_interactions,
                (SELECT COUNT(*) FROM memories) as total_memories,
                (SELECT COUNT(*) FROM bot_commands) as total_commands,
                (SELECT metric_value FROM system_metrics WHERE metric_name='questions_asked') as questions_asked
        """).fetchone()
        
        recent_activity = conn.execute("""
            SELECT intent_type, COUNT(*) as count 
            FROM interactions 
            WHERE timestamp > datetime('now', '-1 day')
            GROUP BY intent_type
        """).fetchall()
    
    return {
        "total_knowledge": stats["total_knowledge"],
        "total_interactions": stats["total_interactions"],
        "total_memories": stats["total_memories"],
        "total_commands": stats["total_commands"],
        "questions_asked": stats["questions_asked"] or 0,
        "recent_activity": [dict(row) for row in recent_activity]
    }

if __name__ == "__main__":
    import uvicorn
    uvicorn.run(app, host="0.0.0.0", port=8210, log_level="info")
PY

    ok "الحزمة البرمجية المتكاملة جاهزة"
}

# ---------- إعداد systemd services ----------
setup_systemd_services() {
    log "إعداد خدمات النظام الذكية..."
    
    # service file رئيسي
    cat > "$SYSD/smartfrind-api.service" <<EOF
[Unit]
Description=SmartFrind AI API Server v4.3
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
User=root
EnvironmentFile=$ENVF
Environment=PYTHONPATH=$APPD
WorkingDirectory=$APPD
ExecStart=$VENV/bin/uvicorn smartfrind.api:app --host 0.0.0.0 --port $PORT --workers 2 --proxy-headers
ExecReload=/bin/kill -HUP \$MAINPID
Restart=always
RestartSec=3
StandardOutput=journal
StandardError=journal

# الأمان
NoNewPrivileges=yes
ProtectSystem=strict
ProtectHome=yes
ReadWritePaths=$ROOT /var/log/smartfrind
PrivateTmp=yes

[Install]
WantedBy=multi-user.target
