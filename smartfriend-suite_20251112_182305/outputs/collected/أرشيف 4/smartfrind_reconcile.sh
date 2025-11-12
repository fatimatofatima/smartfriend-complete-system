#!/usr/bin/env bash
set -Eeuo pipefail
umask 027

APP=smartfrind
ROOT=/opt/$APP
APPD=$ROOT/app
VENV=$ROOT/venv
LOGD=/var/log/$APP
VARD=/var/lib/$APP
SECURE=$ROOT/secure
ENVF=$ROOT/.env
API_UNIT=/etc/systemd/system/$APP-api.service
BOT_UNIT=/etc/systemd/system/$APP-bot.service
BOT_PY=$APPD/smartfrind_bot.py

log(){ echo "[+][$APP] $*"; } warn(){ echo "[!][$APP] $*" >&2; }

# 0) مسارات + مستخدم + صلاحيات
id -u $APP >/dev/null 2>&1 || useradd -r -s /usr/sbin/nologin $APP
install -d -m 0755 "$ROOT" "$APPD" "$LOGD" "$VARD" "$SECURE"
touch "$ENVF"
chown -R $APP:$APP "$ROOT" "$LOGD" "$VARD" || true
chmod 750 "$ROOT"; chmod 600 "$ENVF"

# 1) مزامنة التوكن إلى .env (اسمين) من token.seed
TOK=""
if [[ -f "$SECURE/token.seed" ]]; then
  TOK="$(tr -d '\n' < "$SECURE/token.seed")"
  if [[ ${#TOK} -lt 40 ]]; then
    warn "Token قصير/غير صحيح (${#TOK} chars). حدّث $SECURE/token.seed ثم أعد التشغيل."
  fi
  grep -q '^TELEGRAM_BOT_TOKEN=' "$ENVF" && sed -i "s|^TELEGRAM_BOT_TOKEN=.*|TELEGRAM_BOT_TOKEN=$TOK|" "$ENVF" || echo "TELEGRAM_BOT_TOKEN=$TOK" >> "$ENVF"
  grep -q '^TELEGRAM_TOKEN='     "$ENVF" && sed -i "s|^TELEGRAM_TOKEN=.*|TELEGRAM_TOKEN=$TOK|"         "$ENVF" || echo "TELEGRAM_TOKEN=$TOK"     >> "$ENVF"
  chown $APP:$APP "$ENVF"; chmod 600 "$ENVF"
  log "Token synced into .env"
else
  warn "No $SECURE/token.seed — البوت هيفشل من غيره."
fi

# 2) سكربت بوت بسيط ومستقر
cat > "$BOT_PY" <<'PY'
#!/usr/bin/env python3
import os, logging
from telegram import Update
from telegram.ext import Application, CommandHandler, MessageHandler, filters, ContextTypes

logging.basicConfig(format='%(asctime)s - %(levelname)s - %(message)s', level=logging.INFO)
log = logging.getLogger(__name__)

async def start(update: Update, context: ContextTypes.DEFAULT_TYPE):
    await update.message.reply_text('SmartFrind Bot ✅ جاهز')

async def echo(update: Update, context: ContextTypes.DEFAULT_TYPE):
    await update.message.reply_text(update.message.text)

def main():
    token = os.getenv('TELEGRAM_BOT_TOKEN') or os.getenv('TELEGRAM_TOKEN')
    if not token:
        log.error("❌ TELEGRAM_BOT_TOKEN/TELEGRAM_TOKEN غير موجود")
        raise SystemExit(1)
    app = Application.builder().token(token).build()
    app.add_handler(CommandHandler("start", start))
    app.add_handler(MessageHandler(filters.TEXT & ~filters.COMMAND, echo))
    log.info("Bot polling…")
    app.run_polling()

if __name__ == "__main__":
    main()
PY
chmod +x "$BOT_PY"; chown $APP:$APP "$BOT_PY"

# 3) خدمة API عبر uvicorn + PYTHONPATH
API_MODULE="smartfrind_api:app"
[[ -f "$APPD/smartfrind_app.py" ]] && API_MODULE="smartfrind_app:app"

cat > "$API_UNIT" <<UNIT
[Unit]
Description=SmartFrind API
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
User=$APP
WorkingDirectory=$APPD
Environment=PYTHONPATH=$APPD
EnvironmentFile=$ENVF
ExecStart=$VENV/bin/uvicorn $API_MODULE --host 0.0.0.0 --port 8000
Restart=always
RestartSec=3
NoNewPrivileges=yes

[Install]
WantedBy=multi-user.target
UNIT

# 4) خدمة البوت كسكربت مباشر (بدون -m وبدون ExecStartPre)
cat > "$BOT_UNIT" <<UNIT
[Unit]
Description=SmartFrind Telegram Bot
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
User=$APP
WorkingDirectory=$APPD
EnvironmentFile=$ENVF
Environment=PYTHONPATH=$APPD
ExecStart=$VENV/bin/python $BOT_PY
Restart=always
RestartSec=5
NoNewPrivileges=yes

[Install]
WantedBy=multi-user.target
UNIT

# 5) reload + restart
systemctl daemon-reload
systemctl enable $APP-api.service $APP-bot.service >/dev/null || true
systemctl restart $APP-api.service || true
systemctl restart $APP-bot.service || true

# 6) ملخص سريع
sleep 1
systemctl is-active $APP-api.service && log "API: active" || warn "API: not active"
systemctl is-active $APP-bot.service && log "Bot: active" || warn "Bot: not active"
