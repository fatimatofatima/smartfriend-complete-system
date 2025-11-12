#!/bin/bash
# 🚀 رافع ذكي يتعامل مع حدود GitHub Gist

echo "🚀 بدء الرفع الذكي المتكامل..."
echo "=============================="

# استراتيجيات بديلة للرفع
upload_strategies() {
    echo "📦 استراتيجيات الرفع المتاحة:"
    echo "1. 📁 رفع الملفات الصغيرة أولاً (<10KB)"
    echo "2. 🎯 رفع الملفات الأساسية فقط"
    echo "3. 🔄 تجميع الملفات المتشابهة"
    echo "4. 💾 إنرشيف شامل"
    echo "5. ☁️ استخدام خدمات سحابية بديلة"
}

# رفع الملفات الصغيرة
upload_small_files() {
    echo "📤 رفع الملفات الصغيرة..."
    find /opt /root -type f \( -name "*.sh" -o -name "*.py" \) -size -10k 2>/dev/null | \
    while read file; do
        filename=$(basename "$file")
        if ! gh gist list | grep -q "$filename"; then
            echo "📤 محاولة رفع: $filename"
            if gh gist create "$file" --public --desc "Small file: $file" 2>/dev/null; then
                echo "✅ تم: $filename"
            else
                echo "❌ فشل: $filename - تجاوز الحدود"
                break
            fi
        fi
    done
}

# إنشاء أرشيف شامل
create_master_archive() {
    echo "💾 إنشاء الأرشيف الشامل..."
    TIMESTAMP=$(date +%Y%m%d_%H%M%S)
    ARCHIVE_FILE="/opt/BRAIN_CORE/backups/master_archive_$TIMESTAMP.tar.gz"
    
    # أرشيف للملفات المهمة فقط
    tar -czf "$ARCHIVE_FILE" \
        /opt/ffactory/scripts/*.sh \
        /opt/smartfrind/*.sh \
        /opt/smartfrind/*.py \
        /root/*.sh 2>/dev/null
    
    echo "✅ الأرشيف جاهز: $ARCHIVE_FILE"
    echo "📊 الحجم: $(du -h "$ARCHIVE_FILE" | cut -f1)"
}

# تقرير الحالة
generate_upload_report() {
    echo "📈 تقرير الرفع:"
    UPLOADED=$(gh gist list --limit 100 | wc -l)
    echo "☁️  المرفوع: $UPLOADED ملف"
    echo "📦 الأرشيفات: $(ls /opt/BRAIN_CORE/backups/*.tar.gz 2>/dev/null | wc -l)"
    echo "🎯 الاستراتيجية: رفع الملفات الصغيرة والأرشيفات"
}

main() {
    upload_strategies
    echo ""
    upload_small_files
    echo ""
    create_master_archive  
    echo ""
    generate_upload_report
}

main "$@"
