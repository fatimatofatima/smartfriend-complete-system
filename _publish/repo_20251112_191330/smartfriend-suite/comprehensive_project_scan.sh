#!/bin/bash
set -e

echo "=== 🔍 فحص شامل للمشروعين BRAIN_CORE و smartfriend-suite ==="
echo

# ألوان للoutput
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

# دالة للطباعة الملونة
print_status() { echo -e "${BLUE}[INFO]${NC} $1"; }
print_success() { echo -e "${GREEN}[SUCCESS]${NC} $1"; }
print_warning() { echo -e "${YELLOW}[WARNING]${NC} $1"; }
print_error() { echo -e "${RED}[ERROR]${NC} $1"; }

# 1. فحص المشروعين الأساسيين
print_status "1. فحص المشروعين الأساسيين..."
echo "--------------------------------------------------"

check_project() {
    local project_path=$1
    local project_name=$2
    
    if [ -d "$project_path" ]; then
        print_success "✅ $project_name موجود في: $project_path"
        echo "   محتويات المجلد:"
        ls -la "$project_path" | head -10
        echo "   حجم المجلد: $(du -sh "$project_path" 2>/dev/null | cut -f1) || غير متاح"
    else
        print_error "❌ $project_name غير موجود في: $project_path"
    fi
    echo
}

check_project "/opt/BRAIN_CORE" "BRAIN_CORE"
check_project "/opt/smartfriend-suite" "smartfriend-suite"

# 2. فحص هيكل BRAIN_CORE المفصل
print_status "2. فحص هيكل BRAIN_CORE المفصل..."
echo "--------------------------------------------------"

BRAIN_PATHS=(
    "/opt/BRAIN_CORE/analysis"
    "/opt/BRAIN_CORE/backups" 
    "/opt/BRAIN_CORE/communication"
    "/opt/BRAIN_CORE/control"
    "/opt/BRAIN_CORE/logs"
    "/opt/BRAIN_CORE/memory"
    "/opt/BRAIN_CORE/instant_backup.sh"
    "/opt/BRAIN_CORE/smart_uploader.sh"
    "/opt/BRAIN_CORE/unified_train.sh"
)

for path in "${BRAIN_PATHS[@]}"; do
    if [ -e "$path" ]; then
        if [ -f "$path" ]; then
            print_success "📄 ملف: $path"
            echo "   الحجم: $(ls -lh "$path" | awk '{print $5}')"
            echo "   الصلاحيات: $(ls -la "$path" | awk '{print $1}')"
        elif [ -d "$path" ]; then
            print_success "📁 مجلد: $path"
            echo "   عدد الملفات: $(find "$path" -type f 2>/dev/null | wc -l) || 0"
        fi
    else
        print_error "❌ مفقود: $path"
    fi
done
echo

# 3. فحص هيكل smartfriend-suite المفصل
print_status "3. فحص هيكل smartfriend-suite المفصل..."
echo "--------------------------------------------------"

SMART_PATHS=(
    "/opt/smartfriend-suite/apps"
    "/opt/smartfriend-suite/ops" 
    "/opt/smartfriend-suite/data"
    "/opt/smartfriend-suite/factory"
    "/opt/smartfriend-suite/ENV"
    "/opt/smartfriend-suite/venv"
    "/opt/smartfriend-suite/apps/memory_api.py"
    "/opt/smartfriend-suite/apps/unified"
    "/opt/smartfriend-suite/ops/health_gate.py"
)

for path in "${SMART_PATHS[@]}"; do
    if [ -e "$path" ]; then
        if [ -f "$path" ]; then
            print_success "📄 ملف: $path"
            echo "   الحجم: $(ls -lh "$path" | awk '{print $5}')"
            echo "   التعديل الأخير: $(ls -la "$path" | awk '{print $6, $7, $8}')"
        elif [ -d "$path" ]; then
            print_success "📁 مجلد: $path"
            echo "   المحتويات: $(ls "$path" | wc -l) عنصر"
        fi
    else
        print_warning "⚠️  مفقود: $path"
    fi
done
echo

# 4. فحص الخدمات systemd
print_status "4. فحص حالة الخدمات systemd..."
echo "--------------------------------------------------"

SERVICES=(
    "sf-memory.service"
    "ffactory.service" 
    "sf-health.service"
    "sf-unified.service"
    "factory-gw.service"
)

for service in "${SERVICES[@]}"; do
    if systemctl is-active "$service" >/dev/null 2>&1; then
        print_success "🟢 $service: نشط"
    elif systemctl is-enabled "$service" >/dev/null 2>&1; then
        print_warning "🟡 $service: معطل ولكن مفعل"
    else
        print_error "🔴 $service: غير نشط"
    fi
done
echo

# 5. فحص المنافذ والشبكات
print_status "5. فحص المنافذ والشبكات..."
echo "--------------------------------------------------"

PORTS=("8170" "8210" "8214" "8220" "8383")

for port in "${PORTS[@]}"; do
    if ss -tulpn | grep ":$port " >/dev/null; then
        process=$(ss -tulpn | grep ":$port " | awk '{print $7}')
        print_success "🔌 المنفذ $port: مشغول بواسطة $process"
    else
        print_error "🔌 المنفذ $port: غير مشغول"
    fi
done
echo

# 6. فحص قواعد البيانات
print_status "6. فحص قواعد البيانات..."
echo "--------------------------------------------------"

DB_PATHS=(
    "/opt/smartfriend-suite/data/smartfriend_unified.db"
    "/opt/BRAIN_CORE/memory/memory.db"
    "/opt/smartfriend-suite/data/keys.json"
)

for db_path in "${DB_PATHS[@]}"; do
    if [ -f "$db_path" ]; then
        size=$(ls -lh "$db_path" | awk '{print $5}')
        print_success "🗃️  قاعدة بيانات: $db_path"
        echo "   الحجم: $size"
        
        # فحص SQLite databases
        if [[ "$db_path" == *.db ]] && command -v sqlite3 >/dev/null; then
            table_count=$(sqlite3 "$db_path" "SELECT count(*) FROM sqlite_master WHERE type='table';" 2>/dev/null || echo "error")
            echo "   عدد الجداول: $table_count"
        fi
    else
        print_warning "🗃️  قاعدة بيانات مفقودة: $db_path"
    fi
done
echo

# 7. فحص المتغيرات البيئية
print_status "7. فحص ملفات البيئة..."
echo "--------------------------------------------------"

ENV_FILES=(
    "/opt/smartfriend-suite/ENV/memory.env"
    "/opt/smartfriend-suite/ENV/core.env" 
    "/opt/smartfriend-suite/ENV/health.env"
    "/opt/smartfriend-suite/ENV/unified.env"
    "/opt/smartfriend-suite/ENV/secrets.env"
)

for env_file in "${ENV_FILES[@]}"; do
    if [ -f "$env_file" ]; then
        print_success "🌿 ملف بيئة: $env_file"
        echo "   المتغيرات: $(grep -c '=' "$env_file" || echo 0)"
        # عرض بعض المتغيرات (بدون قيم حساسة)
        grep -E "^(PORT|FACTORY_BASE|ENVIRONMENT)=" "$env_file" 2>/dev/null | head -3 || true
    else
        print_warning "🌿 ملف بيئة مفقود: $env_file"
    fi
done
echo

# 8. فحص السجلات
print_status "8. فحص السجلات..."
echo "--------------------------------------------------"

LOG_PATHS=(
    "/opt/BRAIN_CORE/logs"
    "/opt/smartfriend-suite/logs"
    "/var/log/smartfriend"
)

for log_path in "${LOG_PATHS[@]}"; do
    if [ -d "$log_path" ]; then
        log_count=$(find "$log_path" -name "*.log" -type f 2>/dev/null | wc -l)
        recent_logs=$(find "$log_path" -name "*.log" -type f -mtime -1 2>/dev/null | wc -l)
        print_success "📋 مجلد سجلات: $log_path"
        echo "   إجمالي ملفات السجل: $log_count"
        echo "   السجلات الحديثة (24 ساعة): $recent_logs"
    else
        print_warning "📋 مجلد سجلات مفقود: $log_path"
    fi
done
echo

# 9. فحص النسخ الاحتياطية
print_status "9. فحص النسخ الاحتياطية..."
echo "--------------------------------------------------"

BACKUP_PATHS=(
    "/opt/BRAIN_CORE/backups"
    "/opt/smartfriend-suite/backups"
)

for backup_path in "${BACKUP_PATHS[@]}"; do
    if [ -d "$backup_path" ]; then
        backup_count=$(find "$backup_path" -type f 2>/dev/null | wc -l)
        recent_backups=$(find "$backup_path" -type f -mtime -1 2>/dev/null | wc -l)
        print_success "💾 نسخ احتياطية: $backup_path"
        echo "   إجمالي النسخ: $backup_count"
        echo "   النسخ الحديثة: $recent_backups"
        
        # عرض أحدث 3 نسخ
        find "$backup_path" -type f -printf "%T+ %p\n" 2>/dev/null | sort -r | head -3 | while read line; do
            echo "   - $(echo $line | cut -d' ' -f2-)"
        done
    else
        print_warning "💾 مجلد نسخ احتياطية مفقود: $backup_path"
    fi
done
echo

# 10. فحص الاعتمادات والمكتبات
print_status "10. فحص الاعتمادات والمكتبات..."
echo "--------------------------------------------------"

# فحص Python packages
if [ -d "/opt/smartfriend-suite/venv" ]; then
    print_success "🐍 بيئة Python افتراضية موجودة"
    echo "   المكتبات المثبتة:"
    /opt/smartfriend-suite/venv/bin/pip list 2>/dev/null | grep -E "(fastapi|uvicorn|sqlalchemy)" | head -5 || true
else
    print_warning "🐍 بيئة Python افتراضية مفقودة"
fi

# 11. ملخص النتائج
print_status "11. ملخص النتائج..."
echo "--------------------------------------------------"

print_success "✅ الفحص اكتمل"
echo
echo "📊 التوصيات:"
echo "1. تأكد من وجود جميع الملفات المفقودة في القائمة أعلاه"
echo "2. تحقق من حالة الخدمات غير النشطة"
echo "3. تأكد من تشغيل المنافذ المطلوبة"
echo "4. تحقق من صحة قواعد البيانات والبيئة"

echo
echo "🔧 للأوامر السريعة:"
echo "   - إعادة تشغيل الخدمات: systemctl restart sf-memory ffactory sf-health sf-unified factory-gw"
echo "   - فحص السجلات: journalctl -u sf-memory -f"
echo "   - اختبار المنافذ: curl http://127.0.0.1:8220/health"

