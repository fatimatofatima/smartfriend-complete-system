#!/bin/bash
# 📊 مراقب الوقت الحقيقي - Live Upload Monitor
# 🎯 لعرض تقدم رفع 46,322 ملف

echo "📊 بدء مراقبة الرفع في الوقت الحقيقي..."
echo "======================================"

# ألوان للتقدم
GREEN='\033[0;32m'
BLUE='\033[0;34m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
NC='\033[0m'

monitor_progress() {
    while true; do
        clear
        echo -e "${BLUE}📊 مراقب الرفع في الوقت الحقيقي${NC}"
        echo "================================"
        
        # إحصائيات حية
        TOTAL_FILES=46322
        CURRENT_UPLOADED=$(gh gist list --limit 1000 | wc -l)
        REMAINING=$((TOTAL_FILES - CURRENT_UPLOADED))
        PERCENTAGE=$((CURRENT_UPLOADED * 100 / TOTAL_FILES))
        
        # شريط التقدم
        BAR_WIDTH=50
        FILLED=$((CURRENT_UPLOADED * BAR_WIDTH / TOTAL_FILES))
        EMPTY=$((BAR_WIDTH - FILLED))
        
        echo -e "📁 الإجمالي: $TOTAL_FILES ملف"
        echo -e "☁️  المرفوع: $CURRENT_UPLOADED ملف"
        echo -e "📦 المتبقي: $REMAINING ملف"
        echo -e "📊 النسبة: $PERCENTAGE%"
        echo ""
        echo -e "${GREEN}[$(printf '%*s' $FILLED '' | tr ' ' '█')${NC}${YELLOW}$(printf '%*s' $EMPTY '' | tr ' ' '░')${NC}]"
        echo ""
        
        # سرعة الرفع (تقديرية)
        if [[ -f "/tmp/upload_speed.txt" ]]; then
            SPEED=$(tail -1 /tmp/upload_speed.txt)
            echo -e "⚡ السرعة: $SPEED ملف/دقيقة"
        fi
        
        # الوقت المتبقي تقديرياً
        if [[ $CURRENT_UPLOADED -gt 10 ]]; then
            FILES_PER_MIN=30  # تقدير
            MINUTES_LEFT=$((REMAINING / FILES_PER_MIN))
            HOURS_LEFT=$((MINUTES_LEFT / 60))
            MINUTES_LEFT=$((MINUTES_LEFT % 60))
            
            if [[ $HOURS_LEFT -gt 0 ]]; then
                echo -e "⏱️  الوقت المتبقي: ${HOURS_LEFT} ساعة ${MINUTES_LEFT} دقيقة"
            else
                echo -e "⏱️  الوقت المتبقي: ${MINUTES_LEFT} دقيقة"
            fi
        fi
        
        echo ""
        echo -e "${YELLOW}🔄 التحديث خلال 10 ثواني... (Ctrl+C للإيقاف)${NC}"
        sleep 10
    done
}

main() {
    monitor_progress
}

main "$@"
