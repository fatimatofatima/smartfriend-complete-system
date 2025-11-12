#!/usr/bin/env bash
set -Eeuo pipefail

echo "=== الإصلاح النهائي: تحديث التوكن في token.seed ==="

# 1. فك القفل عن token.seed (إذا كان مقفولاً)
chattr -i /opt/smartfrind/secure/token.seed 2>/dev/null || true

# 2. وضع التوكن الحقيقي
echo -n "7985788141:AAFD11-4xxKKZS2DmsR_XuB1zCW3ZIp1RJI" > /opt/smartfrind/secure/token.seed

# 3. إعادة القفل
chattr +i /opt/smartfrind/secure/token.seed 2>/dev/null || true

# 4. التحقق من الكتابة
echo "🔍 التحقق من token.seed:"
head -c 20 /opt/smartfrind/secure/token.seed && echo "..."
echo "📏 الطول: $(wc -c < /opt/smartfrind/secure/token.seed) حرف"

# 5. تشغيل token-keeper يدوياً للتأكد
echo "🔧 تشغيل token-keeper..."
sudo -u smartfrind /opt/smartfrind/bin/token-keeper.sh

# 6. التحقق من .env
echo "🔍 التحقق من .env:"
sudo -u smartfrind grep TELEGRAM_BOT_TOKEN /opt/smartfrind/.env | head -c 50 && echo "..."

# 7. إعادة تشغيل البوت
echo "🔧 إعادة تشغيل البوت..."
systemctl restart smartfrind-bot

echo "✅ تم التحديث النهائي"
