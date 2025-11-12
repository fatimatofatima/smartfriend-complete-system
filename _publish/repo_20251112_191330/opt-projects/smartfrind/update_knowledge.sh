#!/bin/bash
# سكريبت التحديث المعرفي التلقائي

LOG_FILE="/var/log/smartfrind-knowledge-update.log"
DB_PATH="/var/lib/smartfrind/smart_memory.db"

echo "$(date): بدء تحديث المعرفة" >> $LOG_FILE

# الانتقال لمجلد المصادر
cd /opt/smartfrind/knowledge_sources

# تحديث المصادر (يمكن إضافة مصادر ديناميكية هنا)
python3 /opt/smartfrind/process_sources.py >> $LOG_FILE 2>&1

# إعادة تشغيل الخدمة لتطبيق التحديثات
systemctl restart smartfrind-gateway.service >> $LOG_FILE 2>&1

echo "$(date): اكتمل تحديث المعرفة" >> $LOG_FILE
