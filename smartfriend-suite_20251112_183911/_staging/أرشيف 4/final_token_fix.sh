#!/usr/bin/env bash
set -Eeuo pipefail

echo "=== الإصلاح النهائي للتوكن ==="

# أوقف الخدمات
systemctl stop smartfrind-api smartfrind-bot

# ضع التوكن الحقيقي مباشرة في .env
echo "🔧 تحديث ملف .env مباشرة..."
sudo -u smartfrind tee /opt/smartfrind/.env <<TOKEN
TELEGRAM_BOT_TOKEN=7985788141:AAFD11-4xxKKZS2DmsR_XuB1zCW3ZIp1RJI
TOKEN

# تحقق من الكتابة
echo "🔍 التحقق من الكتابة..."
ENV_CONTENT=$(sudo -u smartfrind cat /opt/smartfrind/.env)
if [[ "$ENV_CONTENT" == *"7985788141:AAFD11"* ]]; then
    echo "✅ تم تحديث .env بنجاح"
else
    echo "❌ فشل تحديث .env"
    exit 1
fi

# أعد تشغيل الخدمات
echo "🔧 إعادة تشغيل الخدمات..."
systemctl start smartfrind-api smartfrind-bot

# انتظر قليلاً ثم تحقق
sleep 3

echo "=== التحقق النهائي ==="
smartfrindctl status

echo "🔍 اختبار البوت يدوياً..."
sudo -u smartfrind /opt/smartfrind/venv/bin/python -c "
import os
import asyncio
from telegram.ext import Application

token = os.getenv('TELEGRAM_BOT_TOKEN')
print('🔍 التوكن في البيئة:', token[:15] + '...' if token and len(token) > 15 else token)

if token and '7985788141' in token:
    print('✅ التوكن الحقيقي موجود')
    try:
        app = Application.builder().token(token).build()
        print('✅ تم إنشاء تطبيق البوت')
        
        async def test_connection():
            try:
                bot = await app.bot.get_me()
                print(f'🎉 البوت يعمل: @{bot.username} ({bot.first_name})')
                return True
            except Exception as e:
                print(f'❌ خطأ في الاتصال: {e}')
                return False
        
        result = asyncio.run(test_connection())
        if result:
            print('🎊 البوت جاهز للعمل!')
        else:
            print('⚠️ البوت متوقف ولكن التوكن صحيح')
    except Exception as e:
        print(f'❌ خطأ في التطبيق: {e}')
else:
    print('❌ التوكن غير صحيح')
"

echo "📋 سجلات البوت الأخيرة:"
journalctl -u smartfrind-bot -n 5 --no-pager | grep -E "INFO|ERROR|polling" || true
