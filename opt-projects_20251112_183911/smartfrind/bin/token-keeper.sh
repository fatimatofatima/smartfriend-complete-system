#!/usr/bin/env bash
set -Eeuo pipefail
APP="smartfrind"
ROOT="/opt/$APP"
SEED="$ROOT/secure/token.seed"
ENVF="$ROOT/.env"

# قراءة التوكن من المصدر الأساسي
TOKEN=$(cat "$SEED" 2>/dev/null | head -1 | tr -d '\r\n')

if [[ -z "$TOKEN" ]]; then
    echo "❌ token.seed فارغ أو غير موجود" >&2
    exit 1
fi

# تحديث .env بشكل آمن
tmp=$(mktemp)
{
    grep -v '^TELEGRAM_BOT_TOKEN=' "$ENVF" 2>/dev/null || true
    echo "TELEGRAM_BOT_TOKEN=$TOKEN"
} > "$tmp"

chmod 600 "$tmp"
chown "$APP:$APP" "$tmp"
mv "$tmp" "$ENVF"

echo "✅ تم مزامنة التوكن إلى .env"
