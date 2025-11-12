#!/usr/bin/env bash
set -Eeuo pipefail

TOKEN_FILE="/opt/smartfrind/secure/token.seed"
REAL_TOKEN="7985788141:AAFD11-4xxKKZS2DmsR_XuB1zCW3ZIp1RJI"

echo "=== إصلاح التوكن ==="

# أوقف البوت
systemctl stop smartfrind-bot

# تأكد من وجود المجلد
mkdir -p /opt/smartfrind/secure/

# ضع التوكن الحقيقي
echo "$REAL_TOKEN" > "$TOKEN_FILE"
chmod 600 "$TOKEN_FILE"

echo "✅ تم حفظ التوكن في: $TOKEN_FILE"
echo "📏 طول التوكن: ${#REAL_TOKEN} حرف"

# مزامنة التوكن
sudo -u smartfrind /opt/smartfrind/bin/token-keeper.sh

# تحقق
echo "=== التحقق ==="
if grep -q "PASTE_YOUR" /opt/smartfrind/.env; then
    echo "❌ لا يزال التوكن غير صحيح في .env"
else
    echo "✅ التوكن صحيح في .env"
    grep TELEGRAM_BOT_TOKEN /opt/smartfrind/.env | head -c 50
    echo "..."
fi

# أعد التشغيل
systemctl restart smartfrind-bot

echo "✅ تم إصلاح التوكن وإعادة التشغيل"
