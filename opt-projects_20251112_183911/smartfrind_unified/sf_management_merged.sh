#!/bin/bash
# 🧠 SmartFrind MANAGEMENT - ملف مدمج
# 📅 تم الإنشاء: Sat Nov  8 05:22:45 +03 2025
# 🔄 دمج تلقائي من مصادر متعددة

echo "🚀 تشغيل management المدمج..."

# ===================================================
# 📄 المصدر: /root/sf_advanced_manager.sh
# ===================================================
#!/bin/bash
# أداة إدارة النظام المتقدم

ADVANCED_URL="http://127.0.0.1:8212"
LEGACY_URL="http://127.0.0.1:8210"

# ألوان
BLUE='\033[0;34m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
CYAN='\033[0;36m'
NC='\033[0m'

log() { echo -e "${BLUE}[$(date '+%T')]${NC} $1"; }
ok() { echo -e "${GREEN}✅ $1${NC}"; }
warn() { echo -e "${YELLOW}⚠️  $1${NC}"; }
error() { echo -e "${RED}❌ $1${NC}"; }
info() { echo -e "${CYAN}💡 $1${NC}"; }

case "${1:-help}" in
    "status")
        echo "=== 🧠 حالة النظام المتقدم ==="
        
        # الخدمة المتقدمة
        if systemctl is-active smartfrind-advanced.service >/dev/null; then
            ok "الخدمة المتقدمة: نشطة (منفذ 8212)"
            curl -s "$ADVANCED_URL/v2/health" | jq '.insights' 2>/dev/null || error "لا يمكن الاتصال بالخدمة المتقدمة"
        else
            warn "الخدمة المتقدمة: غير نشطة"
        fi
        
        echo ""
        
        # الخدمة التقليدية
        if systemctl is-active smartfrind-gateway.service >/dev/null; then
            ok "الخدمة التقليدية: نشطة (منفذ 8210)"
            curl -s "$LEGACY_URL/health" | jq '.memory_system' 2>/dev/null || error "لا يمكن الاتصال بالخدمة التقليدية"
        else
            warn "الخدمة التقليدية: غير نشطة"
        fi
        ;;
    
    "learn-advanced")
        if [[ -z "$2" ]]; then
            error "يجب تقديم النص للتعلم"
            echo "استخدام: $0 learn-advanced 'نص المستخدم' ['رد الذكاء الاصطناعي'] [معرف المستخدم]"
            exit 1
        fi
        
        user_input="$2"
        ai_response="${3:-}"
        user_id="${4:-advanced_user}"
        
        echo "=== 🎓 تعلم متقدم ==="
        result=$(curl -s -X POST "$ADVANCED_URL/v2/learn" \
            -H "Content-Type: application/json" \
            -d "{\"user_input\": \"$user_input\", \"ai_response\": \"$ai_response\", \"user_id\": \"$user_id\"}")
        
        echo "$result" | jq . 2>/dev/null || echo "$result"
        ;;
    
    "recall-advanced")
        query="${2:-}"
        limit="${3:-10}"
        
        echo "=== 🔍 استرجاع متقدم ==="
        result=$(curl -s "$ADVANCED_URL/v2/recall?query=$query&limit=$limit&smart=true")
        echo "$result" | jq . 2>/dev/null || echo "$result"
        ;;
    
    "analyze")
        if [[ -z "$2" ]]; then
            error "يجب تقديم نص للتحليل"
            echo "استخدام: $0 analyze 'نص للتحليل'"
            exit 1
        fi
        
        text="$2"
        
        echo "=== 🔬 تحليل النص ==="
        result=$(curl -s -X POST "$ADVANCED_URL/v2/analyze" \
            -H "Content-Type: application/json" \
            -d "{\"text\": \"$text\"}")
        
        echo "$result" | jq . 2>/dev/null || echo "$result"
        ;;
    
    "insights")
        echo "=== 📊 الرؤى المتقدمة ==="
        result=$(curl -s "$ADVANCED_URL/v2/insights")
        echo "$result" | jq . 2>/dev/null || echo "$result"
        ;;
    
    "migrate")
        echo "=== 🔄 نقل البيانات للإصدار المتقدم ==="
        warn "هذه الميزة قيد التطوير..."
        info "يمكنك استخدام learn-advanced لإضافة بيانات جديدة مباشرة"
        ;;
    
    "monitor")
        echo "=== 📈 مراقبة حية للنظام المتقدم ==="
        while true; do
            clear
            echo "🔄 تحديث: $(date '+%T')"
            echo ""
            echo "=== النظام المتقدم ==="
            curl -s "$ADVANCED_URL/v2/health" | jq '.insights' 2>/dev/null || error "غير متاح"
            echo ""
            echo "اضغط Ctrl+C للإيقاف..."
            sleep 10
        done
        ;;
    
    "help"|*)
        echo "=== 🧠 مدير النظام المتقدم ==="
        echo "أوامر متاحة:"
        echo "  $0 status          - حالة النظام المتقدم"
        echo "  $0 learn-advanced  - تعلم متقدم"
        echo "  $0 recall-advanced - استرجاع متقدم"
        echo "  $0 analyze         - تحليل النص"
        echo "  $0 insights        - الرؤى المتقدمة"
        echo "  $0 migrate         - نقل البيانات (قيد التطوير)"
        echo "  $0 monitor         - مراقبة حية"
        echo ""
        echo "🔗 الروابط:"
        echo "  المتقدم: http://127.0.0.1:8212/docs"
        echo "  التقليدي: http://127.0.0.1:8210"
        ;;
esac

# ===================================================
# 📄 المصدر: /root/sf_smart_manager.sh
# ===================================================
#!/usr/bin/env bash
set -Eeuo pipefail
BASE_URL="${BASE_URL:-http://127.0.0.1:8210}"
JQ="${JQ_PATH:-jq}"
case "${1:-help}" in
  status)
    systemctl is-active smartfrind-gateway.service >/dev/null && echo "service: active" || echo "service: inactive"
    curl -s "$BASE_URL/health" | $JQ . || true
    ;;
  test)
    echo "[1] ping";   curl -s "$BASE_URL/ping" | $JQ . || true
    echo "[2] health"; curl -s "$BASE_URL/health" | $JQ . || true
    echo "[3] learn"
    curl -s -X POST "$BASE_URL/learn" -H 'Content-Type: application/json' \
      -d '{"user_input":"اختبار","ai_response":"نجح","category":"test","importance":1}' | $JQ . || true
    echo "[4] recall"; curl -s "$BASE_URL/recall?limit=5" | $JQ . || true
    echo "[5] search"; curl -s "$BASE_URL/search?q=اختبار&limit=10" | $JQ . || true
    echo "[6] stats";  curl -s "$BASE_URL/stats" | $JQ . || true
    ;;
  *) echo "usage: $0 {status|test}";;
esac

# ===================================================
# 📄 المصدر: /root/sf_unified_manager.sh
# ===================================================
#!/usr/bin/env bash
# sf_unified_manager.sh — SmartFrind Unified Project Manager (v1.0)
set -Eeuo pipefail
umask 027

# ==================== الثوابت ====================
APP="smartfrind"
PORT="8210"
API="http://127.0.0.1:${PORT}"
CORE_URL="${CORE_URL:-http://127.0.0.1:8213}"
TO=6

# ==================== الأدوات المساعدة ====================
green(){ echo -e "\e[32m[OK]\e[0m $*"; }
warn(){  echo -e "\e[33m[!]\e[0m $*"; }
err(){   echo -e "\e[31m[x]\e[0m $*"; }
info(){  echo -e "\e[36m[i]\e[0m $*"; }
http_code(){ curl -sS -m "$TO" -o /dev/null -w '%{http_code}' "$@"; }

# ==================== التشخيص ====================
core_diagnose() {
    info "تشخيص النواة CORE: ${CORE_URL}"
    local C_HEALTH C_SEARCH C_INGEST
    C_HEALTH=$(http_code "$CORE_URL/health")
    C_SEARCH=$(http_code "$CORE_URL/kb/search?q=test&k=1")
    C_INGEST=$(http_code -H 'Content-Type: application/json' -X POST "$CORE_URL/ingest" --data '{"title":"t","text":"x","source_link":"test"}' 2>/dev/null || echo 000)

    echo "CORE_HEALTH=$C_HEALTH"
    echo "CORE_SEARCH=$C_SEARCH" 
    echo "CORE_INGEST=$C_INGEST"

    if [[ "$C_HEALTH" == "200" && "$C_SEARCH" == "200" && "$C_INGEST" =~ "200|422" ]]; then
        green "CORE جاهزة لـ PROXY/RAG بالكامل."
        echo "TARGET_MODE=proxy"
    else
        warn "CORE غير جاهزة لـ RAG (Search/Ingest تُرْجع 404/000)."
        echo "TARGET_MODE=compat"
    fi
}

dashboard() {
    info "عرض لوحة التحكم SmartFrind..."
    echo "=== حالة النظام ==="
    systemctl is-active smartfrind-gateway.service && green "Gateway: نشط" || err "Gateway: غير نشط"
    systemctl is-active $(systemctl list-units | grep smartfrind | grep -E '(core|api)' | head -1 | cut -d' ' -f1) && green "CORE: نشط" || warn "CORE: غير نشط"
    
    echo "=== الاختبارات ==="
    local HEALTH=$(curl -s http://127.0.0.1:8210/health | jq -r '.status // "unknown"')
    [[ "$HEALTH" == "ok" ]] && green "Health: $HEALTH" || err "Health: $HEALTH"
    
    local SEARCH=$(curl -s -H 'accept: application/json' "http://127.0.0.1:8210/search_refs?q=test&k=1" | jq -r '.items | length' 2>/dev/null || echo "error")
    [[ "$SEARCH" != "error" ]] && green "Search: يعمل (نتائج: $SEARCH)" || warn "Search: مشكلة"
}

case "${1:-}" in
    "status"|"diag")
        core_diagnose
        dashboard
        ;;
    "apply")
        info "تطبيق الوضع التلقائي..."
        DIAG_OUTPUT=$(core_diagnose)
        TARGET_MODE=$(echo "$DIAG_OUTPUT" | grep 'TARGET_MODE' | cut -d'=' -f2)
        green "الوضع المحدد: $TARGET_MODE"
        dashboard
        ;;
    *)
        echo "=== SmartFrind Unified Manager ==="
        echo "الاستخدام:"
        echo "  $0 status|diag     : تشخيص حالة CORE وتحديد الوضع المقترح."
        echo "  $0 apply          : تحديد الوضع الصحيح (COMPAT/PROXY) وعرض النتائج."
        ;;
esac

# ===================================================
# 📄 المصدر: /root/sf_control_panel.sh
# ===================================================
#!/usr/bin/env bash
# لوحة تحكم SmartFrind المبسطة

set -Eeuo pipefail

# الألوان
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

APP="smartfrind"
SERVICES=("smartfrind-core.service" "smartfrind-gateway.service" "smartfrind-qa.service" "smartfrind-api.service")

show_menu() {
    clear
    echo -e "${BLUE}╔══════════════════════════════════╗"
    echo -e "║      لوحة تحكم SmartFrind       ║"
    echo -e "╚══════════════════════════════════╝${NC}"
    echo
    echo -e "${GREEN}1. عرض حالة النظام"
    echo -e "2. تشغيل جميع الخدمات"
    echo -e "3. إيقاف جميع الخدمات"
    echo -e "4. إعادة تشغيل جميع الخدمات"
    echo -e "5. عرض السجلات"
    echo -e "6. البناء الشامل"
    echo -e "7. الخروج${NC}"
    echo
}

check_services() {
    echo -e "${BLUE}=== حالة الخدمات ===${NC}"
    for service in "${SERVICES[@]}"; do
        if systemctl is-active "$service" >/dev/null 2>&1; then
            echo -e "  $service: ${GREEN}نشطة${NC}"
        else
            echo -e "  $service: ${RED}غير نشطة${NC}"
        fi
    done
}

start_services() {
    echo -e "${BLUE}تشغيل الخدمات...${NC}"
    for service in "${SERVICES[@]}"; do
        if systemctl start "$service" 2>/dev/null; then
            echo -e "  $service: ${GREEN}تم التشغيل${NC}"
        else
            echo -e "  $service: ${RED}فشل التشغيل${NC}"
        fi
    done
}

stop_services() {
    echo -e "${BLUE}إيقاف الخدمات...${NC}"
    for service in "${SERVICES[@]}"; do
        if systemctl stop "$service" 2>/dev/null; then
            echo -e "  $service: ${YELLOW}تم الإيقاف${NC}"
        else
            echo -e "  $service: ${RED}فشل الإيقاف${NC}"
        fi
    done
}

restart_services() {
    echo -e "${BLUE}إعادة تشغيل الخدمات...${NC}"
    for service in "${SERVICES[@]}"; do
        if systemctl restart "$service" 2>/dev/null; then
            echo -e "  $service: ${GREEN}تم إعادة التشغيل${NC}"
        else
            echo -e "  $service: ${RED}فشل إعادة التشغيل${NC}"
        fi
    done
}

show_logs() {
    echo -e "${BLUE}=== أحدث السجلات ===${NC}"
    for service in "${SERVICES[@]}"; do
        if systemctl is-active "$service" >/dev/null 2>&1; then
            echo -e "${YELLOW}سجلات $service:${NC}"
            journalctl -u "$service" -n 5 --no-pager
            echo
        fi
    done
}

main() {
    while true; do
        show_menu
        read -p "اختر خيارًا [1-7]: " choice
        
        case $choice in
            1)
                check_services
                ;;
            2)
                start_services
                ;;
            3)
                stop_services
                ;;
            4)
                restart_services
                ;;
            5)
                show_logs
                ;;
            6)
                echo -e "${BLUE}تشغيل البناء الشامل...${NC}"
                /root/sf_master_builder_fixed.sh build
                ;;
            7)
                echo -e "${GREEN}مع السلامة!${NC}"
                exit 0
                ;;
            *)
                echo -e "${RED}اختيار غير صحيح!${NC}"
                ;;
        esac
        
        echo
        read -p "اضغط Enter للمتابعة..."
    done
}

main "$@"

# ===================================================
# 📄 المصدر: /root/sf_control_panel_fixed.sh
# ===================================================
#!/usr/bin/env bash
# لوحة تحكم SmartFrind المبسطة والمصححة

set -Eeuo pipefail

# الألوان
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

APP="smartfrind"
SERVICES=("smartfrind-core.service" "smartfrind-gateway.service" "smartfrind-qa.service" "smartfrind-api.service")

show_menu() {
    clear
    echo -e "${BLUE}╔══════════════════════════════════╗"
    echo -e "║      لوحة تحكم SmartFrind       ║"
    echo -e "╚══════════════════════════════════╝${NC}"
    echo
    echo -e "${GREEN}1. عرض حالة النظام"
    echo -e "2. تشغيل جميع الخدمات"
    echo -e "3. إيقاف جميع الخدمات"
    echo -e "4. إعادة تشغيل جميع الخدمات"
    echo -e "5. عرض السجلات"
    echo -e "6. البناء الشامل"
    echo -e "7. الخروج${NC}"
    echo
}

check_services() {
    echo -e "${BLUE}=== حالة الخدمات ===${NC}"
    for service in "${SERVICES[@]}"; do
        if systemctl is-active "$service" >/dev/null 2>&1; then
            echo -e "  $service: ${GREEN}نشطة${NC}"
        else
            echo -e "  $service: ${RED}غير نشطة${NC}"
        fi
    done
}

start_services() {
    echo -e "${BLUE}تشغيل الخدمات...${NC}"
    for service in "${SERVICES[@]}"; do
        if systemctl start "$service" 2>/dev/null; then
            echo -e "  $service: ${GREEN}تم التشغيل${NC}"
        else
            echo -e "  $service: ${RED}فشل التشغيل${NC}"
        fi
    done
}

stop_services() {
    echo -e "${BLUE}إيقاف الخدمات...${NC}"
    for service in "${SERVICES[@]}"; do
        if systemctl stop "$service" 2>/dev/null; then
            echo -e "  $service: ${YELLOW}تم الإيقاف${NC}"
        else
            echo -e "  $service: ${RED}فشل الإيقاف${NC}"
        fi
    done
}

restart_services() {
    echo -e "${BLUE}إعادة تشغيل الخدمات...${NC}"
    for service in "${SERVICES[@]}"; do
        if systemctl restart "$service" 2>/dev/null; then
            echo -e "  $service: ${GREEN}تم إعادة التشغيل${NC}"
        else
            echo -e "  $service: ${RED}فشل إعادة التشغيل${NC}"
        fi
    done
}

show_logs() {
    echo -e "${BLUE}=== أحدث السجلات ===${NC}"
    for service in "${SERVICES[@]}"; do
        if systemctl is-active "$service" >/dev/null 2>&1; then
            echo -e "${YELLOW}سجلات $service:${NC}"
            journalctl -u "$service" -n 5 --no-pager 2>/dev/null || echo "    لا توجد سجلات"
            echo
        fi
    done
}

main() {
    while true; do
        show_menu
        read -p "اختر خيارًا [1-7]: " choice
        
        case $choice in
            1)
                check_services
                ;;
            2)
                start_services
                ;;
            3)
                stop_services
                ;;
            4)
                restart_services
                ;;
            5)
                show_logs
                ;;
            6)
                echo -e "${BLUE}تشغيل البناء الشامل...${NC}"
                /root/sf_master_builder_fixed.sh build
                ;;
            7)
                echo -e "${GREEN}مع السلامة!${NC}"
                exit 0
                ;;
            *)
                echo -e "${RED}اختيار غير صحيح!${NC}"
                ;;
        esac
        
        echo
        read -p "اضغط Enter للمتابعة..."
    done
}

main "$@"

# ===================================================
# 📄 المصدر: /root/sf_simple_control.sh
# ===================================================
#!/usr/bin/env bash
# لوحة تحكم SmartFrind المبسطة والنهائية

set -Eeuo pipefail

# الألوان
GREEN='\033[0;32m'
RED='\033[0;31m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

echo -e "${BLUE}"
echo "╔══════════════════════════════════╗"
echo "║      SmartFrind - التحكم        ║"  
echo "╚══════════════════════════════════╝"
echo -e "${NC}"

while true; do
    echo
    echo -e "${YELLOW}=== حالة الخدمات ===${NC}"
    
    # عرض حالة الخدمات
    services=("smartfrind-gateway" "smartfrind-api" "smartfrind-qa")
    for service in "${services[@]}"; do
        if systemctl is-active "${service}.service" >/dev/null 2>&1; then
            echo -e "  ✅ ${service}: ${GREEN}نشط${NC}"
        else
            echo -e "  ❌ ${service}: ${RED}متوقف${NC}"
        fi
    done
    
    echo
    echo -e "${YELLOW}=== الأوامر السريعة ===${NC}"
    echo -e "  ${BLUE}1${NC} - تشغيل الكل"
    echo -e "  ${BLUE}2${NC} - إيقاف الكل"
    echo -e "  ${BLUE}3${NC} - إعادة تشغيل الكل" 
    echo -e "  ${BLUE}4${NC} - اختبار الواجهات"
    echo -e "  ${BLUE}5${NC} - عرض السجلات"
    echo -e "  ${BLUE}6${NC} - الخروج"
    echo
    
    read -p "اختر رقم الأمر: " choice
    
    case $choice in
        1)
            echo "🔧 تشغيل جميع الخدمات..."
            systemctl start smartfrind-gateway.service smartfrind-api.service smartfrind-qa.service
            ;;
        2)
            echo "🛑 إيقاف جميع الخدمات..."
            systemctl stop smartfrind-gateway.service smartfrind-api.service smartfrind-qa.service
            ;;
        3)
            echo "🔄 إعادة تشغيل جميع الخدمات..."
            systemctl restart smartfrind-gateway.service smartfrind-api.service smartfrind-qa.service
            ;;
        4)
            echo "🧪 اختبار الواجهات..."
            echo -n "Gateway (8210): " && curl -s http://127.0.0.1:8210/compat/health | grep status || echo "فشل"
            echo -n "API (8220): " && curl -s http://127.0.0.1:8220/health | grep status || echo "فشل" 
            echo -n "QA (8212): " && curl -s http://127.0.0.1:8212/health | grep status || echo "فشل"
            ;;
        5)
            echo "📋 آخر السجلات..."
            journalctl -u smartfrind-gateway.service -n 5 --no-pager
            ;;
        6)
            echo "مع السلامة! 👋"
            exit 0
            ;;
        *)
            echo "❌ اختيار غير صحيح!"
            ;;
    esac
    
    echo
    read -p "اضغط Enter للمتابعة..."
    clear
done
