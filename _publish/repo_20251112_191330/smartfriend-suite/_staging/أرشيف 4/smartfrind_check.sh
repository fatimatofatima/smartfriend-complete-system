#!/usr/bin/env bash
set -Eeuo pipefail

APP="smartfrind"
echo "=== فحص نظام $APP ==="
echo "الوقت: $(date)"
echo ""

# 1. فحص الخدمات
echo "--- فحص الخدمات ---"
systemctl is-active ${APP}-api.service && echo "✅ API نشط" || echo "❌ API غير نشط"
systemctl is-active ${APP}-bot.service && echo "✅ Bot نشط" || echo "❌ Bot غير نشط"
systemctl is-enabled ${APP}-api.service && echo "✅ API مفعل" || echo "❌ API غير مفعل"
systemctl is-enabled ${APP}-bot.service && echo "✅ Bot مفعل" || echo "❌ Bot غير مفعل"
echo ""

# 2. فحص العمليات
echo "--- فحص العمليات ---"
pgrep -f "smartfrind.*api" && echo "✅ عملية API تعمل" || echo "❌ لا توجد عملية API"
pgrep -f "smartfrind.*bot" && echo "✅ عملية Bot تعمل" || echo "❌ لا توجد عملية Bot"
echo ""

# 3. فحص الشبكة والمنافذ
echo "--- فحص المنافذ ---"
netstat -tlnp | grep :8000 && echo "✅ منفذ 8000 مفتوح (API)" || echo "❌ منفذ 8000 مغلق"
echo ""

# 4. فحص الملفات والمسارات
echo "--- فحص المسارات ---"
[ -d "/opt/${APP}" ] && echo "✅ مجلد التطبيق موجود" || echo "❌ مجلد التطبيق مفقود"
[ -d "/opt/${APP}/bin" ] && echo "✅ مجلد bin موجود" || echo "❌ مجلد bin مفقود"
[ -d "/opt/${APP}/app" ] && echo "✅ مجلد app موجود" || echo "❌ مجلد app مفقود"
[ -d "/opt/${APP}/secure" ] && echo "✅ مجلد secure موجود" || echo "❌ مجلد secure مفقود"
[ -f "/opt/${APP}/secure/token.seed" ] && echo "✅ ملف التوكن موجود" || echo "❌ ملف التوكن مفقود"
[ -f "/opt/${APP}/.env" ] && echo "✅ ملف .env موجود" || echo "❌ ملف .env مفقود"
echo ""

# 5. فحص التوكن
echo "--- فحص التوكن ---"
if [ -f "/opt/${APP}/secure/token.seed" ]; then
    TOKEN=$(cat /opt/${APP}/secure/token.seed)
    if [ -n "$TOKEN" ]; then
        echo "✅ التوكن موجود وغير فارغ"
        echo "   الطول: ${#TOKEN} حرف"
    else
        echo "❌ التوكن فارغ"
    fi
else
    echo "❌ ملف التوكن غير موجود"
fi
echo ""

# 6. فحص السكربتات
echo "--- فحص السكربتات ---"
[ -f "/opt/${APP}/bin/smartfrind-guard.sh" ] && echo "✅ guard.sh موجود" || echo "❌ guard.sh مفقود"
[ -f "/opt/${APP}/bin/smartfrindctl" ] && echo "✅ smartfrindctl موجود" || echo "❌ smartfrindctl مفقود"
[ -f "/opt/${APP}/bin/smartfrind-backup.sh" ] && echo "✅ backup.sh موجود" || echo "❌ backup.sh مفقود"
echo ""

# 7. فحص الصلاحيات
echo "--- فحص الصلاحيات ---"
ls -ld /opt/${APP} | grep -q "drwxr-xr-x" && echo "✅ صلاحيات مجلد التطبيق صحيحة" || echo "❌ صلاحيات مجلد التطبيق خاطئة"
ls -l /opt/${APP}/secure/token.seed 2>/dev/null | grep -q "rw-------" && echo "✅ صلاحيات التوكن آمنة" || echo "❌ صلاحيات التوكن غير آمنة"
echo ""

# 8. فحص الاتصال بالإنترنت
echo "--- فحص الاتصال ---"
ping -c 1 -W 2 8.8.8.8 >/dev/null 2>&1 && echo "✅ اتصال إنترنت نشط" || echo "❌ لا يوجد اتصال إنترنت"
curl -s --connect-timeout 5 https://api.telegram.org >/dev/null && echo "✅ الوصول لـ Telegram متاح" || echo "❌ لا يمكن الوصول لـ Telegram"
echo ""

# 9. فحص قاعدة البيانات
echo "--- فحص قاعدة البيانات ---"
[ -f "/var/lib/${APP}/${APP}.db" ] && echo "✅ قاعدة البيانات موجودة" || echo "❌ قاعدة البيانات مفقودة"
echo ""

# 10. فحص الـ logs الحديثة
echo "--- فحص السجلات ---"
journalctl -u ${APP}-api -n 5 --no-pager --quiet && echo "✅ سجلات API موجودة" || echo "❌ لا توجد سجلات API"
journalctl -u ${APP}-bot -n 5 --no-pager --quiet && echo "✅ سجلات Bot موجودة" || echo "❌ لا توجد سجلات Bot"
echo ""

# 11. اختبار الـ API
echo "--- اختبار API ---"
curl -s http://127.0.0.1:8000/health >/dev/null && echo "✅ API يستجيب" || echo "❌ API لا يستجيب"
echo ""

# 12. فحص الـ systemd units
echo "--- فحص وحدات systemd ---"
systemctl list-timers | grep -q "${APP}" && echo "✅ Timers نشطة" || echo "❌ لا توجد timers"
systemctl list-unit-files | grep -q "${APP}" && echo "✅ الوحدات مسجلة" || echo "❌ الوحدات غير مسجلة"
echo ""

echo "=== انتهى الفحص ==="
