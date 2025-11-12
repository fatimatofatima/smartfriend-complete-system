#!/usr/bin/env bash
set -Eeuo pipefail
umask 027

APP=smartfrind
ROOT=/opt/$APP
SECD="$ROOT/secure"
ENVF="$ROOT/.env"
TOK="${1:-}"

die(){ echo "[ERR] $*" >&2; exit 1; }
need(){ command -v "$1" >/dev/null || die "مطلوب: $1"; }

[[ -n "$TOK" ]] || die "اكتب التوكن كوسيطة أولى"
install -d -m 0750 "$SECD"
touch "$ENVF"; chmod 600 "$ENVF"

# إزالة القفل مؤقتًا إن وُجد
if command -v chattr >/dev/null 2>&1; then
  chattr -i "$ENVF"       2>/dev/null || true
  chattr -i "$SECD/token.seed" 2>/dev/null || true
  chattr -i "$SECD/token.backup" 2>/dev/null || true
  chattr -i "$SECD/token.sha256" 2>/dev/null || true
fi

# كتابة ملفات الـsecure
printf "%s" "$TOK" > "$SECD/token.seed"
printf "%s" "$TOK" > "$SECD/token.backup"
sha256sum "$SECD/token.backup" | awk '{print $1}' > "$SECD/token.sha256"
chmod 600 "$SECD/token."{seed,backup,sha256}

# تحديث .env (بدون حذف مفاتيح أخرى) + توحيد الاسمين
tmp=$(mktemp)
awk -v tok="$TOK" '
  BEGIN{tg=0; tgm=0}
  /^TG_BOT_TOKEN=/{print "TG_BOT_TOKEN=" tok; tg=1; next}
  /^TELEGRAM_BOT_TOKEN=/{print "TELEGRAM_BOT_TOKEN=" tok; tgm=1; next}
  {print}
  END{
    if(!tg)  print "TG_BOT_TOKEN=" tok;
    if(!tgm) print "TELEGRAM_BOT_TOKEN=" tok;
  }
' "$ENVF" > "$tmp"
install -m 600 "$tmp" "$ENVF"
rm -f "$tmp"

# إعادة القفل (يمنع الحذف العرضي)
if command -v chattr >/dev/null 2>&1; then
  chattr +i "$SECD/token.seed" "$SECD/token.backup" "$SECD/token.sha256" "$ENVF" || true
fi

# إعادة تشغيل البوت وخدمات الوكيل
systemctl daemon-reload
systemctl enable --now smartfrind-api.service  >/dev/null 2>&1 || true
systemctl enable --now smartfrind-telebot.service || true
systemctl restart smartfrind-telebot.service

echo "[OK] token applied & locked."
systemctl --no-pager -l status smartfrind-telebot.service | sed -n '1,20p'
