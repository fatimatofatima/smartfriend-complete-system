#!/usr/bin/env bash
set -Eeuo pipefail

echo "=== الإصلاح الشامل للصلاحيات والتوكن ==="

# أوقف الخدمات
systemctl stop smartfrind-api smartfrind-bot

# إصلاح الملكيات
echo "🔧 إصلاح الملكيات..."
chown -R smartfrind:smartfrind /opt/smartfrind
chown -R smartfrind:smartfrind /var/log/smartfrind
chown -R smartfrind:smartfrind /var/lib/smartfrind

# إصلاح الصلاحيات
echo "🔧 إصلاح الصلاحيات..."
chmod 755 /opt/smartfrind
chmod 700 /opt/smartfrind/secure
chmod 600 /opt/smartfrind/secure/token.seed
chmod 600 /opt/smartfrind/.env
chmod 755 /opt/smartfrind/bin/*.sh

# ضع التوكن الحقيقي
echo "🔧 تحديث التوكن..."
REAL_TOKEN="7985788141:AAFD11-4xxKKZS2DmsR_XuB1zCW3ZIp1RJI"
echo "$REAL_TOKEN" > /opt/smartfrind/secure/token.seed

# مزامنة التوكن
echo "🔧 مزامنة التوكن..."
sudo -u smartfrind /opt/smartfrind/bin/token-keeper.sh

# التحقق
echo "=== التحقق ==="
echo "📁 صلاحيات token.seed:"
ls -la /opt/smartfrind/secure/token.seed
echo "📁 محتوى token.seed:"
head -c 20 /opt/smartfrind/secure/token.seed && echo "..."
echo "📁 محتوى .env:"
grep TELEGRAM_BOT_TOKEN /opt/smartfrind/.env | head -c 50 && echo "..."

# أعد التشغيل
echo "🔧 إعادة تشغيل الخدمات..."
systemctl start smartfrind-api smartfrind-bot

echo "✅ تم الإصلاح الشامل"
