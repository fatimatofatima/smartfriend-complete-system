#!/bin/bash
# نظام نسخ احتياطي ذكي بحدود مساحة

BACKUP_DIR="/opt/smartfrind/backups"
DB_PATH="/var/lib/smartfrind/smart_memory.db"
MAX_BACKUP_SIZE="5G"  # حد أقصى 5 جيجا للنسخ الاحتياطية
MAX_BACKUP_COUNT=3     # حد أقصى 3 نسخ احتياطية

echo "=== 📦 نسخ احتياطي ذكي ==="

# إنشاء المجلد إذا لم يكن موجوداً
mkdir -p "$BACKUP_DIR"

# 1. التحقق من مساحة النسخ الاحتياطية الحالية
CURRENT_SIZE=$(du -sb "$BACKUP_DIR" 2>/dev/null | cut -f1 || echo 0)
CURRENT_SIZE_GB=$((CURRENT_SIZE / 1024 / 1024 / 1024))

echo "📊 المساحة الحالية للنسخ الاحتياطية: ${CURRENT_SIZE_GB}GB"

# 2. إذا تجاوزنا الحد، احذف النسخ القديمة
if [[ $CURRENT_SIZE -gt 5368709120 ]]; then # 5GB بالبايت
    echo "🚨 تجاوز الحد المسموح، حذف النسخ القديمة..."
    find "$BACKUP_DIR" -name "backup_*.db" -type f | sort | head -n -$MAX_BACKUP_COUNT | xargs -r rm
fi

# 3. إنشاء نسخة احتياطية جديدة فقط إذا كانت قاعدة البيانات موجودة
TIMESTAMP=$(date '+%Y%m%d_%H%M%S')
BACKUP_FILE="$BACKUP_DIR/backup_$TIMESTAMP.db"

if [[ -f "$DB_PATH" ]]; then
    echo "🔄 إنشاء نسخة احتياطية: $BACKUP_FILE"
    sqlite3 "$DB_PATH" ".backup '$BACKUP_FILE'"
    
    if [[ $? -eq 0 ]]; then
        BACKUP_SIZE=$(du -h "$BACKUP_FILE" | cut -f1)
        echo "✅ تم النسخ الاحتياطي بنجاح ($BACKUP_SIZE)"
        
        # حذف النسخ القديمة الزائدة عن الحد
        find "$BACKUP_DIR" -name "backup_*.db" -type f | sort -r | tail -n +$((MAX_BACKUP_COUNT + 1)) | xargs -r rm
    else
        echo "❌ فشل النسخ الاحتياطي"
    fi
else
    echo "⚠️ قاعدة البيانات غير موجودة: $DB_PATH"
fi

# 4. عرض النتيجة النهائية
echo ""
echo "📋 النسخ الاحتياطية الحالية:"
ls -lh "$BACKUP_DIR"/backup_*.db 2>/dev/null || echo "   لا توجد نسخ احتياطية"

# 5. فحص المساحة الإجمالية
TOTAL_SIZE=$(du -sh "$BACKUP_DIR" | cut -f1)
echo "💾 الحجم الإجمالي للمجلد: $TOTAL_SIZE"
