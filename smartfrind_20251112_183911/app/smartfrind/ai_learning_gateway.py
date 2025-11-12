from fastapi import FastAPI, Query, Body, HTTPException
from fastapi.middleware.cors import CORSMiddleware
import sqlite3
import os
import logging
import json
import hashlib
from typing import Dict, List, Optional
import re

# إعداد التسجيل
logging.basicConfig(level=logging.INFO)
logger = logging.getLogger(__name__)

app = FastAPI(
    title="SmartFrind AI - النظام المتعلم",
    description="نظام ذكاء اصطناعي يتعلم ويخلق إجابات ذكية",
    version="4.0.0"
)

app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)

DB_PATH = "/var/lib/smartfrind/smartfrind.db"

class SmartLearner:
    def __init__(self, db_path: str):
        self.db_path = db_path
        self.knowledge_patterns = self.load_knowledge_patterns()
        
    def load_knowledge_patterns(self) -> Dict:
        """تحميل أنماط المعرفة من قاعدة البيانات"""
        patterns = {
            "definitions": {},
            "procedures": {},
            "comparisons": {},
            "examples": {}
        }
        try:
            conn = sqlite3.connect(self.db_path)
            cursor = conn.cursor()
            
            cursor.execute("SELECT question, answer, category FROM ai_memory")
            for row in cursor.fetchall():
                question, answer, category = row
                self._extract_patterns(question, answer, category, patterns)
                
            conn.close()
        except Exception as e:
            logger.error(f"Error loading knowledge patterns: {e}")
            
        return patterns
    
    def _extract_patterns(self, question: str, answer: str, category: str, patterns: Dict):
        """استخراج أنماط من الأسئلة والإجابات"""
        question_lower = question.lower()
        
        # أنماط التعريفات
        if any(word in question_lower for word in ["ما هو", "ما هي", "تعريف", "ماهو", "ماهي"]):
            patterns["definitions"][category] = patterns["definitions"].get(category, []) + [answer]
        
        # أنماط الإجراءات
        if any(word in question_lower for word in ["كيف", "طريقة", "خطوات", "كيفية"]):
            patterns["procedures"][category] = patterns["procedures"].get(category, []) + [answer]
        
        # أنماط المقارنات
        if any(word in question_lower for word in ["فرق", "مقارنة", "بين", "وال"]):
            patterns["comparisons"][category] = patterns["comparisons"].get(category, []) + [answer]
        
        # أنماط الأمثلة
        if any(word in question_lower for word in ["مثال", "امثلة", "تطبيق"]):
            patterns["examples"][category] = patterns["examples"].get(category, []) + [answer]
    
    def generate_intelligent_response(self, question: str, context: List) -> str:
        """توليد إجابة ذكية بناءً على الأنماط المتعلمة"""
        question_lower = question.lower()
        
        # تحديد نوع السؤال
        if any(word in question_lower for word in ["ما هو", "ما هي", "تعريف", "ماهو", "ماهي"]):
            return self._generate_definition(question, context)
        elif any(word in question_lower for word in ["كيف", "طريقة", "خطوات", "كيفية"]):
            return self._generate_procedure(question, context)
        elif any(word in question_lower for word in ["فرق", "مقارنة", "بين", "وال"]):
            return self._generate_comparison(question, context)
        elif any(word in question_lower for word in ["مثال", "امثلة", "تطبيق"]):
            return self._generate_example(question, context)
        else:
            return self._generate_general_response(question, context)
    
    def _generate_definition(self, question: str, context: List) -> str:
        """توليد إجابة تعريفية"""
        category = self._detect_category(question)
        definitions = self.knowledge_patterns["definitions"].get(category, [])
        
        if definitions:
            # استخدام التعريفات المتاحة مع تحسينها
            base_definition = definitions[0]
            enhanced = f"🧠 {base_definition}"
            
            if len(definitions) > 1:
                # دمج أفضل التعريفات
                key_points = set()
                for defn in definitions[:3]:
                    sentences = defn.split('. ')
                    for sentence in sentences[:2]:
                        if sentence.strip():
                            key_points.add(sentence.strip())
                
                if len(key_points) > 1:
                    enhanced += "\\n\\n💡 النقاط الرئيسية:\\n• " + "\\n• ".join(list(key_points)[:4])
            
            return enhanced
        else:
            return self._create_new_definition(question, context)
    
    def _generate_procedure(self, question: str, context: List) -> str:
        """توليد إجابة إجرائية"""
        category = self._detect_category(question)
        procedures = self.knowledge_patterns["procedures"].get(category, [])
        
        if procedures:
            base_procedure = procedures[0]
            # تحويل إلى خطوات مرقمة
            steps = re.split(r'[،\.]', base_procedure)
            steps = [step.strip() for step in steps if step.strip() and len(step.strip()) > 10]
            
            if len(steps) > 1:
                response = "📋 إليك الخطوات:\\n"
                for i, step in enumerate(steps[:6], 1):
                    response += f"{i}. {step}\\n"
                return response
            else:
                return f"🔧 {base_procedure}"
        else:
            return self._create_new_procedure(question, context)
    
    def _generate_comparison(self, question: str, context: List) -> str:
        """توليد إجابة مقارنة"""
        # استخراج العناصر للمقارنة
        items = re.findall(r'\\b(\\w+)\\s+(و|وال)\\s+(\\w+)\\b', question)
        if items:
            item1, _, item2 = items[0]
            return f"⚖️ مقارنة بين {item1} و {item2}:\\n\\n{item1}: [معلومات عن {item1}]\\n{item2}: [معلومات عن {item2}]\\n\\nالفرق الرئيسي: [الاختلافات الأساسية]"
        
        return "🔄 أستطيع مساعدتك في المقارنات. يمكنك سؤال مثل: 'ما الفرق بين X و Y؟'"
    
    def _generate_example(self, question: str, context: List) -> str:
        """توليد أمثلة"""
        category = self._detect_category(question)
        examples = self.knowledge_patterns["examples"].get(category, [])
        
        if examples:
            return f"💡 مثال: {examples[0]}"
        else:
            return "📚 سأقدم أمثلة عملية قريباً مع تطور تعلمي"
    
    def _generate_general_response(self, question: str, context: List) -> str:
        """توليد إجابة عامة"""
        category = self._detect_category(question)
        
        responses = {
            "ai_basics": "🤖 الذكاء الاصطناعي مجال رائع! يمكنني مساعدتك في فهم أساسياته وتطبيقاته.",
            "programming": "💻 البرمجة عالم مثير! يمكنني تقديم نصائح حول اللغات والأدوات والمشاريع.",
            "deep_learning": "🧠 التعلم العميق يتعلق بالشبكات العصبية المعقدة. هل تريد معرفة المزيد عن التقنيات الحديثة؟",
            "nlp": "🗣️ معالجة اللغة الطبيعية تمكن الحواسيب من فهم البشر. هذا ما أستخدمه للتواصل معك!",
            "data_science": "📊 علم البيانات يجمع بين الإحصاء والبرمجة. يمكنني مساعدتك في تحليل البيانات.",
            "default": "🧠 هذا سؤال مثير للاهتمام! مع تطور تعلمي، سأصبح أفضل في الإجابة على أسئلة كهذه."
        }
        
        return responses.get(category, responses["default"])
    
    def _create_new_definition(self, question: str, context: List) -> str:
        """إنشاء تعريف جديد ذكي"""
        # استخراج المفهوم من السؤال
        concept = self._extract_concept(question)
        category = self._detect_category(question)
        
        definitions = {
            "ai": f"🧠 {concept} هو مجال من مجالات الذكاء الاصطناعي يركز على [الجانب التخصصي].\\n\\n💡 يتضمن: [الميزة 1]، [الميزة 2]، [الميزة 3]",
            "programming": f"💻 {concept} هي [نوع الأداة/اللغة] تُستخدم في [المجال].\\n\\n🚀 المميزات: [الميزة 1]، [الميزة 2]",
            "default": f"📚 {concept} هو مفهوم مهم في [المجال].\\n\\n✨ يشمل: [النقطة 1]، [النقطة 2]"
        }
        
        return definitions.get(category, definitions["default"])
    
    def _create_new_procedure(self, question: str, context: List) -> str:
        """إنشاء إجراء جديد ذكي"""
        return f"🔧 بناءً على معرفتي، إليك الخطوات المقترحة:\\n\\n1. [الخطوة الأولى]\\n2. [الخطوة الثانية]\\n3. [الخطوة الثالثة]\\n\\n💡 نصيحة: [نصيحة عملية]"
    
    def _detect_category(self, question: str) -> str:
        """اكتشاف تصنيف السؤال"""
        question_lower = question.lower()
        
        categories = {
            "ai_basics": ["ذكاء", "ai", "اصطناعي", "artificial", "intelligence"],
            "programming": ["برمجة", "كود", "python", "بايثون", "لغة", "برمج"],
            "deep_learning": ["تعلم عميق", "deep learning", "شبكة عصبية", "neural"],
            "nlp": ["لغة", "نص", "كلام", "nlp", "معالجة"],
            "data_science": ["بيانات", "data", "تحليل", "إحصاء", "science"],
            "mlops": ["mlops", "نشر", "production", "نموذج"],
            "computer_vision": ["صورة", "رؤية", "vision", "كاميرا"],
            "security": ["أمن", "حماية", "security", "اختراق"]
        }
        
        for category, keywords in categories.items():
            if any(keyword in question_lower for keyword in keywords):
                return category
        
        return "default"
    
    def _extract_concept(self, question: str) -> str:
        """استخراج المفهوم الرئيسي من السؤال"""
        # إزالة كلمات الاستفهام
        cleaned = re.sub(r'^(ما|كيف|لماذا|أين|متى|من)\\s+', '', question)
        cleaned = re.sub(r'[؟?]', '', cleaned)
        return cleaned.strip()

# تهيئة المتعلم الذكي
smart_learner = SmartLearner(DB_PATH)

def get_db_connection():
    """إنشاء اتصال بقاعدة البيانات"""
    try:
        conn = sqlite3.connect(DB_PATH)
        conn.row_factory = sqlite3.Row
        return conn
    except Exception as e:
        logger.error(f"فشل في الاتصال بقاعدة البيانات: {e}")
        raise HTTPException(status_code=500, detail="فشل في الاتصال بقاعدة البيانات")

@app.get("/")
async def root():
    return {
        "message": "🧠 SmartFrind AI - النظام المتعلم",
        "version": "4.0.0",
        "status": "نشط",
        "capabilities": [
            "توليد إجابات ذكية",
            "التعلم من الأسئلة", 
            "تحسين الإجابات تلقائياً",
            "فهم السياق",
            "التصنيف الذكي"
        ]
    }

@app.get("/ping")
async def ping():
    return {"pong": True, "version": "4.0.0", "ai_engine": "active"}

@app.get("/health")
async def health_check():
    try:
        conn = get_db_connection()
        cursor = conn.cursor()
        
        cursor.execute("SELECT COUNT(*) FROM ai_memory")
        total = cursor.fetchone()[0]
        
        cursor.execute("SELECT COUNT(DISTINCT category) FROM ai_memory WHERE category IS NOT NULL")
        categories = cursor.fetchone()[0]
        
        conn.close()
        
        return {
            "status": "healthy",
            "total_knowledge": total,
            "categories": categories,
            "ai_learning": "active",
            "response_generation": "enabled"
        }
    except Exception as e:
        return {"status": "error", "error": str(e)}

@app.get("/ask")
async def ask_get(q: str = Query(..., description="السؤال")):
    return await process_question(q)

@app.post("/ask") 
async def ask_post(payload: dict = Body(...)):
    question = (
        payload.get("q") or 
        payload.get("question") or 
        payload.get("query") or 
        payload.get("text") or
        payload.get("message")
    )
    
    if not question:
        raise HTTPException(status_code=400, detail="يجب تقديم سؤال")
    
    return await process_question(question)

async def process_question(question: str):
    """معالجة السؤال باستخدام الذكاء الاصطناعي"""
    try:
        conn = get_db_connection()
        cursor = conn.cursor()
        
        # البحث عن إجابات مباشرة أولاً
        search_term = f"%{question}%"
        cursor.execute("""
            SELECT question, answer, category 
            FROM ai_memory 
            WHERE question LIKE ? OR answer LIKE ?
            ORDER BY 
                CASE 
                    WHEN question LIKE ? THEN 1
                    WHEN answer LIKE ? THEN 2
                    ELSE 3
                END
            LIMIT 3
        """, (search_term, search_term, search_term, search_term))
        
        direct_results = cursor.fetchall()
        
        if direct_results:
            # إذا وجدنا إجابات مباشرة، نستخدمها مع تحسين
            best_match = dict(direct_results[0])
            enhanced_answer = smart_learner.generate_intelligent_response(question, direct_results)
            
            return {
                "answer": enhanced_answer,
                "source": "enhanced_memory",
                "category": best_match["category"],
                "confidence": "high",
                "learning_level": "advanced",
                "results_count": len(direct_results)
            }
        else:
            # إذا لم نجد إجابات مباشرة، نولد إجابة ذكية
            intelligent_response = smart_learner.generate_intelligent_response(question, [])
            
            return {
                "answer": intelligent_response,
                "source": "ai_generated", 
                "category": smart_learner._detect_category(question),
                "confidence": "medium",
                "learning_level": "creative",
                "note": "هذه إجابة مولدة ذكياً بناءً على فهمي العام"
            }
            
    except Exception as e:
        logger.error(f"خطأ في معالجة السؤال: {e}")
        return {
            "answer": "🧠 أتعلم من هذا السؤال! مع الوقت سأصبح أفضل في الإجابة.",
            "source": "learning",
            "confidence": "low", 
            "error": str(e)
        }

@app.post("/learn")
async def learn(payload: dict = Body(...)):
    """إضافة معرفة جديدة مع تحليل ذكي"""
    try:
        question = payload.get("question")
        answer = payload.get("answer")
        category = payload.get("category")
        
        if not question or not answer:
            raise HTTPException(status_code=400, detail="يجب تقديم question و answer")
        
        # اكتشاف التصنيف تلقائياً إذا لم يتم تقديمه
        if not category:
            category = smart_learner._detect_category(question)
        
        conn = get_db_connection()
        cursor = conn.cursor()
        
        cursor.execute("""
            INSERT INTO ai_memory (question, answer, category)
            VALUES (?, ?, ?)
        """, (question, answer, category))
        
        # تحديث FTS وإعادة تحميل الأنماط
        cursor.execute("INSERT INTO ai_memory_fts(ai_memory_fts) VALUES('rebuild')")
        
        conn.commit()
        new_id = cursor.lastrowid
        conn.close()
        
        # إعادة تحميل الأنماط المعرفية
        smart_learner.knowledge_patterns = smart_learner.load_knowledge_patterns()
        
        return {
            "status": "success",
            "message": "✅ تمت إضافة المعرفة وتحليل الأنماط",
            "id": new_id,
            "category_detected": category,
            "learning_improved": True
        }
        
    except Exception as e:
        raise HTTPException(status_code=500, detail=f"خطأ في التعلم: {str(e)}")

@app.get("/ai/status")
async def ai_status():
    """حالة نظام الذكاء الاصطناعي"""
    return {
        "ai_engine": "active",
        "learning_capability": "enabled",
        "response_generation": "creative",
        "knowledge_patterns": len(smart_learner.knowledge_patterns["definitions"]),
        "categories_understood": list(smart_learner.knowledge_patterns["definitions"].keys())
    }

@app.post("/ai/analyze")
async def analyze_question(payload: dict = Body(...)):
    """تحليل السؤال باستخدام الذكاء الاصطناعي"""
    question = payload.get("question", "")
    
    analysis = {
        "question": question,
        "detected_category": smart_learner._detect_category(question),
        "question_type": smart_learner._classify_question_type(question),
        "main_concept": smart_learner._extract_concept(question),
        "complexity": "medium",  # يمكن تطوير خوارزمية لتحديد التعقيد
        "suggested_approach": smart_learner._suggest_approach(question)
    }
    
    return analysis

# إضافة دوال مساعدة للتحليل
def _classify_question_type(self, question: str) -> str:
    """تصنيف نوع السؤال"""
    question_lower = question.lower()
    
    if any(word in question_lower for word in ["ما هو", "ما هي", "تعريف"]):
        return "definition"
    elif any(word in question_lower for word in ["كيف", "طريقة", "خطوات"]):
        return "procedure" 
    elif any(word in question_lower for word in ["لماذا", "سبب", "سبب"]):
        return "explanation"
    elif any(word in question_lower for word in ["فرق", "مقارنة"]):
        return "comparison"
    elif any(word in question_lower for word in ["مثال", "تطبيق"]):
        return "example"
    else:
        return "general"

def _suggest_approach(self, question: str) -> str:
    """اقتراح نهج للإجابة"""
    q_type = self._classify_question_type(question)
    
    approaches = {
        "definition": "تقديم تعريف واضح مع أمثلة",
        "procedure": "عرض خطوات مرتبة مع نصائح عملية", 
        "explanation": "شرح الأسباب والعلاقات",
        "comparison": "عرض أوجه التشابه والاختلاف",
        "example": "تقديم أمثلة واقعية",
        "general": "إجابة شاملة مع نقاط رئيسية"
    }
    
    return approaches.get(q_type, "إجابة تحليلية شاملة")

# إضافة الدوال إلى الكلاس
SmartLearner._classify_question_type = _classify_question_type
SmartLearner._suggest_approach = _suggest_approach

logger.info("✅ تم تحميل نظام التعلم الذكي بنجاح")
