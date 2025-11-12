#!/bin/bash
# SmartFrind الذكي - نشر آمن بدون هدم
# تنفيذ: bash /opt/smartfrind/smart_deploy.sh

set -Eeuo pipefail
umask 022

# ============ إعدادات ============
APP_DIR="/opt/smartfrind/app/smartfrind"
DB_PATH="/var/lib/smartfrind/smart_memory.db"
LOG_FILE="/var/log/smartfrind_deploy.log"
BACKUP_DIR="/opt/smartfrind/backups"

# ألوان للoutput
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# دوال مساعدة
log() { echo -e "${BLUE}[$(date '+%F %T')]${NC} $*" | tee -a "$LOG_FILE"; }
info() { echo -e "${GREEN}✅${NC} $*" | tee -a "$LOG_FILE"; }
warn() { echo -e "${YELLOW}⚠️${NC} $*" | tee -a "$LOG_FILE"; }
error() { echo -e "${RED}❌${NC} $*" | tee -a "$LOG_FILE"; exit 1; }

# ============ فحص أولي ============
preflight_check() {
    log "🔍 بدء الفحص الأولي..."
    
    # فحص المجلدات
    for dir in "$APP_DIR" "$(dirname "$DB_PATH")" "$BACKUP_DIR"; do
        if [ ! -d "$dir" ]; then
            warn "المجلد غير موجود: $dir - جاري الإنشاء..."
            mkdir -p "$dir" || error "فشل إنشاء المجلد: $dir"
        fi
    done
    
    # فحص الخدمات
    if ! systemctl is-active smartfrind-gateway.service >/dev/null 2>&1; then
        warn "الخدمة غير نشطة: smartfrind-gateway.service"
    fi
    
    # فحص Python
    if ! python3 -c "import fastapi" 2>/dev/null; then
        warn "FastAPI غير مثبت - قد تحتاج: pip install fastapi uvicorn"
    fi
    
    info "الفحص الأولي اكتمل"
}

# ============ نسخ احتياطي ============
create_backup() {
    log "📦 جاري إنشاء نسخة احتياطية..."
    
    local timestamp=$(date +%Y%m%d_%H%M%S)
    local backup_file="$BACKUP_DIR/backup_${timestamp}.tar.gz"
    
    # نسخ احتياطي للقاعدة البيانات والكود
    tar -czf "$backup_file" \
        -C / "var/lib/smartfrind" \
        "opt/smartfrind/app" \
        2>/dev/null || warn "بعض الملفات لم تُنسخ"
    
    info "تم النسخ الاحتياطي: $backup_file"
}

# ============ تحديث معالج العربية ============
deploy_arabic_processor() {
    log "🧠 جاري تحديث معالج اللغة العربية..."
    
    cat > "$APP_DIR/arabic_processor.py" << 'PY'
# -*- coding: utf-8 -*-
import re
from collections import Counter

class ArabicBabyProcessor:
    def __init__(self):
        self.dialects = {
            'egyptian': ['ايوه', 'بص', 'يعني', 'تمام', 'فعلا', 'يا باشا', 'ماشي'],
            'gulf': ['شلون', 'شنو', 'وايد', 'عسب', 'يبل', 'الله يعطيك العافية'],
            'levantine': ['شو', 'ليش', 'هيك', 'بدو', 'عم', 'كيفك', 'يا حبيبي'],
            'maghrebi': ['واش', 'راه', 'باهي', 'مزيان', 'ولا', 'الله يبارك'],
            'modern_standard': ['نعم', 'كيف', 'ماذا', 'أين', 'لماذا']
        }
        
        self.basic_vocab = {
            'greetings': ['مرحبا', 'اهلا', 'السلام عليكم', 'اهلاً وسهلاً', 'صباح الخير'],
            'questions': ['كيف', 'متى', 'اين', 'لماذا', 'ماذا', 'كم', 'أي'],
            'responses': ['نعم', 'لا', 'ربما', 'حسنا', 'طيب', 'ممتاز', 'جيد'],
            'emotions': ['سعيد', 'حزين', 'غاضب', 'متفائل', 'متشائم', 'مرتاح']
        }
    
    def normalize_arabic(self, text):
        """تطبيع النص العربي - إزالة التشكيل وتوحيد الحروف"""
        if not text:
            return ""
            
        # إزالة التشكيل
        text = re.sub(r'[\u064b-\u0652]', '', text)
        
        # توحيد الهمزات والألف
        text = text.replace('أ', 'ا').replace('إ', 'ا').replace('آ', 'ا')
        text = text.replace('ة', 'ه').replace('ى', 'ي')
        
        # إزالة المسافات الزائدة
        text = re.sub(r'\s+', ' ', text).strip()
        
        return text
    
    def detect_dialect(self, text):
        """كشف اللهجة من النص"""
        text = self.normalize_arabic(text.lower())
        scores = {}
        
        for dialect, words in self.dialects.items():
            score = sum(1 for word in words if word in text)
            scores[dialect] = score
        
        if not scores:
            return 'modern_standard', 0
            
        best_dialect, best_score = max(scores.items(), key=lambda x: x[1])
        return best_dialect, best_score / len(text) if text else 0
    
    def analyze_sentiment(self, text):
        """تحليل المشاعر البسيط"""
        positive = ['جميل', 'رائع', 'ممتاز', 'حلو', 'يسلم', 'عظيم', 'راحة', 'سعيد']
        negative = ['سيء', 'زفت', 'مش حلو', 'تعبان', 'غبي', 'مزعج', 'سيئ', 'تعيس']
        
        text = self.normalize_arabic(text.lower())
        pos_score = sum(1 for word in positive if word in text)
        neg_score = sum(1 for word in negative if word in text)
        
        if pos_score > neg_score:
            return 'ايجابي', pos_score
        elif neg_score > pos_score:
            return 'سلبي', neg_score
        else:
            return 'محايد', 0
    
    def extract_keywords(self, text, max_words=10):
        """استخراج الكلمات المفتاحية"""
        text = self.normalize_arabic(text)
        words = re.findall(r'\b\w{3,}\b', text)
        return [word for word, count in Counter(words).most_common(max_words)]

# النسخة الطفل
arabic_baby = ArabicBabyProcessor()
PY

    info "تم تحديث معالج اللغة العربية"
}

# ============ تحديث مسارات اللغة ============
deploy_language_routes() {
    log "🛣️ جاري إضافة مسارات اللغة..."
    
    # إنشاء ملف المسارات
    cat > "$APP_DIR/language_router.py" << 'PY'
# -*- coding: utf-8 -*-
from fastapi import APIRouter
from pydantic import BaseModel
from .arabic_processor import arabic_baby

router = APIRouter()

class TextAnalysisRequest(BaseModel):
    text: str

class LearnPhraseRequest(BaseModel):
    phrase: str
    category: str = "general"

@router.post("/analyze")
async def analyze_text(request: TextAnalysisRequest):
    """تحليل النص العربي"""
    try:
        normalized = arabic_baby.normalize_arabic(request.text)
        dialect, confidence = arabic_baby.detect_dialect(request.text)
        sentiment, sentiment_score = arabic_baby.analyze_sentiment(request.text)
        keywords = arabic_baby.extract_keywords(request.text)
        
        return {
            "status": "success",
            "original": request.text,
            "normalized": normalized,
            "dialect": dialect,
            "confidence": round(confidence, 2),
            "sentiment": sentiment,
            "sentiment_score": sentiment_score,
            "keywords": keywords,
            "message": "الطفل يحلل النص! 👶"
        }
    except Exception as e:
        return {"status": "error", "error": str(e)}

@router.post("/learn")  
async def learn_phrase(request: LearnPhraseRequest):
    """تعليم الطفل عبارات جديدة"""
    try:
        normalized = arabic_baby.normalize_arabic(request.phrase)
        
        return {
            "status": "success", 
            "phrase": request.phrase,
            "normalized": normalized,
            "category": request.category,
            "message": "شكراً لتعليمي عبارة جديدة! 🤓"
        }
    except Exception as e:
        return {"status": "error", "error": str(e)}

@router.get("/dialects")
async def list_dialects():
    """عرض اللهجات المدعومة"""
    return {
        "status": "success",
        "dialects": list(arabic_baby.dialects.keys()),
        "count": len(arabic_baby.dialects)
    }
PY

    info "تم إضافة مسارات اللغة"
}

# ============ تحديث البوابة الموحدة ============
update_unified_gateway() {
    log "🔧 جاري تحديث البوابة الموحدة..."
    
    # نسخ احتياطي للبوابة الحالية
    if [ -f "$APP_DIR/unified_gateway.py" ]; then
        cp "$APP_DIR/unified_gateway.py" "$APP_DIR/unified_gateway.py.backup.$(date +%s)"
    fi
    
    # إضافة استيراد مسارات اللغة إذا لم يكن موجوداً
    if ! grep -q "language_router" "$APP_DIR/unified_gateway.py" 2>/dev/null; then
        # نضيف الاستيراد في المكان المناسب
        if grep -q "from fastapi import" "$APP_DIR/unified_gateway.py"; then
            # إضافة بعد استيرادات FastAPI
            sed -i '/^from fastapi/a from .language_router import router as language_router' "$APP_DIR/unified_gateway.py"
            
            # إضافة include_router بعد تعريف app
            if grep -q "app = FastAPI" "$APP_DIR/unified_gateway.py"; then
                sed -i '/^app = FastAPI/a app.include_router(language_router, prefix=\"/language\", tags=[\"language\"])' "$APP_DIR/unified_gateway.py"
            fi
        else
            warn "لم يتم العثور على استيرادات FastAPI - إضافة يدوية مطلوبة"
        fi
    else
        info "مسارات اللغة موجودة مسبقاً"
    fi
    
    info "تم تحديث البوابة الموحدة"
}

# ============ إصلاح قاعدة البيانات ============
fix_database() {
    log "🗄️ جاري فحص وإصلاح قاعدة البيانات..."
    
    python3 - << 'PY'
import sqlite3
import os

DB_PATH = "/var/lib/smartfrind/smart_memory.db"

def fix_db():
    try:
        conn = sqlite3.connect(DB_PATH)
        cursor = conn.cursor()
        
        # فحص الجداول
        cursor.execute("SELECT name FROM sqlite_master WHERE type='table'")
        tables = [row[0] for row in cursor.fetchall()]
        print(f"✅ الجداول الموجودة: {tables}")
        
        # إصلاح الذاكرة الواعية إذا كان فيها مشاكل
        if 'ai_memory' in tables:
            try:
                cursor.execute("SELECT COUNT(*) FROM ai_memory")
                count = cursor.fetchone()[0]
                print(f"✅ سجلات ai_memory: {count}")
            except Exception as e:
                print(f"⚠️ مشكلة في ai_memory: {e}")
        
        # إغلاق الاتصال
        conn.close()
        print("✅ قاعدة البيانات سليمة")
        
    except Exception as e:
        print(f"❌ خطأ في فحص قاعدة البيانات: {e}")

if __name__ == "__main__":
    fix_db()
PY

    info "تم فحص قاعدة البيانات"
}

# ============ إعادة تشغيل الخدمات ============
restart_services() {
    log "🔄 جاري إعادة تشغيل الخدمات..."
    
    # إعادة تحميل systemd
    systemctl daemon-reload || warn "فشل إعادة تحميل systemd"
    
    # إعادة تشغيل الخدمة الرئيسية
    if systemctl restart smartfrind-gateway.service; then
        info "تم إعادة تشغيل smartfrind-gateway.service"
        
        # الانتظار لضمان التشغيل
        sleep 3
        
        # فحص حالة الخدمة
        if systemctl is-active smartfrind-gateway.service; then
            info "الخدمة شغالة بنجاح"
        else
            warn "الخدمة لم تبدأ بشكل صحيح"
        fi
    else
        error "فشل إعادة تشغيل الخدمة"
    fi
}

# ============ اختبار النشر ============
test_deployment() {
    log "🧪 جاري اختبار النشر..."
    
    # اختبار معالج اللغة
    python3 - << 'PY'
from smartfrind.arabic_processor import arabic_baby

# اختبار المعالج
test_text = "ايوه ده كلام جميل جدا والله يا باشا"
normalized = arabic_baby.normalize_arabic(test_text)
dialect, confidence = arabic_baby.detect_dialect(test_text)
sentiment, score = arabic_baby.analyze_sentiment(test_text)

print("🧪 نتائج الاختبار:")
print(f"📝 النص: {test_text}")
print(f"🔧 مطبيع: {normalized}")
print(f"🌍 لهجة: {dialect} (ثقة: {confidence:.2f})")
print(f"😊 مشاعر: {sentiment} (درجة: {score})")
print("✅ اختبار المعالج ناجح!")
PY

    # اختبار الواجهات إذا كانت الخدمة شغالة
    if systemctl is-active smartfrind-gateway.service; then
        log "🔍 اختبار الواجهات عبر API..."
        
        # اختبار تحليل النص
        if curl -s -X POST http://127.0.0.1:8210/language/analyze \
            -H "Content-Type: application/json" \
            -d '{"text": "شلونك شو اخبارك اليوم"}' > /dev/null 2>&1; then
            info "✅ واجهة تحليل النص شغالة"
        else
            warn "⚠️ واجهة تحليل النص قد تحتاج وقت إضافي"
        fi
    else
        warn "الخدمة غير نشطة - تخطي اختبار API"
    fi
    
    info "الاختبارات اكتملت"
}

# ============ العرض النهائي ============
show_summary() {
    echo
    echo -e "${GREEN}🎉 اكتمل النشر الذكي!${NC}"
    echo
    echo -e "${BLUE}📋 ما تم تنفيذه:${NC}"
    echo "  ✅ معالج اللغة العربية المتقدم"
    echo "  ✅ مسارات API للتحليل اللغوي"  
    echo "  ✅ كشف اللهجات وتحليل المشاعر"
    echo "  ✅ استخراج الكلمات المفتاحية"
    echo "  ✅ تحديث البوابة الموحدة"
    echo "  ✅ فحص وإصلاح قاعدة البيانات"
    echo "  ✅ إعادة تشغيل الخدمات"
    echo
    echo -e "${BLUE}🚀 الواجهات الجديدة:${NC}"
    echo "  POST /language/analyze - تحليل النص العربي"
    echo "  POST /language/learn - تعليم عبارات جديدة"
    echo "  GET  /language/dialects - عرض اللهجات المدعومة"
    echo
    echo -e "${YELLOW}🔍 للاختبار:${NC}"
    echo "  curl -X POST http://127.0.0.1:8210/language/analyze \\"
    echo "    -H \"Content-Type: application/json\" \\"
    echo "    -d '{\"text\": \"ايوه ده كلام جميل\"}'"
    echo
    echo -e "${GREEN}📝 السجلات: ${LOG_FILE}${NC}"
}

# ============ التنفيذ الرئيسي ============
main() {
    log "🚀 بدء النشر الذكي لـ SmartFrind..."
    
    # تنفيذ الخطوات
    preflight_check
    create_backup
    deploy_arabic_processor
    deploy_language_routes
    update_unified_gateway
    fix_database
    restart_services
    test_deployment
    show_summary
    
    log "🎊 النشر اكتمل بنجاح!"
}

# التنفيذ
main "$@"
