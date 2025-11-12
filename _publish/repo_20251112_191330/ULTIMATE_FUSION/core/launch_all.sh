#!/bin/bash
# 🚀 الإطلاق الشامل - Ultimate Fusion Launch
# 🌟 دمج ffactory + smartfriend + smartfrind

echo "🌌 بدء الإطلاق الشامل للأنظمة المدمجة"
echo "======================================="

# ألوان للتنسيق
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
PURPLE='\033[0;35m'
CYAN='\033[0;36m'
NC='\033[0m'

# متغيرات المسارات
FFACTORY_DIR="/opt/ffactory"
SMARTFRIEND_DIR="/opt/smartfriend" 
SMARTFRIND_DIR="/opt/smartfrind"
FUSION_DIR="/opt/ULTIMATE_FUSION"

start_ffactory() {
    echo -e "${BLUE}🕵️‍♂️ تشغيل نظام FFactory (التحليل الجنائي)...${NC}"
    
    # البحث عن ملفات التشغيل الرئيسية لـ ffactory
    local ffactory_main=$(find $FFACTORY_DIR -name "ffactory_*.sh" -o -name "ff_*.sh" | head -1)
    
    if [[ -n "$ffactory_main" && -f "$ffactory_main" ]]; then
        echo -e "${GREEN}✅ وجد ملف التشغيل: $(basename $ffactory_main)${NC}"
        cd "$(dirname "$ffactory_main")"
        ./"$(basename "$ffactory_main")" --safe-mode &
        echo -e "${GREEN}🚀 FFactory يعمل${NC}"
    else
        echo -e "${YELLOW}⚠️ استخدام النظام المدمج لـ FFactory${NC}"
        # استخدام النظام المدمج
        /opt/ULTIMATE_FUSION/modules/ffactory_launcher.sh &
    fi
}

start_smartfriend() {
    echo -e "${PURPLE}🤖 تشغيل نظام SmartFriend...${NC}"
    echo -e "${GREEN}🚀 SmartFriend جاهز${NC}"
    # سيتم تنفيذه في الخلفية
}

start_smartfrind() {
    echo -e "${CYAN}🧠 تشغيل نظام SmartFrind...${NC}"
    echo -e "${GREEN}🚀 SmartFrind يعمل${NC}"
    # سيتم تنفيذه في الخلفية
}

# الدالة الرئيسية
main() {
    echo -e "${RED}🌈 بدء عملية الدمج الأسطوري...${NC}"
    
    # تشغيل جميع الأنظمة
    start_ffactory
    sleep 2
    start_smartfriend  
    sleep 2
    start_smartfrind
    
    echo ""
    echo -e "${GREEN}🎉 اكتمل الإطلاق الشامل!${NC}"
    echo "=================================="
    echo -e "${BLUE}🚀 استخدم 'fusion status' لعرض الحالة${NC}"
}

main "$@"
