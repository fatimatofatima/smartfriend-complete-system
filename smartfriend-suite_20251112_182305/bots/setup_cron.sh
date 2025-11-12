#!/bin/bash
# إعداد الجدولة التلقائية

# إضافة المهمة اليومية
(crontab -l 2>/dev/null; echo "0 2 * * * /opt/smartfrind/daily_spider.sh") | crontab -

# إضافة مهمة تنظيف أسبوعية
(crontab -l 2>/dev/null; echo "0 3 * * 0 /usr/bin/find /var/log/smartfrind-*.log -mtime +30 -delete") | crontab -

echo "✅ تم إعداد الجدولة التلقائية"
echo "   - الزحف اليومي: 2:00 صباحاً"
echo "   - تنظيف السجلات: أسبوعياً"
