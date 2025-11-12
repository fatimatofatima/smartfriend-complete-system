#!/usr/bin/env bash
set -Eeuo pipefail
umask 027

# --------- ثوابت العمل ---------
APP="smartfrind"
ROOT="/opt/$APP"
APPD="$ROOT/app"
BIND="$ROOT/bin"
VARD="/var/lib/$APP"
LOGD="/var/log/$APP"
SEEDD="$APPD/.seed"
BKD="$ROOT/backups"
ENVF="/etc/$APP.env"
JOUR_DROP="/etc/systemd/journald.conf.d/$APP.conf"
API_UNIT="/etc/systemd/system/$APP-api.service"
BOT_UNIT="/etc/systemd/system/$APP-bot.service"
GUARD_UNIT="/etc/systemd/system/$APP-guard.service"
GUARD_TIMER="/etc/systemd/system/$APP-guard.timer"
BOT_PATH="/etc/systemd/system/$APP-bot.path"
CTL="$BIND/${APP}ctl"

API="$APPD/${APP}_api.py"
BOT="$APPD/${APP}_bot.py"
BOT_SEED="$SEEDD/${APP}_bot.py.seed"
BOT_SHA="$SEEDD/${APP}_bot.sha256"
GUARD="$BIND/${APP}-guard.sh"
BK_SCRIPT="$BIND/${APP}-backup.sh"

PYV="$ROOT/venv"
PY="$PYV/bin/python"
PIP="$PYV/bin/pip"

# ——— التوكن والهوية ———
TOKEN_CONST="7985788141:AAFDi1-4xxKkZS2DmsR_XuBlzCW3ZIp1RJI"
BOT_USER="SmartFrindbot"
ADMIN_ID="795444729"

# --------- أدوات سجل ---------
GREEN='\033[0;32m'; YLW='\033[1;33m'; RED='\033[0;31m'; NC='\033[0m'
log(){ echo -e "${GREEN}[+][$APP]${NC} $*"; }
warn(){ echo -e "${YLW}[!][$APP]${NC} $*"; }
die(){ echo -e "${RED}[x][$APP]${NC} $*"; exit 1; }

# --------- فحص تمهيدي ---------
preflight(){
  [[ $EUID -eq 0 ]] || die "يتطلب root"
  command -v systemctl >/dev/null || die "systemd غير متاح"
  mkdir -p "$ROOT" "$APPD" "$BIND" "$VARD" "$LOGD" "$SEEDD" "$BKD"
  # قياسات أساسية
  OS=$(grep -oP '(?<=^PRETTY_NAME=).+' /etc/os-release | tr -d '"') || OS=$(uname -a)
  DISK=$(df -Pk / | awk 'END{print $4}')
  MEM=$(awk '/MemAvailable/{print int($2/1024)}' /proc/meminfo)
  NET="OK"; ping -c1 -W2 1.1.1.1 >/dev/null 2>&1 || NET="WARN"
  cat > "$LOGD/readiness.json" <<J
{"os":$([ -n "$OS" ] && echo "\"$OS\"" || echo "\"?\"" ),"disk_mb":$DISK,"mem_mb":$MEM,"net":"$NET","ts":"$(date -Iseconds)"}
J
  log "تقرير الجاهزية: $LOGD/readiness.json"
  [[ ${DISK:-0} -lt 512000 ]] && warn "مساحة الجذر < 500GB؟ ($DISK MB)" || true
  [[ ${MEM:-0}  -lt 512     ]] && warn "الذاكرة المتاحة < 512MB" || true
}

# --------- نسخ احتياطي واضح ---------
backup_now(){
  TS=$(date +%Y%m%d_%H%M%S)
  INC="$BKD/include.list"
  MAN="$BKD/manifest_$TS.txt"
  TARB="$BKD/full_$TS.tar.gz"

  cat > "$INC" <<INC
/etc/$APP.env
$API
$BOT
$BIND/
$SEEDD/
$VARD/
/var/log/$APP/
/etc/systemd/system/$APP-api.service
/etc/systemd/system/$APP-bot.service
/etc/systemd/system/$APP-guard.service
/etc/systemd/system/$APP-guard.timer
/etc/systemd/system/$APP-bot.path
$JOUR_DROP
INC

  # استثناءات لتقليل الحجم والضوضاء
  EXC=( --exclude "$ROOT/venv/*" --exclude "*.pyc" --exclude "__pycache__" --exclude "*/pip/*" )
  tar -czf "$TARB" --files-from "$INC" "${EXC[@]}" 2>/dev/null || true
  tar -tzf "$TARB" | sort > "$MAN" || true

  [[ -s "$TARB" ]] && log "Backup → $TARB" || warn "Backup فارغ"
  [[ -s "$MAN"  ]] && log "Manifest → $MAN"
}

# --------- إنشاء/تحديث ENV ---------
ensure_env(){
  touch "$ENVF"
  chmod 0640 "$ENVF"
  grep -q '^APP_ENV=' "$ENVF" || echo "APP_ENV=production" >> "$ENVF"
  for kv in \
    "APP_HOST=0.0.0.0" \
    "APP_PORT=8000" \
    "DB_PATH=$VARD/$APP.db" \
    "ENABLE_BOT=1" \
    "TELEGRAM_BOT_TOKEN=$TOKEN_CONST" \
    "TELEGRAM_BOT_USERNAME=$BOT_USER" \
    "TELEGRAM_ADMIN_ID=$ADMIN_ID"; do
      k=${kv%%=*}; v=${kv#*=}
      if grep -q "^$k=" "$ENVF"; then sed -ri "s|^$k=.*|$k=$v|g" "$ENVF"; else echo "$kv" >> "$ENVF"; fi
  done
  log "ENV محدث: $ENVF"
}

# --------- journald drop-in ---------
ensure_journald(){
  mkdir -p "$(dirname "$JOUR_DROP")"
  cat > "$JOUR_DROP" <<J
[Journal]
Storage=persistent
SystemMaxUse=200M
RuntimeMaxUse=50M
MaxRetentionSec=14day
J
  systemctl restart systemd-journald || true
  log "journald drop-in مفعل"
}

# --------- Python venv + حزم ---------
ensure_python(){
  apt-get update -y >/dev/null 2>&1 || true
  apt-get install -y python3 python3-venv python3-pip ca-certificates curl >/dev/null 2>&1 || true
  [[ -d "$PYV" ]] || python3 -m venv "$PYV"
  "$PIP" install --upgrade pip >/dev/null
  "$PIP" install fastapi uvicorn[standard] "python-telegram-bot==20.*" >/dev/null
  log "venv جاهز"
}

# --------- ملفات التطبيق ---------
write_api(){
  cat > "$API" <<'PY'
import os, sqlite3
from datetime import datetime
from fastapi import FastAPI
from fastapi.responses import JSONResponse

APP_ENV=os.getenv("APP_ENV","production")
DB_PATH=os.getenv("DB_PATH","/var/lib/smartfrind/smartfrind.db")
app=FastAPI(title="SmartFrind API",version="1.0")

def init_db():
  os.makedirs(os.path.dirname(DB_PATH), exist_ok=True)
  con=sqlite3.connect(DB_PATH)
  con.executescript("""PRAGMA journal_mode=WAL;
    CREATE TABLE IF NOT EXISTS system_logs(id INTEGER PRIMARY KEY, level TEXT, message TEXT, ts DATETIME DEFAULT CURRENT_TIMESTAMP);
  """); con.commit(); con.close()

@app.get("/") 
def root(): return {"status":"ok","env":APP_ENV,"time":datetime.now().isoformat()}

@app.get("/health")
def health():
  try: init_db(); return {"ok":True,"db":os.path.exists(DB_PATH)}
  except Exception as e: return JSONResponse(status_code=500, content={"ok":False,"error":str(e)})
PY
  log "API كتب"
}

write_bot(){
  cat > "$BOT" <<'PY'
import os, tarfile, json, subprocess
from datetime import datetime
from telegram import Update
from telegram.ext import Application, CommandHandler, ContextTypes

APP_ENV=os.getenv("APP_ENV","production")
ADMIN_ID=int(os.getenv("TELEGRAM_ADMIN_ID","0"))
DB_PATH=os.getenv("DB_PATH","/var/lib/smartfrind/smartfrind.db")
BK_DIR="/opt/smartfrind/backups"
def is_admin(uid:int)->bool: return uid==ADMIN_ID

async def start(u:Update,c): await u.message.reply_text("SmartFrind bot: /backup /report /reload_api")
async def backup(u:Update,c):
  if not is_admin(u.effective_user.id): return await u.message.reply_text("غير مخوّل.")
  os.makedirs(BK_DIR, exist_ok=True)
  ts=datetime.now().strftime("%Y%m%d_%H%M%S"); dest=f"{BK_DIR}/tg_{ts}.tar.gz"
  with tarfile.open(dest,"w:gz") as t:
    for p in ["/etc/smartfrind.env","/opt/smartfrind/bin","/opt/smartfrind/app","/var/lib/smartfrind","/var/log/smartfrind"]:
      if os.path.exists(p): t.add(p, arcname=p.lstrip("/"))
  await u.message.reply_text(f"Backup: {dest}")

async def report(u:Update,c):
  d={"env":APP_ENV,"db":os.path.exists(DB_PATH)}
  await u.message.reply_text(json.dumps(d, ensure_ascii=False))

async def reload_api(u:Update,c):
  if not is_admin(u.effective_user.id): return await u.message.reply_text("غير مخوّل.")
  subprocess.run(["systemctl","restart","smartfrind-api.service"])
  await u.message.reply_text("smartfrind-api أعيد تشغيله.")

def main():
  token=os.getenv("TELEGRAM_BOT_TOKEN","")
  if not token: print("No token"); return
  app=Application.builder().token(token).build()
  app.add_handler(CommandHandler("start", start))
  app.add_handler(CommandHandler("backup", backup))
  app.add_handler(CommandHandler("report", report))
  app.add_handler(CommandHandler("reload_api", reload_api))
  app.run_polling(allowed_updates=[])

if __name__=="__main__": main()
PY
  log "Bot كتب"
  cp -f "$BOT" "$BOT_SEED"; sha256sum "$BOT_SEED" | awk '{print $1}' > "$BOT_SHA"
}

# --------- الحارس ---------
write_guard(){
  cat > "$GUARD" <<'SH'
#!/usr/bin/env bash
set -Eeuo pipefail; umask 027
APP="smartfrind"; ROOT="/opt/$APP"; APPD="$ROOT/app"; SEEDD="$APPD/.seed"
BOT="$APPD/${APP}_bot.py"; SEED="$SEEDD/${APP}_bot.py.seed"; SHA="$SEEDD/${APP}_bot.sha256"
ENVF="/etc/$APP.env"
TOKEN_CONST="7985788141:AAFDi1-4xxKkZS2DmsR_XuBlzCW3ZIp1RJI"; BOT_USER="SmartFrindbot"; ADMIN_ID="795444729"

touch "$ENVF"; chmod 0640 "$ENVF"
for kv in ENABLE_BOT=1 TELEGRAM_BOT_TOKEN="$TOKEN_CONST" TELEGRAM_BOT_USERNAME="$BOT_USER" TELEGRAM_ADMIN_ID="$ADMIN_ID"; do
  k="${kv%%=*}"; v="${kv#*=}"
  grep -q "^$k=" "$ENVF" && sed -ri "s|^$k=.*|$k=$v|g" "$ENVF" || echo "$k=$v" >> "$ENVF"
done

# استعادة bot عند الحذف/التفريغ
if [[ ! -s "$BOT" || $(stat -c%s "$BOT" 2>/dev/null || echo 0) -lt 200 ]]; then
  cp -f "$SEED" "$BOT"; chmod 0644 "$BOT"
fi
SH
  chmod +x "$GUARD"
  log "Guard كتب"
}

# --------- سكربت النسخ الاحتياطي المخصص ---------
write_backup_script(){
  cat > "$BK_SCRIPT" <<'SH'
#!/usr/bin/env bash
set -Eeuo pipefail
APP="smartfrind"; ROOT="/opt/$APP"; BKD="$ROOT/backups"
INC="$BKD/include.list"; TS=$(date +%Y%m%d_%H%M%S)
TARB="$BKD/full_$TS.tar.gz"; MAN="$BKD/manifest_$TS.txt"
mkdir -p "$BKD"

cat > "$INC" <<INC
/etc/$APP.env
/opt/$APP/bin
/opt/$APP/app
/var/lib/$APP
/var/log/$APP
/etc/systemd/system/$APP-api.service
/etc/systemd/system/$APP-bot.service
/etc/systemd/system/$APP-guard.service
/etc/systemd/system/$APP-guard.timer
/etc/systemd/system/$APP-bot.path
/etc/systemd/journald.conf.d/$APP.conf
INC

EXC=( --exclude "/opt/$APP/venv/*" --exclude "*.pyc" --exclude "__pycache__" --exclude "*/pip/*" )
tar -czf "$TARB" --files-from "$INC" "${EXC[@]}" 2>/dev/null || true
tar -tzf "$TARB" | sort > "$MAN" || true
echo "[backup] tar=$TARB"
echo "[backup] manifest=$MAN"
SH
  chmod +x "$BK_SCRIPT"
  log "Backup script كتب"
}

# --------- systemd ---------
write_units(){
  cat > "$API_UNIT" <<UNIT
[Unit]
Description=SmartFrind API
After=network-online.target
Wants=network-online.target
[Service]
Type=simple
EnvironmentFile=$ENVF
WorkingDirectory=$APPD
ExecStart=$PY -m uvicorn $(basename "$API" .py):app --host \${APP_HOST} --port \${APP_PORT} --workers 1
Restart=always
RestartSec=2
User=root
NoNewPrivileges=yes
PrivateTmp=yes
ProtectSystem=full
ProtectHome=read-only
ReadWritePaths=$ROOT $LOGD $VARD $ENVF
[Install]
WantedBy=multi-user.target
UNIT

  cat > "$BOT_UNIT" <<UNIT
[Unit]
Description=SmartFrind Telegram Bot
After=network-online.target
Wants=network-online.target
[Service]
Type=simple
EnvironmentFile=$ENVF
WorkingDirectory=$APPD
ExecStartPre=$GUARD
ExecStart=$PY $BOT
Restart=always
RestartSec=2
User=root
NoNewPrivileges=yes
PrivateTmp=yes
ProtectSystem=full
ProtectHome=read-only
ReadWritePaths=$ROOT $LOGD $VARD $ENVF
[Install]
WantedBy=multi-user.target
UNIT

  cat > "$GUARD_UNIT" <<UNIT
[Unit]
Description=SmartFrind Guard
After=network-online.target
[Service]
Type=oneshot
ExecStart=$GUARD
User=root
UNIT

  cat > "$GUARD_TIMER" <<UNIT
[Unit]
Description=SmartFrind Guard Timer
[Timer]
OnBootSec=20s
OnUnitActiveSec=30s
Unit=$(basename "$GUARD_UNIT")
[Install]
WantedBy=timers.target
UNIT

  cat > "$BOT_PATH" <<UNIT
[Unit]
Description=Restore bot on change
[Path]
PathChanged=$BOT
Unit=$(basename "$GUARD_UNIT")
[Install]
WantedBy=multi-user.target
UNIT
  log "systemd units كتبت"
}

# --------- أداة تحكم مبسطة ---------
write_ctl(){
  cat > "$CTL" <<'SH'
#!/usr/bin/env bash
set -Eeuo pipefail
APP="smartfrind"
case "${1:-status}" in
  status)   systemctl --no-pager status ${APP}-api ${APP}-bot || true ;;
  backup)   /opt/${APP}/bin/${APP}-backup.sh ;;
  log)      journalctl -u ${APP}-api -u ${APP}-bot -n 200 --no-pager ;;
  restart)  systemctl restart ${APP}-api ${APP}-bot ;;
  *) echo "usage: ${APP}ctl [status|backup|log|restart]";;
esac
SH
  chmod +x "$CTL"
}

# ================== تنفيذ الخطة ==================
preflight
backup_now                         # نسخة احتياطية قبل أي تعديل
ensure_env
ensure_journald
ensure_python
write_api
write_bot
write_guard
write_backup_script
write_units
write_ctl

systemctl daemon-reload
systemctl enable "$(basename "$API_UNIT")" "$(basename "$BOT_UNIT")" "$(basename "$GUARD_TIMER")" "$(basename "$BOT_PATH")"
systemctl restart "$(basename "$GUARD_TIMER")"
systemctl restart "$(basename "$GUARD_UNIT")" || true
systemctl restart "$(basename "$API_UNIT")"
systemctl restart "$(basename "$BOT_UNIT")"

log "جاهز. الخدمات تعمل واستعادة ذاتية فعالة."
echo "تحقق:"
echo "  curl -s http://127.0.0.1:8000/health"
echo "  $CTL status"
echo "نسخة احتياطية شاملة: $BKD  | سكربت: $BK_SCRIPT"
