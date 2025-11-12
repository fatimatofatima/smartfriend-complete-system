#!/bin/bash
# سكريبت التعلم المستمر من المصادر الممتازة

LOG_FILE="/var/log/smartfrind-continuous-learning.log"
echo "$(date): بدء جلسة التعلم المستمر" >> $LOG_FILE

# الانتقال للمجلد
cd /opt/smartfrind

# تحديث المعرفة من المصادر الممتازة
python3 /opt/smartfrind/learn_from_premium_sources.py >> $LOG_FILE 2>&1

# تحديث إضافي من الرواقع المحددة
python3 /opt/smartfrind/learn_from_specific_urls.py >> $LOG_FILE 2>&1

# إعادة تشغيل الخدمة
systemctl restart smartfrind-gateway.service >> $LOG_FILE 2>&1

# تسجيل الإحصائيات
curl -s "http://127.0.0.1:8210/memory/stats" >> $LOG_FILE 2>&1

echo "$(date): اكتملت جلسة التعلم المستمر" >> $LOG_FILE
echo "======================================" >> $LOG_FILE
