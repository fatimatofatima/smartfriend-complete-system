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
API_UNIT="/etc/systemd/system/$APP-api.service"
BOT_UNIT="/etc/systemd/system/$APP-bot.service"

log(){ echo "[+][$APP] $*"; }
die(){ echo "[!][$APP] $*" >&2; exit 1; }

# --- تأكيد مسارات وصلاحيات أساسية ---
install -d -m 0755 "$ROOT" "$APPD" "$BIND" "$LOGD" "$VARD"
touch "$ENVF"
chown -R $APP:$APP "$ROOT" "$LOGD" "$VARD" || true
chmod 750 "$ROOT"
chmod 600 "$ENVF"

# --- كشف نقطة تشغيل البوت ---
BOT_MODE="$("$VENV/bin/python" - <<'PY'
import importlib.util
print("pkg" if importlib.util.find_spec("smartfrind.bot") else "nospec")
PY
)"

BOT_CMD=""
if [[ "$BOT_MODE" == "pkg" ]]; then
  BOT_CMD="$VENV/bin/python -m smartfrind.bot"
else
  if [[ -f "$APPD/smartfrind_bot.py" ]]; then
    BOT_CMD="$VENV/bin/python $APPD/smartfrind_bot.py"
  elif [[ -f "$APPD/bot.py" ]]; then
    BOT_CMD="$VENV/bin/python $APPD/bot.py"
  else
    die "لا يوجد smartfrind.bot كـpackage ولا ملف bot داخل $APPD"
  fi
fi
log "Bot ExecStart = $BOT_CMD"

# --- إصلاح typing في الـAPI لو ناقص ---
API_MAIN_CANDIDATES=(
  "$APPD/smartfrind_api.py"
  "$APPD/smartfrind_app.py"
  "$APPD/api.py"
)
API_FILE=""
for f in "${API_MAIN_CANDIDATES[@]}"; do
  [[ -f "$f" ]] && { API_FILE="$f"; break; }
done
[[ -z "$API_FILE" ]] && die "لم أجد ملف API رئيسي داخل $APPD"

if ! grep -qE 'from\s+typing\s+import\s+.*\bAny\b' "$API_FILE"; then
  sed -i '1i from typing import Any, Dict, List' "$API_FILE"
  log "أضفت from typing import Any, Dict, List إلى $(basename "$API_FILE")"
fi

# --- وحدة API (تشغيل مباشر للملف) ---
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
ExecStart=$VENV/bin/python $API_FILE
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
log "كتبّت $API_UNIT"

# --- وحدة BOT (باستخدام BOT_CMD المكتشف) ---
# تأكد من وجود الحارس قبل البدء
[[ -x "$BIND/$APP-guard.sh" ]] || cat > "$BIND/$APP-guard.sh" <<'G'
#!/usr/bin/env bash
set -Eeuo pipefail
# يحقن TELEGRAM_TOKEN إذا وجد seed
ROOT="/opt/smartfrind"
ENVF="$ROOT/.env"
SEED="$ROOT/secure/token.seed"
install -d -m 0755 "$ROOT/secure" || true
touch "$ENVF"
chmod 600 "$ENVF"
if [[ -f "$SEED" ]]; then
  TOK="$(tr -d '\n' < "$SEED")"
  if ! grep -q '^TELEGRAM_TOKEN=' "$ENVF"; then
    echo "TELEGRAM_TOKEN=$TOK" >> "$ENVF"
  else
    sed -i "s|^TELEGRAM_TOKEN=.*|TELEGRAM_TOKEN=$TOK|" "$ENVF"
  fi
fi
G
chmod +x "$BIND/$APP-guard.sh"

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
ExecStart=$BOT_CMD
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
log "كتبّت $BOT_UNIT"

# --- تفعيل وإقلاع ---
systemctl daemon-reload
systemctl enable "$APP-api.service" "$APP-bot.service" >/dev/null || true
systemctl restart "$APP-api.service"
sleep 1
systemctl restart "$APP-bot.service"
sleep 1

# --- عرض حالة مختصرة ---
systemctl --no-pager --full status "$APP-api.service" | sed -n '1,12p' || true
systemctl --no-pager --full status "$APP-bot.service" | sed -n '1,12p' || true
journalctl -u "$APP-api.service" -n 30 --no-pager || true
journalctl -u "$APP-bot.service" -n 30 --no-pager || true
log "انتهى."
