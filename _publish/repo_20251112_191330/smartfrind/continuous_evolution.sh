#!/bin/bash
# سكريبت التطور الذاتي المستمر

LOG_FILE="/var/log/smartfrind-evolution.log"
echo "$(date): بدء دورة التطور الذاتي" >> $LOG_FILE

# الانتقال للمجلد
cd /opt/smartfrind

# تشغيل نظام التطور
python3 /opt/smartfrind/auto_evolution.py >> $LOG_FILE 2>&1

# إعادة تشغيل الخدمة لتطبيق التحديثات
systemctl restart smartfrind-gateway.service >> $LOG_FILE 2>&1

echo "$(date): اكتملت دورة التطور الذاتي" >> $LOG_FILE
echo "======================================" >> $LOG_FILE
