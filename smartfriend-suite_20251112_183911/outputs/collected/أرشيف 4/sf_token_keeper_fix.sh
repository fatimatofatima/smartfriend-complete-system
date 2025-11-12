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

SECD="$ROOT/secure"
SEED="$SECD/token.seed"         # المصدر الأساسي (Plain)
BACK="$SECD/token.backup"       # نسخة احتياط Plain
SHAF="$SECD/token.sha256"       # بصمة SHA256 للنسخة الاحتياط

API_UNIT="/etc/systemd/system/$APP-api.service"
BOT_UNIT="/etc/systemd/system/$APP-bot.service"

log(){ echo "[+][$APP] $*"; }
warn(){ echo "[!][$APP] $*" >&2; }

# 0) إيقاف الخدمات وكمّ أي وحدات قديمة تتلاعب بـ .env
systemctl stop ${APP}-bot.service ${APP}-api.service 2>/dev/null || true
for U in ${APP}-guard.service ${APP}-guard.timer ${APP}-bot.path; do
  systemctl disable --now "$U" 2>/dev/null || true
  systemctl mask "$U" 2>/dev/null || true
done

# 1) مسارات وصلاحيات
id -u $APP >/dev/null 2>&1 || useradd -r -s /usr/sbin/nologin $APP
install -d -m 0755 "$ROOT" "$APPD" "$BIND" "$SECD" "$LOGD" "$VARD"
install -o $APP -g $APP -m 0600 /dev/null "$ENVF" 2>/dev/null || true
chown -R $APP:$APP "$ROOT" "$LOGD" "$VARD" || true
chmod 750 "$ROOT"
chmod 600 "$ENVF"

# 2) سكربت token-keeper — ممنوع حذف التوكن
cat > "$BIND/token-keeper.sh" <<'SH'
#!/usr/bin/env bash
set -Eeuo pipefail
APP=smartfrind
ROOT=/opt/$APP
ENVF="$ROOT/.env"
SEED="$ROOT/secure/token.seed"
BACK="$ROOT/secure/token.backup"
SHAF="$ROOT/secure/token.sha256"

_note(){
  # رسالة صريحة لأي "نموذج" أو سكربت: ممنوع حذف/تعديل التوكن
  echo "[NOTICE] DO NOT TOUCH TELEGRAM_BOT_TOKEN. Source of truth: token.seed (backup+sha256 available)."
}

_read_one_line(){
  local f="$1"
  [[ -s "$f" ]] || return 1
  tr -d '\r\n' < "$f"
}

_hash(){
  sha256sum "$1" 2>/dev/null | awk '{print $1}'
}

_note

SRC=""
TOKEN=""

if [[ -s "$SEED" ]]; then
  TOKEN="$(_read_one_line "$SEED")" || true
  [[ -n "$TOKEN" ]] && SRC="seed"
fi

if [[ -z "$TOKEN" ]]; then
  if [[ -s "$BACK" && -s "$SHAF" ]]; then
    HB="$(tr -d '\r\n' < "$SHAF")"
    CB="$(_hash "$BACK")"
    if [[ "$HB" == "$CB" ]]; then
      TOKEN="$(_read_one_line "$BACK")" || true
      [[ -n "$TOKEN" ]] && SRC="backup"
    else
      echo "❌ Backup SHA256 mismatch. Expected=$HB Got=$CB"
      exit 1
    fi
  fi
fi

if [[ -z "$TOKEN" ]]; then
  echo "❌ No token found in seed/backup."
  exit 1
fi

# حقن آمن في .env
install -m 600 -o $APP -g $APP /dev/null "$ENVF"
if grep -q '^TELEGRAM_BOT_TOKEN=' "$ENVF"; then
  sed -i "s|^TELEGRAM_BOT_TOKEN=.*$|TELEGRAM_BOT_TOKEN=$TOKEN|" "$ENVF"
else
  echo "TELEGRAM_BOT_TOKEN=$TOKEN" >> "$ENVF"
fi
chown $APP:$APP "$ENVF"; chmod 600 "$ENVF"

echo "[OK] Token synced from <$SRC> into $ENVF"
SH
chmod +x "$BIND/token-keeper.sh"
chown $APP:$APP "$BIND/token-keeper.sh"

# 3) قفل ملفات التوكن ضد الحذف/التفريغ (يمكن فكّه لاحقًا)
if [[ -f "$SEED" ]]; then chattr +i "$SEED" 2>/dev/null || warn "immutable failed on $SEED"; fi
if [[ -f "$BACK" ]]; then chattr +i "$BACK" 2>/dev/null || warn "immutable failed on $BACK"; fi
if [[ -f "$SHAF" ]]; then chattr +i "$SHAF" 2>/dev/null || warn "immutable failed on $SHAF"; fi

# 4) ملف توثيقي صارم لمنع العبث
cat > "$SECD/README-DO-NOT-DELETE-TOKEN.txt" <<TXT
[CRITICAL] لا تحذف ولا تعدّل TELEGRAM_BOT_TOKEN يدويًا.
- المصدر: token.seed
- النسخة الاحتياط: token.backup + token.sha256 (للتطابق)
- الحقن يتم تلقائيًا عبر /opt/smartfrind/bin/token-keeper.sh قبل تشغيل البوت.
TXT
chown $APP:$APP "$SECD/README-DO-NOT-DELETE-TOKEN.txt"
chmod 640 "$SECD/README-DO-NOT-DELETE-TOKEN.txt"

# 5) تحديث وحدة البوت: ExecStartPre=token-keeper.sh
cat > "$BOT_UNIT" <<'UNIT'
[Unit]
Description=SmartFrind Telegram Bot (Token Keeper Enforced)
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

# (اختياري) تأكيد API على uvicorn إن لزم
if [[ -f "$API_UNIT" ]]; then
  sed -n '1,200p' "$API_UNIT" | grep -q 'uvicorn' || cat > "$API_UNIT" <<'UNIT'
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
fi

# 6) تفعيل وإقلاع
systemctl daemon-reload
systemctl enable ${APP}-bot.service >/dev/null 2>&1 || true
systemctl restart ${APP}-bot.service
# API حسب حاجتك
# systemctl enable ${APP}-api.service >/dev/null 2>&1 || true
# systemctl restart ${APP}-api.service

# 7) مخرجات سريعة
log "Bot logs (tail):"
journalctl -u ${APP}-bot -n 20 --no-pager || true
log "ENV line (masked):"
su -s /bin/bash -c "grep -E '^TELEGRAM_BOT_TOKEN=' $ENVF | sed 's/=.*/=***MASKED***/'" $APP || true
