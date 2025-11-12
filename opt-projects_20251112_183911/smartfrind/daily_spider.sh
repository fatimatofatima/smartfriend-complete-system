#!/bin/bash
# السبايدر اليومي التلقائي

LOG_FILE="/var/log/smartfrind-spider.log"
echo "======================================" >> $LOG_FILE
echo "$(date): بدء الزحف اليومي التلقائي" >> $LOG_FILE

cd /opt/smartfrind

# تشغيل السبايدر الرئيسي
python3 smart_spider.py >> $LOG_FILE 2>&1

# إحصائيات النظام
echo "$(date): إحصائيات النظام:" >> $LOG_FILE
curl -s "http://127.0.0.1:8210/memory/stats" >> $LOG_FILE 2>&1

echo "$(date): اكتمل الزحف اليومي" >> $LOG_FILE
