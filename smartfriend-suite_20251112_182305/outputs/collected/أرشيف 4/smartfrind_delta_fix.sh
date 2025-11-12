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
GUARD_SH=$BIND/$APP-guard.sh
CTL=$BIND/${APP}ctl

log(){ echo "[+][$APP] $*"; }

# 0) تأكيد مسارات وصلاحيات
install -d -m 0755 "$ROOT" "$APPD" "$BIND" "$SECURE" "$BK" "$LOGD" "$VARD"
id -u $APP >/dev/null 2>&1 || useradd -r -s /usr/sbin/nologin $APP || true
touch "$ENVF"; chown $APP:$APP "$ENVF"; chmod 0600 "$ENVF"

# 1) guard جديد — يحقن التوكن من token.seed داخل /opt فقط، ولا يلمس /etc
cat > "$GUARD_SH" <<'GUARD'
#!/usr/bin/env bash
set -Eeuo pipefail
ENVF=/opt/smartfrind/.env
SEED=/opt/smartfrind/secure/token.seed
touch "$ENVF"; chmod 0600 "$ENVF"
# إذا وُجد seed ومتحول التوكن فارغ في .env ⇒ اكتب القيمة
if [[ -s "$SEED" ]]; then
  CUR=$(grep -E '^SMARTFRIND_TELEGRAM_BOT_TOKEN=' "$ENVF" | cut -d= -f2- || true)
  SEEDV=$(cat "$SEED")
  if [[ -z "${CUR:-}" && -n "${SEEDV:-}" ]]; then
    tmp=$(mktemp); trap 'rm -f "$tmp"' EXIT
    # احذف السطر القديم إن وُجد ثم أعد كتابته
    grep -v '^SMARTFRIND_TELEGRAM_BOT_TOKEN=' "$ENVF" > "$tmp" || true
    echo "SMARTFRIND_TELEGRAM_BOT_TOKEN=$SEEDV" >> "$tmp"
    mv "$tmp" "$ENVF"; chmod 0600 "$ENVF"
  fi
fi
exit 0
GUARD
chmod +x "$GUARD_SH"
chown -R $APP:$APP "$ROOT" "$VARD" "$LOGD"

# 2) smartfrindctl — تحكم سريع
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
  *) echo "usage: ${0##*/} {status|start|stop|restart|backup|health}";;
esac
CTL
chmod +x "$CTL"
ln -sf "$CTL" /usr/local/bin/${APP}ctl

# 3) backup مصحّح — بدون متغيرات غير معرفة
cat > "$BIND/$APP-backup.sh" <<'BKP'
#!/usr/bin/env bash
set -Eeuo pipefail
APP=smartfrind
ROOT=/opt/$APP
BK="$ROOT/backups"
STAMP=$(date +%Y%m%d_%H%M%S)
SNAP="$BK/snapshot_$STAMP"
TAR="$BK/full_${STAMP}.tar.gz"

mkdir -p "$SNAP"
# لقطات ملفات مهمة
cp -a /etc/systemd/system/$APP-*.service "$SNAP"/ 2>/dev/null || true
cp -a /etc/systemd/system/$APP-*.timer "$SNAP"/ 2>/dev/null || true
cp -a /etc/systemd/system/$APP-*.path   "$SNAP"/ 2>/dev/null || true
[[ -f /opt/$APP/.env ]] && install -m 0600 /opt/$APP/.env "$SNAP/.env"
[[ -f /var/lib/$APP/$APP.db ]] && cp -a /var/lib/$APP/$APP.db "$SNAP/$APP.db"
pip3 freeze > "$SNAP/pip.freeze" 2>/dev/null || true
# أرشيف شامل
tar -C / -czf "$TAR" \
  opt/$APP \
  var/lib/$APP \
  var/log/$APP \
  etc/systemd/system/$APP-*.service \
  etc/systemd/system/$APP-*.timer \
  etc/systemd/system/$APP-*.path 2>/dev/null || true
# مانيفست
( cd "$SNAP" && find . -type f -print0 | xargs -0 sha256sum ) > "$SNAP/manifest.sha256"
echo "$TAR"
BKP
chmod +x "$BIND/$APP-backup.sh"

# 4) إعادة تحميل وحدات وخدمات (بدون تغيير API Unit)
systemctl daemon-reload
# guard يعمل في ExecStartPre للبوت — أعد تشغيل البوت
systemctl restart $APP-bot.service || true

log "Delta Fix applied."
