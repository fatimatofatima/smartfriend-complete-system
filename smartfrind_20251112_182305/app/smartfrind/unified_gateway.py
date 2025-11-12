from fastapi import FastAPI, Query, HTTPException
from fastapi.middleware.cors import CORSMiddleware
import sqlite3, os, random, logging

# إعداد التسجيل
logging.basicConfig(level=logging.INFO)
logger = logging.getLogger(__name__)

app = FastAPI(
    title="SmartFrind API",
    description="بوابة API ذكية للذاكرة المعرفية",
    version="2.3.0"
)

app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)

# مسار قاعدة البيانات
DB_PATH = os.getenv("SF_DB", "/var/lib/smartfrind/smartfrind.db")
logger.info(f"Using database: {DB_PATH}")

def get_connection():
    """إنشاء اتصال آمن بقاعدة البيانات"""
    try:
        conn = sqlite3.connect(DB_PATH, timeout=10)
        conn.row_factory = sqlite3.Row
        return conn
    except Exception as e:
        logger.error(f"فشل في الاتصال بقاعدة البيانات: {e}")
        raise HTTPException(status_code=500, detail="فشل في الاتصال بقاعدة البيانات")

def table_exists(conn, table_name):
    """التحقق من وجود الجدول"""
    try:
        cursor = conn.execute(
            "SELECT name FROM sqlite_master WHERE type='table' AND name=?", 
            (table_name,)
        )
        return cursor.fetchone() is not None
    except Exception as e:
        logger.error(f"خطأ في التحقق من الجدول: {e}")
        return False

@app.get("/")
async def root():
    """الصفحة الرئيسية"""
    return {
        "message": "مرحباً بكم في SmartFrind API",
        "version": "2.3.0",
        "status": "نشط",
        "endpoints": {
            "health": "GET /health",
            "ping": "GET /ping", 
            "ask": "GET /ask?q=سؤال",
            "search": "GET /search?query=بحث",
            "categories": "GET /categories",
            "stats": "GET /memory/stats"
        }
    }

@app.get("/ping")
async def ping():
    """فحص البنية"""
    return {"pong": True, "version": "2.3.0", "status": "active"}

@app.get("/health")
async def health_check():
    """فحص صحة النظام"""
    try:
        conn = get_connection()
        try:
            # التحقق من وجود الجدول
            if not table_exists(conn, "ai_memory"):
                return {
                    "status": "degraded",
                    "message": "الذاكرة غير مهيأة",
                    "database": DB_PATH
                }
            
            # التحقق من عدد السجلات
            cursor = conn.execute("SELECT COUNT(*) as count FROM ai_memory")
            count = cursor.fetchone()["count"]
            
            return {
                "status": "healthy",
                "memory_entries": count,
                "database": DB_PATH,
                "timestamp": os.path.getmtime(DB_PATH) if os.path.exists(DB_PATH) else 0
            }
        finally:
            conn.close()
    except Exception as e:
        logger.error(f"خطأ في فحص الصحة: {e}")
        return {
            "status": "error",
            "error": str(e),
            "database": DB_PATH
        }

@app.get("/ask")
async def ask_question(q: str = Query(..., description="السؤال")):
    """طرح سؤال على الذاكرة"""
    try:
        conn = get_connection()
        try:
            if not table_exists(conn, "ai_memory"):
                return {
                    "answer": "الذاكرة غير مهيأة بعد. يرجى التحقق من الإعدادات.",
                    "source": "fallback",
                    "confidence": "low"
                }
            
            # بحث محسّن في السؤال والإجابة
            search_term = f"%{q}%"
            cursor = conn.execute("""
                SELECT question, answer, category 
                FROM ai_memory 
                WHERE question LIKE ? OR answer LIKE ?
                ORDER BY 
                    CASE 
                        WHEN question LIKE ? THEN 1
                        WHEN answer LIKE ? THEN 2
                        ELSE 3
                    END,
                    LENGTH(question) ASC
                LIMIT 10
            """, (search_term, search_term, search_term, search_term))
            
            results = cursor.fetchall()
            
            if results:
                # اختيار أفضل نتيجة
                best_match = dict(results[0])
                return {
                    "answer": best_match["answer"],
                    "source": "memory",
                    "category": best_match["category"],
                    "confidence": "high",
                    "results_count": len(results)
                }
            else:
                return {
                    "answer": "🧠 لم أجد إجابة في الذاكرة. يمكنك تجربة صياغة أخرى أو إضافة المزيد من المعرفة.",
                    "source": "fallback", 
                    "confidence": "low"
                }
                
        finally:
            conn.close()
    except Exception as e:
        logger.error(f"خطأ في معالجة السؤال: {e}")
        raise HTTPException(
            status_code=500, 
            detail=f"خطأ في الخادم: {str(e)}"
        )

@app.get("/search")
async def search_memory(
    query: str = Query(..., description="كلمة البحث"),
    limit: int = Query(20, description="عدد النتائج", ge=1, le=100)
):
    """بحث في الذاكرة"""
    try:
        conn = get_connection()
        try:
            if not table_exists(conn, "ai_memory"):
                return {
                    "query": query,
                    "results": [],
                    "count": 0,
                    "message": "الذاكرة غير مهيأة"
                }
            
            search_term = f"%{query}%"
            cursor = conn.execute("""
                SELECT question, answer, category 
                FROM ai_memory 
                WHERE question LIKE ? OR answer LIKE ? OR category LIKE ?
                ORDER BY 
                    CASE 
                        WHEN question LIKE ? THEN 1
                        WHEN answer LIKE ? THEN 2 
                        ELSE 3
                    END
                LIMIT ?
            """, (search_term, search_term, search_term, search_term, search_term, limit))
            
            results = [
                {
                    "question": row["question"],
                    "answer": row["answer"], 
                    "category": row["category"]
                }
                for row in cursor.fetchall()
            ]
            
            return {
                "query": query,
                "results": results,
                "count": len(results)
            }
            
        finally:
            conn.close()
    except Exception as e:
        logger.error(f"خطأ في البحث: {e}")
        raise HTTPException(
            status_code=500,
            detail=f"خطأ في البحث: {str(e)}"
        )

@app.get("/memory/stats")
async def memory_stats():
    """إحصائيات الذاكرة"""
    try:
        conn = get_connection()
        try:
            if not table_exists(conn, "ai_memory"):
                return {
                    "status": "degraded",
                    "total_entries": 0,
                    "categories": {},
                    "message": "الذاكرة غير مهيأة"
                }
            
            # عدد السجلات الإجمالي
            cursor = conn.execute("SELECT COUNT(*) as count FROM ai_memory")
            total = cursor.fetchone()["count"]
            
            # التصنيفات وعددها
            cursor = conn.execute("""
                SELECT category, COUNT(*) as count 
                FROM ai_memory 
                WHERE category IS NOT NULL AND category != ''
                GROUP BY category
            """)
            categories = {row["category"]: row["count"] for row in cursor.fetchall()}
            
            # حجم قاعدة البيانات
            db_size = os.path.getsize(DB_PATH) if os.path.exists(DB_PATH) else 0
            
            return {
                "status": "healthy",
                "total_entries": total,
                "categories": categories,
                "database_size": db_size,
                "categories_count": len(categories)
            }
            
        finally:
            conn.close()
    except Exception as e:
        logger.error(f"خطأ في إحصائيات الذاكرة: {e}")
        raise HTTPException(
            status_code=500,
            detail=f"خطأ في الإحصائيات: {str(e)}"
        )

@app.get("/categories")
async def get_categories():
    """الحصول على التصنيفات المتاحة"""
    try:
        conn = get_connection()
        try:
            if not table_exists(conn, "ai_memory"):
                return {
                    "categories": [],
                    "count": 0,
                    "message": "الذاكرة غير مهيأة"
                }
            
            cursor = conn.execute("""
                SELECT DISTINCT category 
                FROM ai_memory 
                WHERE category IS NOT NULL AND category != ''
                ORDER BY category
            """)
            
            categories = [row["category"] for row in cursor.fetchall()]
            
            return {
                "categories": categories,
                "count": len(categories)
            }
            
        finally:
            conn.close()
    except Exception as e:
        logger.error(f"خطأ في جلب التصنيفات: {e}")
        raise HTTPException(
            status_code=500,
            detail=f"خطأ في جلب التصنيفات: {str(e)}"
        )

# دعم POST للتوافق
@app.post("/ask")
async def ask_question_post(payload: dict):
    """طرح سؤال عبر POST"""
    question = (
        payload.get("q") or 
        payload.get("question") or 
        payload.get("query") or 
        payload.get("text")
    )
    
    if not question:
        raise HTTPException(
            status_code=400,
            detail="يجب تقديم سؤال في payload. استخدم: q, question, query, أو text"
        )
    
    return await ask_question(q=question)

