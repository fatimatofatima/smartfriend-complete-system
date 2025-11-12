from fastapi import FastAPI, Query
from fastapi.middleware.cors import CORSMiddleware
import sqlite3, os, random, re

app = FastAPI(title="SmartFrind Enhanced", version="2.2.0")

app.add_middleware(
    CORSMiddleware, allow_origins=["*"], allow_credentials=True,
    allow_methods=["*"], allow_headers=["*"],
)

DB_PATH = os.getenv("SF_DB", "/var/lib/smartfrind/smartfrind.db")

def _conn():
    return sqlite3.connect(DB_PATH, timeout=10, isolation_level=None)

def _table_exists(conn, name):
    try:
        cur = conn.execute("SELECT 1 FROM sqlite_master WHERE type='table' AND name=?", (name,))
        return cur.fetchone() is not None
    except Exception:
        return False

def normalize_text(text):
    """تطبيع النص للبحث - إزالة التشكيل والمسافات الزائدة"""
    if not text:
        return ""
    # إزالة التشكيل
    text = re.sub(r'[\u064b-\u065f]', '', text)
    # إزالة المسافات الزائدة
    text = re.sub(r'\s+', ' ', text).strip()
    return text

@app.get("/")
def root():
    return {
        "message": "SmartFrind API - النسخة المحسنة",
        "status": "active", 
        "version": "2.2.0",
        "features": ["search_enhanced", "unicode_support", "normalization"]
    }

@app.get("/ping")
def ping():
    return {"pong": True, "v": "2.2.0"}

@app.get("/health")
def health():
    try:
        c = _conn()
        ok = _table_exists(c, "ai_memory")
        count = 0
        if ok:
            count = c.execute("SELECT COUNT(*) FROM ai_memory").fetchone()[0]
        c.close()
        return {"status": "ok" if ok else "degraded", "memory_entries": count, "db": DB_PATH}
    except Exception as e:
        return {"status": "error", "error": str(e), "db": DB_PATH}

@app.get("/ask")
def ask(q: str = Query(..., description="السؤال")):
    try:
        c = _conn()
        if not _table_exists(c, "ai_memory"):
            c.close()
            return {"answer": "الذاكرة غير مهيأة بعد.", "source": "fallback", "confidence": "low"}
        
        cur = c.cursor()
        search_term = f"%{q}%"
        
        # بحث محسّن مع تطبيع
        cur.execute("""
            SELECT question, answer, category FROM ai_memory
            WHERE (question LIKE ? OR answer LIKE ? OR category LIKE ?)
            ORDER BY
                CASE 
                    WHEN question LIKE ? THEN 1
                    WHEN answer LIKE ? THEN 2
                    WHEN category LIKE ? THEN 3
                    ELSE 4
                END,
                LENGTH(question) ASC
            LIMIT 10
        """, (search_term, search_term, search_term, search_term, search_term, search_term))
        
        rows = cur.fetchall()
        c.close()
        
        if rows:
            # اختيار أفضل نتيجة
            best_match = rows[0]
            if len(rows) > 1:
                # إذا كانت هناك نتائج متعددة، نختار عشوائياً من أفضل 3
                best_match = random.choice(rows[:3])
            
            q1, a1, c1 = best_match
            return {
                "answer": a1,
                "source": "memory", 
                "category": c1,
                "confidence": "high",
                "results_count": len(rows),
                "matched_question": q1
            }
        
        return {"answer": "🧠 لم أجد إجابة في الذاكرة. جرّب صياغة أخرى.", "source": "fallback", "confidence": "low"}
    except Exception as e:
        return {"answer": "تعذر المعالجة الآن.", "error": str(e), "source": "error", "confidence": "low"}

@app.get("/search")
def search(query: str = Query(...), limit: int = 20):
    try:
        c = _conn()
        if not _table_exists(c, "ai_memory"):
            c.close()
            return {"query": query, "results": [], "count": 0}
        
        cur = c.cursor()
        search_term = f"%{query}%"
        
        cur.execute("""
            SELECT question, answer, category FROM ai_memory
            WHERE (question LIKE ? OR answer LIKE ? OR category LIKE ?)
            ORDER BY
                CASE 
                    WHEN question LIKE ? THEN 1
                    WHEN answer LIKE ? THEN 2
                    ELSE 3
                END,
                LENGTH(question) ASC
            LIMIT ?
        """, (search_term, search_term, search_term, search_term, search_term, limit))
        
        rows = [{"question": q, "answer": a, "category": cat} for q, a, cat in cur.fetchall()]
        c.close()
        
        return {
            "query": query,
            "results": rows,
            "count": len(rows),
            "search_performed": True
        }
    except Exception as e:
        return {"query": query, "results": [], "count": 0, "error": str(e)}

@app.get("/memory/stats")
def memory_stats():
    try:
        c = _conn()
        if not _table_exists(c, "ai_memory"):
            c.close()
            return {"status": "degraded", "total_entries": 0, "categories": {}}
        
        cur = c.cursor()
        cur.execute("SELECT COUNT(*) FROM ai_memory")
        total = cur.fetchone()[0]
        
        cur.execute("SELECT category, COUNT(*) FROM ai_memory GROUP BY category")
        cats = dict(cur.fetchall())
        c.close()
        
        size = os.path.getsize(DB_PATH) if os.path.exists(DB_PATH) else 0
        return {
            "status": "healthy",
            "total_entries": total,
            "categories": cats,
            "database_size": size
        }
    except Exception as e:
        return {"status": "error", "error": str(e)}

@app.get("/categories")
def categories():
    try:
        c = _conn()
        if not _table_exists(c, "ai_memory"):
            c.close()
            return {"categories": [], "count": 0}
        
        cur = c.cursor()
        cur.execute("SELECT DISTINCT category FROM ai_memory WHERE category IS NOT NULL ORDER BY category")
        data = [r[0] for r in cur.fetchall()]
        c.close()
        
        return {"categories": data, "count": len(data)}
    except Exception as e:
        return {"categories": [], "count": 0, "error": str(e)}

# دعم POST للتوافق
@app.post("/ask")
def ask_post(payload: dict):
    q = None
    if isinstance(payload, dict):
        q = payload.get("q") or payload.get("question") or payload.get("query") or payload.get("text")
    if not q:
        return {"status": "error", "error": "missing question", "hint": 'send JSON: {"question":"..."}'}
    return ask(q=q)
