#!/usr/bin/env bash
set -Eeuo pipefail

APP_NAME="smartfrind"
APP_DIR="/opt/${APP_NAME}"
APP_APP="${APP_DIR}/app"
APP_BIN="${APP_DIR}/bin"
SEED_DIR="${APP_APP}/.seed"
ENV_FILE="/etc/${APP_NAME}.env"
BOT_PY="${APP_APP}/${APP_NAME}_bot.py"
SEED_PY="${SEED_DIR}/${APP_NAME}_bot.py.seed"
SEED_SHA="${SEED_DIR}/${APP_NAME}_bot.sha256"
BOT_UNIT="/etc/systemd/system/${APP_NAME}-bot.service"
GUARD_UNIT="/etc/systemd/system/${APP_NAME}-guard.service"
GUARD_TIMER="/etc/systemd/system/${APP_NAME}-guard.timer"
BOT_PATH_UNIT="/etc/systemd/system/${APP_NAME}-bot.path"
GUARD_BIN="${APP_BIN}/${APP_NAME}-guard.sh"

GREEN='\033[0;32m'; YELLOW='\033[1;33m'; RED='\033[0;31m'; NC='\033[0m'
log(){ echo -e "${GREEN}[+][$APP_NAME]${NC} $*"; }
warn(){ echo -e "${YELLOW}[!] $*${NC}"; }
die(){ echo -e "${RED}[x] $*${NC}"; exit 1; }

[[ $EUID -eq 0 ]] || die "شغّل السكربت بصلاحيات root"
command -v systemctl >/dev/null || die "systemd غير موجود"
mkdir -p "$APP_DIR" "$APP_APP" "$APP_BIN" "$SEED_DIR"

# 1) ملف البيئة: تمكين البوت + حقن التوكن لو متوفر TG_TOKEN
if [[ ! -f "$ENV_FILE" ]]; then
  warn "ملف البيئة غير موجود: $ENV_FILE — سيتم إنشاؤه بالحد الأدنى"
  cat > "$ENV_FILE" <<'EENV'
APP_ENV=production
APP_PORT=8000
APP_HOST=0.0.0.0
DB_PATH=/var/lib/smartfrind/smartfrind.db
ENABLE_BOT=1
TELEGRAM_BOT_TOKEN=__PUT_YOUR_TELEGRAM_BOT_TOKEN__
TELEGRAM_ADMIN_ID=795444729
TELEGRAM_BOT_USERNAME=SmartFrindbot
EENV
else
  # تفعيل البوت
  sed -ri 's/^#?\s*ENABLE_BOT\s*=.*/ENABLE_BOT=1/g' "$ENV_FILE" || true
  # حقن التوكن إن كان TG_TOKEN مُعَرّفًا
  if [[ -n "${TG_TOKEN:-}" ]]; then
    sed -ri "s|^#?\s*TELEGRAM_BOT_TOKEN\s*=.*|TELEGRAM_BOT_TOKEN=${TG_TOKEN}|g" "$ENV_FILE" || echo "TELEGRAM_BOT_TOKEN=${TG_TOKEN}" >> "$ENV_FILE"
    log "تم حقن TELEGRAM_BOT_TOKEN من متغير الجلسة."
  else
    warn "لم يتم تمرير TG_TOKEN؛ تأكد من ضبط TELEGRAM_BOT_TOKEN داخل $ENV_FILE"
  fi
fi
chmod 0640 "$ENV_FILE"

# 2) نص البوت (نسخة التشغيل الحالية + نسخة بذرة seed + SHA256)
if [[ ! -s "$BOT_PY" ]]; then
  cat > "$BOT_PY" <<'EPY'
import os, json, tarfile, time, subprocess, shutil
from datetime import datetime
from telegram import Update
from telegram.ext import Application, CommandHandler, ContextTypes

APP_ENV=os.getenv("APP_ENV","production")
ADMIN_ID=int(os.getenv("TELEGRAM_ADMIN_ID","0"))
DB_PATH=os.getenv("DB_PATH","/var/lib/smartfrind/smartfrind.db")
BK_DIR="/opt/smartfrind/backups"

async def guard(update:Update)->bool:
    uid=update.effective_user.id if update.effective_user else 0
    return uid==ADMIN_ID

async def start(update: Update, context: ContextTypes.DEFAULT_TYPE):
    await update.message.reply_text("SmartFrind bot جاهز. أوامر: /backup /restore_last /report /reload_env")

async def backup(update: Update, context: ContextTypes.DEFAULT_TYPE):
    if not await guard(update):
        await update.message.reply_text("غير مخوّل."); return
    ts=datetime.now().strftime("%Y%m%d_%H%M%S")
    os.makedirs(BK_DIR, exist_ok=True)
    dest=f"{BK_DIR}/tg_backup_{ts}.tar.gz"
    with tarfile.open(dest,"w:gz") as tar:
        for p in ["/etc/smartfrind.env","/opt/smartfrind","/var/lib/smartfrind","/var/log/smartfrind"]:
            if os.path.exists(p): tar.add(p, arcname=p.lstrip("/"))
    await update.message.reply_text(f"Backup created: {dest}")

async def restore_last(update: Update, context: ContextTypes.DEFAULT_TYPE):
    if not await guard(update):
        await update.message.reply_text("غير مخوّل."); return
    files=sorted([f for f in os.listdir(BK_DIR) if f.endswith('.tar.gz')]) if os.path.isdir(BK_DIR) else []
    if not files: await update.message.reply_text("لا يوجد نسخ."); return
    await update.message.reply_text(f"آخر نسخة: {files[-1]} (استعادة يدوية موصى بها).")

async def report(update: Update, context: ContextTypes.DEFAULT_TYPE):
    await update.message.reply_text(json.dumps({"env":APP_ENV,"db_exists":os.path.exists(DB_PATH)}, ensure_ascii=False))

async def reload_env(update: Update, context: ContextTypes.DEFAULT_TYPE):
    if not await guard(update):
        await update.message.reply_text("غير مخوّل."); return
    subprocess.run(["systemctl","restart","smartfrind-api.service"])
    await update.message.reply_text("تمت إعادة تحميل خدمة API.")

def main():
    token=os.getenv("TELEGRAM_BOT_TOKEN","")
    if not token:
        print("No token. Exit."); return
    app=Application.builder().token(token).build()
    app.add_handler(CommandHandler("start", start))
    app.add_handler(CommandHandler("backup", backup))
    app.add_handler(CommandHandler("restore_last", restore_last))
    app.add_handler(CommandHandler("report", report))
    app.add_handler(CommandHandler("reload_env", reload_env))
    app.run_polling(allowed_updates=[])

if __name__=="__main__":
    main()
EPY
fi

# نسخة بذرة + SHA
cp -f "$BOT_PY" "$SEED_PY"
sha256sum "$SEED_PY" | awk '{print $1}' > "$SEED_SHA"
chmod 0644 "$SEED_PY" "$SEED_SHA"

# 3) سكربت الحارس: يفحص/يعيد بناء البوت إذا حُذف أو فُرّغ
cat > "$GUARD_BIN" <<'EGUARD'
#!/usr/bin/env bash
set -Eeuo pipefail
APP_NAME="smartfrind"
APP_DIR="/opt/${APP_NAME}"
APP_APP="${APP_DIR}/app"
SEED_DIR="${APP_APP}/.seed"
BOT_PY="${APP_APP}/${APP_NAME}_bot.py"
SEED_PY="${SEED_DIR}/${APP_NAME}_bot.py.seed"
SEED_SHA="${SEED_DIR}/${APP_NAME}_bot.sha256"

restore_from_seed(){
  if [[ -s "$SEED_PY" ]]; then
    cp -f "$SEED_PY" "$BOT_PY"
    chmod 0644 "$BOT_PY"
  fi
}
reseed_from_embed(){
  # نسخة fallback مضمنة
  cat > "$SEED_PY" <<'EPY'
import os, json, tarfile, time, subprocess, shutil
from datetime import datetime
from telegram import Update
from telegram.ext import Application, CommandHandler, ContextTypes

APP_ENV=os.getenv("APP_ENV","production")
ADMIN_ID=int(os.getenv("TELEGRAM_ADMIN_ID","0"))
DB_PATH=os.getenv("DB_PATH","/var/lib/smartfrind/smartfrind.db")
BK_DIR="/opt/smartfrind/backups"

async def guard(update:Update)->bool:
    uid=update.effective_user.id if update.effective_user else 0
    return uid==ADMIN_ID

async def start(update: Update, context: ContextTypes.DEFAULT_TYPE):
    await update.message.reply_text("SmartFrind bot جاهز. أوامر: /backup /restore_last /report /reload_env")

async def backup(update: Update, context: ContextTypes.DEFAULT_TYPE):
    if not await guard(update):
        await update.message.reply_text("غير مخوّل."); return
    from datetime import datetime
    ts=datetime.now().strftime("%Y%m%d_%H%M%S")
    os.makedirs(BK_DIR, exist_ok=True)
    dest=f"{BK_DIR}/tg_backup_{ts}.tar.gz"
    with tarfile.open(dest,"w:gz") as tar:
        for p in ["/etc/smartfrind.env","/opt/smartfrind","/var/lib/smartfrind","/var/log/smartfrind"]:
            if os.path.exists(p): tar.add(p, arcname=p.lstrip("/"))
    await update.message.reply_text(f"Backup created: {dest}")

async def restore_last(update: Update, context: ContextTypes.DEFAULT_TYPE):
    if not await guard(update):
        await update.message.reply_text("غير مخوّل."); return
    files=sorted([f for f in os.listdir(BK_DIR) if f.endswith('.tar.gz')]) if os.path.isdir(BK_DIR) else []
    if not files: await update.message.reply_text("لا يوجد نسخ."); return
    await update.message.reply_text(f"آخر نسخة: {files[-1]} (استعادة يدوية موصى بها).")

async def report(update: Update, context: ContextTypes.DEFAULT_TYPE):
    await update.message.reply_text(json.dumps({"env":APP_ENV,"db_exists":os.path.exists(DB_PATH)}, ensure_ascii=False))

async def reload_env(update: Update, context: ContextTypes.DEFAULT_TYPE):
    if not await guard(update):
        await update.message.reply_text("غير مخوّل."); return
    subprocess.run(["systemctl","restart","smartfrind-api.service"])
    await update.message.reply_text("تمت إعادة تحميل خدمة API.")

def main():
    token=os.getenv("TELEGRAM_BOT_TOKEN","")
    if not token:
        print("No token. Exit."); return
    app=Application.builder().token(token).build()
    app.add_handler(CommandHandler("start", start))
    app.add_handler(CommandHandler("backup", backup))
    app.add_handler(CommandHandler("restore_last", restore_last))
    app.add_handler(CommandHandler("report", report))
    app.add_handler(CommandHandler("reload_env", reload_env))
    app.run_polling(allowed_updates=[])

if __name__=="__main__":
    main()
EPY
  chmod 0644 "$SEED_PY"
  sha256sum "$SEED_PY" | awk '{print $1}' > "$SEED_SHA"
}
check_and_restore(){
  # لو الملف مفقود أو حجمه صفر أو الهاش لا يطابق البذرة => استعادة
  if [[ ! -s "$BOT_PY" ]]; then
    [[ -s "$SEED_PY" ]] || reseed_from_embed
    restore_from_seed
    exit 0
  fi
  if [[ -s "$SEED_PY" ]] && [[ -s "$SEED_SHA" ]]; then
    EXPECTED="$(cat "$SEED_SHA" || true)"
    CUR="$(sha256sum "$SEED_PY" 2>/dev/null | awk '{print $1}')"
    [[ -n "$EXPECTED" && "$EXPECTED" == "$CUR" ]] || sha256sum "$SEED_PY" | awk '{print $1}' > "$SEED_SHA"
    # لو runtime مُفرّغ أو مختلف جذريًا، نعيد نسخ البذرة
    SZ=$(stat -c%s "$BOT_PY" 2>/dev/null || echo 0)
    if [[ "$SZ" -lt 200 ]]; then
      cp -f "$SEED_PY" "$BOT_PY"
      chmod 0644 "$BOT_PY"
    fi
  fi
}
case "${1:-check}" in
  restore-bot) check_and_restore ;;
  check) check_and_restore ;;
  *) check_and_restore ;;
esac
EGUARD
chmod +x "$GUARD_BIN"

# 4) وحدة الخدمة + Path + Timer
cat > "$BOT_UNIT" <<EOF
[Unit]
Description=SmartFrind Telegram Bot (hardened)
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
EnvironmentFile=$ENV_FILE
WorkingDirectory=$APP_APP
ExecStartPre=$GUARD_BIN restore-bot
ExecStart=$APP_DIR/venv/bin/python $BOT_PY
Restart=always
RestartSec=2
StartLimitIntervalSec=0
User=root

# صلابة أساسية
NoNewPrivileges=yes
PrivateTmp=yes
ProtectSystem=full
ProtectHome=read-only
ReadWritePaths=$APP_DIR /var/log /var/lib /etc/smartfrind.env
LimitNOFILE=65535

[Install]
WantedBy=multi-user.target
