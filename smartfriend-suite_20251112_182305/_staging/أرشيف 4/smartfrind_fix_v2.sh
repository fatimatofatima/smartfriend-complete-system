#!/usr/bin/env bash
set -Eeuo pipefail
umask 027

APP=smartfrind
ROOT=/opt/$APP
APPD=$ROOT/app
BIND=$ROOT/bin
VENV=$ROOT/venv
LOGD=/var/log/$APP
VARD=/var/lib/$APP
ENVF=$ROOT/.env
SECURE=$ROOT/secure
API_PY="$APPD/${APP}_api.py"
BOT_PY="$APPD/${APP}_bot.py"
API_UNIT="/etc/systemd/system/${APP}-api.service"
BOT_UNIT="/etc/systemd/system/${APP}-bot.service"

log(){ echo "[+][$APP] $*"; }

# 0) مستخدم + مسارات + صلاحيات
id -u $APP >/dev/null 2>&1 || useradd -r -s /usr/sbin/nologin $APP
install -d -m 0755 "$ROOT" "$APPD" "$BIND" "$SECURE" "$LOGD" "$VARD"
install -o $APP -g $APP -m 0600 /dev/null "$ENVF" 2>/dev/null || true
chown -R $APP:$APP "$ROOT" "$LOGD" "$VARD"

# 1) بايثون أساسيات (لا يفشل لو offline)
if [[ -x "$VENV/bin/pip" ]]; then
  "$VENV/bin/pip" install --disable-pip-version-check -q fastapi "uvicorn[standard]" "python-telegram-bot>=20,<21" || true
fi

# 2) إصلاح استيراد typing في API إن لزم
if [[ -f "$API_PY" ]] && ! grep -qE 'from typing import .*Any' "$API_PY"; then
  sed -i '1i from typing import Any, List, Dict' "$API_PY"
  log "typing import added to $(basename "$API_PY")"
fi

# 3) إنشاء سكربت بوت مبسّط إن مفقود
if [[ ! -f "$BOT_PY" ]]; then
  cat > "$BOT_PY" <<'PY'
#!/usr/bin/env python3
import os, logging
from telegram.ext import Application, CommandHandler, ContextTypes
from telegram import Update

logging.basicConfig(level=logging.INFO)
TOKEN = os.environ.get("SMARTFRIND_TELEGRAM_BOT_TOKEN","").strip()

async def start(update: Update, context: ContextTypes.DEFAULT_TYPE):
    await update.message.reply_text("SmartFrind Bot ✅")

async def health(update: Update, context: ContextTypes.DEFAULT_TYPE):
    await update.message.reply_text("OK")

def main():
    if not TOKEN:
        raise SystemExit("SMARTFRIND_TELEGRAM_BOT_TOKEN is missing in /opt/smartfrind/.env")
    app = Application.builder().token(TOKEN).build()
    app.add_handler(CommandHandler("start", start))
    app.add_handler(CommandHandler("health", health))
    app.run_polling()

if __name__ == "__main__":
    main()
PY
  chown $APP:$APP "$BOT_PY"; chmod 0755 "$BOT_PY"
  log "created minimal bot at $BOT_PY"
fi

# 4) guard نظيف (لا يلمس /etc)
cat > "$BIND/$APP-guard.sh" <<'GUARD'
#!/usr/bin/env bash
set -Eeuo pipefail
ENVF=/opt/smartfrind/.env
SEED=/opt/smartfrind/secure/token.seed
# يفترض أن الملف مملوك للمستخدم smartfrind من الـunit
if [[ -s "$SEED" ]]; then
  CUR=$(grep -E '^SMARTFRIND_TELEGRAM_BOT_TOKEN=' "$ENVF" | cut -d= -f2- || true)
  SEEDV=$(cat "$SEED")
  if [[ -z "${CUR:-}" && -n "${SEEDV:-}" ]]; then
    tmp=$(mktemp)
    trap 'rm -f "$tmp"' EXIT
    grep -v '^SMARTFRIND_TELEGRAM_BOT_TOKEN=' "$ENVF" > "$tmp" 2>/dev/null || true
    echo "SMARTFRIND_TELEGRAM_BOT_TOKEN=$SEEDV" >> "$tmp"
    mv "$tmp" "$ENVF"; chmod 0600 "$ENVF"
  fi
fi
exit 0
GUARD
chmod +x "$BIND/$APP-guard.sh"; chown $APP:$APP "$BIND/$APP-guard.sh"

# 5) smartfrindctl بسيط إن مفقود
if [[ ! -x /usr/local/bin/${APP}ctl ]]; then
  cat > /usr/local/bin/${APP}ctl <<'CTL'
#!/usr/bin/env bash
set -e
APP=smartfrind
case "${1:-}" in
  status) systemctl --no-pager status $APP-api $APP-bot ;;
  restart) systemctl restart $APP-api $APP-bot ;;
  health) curl -fsS http://127.0.0.1:8000/health || exit 1 ;;
  backup) /opt/smartfrind/bin/smartfrind-backup.sh ;;
  *) echo "usage: ${APP}ctl {status|restart|health|backup}"; exit 2 ;;
esac
CTL
  chmod +x /usr/local/bin/${APP}ctl
fi

# 6) systemd units — API عبر uvicorn، Bot عبر السكربت
cat > "$API_UNIT" <<UNIT
[Unit]
Description=SmartFrind API
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
User=$APP
WorkingDirectory=$APPD
EnvironmentFile=$ENVF
ExecStart=$VENV/bin/python -m uvicorn smartfrind_api:app --host 0.0.0.0 --port 8000
Restart=always
RestartSec=3
NoNewPrivileges=yes
ProtectSystem=full
ProtectHome=true
PrivateTmp=yes
ReadWritePaths=$ROOT $LOGD $VARD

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
User=$APP
WorkingDirectory=$APPD
EnvironmentFile=$ENVF
ExecStartPre=$BIND/$APP-guard.sh
ExecStart=$VENV/bin/python $BOT_PY
Restart=always
RestartSec=3
NoNewPrivileges=yes
ProtectSystem=full
ProtectHome=true
PrivateTmp=yes
ReadWritePaths=$ROOT $LOGD $VARD

[Install]
WantedBy=multi-user.target
UNIT

# 7) إعادة التحميل والتشغيل
systemctl daemon-reload
systemctl enable --now $APP-api.service
systemctl restart $APP-api.service || true
systemctl enable --now $APP-bot.service
systemctl restart $APP-bot.service || true

# 8) فحص سريع
sleep 2
echo "---- STATUS ----"
systemctl --no-pager --lines=6 status $APP-api.service | sed -n '1,12p'
systemctl --no-pager --lines=6 status $APP-bot.service | sed -n '1,12p'
echo "---- HEALTH ----"
curl -fsS http://127.0.0.1:8000/health || true
exit 0
