#!/bin/bash
echo "💾 إنشاء نسخة احتياطية فورية..."
echo "================================"

TIMESTAMP=$(date +%Y%m%d_%H%M%S)
BACKUP_FILE="/opt/BRAIN_CORE/backups/instant_backup_$TIMESTAMP.tar.gz"

# نسخ احتياطي شامل
tar -czf "$BACKUP_FILE" \
    /opt/BRAIN_CORE \
    /opt/smartfriend-suite \
    /opt/ffactory \
    /opt/smartfrind \
    /var/lib/smartfrind \
    /etc/systemd/system/smartfriend-api.service 2>/dev/null

echo "✅ النسخة الاحتياطية جاهزة: $BACKUP_FILE"
echo "📊 الحجم: $(du -h "$BACKUP_FILE" | cut -f1)"

# عرض الملفات المضمنة
echo "📁 الملفات المضمنة:"
tar -tzf "$BACKUP_FILE" | head -10
