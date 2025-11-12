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
