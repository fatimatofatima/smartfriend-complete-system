#!/bin/bash
# 🧠 منظم الملفات الذكي - Smart File Organizer
# 📊 للتعامل مع 46,322 ملف

echo "🧠 بدء التنظيم الذكي لـ 46,322 ملف..."
echo "===================================="

# إحصائيات الملفات
TOTAL_FILES=46322
UPLOADED_FILES=500
REMAINING_FILES=45822

echo "📈 الإحصائيات:"
echo "💾 إجمالي الملفات: $TOTAL_FILES"
echo "☁️  المرفوعة: $UPLOADED_FILES"
echo "📦 المتبقية: $REMAINING_FILES"
echo "📊 النسبة: $((UPLOADED_FILES * 100 / TOTAL_FILES))%"

# تصنيف الملفات حسب النوع والحجم
classify_files() {
    echo "🔍 جاري تصنيف الملفات..."
    
    # عد الملفات حسب النوع
    SH_FILES=$(find /opt /root -name "*.sh" 2>/dev/null | wc -l)
    PY_FILES=$(find /opt /root -name "*.py" 2>/dev/null | wc -l)
    OTHER_FILES=$((TOTAL_FILES - SH_FILES - PY_FILES))
    
    echo "📂 التصنيف حسب النوع:"
    echo "🔧 سكربتات Bash: $SH_FILES"
    echo "🐍 سكربتات Python: $PY_FILES"
    echo "📄 أخرى: $OTHER_FILES"
    
    # عد الملفات حسب الحجم
    echo "📊 التصنيف حسب الحجم:"
    find /opt /root -name "*.sh" -o -name "*.py" 2>/dev/null -exec du -b {} \; | \
    awk '
    BEGIN { small=0; medium=0; large=0; huge=0 }
    { 
        if ($1 < 1024) small++
        else if ($1 < 10240) medium++ 
        else if ($1 < 102400) large++
        else huge++
        total++ 
    }
    END {
        print "📏 صغير (<1KB): " small
        print "📎 متوسط (1-10KB): " medium
        print "📁 كبير (10-100KB): " large
        print "💽 ضخم (>100KB): " huge
        print "📦 المجموع: " total
    }'
}

# استراتيجية الرفع الذكية
smart_upload_strategy() {
    echo "🚀 استراتيجية الرفع الذكية..."
    
    # 1. رفع الملفات الصغيرة أولاً (الأسرع)
    echo "1. 📤 رفع الملفات الصغيرة أولاً..."
    find /opt /root -name "*.sh" -o -name "*.py" 2>/dev/null -size -1k | head -100 | while read file; do
        upload_single_file "$file"
    done
    
    # 2. رفع الملفات المهمة (containing "main", "core", "manager")
    echo "2. 🎯 رفع الملفات الأساسية..."
    find /opt /root \( -name "*.sh" -o -name "*.py" \) -exec grep -l "main\|core\|manager" {} \; 2>/dev/null | head -50 | while read file; do
        upload_single_file "$file"
    done
}

upload_single_file() {
    local file="$1"
    local filename=$(basename "$file")
    
    if ! gh gist list | grep -q "$filename"; then
        echo "📤 رفع: $filename"
        if gh gist create "$file" --public --desc "Auto-upload: $file" 2>/dev/null; then
            echo "✅ تم: $filename"
            return 0
        else
            echo "❌ فشل: $filename"
            return 1
        fi
    else
        echo "⏩ موجود: $filename"
        return 0
    fi
}

# التنفيذ الرئيسي
main() {
    classify_files
    echo ""
    smart_upload_strategy
}

main "$@"
