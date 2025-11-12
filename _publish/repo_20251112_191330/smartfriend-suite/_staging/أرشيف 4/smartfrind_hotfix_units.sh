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
API_PY="$APPD/${APP}_api.py"
BOT_PY="$APPD/${APP}_bot.py"
API_UNIT=/etc/systemd/system/$APP-api.service
BOT_UNIT=/etc/systemd/system/$APP-bot.service

log(){ echo "[+][$APP] $*"; }
err(){ echo "[!][$APP] $*" >&2; }

# 0) مسارات + صلاحيات
install -d -m 0755 "$ROOT" "$APPD" "$BIND" "$LOGD" "$VARD"
touch "$ENVF"
chown -R $APP:$APP "$ROOT" "$LOGD" "$VARD" || true
chown $APP:$APP "$ENVF" || true
chmod 0600 "$ENVF"
chmod 0755 "$ROOT" "$APPD"

# 1) بايثون: تأكد من المتطلبات الأساسية (سريعة وآمنة)
if [[ -x "$VENV/bin/pip" ]]; then
  "$VENV/bin/pip" install --disable-pip-version-check -q fastapi "uvicorn[standard]" "python-telegram-bot>=20,<21" || true
fi

# 2) تصليح API: استيراد typing إذا مفقود
if [[ -f "$API_PY" ]]; then
  if ! grep -qE 'from typing import .*Any' "$API_PY"; then
    sed -i '1i from typing import Any, List, Dict' "$API_PY"
    log "typing import added to $(basename "$API_PY")"
  fi
else
  err "تحذير: ملف API غير موجود: $API_PY (لن أستبدله)."
fi

# 3) إن لم يوجد سكربت البوت، أنشئ أقل إصدار يعمل (لا يغيّر API)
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

# 4) تحديث وحدات systemd لتشغيل السكربتات المباشرة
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
ExecStart=$VENV/bin/python $API_PY
Restart=always
RestartSec=5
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
RestartSec=5
NoNewPrivileges=yes
ProtectSystem=full
ProtectHome=true
PrivateTmp=yes
ReadWritePaths=$ROOT $LOGD $VARD

[Install]
WantedBy=multi-user.target
UNIT

# 5) تأكيد وجود guard.sh وعدم لمسه /etc
if [[ ! -x "$BIND/$APP-guard.sh" ]]; then
  cat > "$BIND/$APP-guard.sh" <<'GUARD'
#!/usr/bin/env bash
set -Eeuo pipefail
ENVF=/opt/smartfrind/.env
SEED=/opt/smartfrind/secure/token.seed
install -m 0600 /dev/null "$ENVF" 2>/dev/null || true
if [[ -s "$SEED" ]]; then
  CUR=$(grep -E '^SMARTFRIND_TELEGRAM_BOT_TOKEN=' "$ENVF" | cut -d= -f2- || true)
  SEEDV=$(cat "$SEED")
  if [[ -z "${CUR:-}" && -n "${SEEDV:-}" ]]; then
    tmp=$(mktemp)
    trap 'rm -f "$tmp"' EXIT
    grep -v '^SMARTFRIND_TELEGRAM_BOT_TOKEN=' "$ENVF" > "$tmp" || true
    echo "SMARTFRIND_TELEGRAM_BOT_TOKEN=$SEEDV" >> "$tmp"
    mv "$tmp" "$ENVF"; chmod 0600 "$ENVF"
  fi
fi
exit 0
GUARD
  chmod +x "$BIND/$APP-guard.sh"
  chown $APP:$APP "$BIND/$APP-guard.sh"
fi

# 6) إعادة تحميل وتشغيل
systemctl daemon-reload
systemctl enable --now $APP-api.service
systemctl restart $APP-api.service || true
systemctl enable --now $APP-bot.service
systemctl restart $APP-bot.service || true

# 7) عرض حالة مختصرة
echo "---- STATUS ----"
systemctl status $APP-api.service --no-pager | sed -n '1,12p'
systemctl status $APP-bot.service --no-pager | sed -n '1,12p'
