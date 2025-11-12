#!/bin/bash
echo "📊 مراقبة SmartFriend System"
echo "============================="

# حالة الخدمات
echo "🔧 حالة الخدمات:"
systemctl is-active ffactory.service sf-cognitive.service sf-telegram.service

# استخدام الذاكرة
echo "💾 استخدام الذاكرة:"
ps aux --sort=-%mem | head -5

# التقارير الحديثة
echo "📋 آخر التقارير:"
sqlite3 /opt/smartfriend-suite/cognitive_system/memory/smartfriend_memory.db \
'SELECT datetime(ts,"unixepoch"), subject, status FROM engineering_reports ORDER BY ts DESC LIMIT 5;'

# المهارات المرفقة
echo "📁 عدد المهارات المرفقة:"
ls -1 /opt/smartfriend-suite/skills/ 2>/dev/null | wc -l
