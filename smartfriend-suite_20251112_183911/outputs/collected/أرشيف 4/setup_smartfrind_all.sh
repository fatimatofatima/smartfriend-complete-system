#!/usr/bin/env bash
set -Eeuo pipefail
umask 027

APP_NAME="smartfrind"
APP_DIR="/opt/${APP_NAME}"
APP_APP="${APP_DIR}/app"
APP_BIN="${APP_DIR}/bin"
APP_LOG="/var/log/${APP_NAME}"
APP_VAR="/var/lib/${APP_NAME}"
SEED_DIR="${APP_APP}/.seed"
ENV_FILE="/etc/${APP_NAME}.env"

API_PY="${APP_APP}/${APP_NAME}_api.py"
BOT_PY="${APP_APP}/${APP_NAME}_bot.py"
SEED_PY="${SEED_DIR}/${APP_NAME}_bot.py.seed"
SEED_SHA="${SEED_DIR}/${APP_NAME}_bot.sha256"

API_UNIT="/etc/systemd/system/${APP_NAME}-api.service"
BOT_UNIT="/etc/systemd/system/${APP_NAME}-bot.service"
GUARD_UNIT="/etc/systemd/system/${APP_NAME}-guard.service"
GUARD_TIMER="/etc/systemd/system/${APP_NAME}-guard.timer"
BOT_PATH_UNIT="/etc/systemd/system/${APP_NAME}-bot.path"
GUARD_BIN="${APP_BIN}/${APP_NAME}-guard.sh"

PY_BIN="${APP_DIR}/venv/bin/python"
PIP_BIN="${APP_DIR}/venv/bin/pip"

# ======= التوكن المزروع (غير قابل للإزالة تلقائيًا) =======
TOKEN_CONST="7985788141:AAFDi1-4xxKkZS2DmsR_XuBlzCW3ZIp1RJI"
BOT_USER="SmartFrindbot"
ADMIN_ID="795444729"

GREEN='\033[0;32m'; YELLOW='\033[1;33m'; RED='\033[0;31m'; NC='\033[0m'
ok(){ echo -e "${GREEN}[OK]${NC} $*"; }
warn(){ echo -e "${YELLOW}[!]${NC} $*"; }
die(){ echo -e "${RED}[X]${NC} $*"; exit 1; }

[[ $EUID -eq 0 ]] || die "شغّل السكربت بصلاحيات root"
command -v systemctl >/dev/null || die "النظام بلا systemd"

# 1) مجلدات
mkdir -p "$APP_DIR" "$APP_APP" "$APP_BIN" "$SEED_DIR" "$APP_LOG" "$APP_VAR" "/opt/${APP_NAME}/backups"
ok "المجلدات جاهزة"

# 2) نسخة احتياطية قبل أي تعديل
TS=$(date +%Y%m%d_%H%M%S)
BK="/opt/${APP_NAME}/backups/preflight_${TS}.tar.gz"
tar -C / -czf "$BK" \
  --ignore-failed-read \
  etc/${APP_NAME}.env \
  opt/${APP_NAME} \
  var/lib/${APP_NAME} \
  var/log/${APP_NAME} 2>/dev/null || true
ok "نسخة احتياطية تمهيدية: $BK"

# 3) ملف البيئة (يغرس التوكن حتى لو الملف موجود)
create_or_fix_env(){
  if [[ ! -f "$ENV_FILE" ]]; then
    cat > "$ENV_FILE" <<EENV
APP_ENV=production
APP_HOST=0.0.0.0
APP_PORT=8000
DB_PATH=/var/lib/${APP_NAME}/${APP_NAME}.db
ENABLE_BOT=1
TELEGRAM_BOT_TOKEN=${TOKEN_CONST}
TELEGRAM_BOT_USERNAME=${BOT_USER}
TELEGRAM_ADMIN_ID=${ADMIN_ID}
EENV
    ok "إنشاء $ENV_FILE"
  else
    # فرض التوكن/الإعدادات دون طباعتها
    sed -ri 's/^#?\s*ENABLE_BOT\s*=.*/ENABLE_BOT=1/g' "$ENV_FILE" || true
    grep -q '^TELEGRAM_BOT_TOKEN=' "$ENV_FILE" \
      && sed -ri "s|^TELEGRAM_BOT_TOKEN=.*|TELEGRAM_BOT_TOKEN=${TOKEN_CONST}|g" "$ENV_FILE" \
      || echo "TELEGRAM_BOT_TOKEN=${TOKEN_CONST}" >> "$ENV_FILE"
    grep -q '^TELEGRAM_BOT_USERNAME=' "$ENV_FILE" \
      && sed -ri "s|^TELEGRAM_BOT_USERNAME=.*|TELEGRAM_BOT_USERNAME=${BOT_USER}|g" "$ENV_FILE" \
      || echo "TELEGRAM_BOT_USERNAME=${BOT_USER}" >> "$ENV_FILE"
    grep -q '^TELEGRAM_ADMIN_ID=' "$ENV_FILE" \
      && sed -ri "s|^TELEGRAM_ADMIN_ID=.*|TELEGRAM_ADMIN_ID=${ADMIN_ID}|g" "$ENV_FILE" \
      || echo "TELEGRAM_ADMIN_ID=${ADMIN_ID}" >> "$ENV_FILE"
    ok "تحديث $ENV_FILE"
  fi
  chmod 0640 "$ENV_FILE"
}
create_or_fix_env

# 4) متطلبات النظام
apt-get update -y >/dev/null 2>&1 || true
DEBS=(python3 python3-venv python3-pip curl tar ca-certificates)
apt-get install -y "${DEBS[@]}" >/dev/null 2>&1 || true
ok "تم تثبيت المتطلبات"

# 5) venv
if [[ ! -d "${APP_DIR}/venv" ]]; then python3 -m venv "${APP_DIR}/venv"; fi
"${PIP_BIN}" install --upgrade pip >/dev/null
"${PIP_BIN}" install fastapi uvicorn[standard] "python-telegram-bot==20.*" >/dev/null
ok "venv + الحزم جاهزة"

# 6) API
cat > "$API_PY" <<'EPY'
import os, json, sqlite3
from fastapi import FastAPI
from fastapi.responses import JSONResponse
from datetime import datetime

APP_ENV=os.getenv("APP_ENV","production")
DB_PATH=os.getenv("DB_PATH","/var/lib/smartfrind/smartfrind.db")

app = FastAPI(title="SmartFrind API", version="1.0")

def init_db():
    os.makedirs(os.path.dirname(DB_PATH), exist_ok=True)
    con=sqlite3.connect(DB_PATH)
    con.executescript("""
    PRAGMA journal_mode=WAL;
    CREATE TABLE IF NOT EXISTS system_logs(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        level TEXT, message TEXT, ts DATETIME DEFAULT CURRENT_TIMESTAMP
    );
    """)
    con.commit(); con.close()

@app.get("/")
def root():
    return {"status":"ok","env":APP_ENV,"time":datetime.now().isoformat()}

@app.get("/health")
def health():
    try:
        init_db()
        return {"ok":True,"db":os.path.exists(DB_PATH)}
    except Exception as e:
        return JSONResponse(status_code=500, content={"ok":False,"error":str(e)})

@app.get("/report")
def report():
    return {"env":APP_ENV,"db_path":DB_PATH}

if __name__ == "__main__":
    init_db()
EPY
ok "API جاهز"

# 7) BOT
cat > "$BOT_PY" <<'EPY'
import os, json, tarfile, subprocess
from datetime import datetime
from telegram import Update
from telegram.ext import Application, CommandHandler, ContextTypes

APP_ENV=os.getenv("APP_ENV","production")
ADMIN_ID=int(os.getenv("TELEGRAM_ADMIN_ID","0"))
DB_PATH=os.getenv("DB_PATH","/var/lib/smartfrind/smartfrind.db")
BK_DIR="/opt/smartfrind/backups"

async def is_admin(update:Update)->bool:
    uid=update.effective_user.id if update.effective_user else 0
    return uid==ADMIN_ID

async def start(update: Update, context: ContextTypes.DEFAULT_TYPE):
    await update.message.reply_text("SmartFrind bot جاهز. أوامر: /backup /restore_last /report /reload_api")

async def backup(update: Update, context: ContextTypes.DEFAULT_TYPE):
    if not await is_admin(update): await update.message.reply_text("غير مخوّل."); return
    os.makedirs(BK_DIR, exist_ok=True)
    ts=datetime.now().strftime("%Y%m%d_%H%M%S"); dest=f"{BK_DIR}/tg_backup_{ts}.tar.gz"
    with tarfile.open(dest,"w:gz") as tar:
        for p in ["/etc/smartfrind.env","/opt/smartfrind","/var/lib/smartfrind","/var/log/smartfrind"]:
            if os.path.exists(p): tar.add(p, arcname=p.lstrip("/"))
    await update.message.reply_text(f"Backup created: {dest}")

async def restore_last(update: Update, context: ContextTypes.DEFAULT_TYPE):
    if not await is_admin(update): await update.message.reply_text("غير مخوّل."); return
    files=sorted([f for f in os.listdir(BK_DIR) if f.endswith('.tar.gz')]) if os.path.isdir(BK_DIR) else []
    await update.message.reply_text("لا يوجد نسخ." if not files else f"آخر نسخة: {files[-1]}")

async def report(update: Update, context: ContextTypes.DEFAULT_TYPE):
    await update.message.reply_text(json.dumps({"env":APP_ENV,"db_exists":os.path.exists(DB_PATH)}, ensure_ascii=False))

async def reload_api(update: Update, context: ContextTypes.DEFAULT_TYPE):
    if not await is_admin(update): await update.message.reply_text("غير مخوّل."); return
    subprocess.run(["systemctl","restart","smartfrind-api.service"])
    await update.message.reply_text("تمت إعادة تشغيل خدمة API.")

def main():
    token=os.getenv("TELEGRAM_BOT_TOKEN","")
    if not token: print("No token. Exit."); return
    app=Application.builder().token(token).build()
    app.add_handler(CommandHandler("start", start))
    app.add_handler(CommandHandler("backup", backup))
    app.add_handler(CommandHandler("restore_last", restore_last))
    app.add_handler(CommandHandler("report", report))
    app.add_handler(CommandHandler("reload_api", reload_api))
    app.run_polling(allowed_updates=[])

if __name__=="__main__":
    main()
EPY
ok "Bot جاهز"

# 8) بذرة + SHA
cp -f "$BOT_PY" "$SEED_PY"
sha256sum "$SEED_PY" | awk '{print $1}' > "$SEED_SHA"
chmod 0644 "$SEED_PY" "$SEED_SHA"
ok "Seed محفوظ"

# 9) الحارس (يستعيد البوت + يفرض التوكن داخل ENV دائمًا)
cat > "$GUARD_BIN" <<EGUARD
#!/usr/bin/env bash
set -Eeuo pipefail
umask 027
APP_NAME="smartfrind"
APP_DIR="/opt/\${APP_NAME}"
APP_APP="\${APP_DIR}/app"
SEED_DIR="\${APP_APP}/.seed"
BOT_PY="\${APP_APP}/\${APP_NAME}_bot.py"
SEED_PY="\${SEED_DIR}/\${APP_NAME}_bot.py.seed"
SEED_SHA="\${SEED_DIR}/\${APP_NAME}_bot.sha256"
ENV_FILE="/etc/\${APP_NAME}.env"

# نفس التوكن المزروع
TOKEN_CONST="7985788141:AAFDi1-4xxKkZS2DmsR_XuBlzCW3ZIp1RJI"
BOT_USER="SmartFrindbot"
ADMIN_ID="795444729"

ensure_env(){
  touch "\${ENV_FILE}" ; chmod 0640 "\${ENV_FILE}"
  grep -q '^ENABLE_BOT=' "\${ENV_FILE}" && sed -ri 's|^ENABLE_BOT=.*|ENABLE_BOT=1|g' "\${ENV_FILE}" || echo "ENABLE_BOT=1" >> "\${ENV_FILE}"
  grep -q '^TELEGRAM_BOT_TOKEN=' "\${ENV_FILE}" && sed -ri "s|^TELEGRAM_BOT_TOKEN=.*|TELEGRAM_BOT_TOKEN=\${TOKEN_CONST}|g" "\${ENV_FILE}" || echo "TELEGRAM_BOT_TOKEN=\${TOKEN_CONST}" >> "\${ENV_FILE}"
  grep -q '^TELEGRAM_BOT_USERNAME=' "\${ENV_FILE}" && sed -ri "s|^TELEGRAM_BOT_USERNAME=.*|TELEGRAM_BOT_USERNAME=\${BOT_USER}|g" "\${ENV_FILE}" || echo "TELEGRAM_BOT_USERNAME=\${BOT_USER}" >> "\${ENV_FILE}"
  grep -q '^TELEGRAM_ADMIN_ID=' "\${ENV_FILE}" && sed -ri "s|^TELEGRAM_ADMIN_ID=.*|TELEGRAM_ADMIN_ID=\${ADMIN_ID}|g" "\${ENV_FILE}" || echo "TELEGRAM_ADMIN_ID=\${ADMIN_ID}" >> "\${ENV_FILE}"
}

reseed_bot(){
  if [[ ! -s "\${SEED_PY}" ]]; then
    cat > "\${SEED_PY}" <<'EPY'
import os, json, tarfile, subprocess
from datetime import datetime
from telegram import Update
from telegram.ext import Application, CommandHandler, ContextTypes
APP_ENV=os.getenv("APP_ENV","production")
ADMIN_ID=int(os.getenv("TELEGRAM_ADMIN_ID","0"))
DB_PATH=os.getenv("DB_PATH","/var/lib/smartfrind/smartfrind.db")
BK_DIR="/opt/smartfrind/backups"
async def is_admin(update:Update)->bool:
    uid=update.effective_user.id if update.effective_user else 0
    return uid==ADMIN_ID
async def start(update: Update, context: ContextTypes.DEFAULT_TYPE):
    await update.message.reply_text("SmartFrind bot جاهز. أوامر: /backup /restore_last /report /reload_api")
async def backup(update: Update, context: ContextTypes.DEFAULT_TYPE):
    if not await is_admin(update): await update.message.reply_text("غير مخوّل."); return
    os.makedirs(BK_DIR, exist_ok=True)
    ts=datetime.now().strftime("%Y%m%d_%H%M%S"); dest=f"{BK_DIR}/tg_backup_{ts}.tar.gz"
    with tarfile.open(dest,"w:gz") as tar:
        for p in ["/etc/smartfrind.env","/opt/smartfrind","/var/lib/smartfrind","/var/log/smartfrind"]:
            if os.path.exists(p): tar.add(p, arcname=p.lstrip("/"))
    await update.message.reply_text(f"Backup created: {dest}")
async def restore_last(update: Update, context: ContextTypes.DEFAULT_TYPE):
    if not await is_admin(update): await update.message.reply_text("غير مخوّل."); return
    files=sorted([f for f in os.listdir(BK_DIR) if f.endswith('.tar.gz')]) if os.path.isdir(BK_DIR) else []
    await update.message.reply_text("لا يوجد نسخ." if not files else f"آخر نسخة: {files[-1]}")
async def report(update: Update, context: ContextTypes.DEFAULT_TYPE):
    await update.message.reply_text(json.dumps({"env":APP_ENV,"db_exists":os.path.exists(DB_PATH)}, ensure_ascii=False))
async def reload_api(update: Update, context: ContextTypes.DEFAULT_TYPE):
    if not await is_admin(update): await update.message.reply_text("غير مخوّل."); return
    subprocess.run(["systemctl","restart","smartfrind-api.service"]); await update.message.reply_text("تمت إعادة تشغيل خدمة API.")
def main():
    token=os.getenv("TELEGRAM_BOT_TOKEN","")
    if not token: print("No token. Exit."); return
    app=Application.builder().token(token).build()
    app.add_handler(CommandHandler("start", start))
    app.add_handler(CommandHandler("backup", backup))
    app.add_handler(CommandHandler("restore_last", restore_last))
    app.add_handler(CommandHandler("report", report))
    app.add_handler(CommandHandler("reload_api", reload_api))
    app.run_polling(allowed_updates=[])
if __name__=="__main__": main()
EPY
    chmod 0644 "\${SEED_PY}"
  fi
  sha256sum "\${SEED_PY}" | awk '{print $1}' > "\${SEED_SHA}"
}

restore_bot_if_needed(){
  if [[ ! -s "\${BOT_PY}" ]]; then
    cp -f "\${SEED_PY}" "\${BOT_PY}" ; chmod 0644 "\${BOT_PY}"
    exit 0
  fi
  SZ=\$(stat -c%s "\${BOT_PY}" 2>/dev/null || echo 0)
  if [[ "\${SZ}" -lt 200 ]]; then
    cp -f "\${SEED_PY}" "\${BOT_PY}" ; chmod 0644 "\${BOT_PY}"
  fi
}

ensure_env
reseed_bot
restore_bot_if_needed
EGUARD
chmod +x "$GUARD_BIN"
ok "حارس البوت جاهز (يفرض التوكن دائمًا)."

# 10) systemd units
cat > "$API_UNIT" <<EOF
[Unit]
Description=SmartFrind API
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
EnvironmentFile=$ENV_FILE
WorkingDirectory=$APP_APP
ExecStart=$PY_BIN -m uvicorn $(basename $API_PY .py):app --host \${APP_HOST} --port \${APP_PORT} --workers 1
Restart=always
RestartSec=2
StartLimitIntervalSec=0
User=root
NoNewPrivileges=yes
PrivateTmp=yes
ProtectSystem=full
ProtectHome=read-only
ReadWritePaths=$APP_DIR $APP_LOG $APP_VAR $ENV_FILE

[Install]
WantedBy=multi-user.target
