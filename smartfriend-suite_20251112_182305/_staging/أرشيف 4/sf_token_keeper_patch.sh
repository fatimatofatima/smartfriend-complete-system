#!/usr/bin/env bash
set -Eeuo pipefail
umask 027

APP=smartfrind
ROOT=/opt/$APP
APPD="$ROOT/app"
BIND="$ROOT/bin"
VENV="$ROOT/venv"
LOGD="/var/log/$APP"
VARD="/var/lib/$APP"
ENVF="$ROOT/.env"
SEED="$ROOT/secure/token.seed"
API_UNIT="/etc/systemd/system/$APP-api.service"
BOT_UNIT="/etc/systemd/system/$APP-bot.service"

log(){ echo "[+][$APP] $*"; }

# 0) مسارات وصلاحيات أساسية
install -d -m 0755 "$ROOT" "$APPD" "$BIND" "$LOGD" "$VARD"
touch "$ENVF"
chown -R $APP:$APP "$ROOT" "$LOGD" "$VARD" || true
chmod 750 "$ROOT"
chmod 600 "$ENVF"

# 1) سكربت token-keeper: يقرأ seed ويُحدّث سطر TELEGRAM_BOT_TOKEN فقط
cat > "$BIND/token-keeper.sh" <<'SH'
#!/usr/bin/env bash
set -Eeuo pipefail
APP=smartfrind
ROOT=/opt/$APP
ENVF="$ROOT/.env"
SEED="$ROOT/secure/token.seed"

[[ -f "$SEED" ]] || { echo "❌ token.seed مفقود: $SEED"; exit 1; }
TOKEN="$(cat "$SEED")"
[[ -n "$TOKEN" ]] || { echo "❌ token فارغ في token.seed"; exit 1; }

install -m 600 -o $APP -g $APP /dev/null "$ENVF"
if grep -q '^TELEGRAM_BOT_TOKEN=' "$ENVF"; then
  sed -i "s|^TELEGRAM_BOT_TOKEN=.*$|TELEGRAM_BOT_TOKEN=$TOKEN|" "$ENVF"
else
  echo "TELEGRAM_BOT_TOKEN=$TOKEN" >> "$ENVF"
fi
chown $APP:$APP "$ENVF"
chmod 600 "$ENVF"
echo "[OK] TELEGRAM_BOT_TOKEN تم مزامنته إلى $ENVF"
SH
chmod +x "$BIND/token-keeper.sh"
chown $APP:$APP "$BIND/token-keeper.sh"
log "token-keeper.sh جاهز"

# 2) وحدة البوت — تعتمد token-keeper قبل التشغيل
cat > "$BOT_UNIT" <<'UNIT'
[Unit]
Description=SmartFrind Telegram Bot
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
User=smartfrind
WorkingDirectory=/opt/smartfrind/app
EnvironmentFile=/opt/smartfrind/.env
ExecStartPre=/opt/smartfrind/bin/token-keeper.sh
ExecStart=/opt/smartfrind/venv/bin/python /opt/smartfrind/app/smartfrind_bot.py
Restart=always
RestartSec=5
UMask=0077
NoNewPrivileges=yes
ProtectSystem=full
ProtectHome=true
ReadWritePaths=/opt/smartfrind /var/log/smartfrind /var/lib/smartfrind

[Install]
WantedBy=multi-user.target
UNIT
log "smartfrind-bot.service محدَّثة"

# 3) وحدة الـ API — تشغيل uvicorn ليظل حيّاً
cat > "$API_UNIT" <<'UNIT'
[Unit]
Description=SmartFrind API
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
User=smartfrind
WorkingDirectory=/opt/smartfrind/app
EnvironmentFile=/opt/smartfrind/.env
ExecStart=/opt/smartfrind/venv/bin/python -m uvicorn smartfrind_api:app --host 0.0.0.0 --port 8000
Restart=always
RestartSec=5
UMask=0077
NoNewPrivileges=yes
ProtectSystem=full
ProtectHome=true
ReadWritePaths=/opt/smartfrind /var/log/smartfrind /var/lib/smartfrind

[Install]
WantedBy=multi-user.target
UNIT
log "smartfrind-api.service محدَّثة"

# 4) تحقق من seed دون كشفه
if [[ ! -f "$SEED" ]]; then
  echo "⚠️ ملاحظة: $SEED غير موجود. ضع التوكن داخله كسطر واحد."
else
  echo "[OK] token.seed موجود. طول التوكن: $(wc -c < "$SEED") بايت"
fi

# 5) إعادة تحميل وتشغيل
systemctl daemon-reload
systemctl enable smartfrind-api smartfrind-bot >/dev/null 2>&1 || true
systemctl restart smartfrind-api smartfrind-bot

echo "---- حالة بعد التصحيح ----"
systemctl --no-pager --lines=0 status smartfrind-api smartfrind-bot || true
