from fastapi import FastAPI, Query
import sqlite3, os

app = FastAPI(title="SmartFrind - النسخة الجديدة", version="3.0.0")

DB_PATH = "/var/lib/smartfrind/smartfrind.db"

@app.get("/")
def root():
    return {
        "message": "مرحباً بكم في SmartFrind - النسخة المُعاد تعلمها",
        "version": "3.0.0", 
        "status": "نشط",
        "features": ["بحث ذكي", "أسئلة وأجوبة", "تصنيفات", "ذاكرة معرفية"]
    }

@app.get("/ping")
def ping():
    return {"pong": True, "version": "3.0.0"}

@app.get("/health")
def health():
    try:
        if not os.path.exists(DB_PATH):
            return {"status": "error", "error": "قاعدة البيانات غير موجودة"}
        
        conn = sqlite3.connect(DB_PATH)
        cursor = conn.cursor()
        
        # التحقق من وجود الجدول
        cursor.execute("SELECT name FROM sqlite_master WHERE type='table' AND name='ai_memory'")
        if not cursor.fetchone():
            return {"status": "degraded", "error": "جدول ai_memory غير موجود"}
        
        # عدد السجلات
        cursor.execute("SELECT COUNT(*) FROM ai_memory")
        count = cursor.fetchone()[0]
        
        # عدد السجلات ذات إجابات
        cursor.execute("SELECT COUNT(*) FROM ai_memory WHERE answer IS NOT NULL AND length(trim(answer)) > 0")
        with_answers = cursor.fetchone()[0]
        
        conn.close()
        
        return {
            "status": "healthy", 
            "total_records": count,
            "records_with_answers": with_answers,
            "database": DB_PATH
        }
    except Exception as e:
        return {"status": "error", "error": str(e)}

@app.get("/ask")
def ask(q: str = Query(..., description="السؤال")):
    try:
        conn = sqlite3.connect(DB_PATH)
        cursor = conn.cursor()
        
        search_term = f"%{q}%"
        
        # البحث في الأسئلة والإجابات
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
            LIMIT 5
        """, (search_term, search_term, search_term, search_term))
        
        results = cursor.fetchall()
        conn.close()
        
        if results:
            # إرجاع أفضل نتيجة
            question, answer, category = results[0]
            return {
                "answer": answer,
                "source": "memory",
                "category": category,
                "confidence": "high",
                "results_count": len(results)
            }
        else:
            return {
                "answer": "🧠 لم أجد إجابة محددة في الذاكرة. يمكنك تجربة صياغة أخرى أو إضافة المزيد من المعرفة.",
                "source": "fallback",
                "confidence": "low"
            }
            
    except Exception as e:
        return {
            "answer": f"⚠️ حدث خطأ في المعالجة: {str(e)}",
            "source": "error",
            "confidence": "low"
        }

@app.get("/search")
def search(query: str = Query(..., description="كلمة البحث"), limit: int = 10):
    try:
        conn = sqlite3.connect(DB_PATH)
        cursor = conn.cursor()
        
        search_term = f"%{query}%"
        
        cursor.execute("""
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
                "question": row[0],
                "answer": row[1],
                "category": row[2]
            }
            for row in cursor.fetchall()
        ]
        
        conn.close()
        
        return {
            "query": query,
            "results": results,
            "count": len(results)
        }
        
    except Exception as e:
        return {
            "query": query,
            "results": [],
            "error": str(e),
            "count": 0
        }

@app.get("/categories")
def categories():
    try:
        conn = sqlite3.connect(DB_PATH)
        cursor = conn.cursor()
        
        cursor.execute("""
            SELECT DISTINCT category 
            FROM ai_memory 
            WHERE category IS NOT NULL AND category != ''
            ORDER BY category
        """)
        
        categories = [row[0] for row in cursor.fetchall()]
        conn.close()
        
        return {
            "categories": categories,
            "count": len(categories)
        }
        
    except Exception as e:
        return {
            "categories": [],
            "error": str(e),
            "count": 0
        }

@app.get("/memory/stats")
def memory_stats():
    try:
        conn = sqlite3.connect(DB_PATH)
        cursor = conn.cursor()
        
        # إحصائيات عامة
        cursor.execute("SELECT COUNT(*) FROM ai_memory")
        total = cursor.fetchone()[0]
        
        cursor.execute("SELECT COUNT(*) FROM ai_memory WHERE answer IS NOT NULL AND length(trim(answer)) > 0")
        with_answers = cursor.fetchone()[0]
        
        # التصنيفات
        cursor.execute("""
            SELECT category, COUNT(*) 
            FROM ai_memory 
            WHERE category IS NOT NULL AND category != ''
            GROUP BY category
            ORDER BY COUNT(*) DESC
        """)
        
        categories = {row[0]: row[1] for row in cursor.fetchall()}
        
        conn.close()
        
        return {
            "status": "healthy",
            "total_entries": total,
            "entries_with_answers": with_answers,
            "categories": categories,
            "categories_count": len(categories)
        }
        
    except Exception as e:
        return {
            "status": "error",
            "error": str(e)
        }

# دعم POST
@app.post("/ask")
def ask_post(payload: dict):
    question = (
        payload.get("q") or 
        payload.get("question") or 
        payload.get("query") or 
        payload.get("text") or
        payload.get("message")
    )
    
    if not question:
        return {
            "answer": "⚠️ يرجى تقديم سؤال في payload",
            "source": "error"
        }
    
    return ask(q=question)


# ===== إصلاح دعم POST =====
from fastapi import Body

@app.post("/ask")
async def ask_post(payload: dict = Body(...)):
    """معالج POST للسؤال"""
    question = (
        payload.get("q") or 
        payload.get("question") or 
        payload.get("query") or 
        payload.get("text") or
        payload.get("message")
    )
    
    if not question:
        return {
            "answer": "⚠️ يرجى تقديم سؤال في payload. استخدم: q, question, query, text, أو message",
            "source": "error"
        }
    
    # استدعاء دالة GET الموجودة
    return ask(q=question)

@app.post("/search")
async def search_post(payload: dict = Body(...)):
    """معالج POST للبحث"""
    query = payload.get("query") or payload.get("q") or payload.get("search")
    limit = payload.get("limit", 10)
    
    if not query:
        return {
            "query": "",
            "results": [],
            "error": "يجب تقديم كلمة بحث في payload"
        }
    
    return search(query=query, limit=limit)
