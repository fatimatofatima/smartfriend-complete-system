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
BK=$ROOT/backups
API_UNIT=/etc/systemd/system/$APP-api.service
BOT_UNIT=/etc/systemd/system/$APP-bot.service
GUARD_SH=$BIND/$APP-guard.sh
CTL=$BIND/${APP}ctl
STAMP=$(date +%Y%m%d_%H%M%S)

log(){ echo "[+][$APP] $*"; }

# ديـر
install -d -m 0755 "$ROOT" "$APPD" "$BIND" "$SECURE" "$BK" "$LOGD" "$VARD"
# مستخدم إن لزم
id -u $APP >/dev/null 2>&1 || useradd -r -s /usr/sbin/nologin $APP

# .env داخل /opt وتأمينه
[[ -f "$ENVF" ]] || {
  touch "$ENVF"
  echo "SMARTFRIND_DB=$VARD/$APP.db" >> "$ENVF"
  echo "SMARTFRIND_TELEGRAM_BOT_TOKEN=" >> "$ENVF"
  echo "SMARTFRIND_TELEGRAM_CHAT_ID=" >> "$ENVF"
}
chown $APP:$APP "$ENVF"; chmod 0600 "$ENVF"

# بذرة التوكن غير القابلة للفقد (ضعها يدويًّا مرة واحدة)
[[ -f "$SECURE/token.seed" ]] || install -m 0600 /dev/null "$SECURE/token.seed"

# نسخ احتياطي واضح + Manifest
cat > "$BIND/$APP-backup.sh" <<'BKP'
#!/usr/bin/env bash
set -Eeuo pipefail
APP=smartfrind; ROOT=/opt/$APP; BK=$ROOT/backups; STAMP=$(date +%Y%m%d_%H%M%S)
T=$BK/full_$STAMP; mkdir -p "$T"
cp -a /etc/systemd/system/$APP-*.service "$T"/ 2>/dev/null || true
cp -a /etc/systemd/system/$APP-*.timer "$T"/ 2>/dev/null || true
cp -a /etc/systemd/system/$APP-*.path "$T"/ 2>/dev/null || true
cp -a /etc/logrotate.d/$APP "$T"/ 2>/dev/null || true
[[ -f /opt/$APP/.env ]] && install -m 0600 /opt/$APP/.env "$T/.env"
[[ -f /var/lib/$APP/$APP.db ]] && cp -a /var/lib/$APP/$APP.db "$T/$APP.db"
pip3 freeze > "$T/pip.freeze" 2>/dev/null || true
tar -C / -czf "$T_root.tar.gz" opt/$APP var/lib/$APP var/log/$APP etc/systemd/system 2>/dev/null || true
{
  echo "# Manifest $STAMP"
  find "$T" -type f -printf "%P\n" | while read -r f; do sha256sum "$T/$f"; done
} > "$T.manifest"
echo "$T_root.tar.gz"
BKP
chmod +x "$BIND/$APP-backup.sh"

# smartfrindctl
cat > "$CTL" <<'CTL'
#!/usr/bin/env bash
set -Eeuo pipefail
APP=smartfrind
case "${1:-}" in
  status)  systemctl status $APP-api $APP-bot --no-pager || true ;;
  start)   systemctl start  $APP-api $APP-bot ;;
  stop)    systemctl stop   $APP-api $APP-bot ;;
  restart) systemctl restart $APP-api $APP-bot ;;
  backup)  /opt/$APP/bin/$APP-backup.sh ;;
  health)  curl -s http://127.0.0.1:8000/health || true ;;
  env)     sudo -n editor ${EDITOR:-/usr/bin/nano} /opt/$APP/.env ;;
  *) echo "usage: ${0##*/} {status|start|stop|restart|backup|health|env}";;
esac
CTL
chmod +x "$CTL"
ln -sf "$CTL" /usr/local/bin/${APP}ctl

# حارس يعيد حقن التوكن من seed إلى .env فقط
cat > "$GUARD_SH" <<'GUARD'
#!/usr/bin/env bash
set -Eeuo pipefail
ENVF=/opt/smartfrind/.env
SEED=/opt/smartfrind/secure/token.seed
touch "$ENVF"; chmod 0600 "$ENVF"
if [[ -s "$SEED" ]]; then
  CUR=$(grep -E '^SMARTFRIND_TELEGRAM_BOT_TOKEN=' "$ENVF" | cut -d= -f2-)
  SEEDV=$(cat "$SEED")
  if [[ -z "$CUR" && -n "$SEEDV" ]]; then
    tmp=$(mktemp); trap 'rm -f "$tmp"' EXIT
    grep -v '^SMARTFRIND_TELEGRAM_BOT_TOKEN=' "$ENVF" > "$tmp" || true
    echo "SMARTFRIND_TELEGRAM_BOT_TOKEN=$SEEDV" >> "$tmp"
    mv "$tmp" "$ENVF"; chmod 0600 "$ENVF"
  fi
fi
GUARD
chmod +x "$GUARD_SH"
chown -R $APP:$APP "$ROOT" "$VARD" "$LOGD"

# وحدات systemd باستخدام /opt/smartfrind/.env وفتح الكتابة لـ/opt فقط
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
ExecStart=/opt/smartfrind/venv/bin/python -m smartfrind.smartfrind_app
Restart=always
RestartSec=3
NoNewPrivileges=yes
ProtectSystem=full
ProtectHome=true
PrivateTmp=yes
ReadWritePaths=/opt/smartfrind /var/log/smartfrind /var/lib/smartfrind

[Install]
WantedBy=multi-user.target
UNIT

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
ExecStart=/opt/smartfrind/venv/bin/python -m smartfrind.bot
ExecStartPre=/opt/smartfrind/bin/smartfrind-guard.sh
Restart=always
RestartSec=5
NoNewPrivileges=yes
ProtectSystem=full
ProtectHome=true
PrivateTmp=yes
ReadWritePaths=/opt/smartfrind /var/log/smartfrind /var/lib/smartfrind

[Install]
WantedBy=multi-user.target
UNIT

# مراقبة تغيّر .env أو bot.py لإعادة تشغيل البوت تلقائيًا
cat > /etc/systemd/system/$APP-bot.path <<'UNIT'
[Unit]
Description=Watch SmartFrind env/bot changes

[Path]
PathChanged=/opt/smartfrind/.env
PathChanged=/opt/smartfrind/app/smartfrind/bot.py

[Install]
WantedBy=multi-user.target
UNIT

# Timer لحارس التوكن
cat > /etc/systemd/system/$APP-guard.timer <<'UNIT'
[Unit]
Description=SmartFrind token guard timer

[Timer]
OnBootSec=30s
OnUnitActiveSec=5m
Unit=smartfrind-bot.service

[Install]
WantedBy=timers.target
UNIT

systemctl daemon-reload
systemctl enable --now $APP-api.service
systemctl enable --now $APP-bot.service
systemctl enable --now $APP-bot.path
systemctl enable --now $APP-guard.timer

echo "[OK] Fixpack applied."
