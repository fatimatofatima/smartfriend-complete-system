#!/bin/bash
# 🚀 رافع الملفات الجماعي الذكي - Bulk Smart Uploader
# ⚡ للتعامل مع 46,322 ملف بكفاءة

echo "🚀 بدء الرفع الجماعي الذكي..."
echo "=============================="

# إعدادات
BATCH_SIZE=50           # عدد الملفات في كل دفعة
PARALLEL_JOBS=4         # عدد العمليات المتوازية
UPLOADED_COUNT=0
FAILED_COUNT=0

# إنشاء قائمة الملفات المراد رفعها
create_file_list() {
    echo "📋 جاري إنشاء قائمة الملفات..."
    
    # البحث عن جميع الملفات غير المرفوعة
    find /opt /root -type f \( -name "*.sh" -o -name "*.py" \) \
      ! -path "*/.git/*" ! -path "*/node_modules/*" ! -path "*/venv/*" \
      2>/dev/null > /tmp/all_files.txt
    
    # ترشيح الملفات غير المرفوعة
    while read -r file; do
        filename=$(basename "$file")
        if ! gh gist list | grep -q "$filename"; then
            echo "$file" >> /tmp/to_upload.txt
        fi
    done < /tmp/all_files.txt
    
    echo "📊 الملفات الجاهزة للرفع: $(wc -l < /tmp/to_upload.txt)"
}

# رفع دفعة من الملفات
upload_batch() {
    local batch_file="$1"
    local batch_num="$2"
    
    echo "🔄 معالجة الدفعة $batch_num..."
    local success=0
    local fail=0
    
    while read -r file; do
        if [[ -f "$file" ]]; then
            filename=$(basename "$file")
            if gh gist create "$file" --public --desc "Batch $batch_num: $file" 2>/dev/null; then
                echo "✅ [$batch_num] $filename"
                ((success++))
                ((UPLOADED_COUNT++))
            else
                echo "❌ [$batch_num] $filename"
                ((fail++))
                ((FAILED_COUNT++))
            fi
        fi
    done < "$batch_file"
    
    echo "📊 دفعة $batch_num: ✅ $success, ❌ $fail"
}

# الرفع المتوازي
parallel_upload() {
    echo "⚡ بدء الرفع المتوازي ($PARALLEL_JOBS عمليات)..."
    
    # تقسيم الملفات إلى دفعات
    split -l $BATCH_SIZE /tmp/to_upload.txt /tmp/batch_
    
    local batch_files=(/tmp/batch_*)
    local total_batches=${#batch_files[@]}
    local current_batch=1
    
    echo "📦 عدد الدفعات: $total_batches"
    
    # معالجة الدفعات بشكل متوازي
    for batch_file in "${batch_files[@]}"; do
        upload_batch "$batch_file" "$current_batch" &
        
        # التحكم بعدد العمليات المتوازية
        if [[ $(jobs -r | wc -l) -ge $PARALLEL_JOBS ]]; then
            wait -n
        fi
        
        ((current_batch++))
    done
    
    # انتظار انتهاء جميع العمليات
    wait
    
    echo "🎉 اكتمل الرفع المتوازي!"
}

# التقرير النهائي
generate_report() {
    echo ""
    echo "📈 التقرير النهائي:"
    echo "=================="
    echo "✅ الملفات المرفوعة بنجاح: $UPLOADED_COUNT"
    echo "❌ الملفات التي فشل رفعها: $FAILED_COUNT"
    echo "📊 نسبة النجاح: $((UPLOADED_COUNT * 100 / (UPLOADED_COUNT + FAILED_COUNT)))%"
    echo "💾 المساحة المتبقية: $(df -h / | awk 'NR==2{print $4}')"
    
    # حفظ التقرير
    cat > /opt/ULTIMATE_FUSION/logs/upload_report_$(date +%Y%m%d_%H%M%S).txt << REPORT
# 📊 تقرير الرفع الجماعي
# 🕒 $(date)

## 📈 الإحصائيات:
- الملفات المرفوعة: $UPLOADED_COUNT
- الملفات الفاشلة: $FAILED_COUNT  
- نسبة النجاح: $((UPLOADED_COUNT * 100 / (UPLOADED_COUNT + FAILED_COUNT)))%

## ⚙️ الإعدادات:
- حجم الدفعة: $BATCH_SIZE
- العمليات المتوازية: $PARALLEL_JOBS

## 🎯 التوصيات:
$(if [[ $FAILED_COUNT -gt 0 ]]; then
    echo "- فحص الملفات الفاشلة وإعادة محاولة رفعها"
    echo "- التحقق من اتصال الإنترنت"
fi)
REPORT
}

main() {
    create_file_list
    parallel_upload
    generate_report
}

main "$@"
