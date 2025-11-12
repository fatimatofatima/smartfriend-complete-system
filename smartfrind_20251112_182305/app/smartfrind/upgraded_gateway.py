from fastapi import FastAPI, Query
import sqlite3
import time
import os

app = FastAPI(title="SmartFrind Upgraded", version="2.0.0")

DB_PATH = "/var/lib/smartfrind/smart_memory.db"

def get_db():
    return sqlite3.connect(DB_PATH, timeout=10.0)

@app.get("/")
def root():
    return {
        "message": "🚀 SmartFrind - النسخة المحسنة",
        "status": "نشط",
        "database": "متصلة",
        "endpoints": ["/health", "/ask?q=سؤال", "/stats"]
    }

@app.get("/ping")
def ping():
    return {"pong": True, "timestamp": time.time()}

@app.get("/health")
def health():
    try:
        conn = get_db()
        cursor = conn.cursor()
        cursor.execute("SELECT COUNT(*) FROM ai_memory")
        count = cursor.fetchone()[0]
        conn.close()
        
        return {
            "status": "healthy",
            "database_records": count,
            "service": "upgraded_gateway"
        }
    except Exception as e:
        return {"status": "degraded", "error": str(e)}

@app.get("/ask")
def ask_question(q: str = Query(..., description="السؤال المطلوب")):
    try:
        conn = get_db()
        cursor = conn.cursor()
        
        # البحث في الذاكرة
        cursor.execute('''
            SELECT question, answer, category 
            FROM ai_memory 
            WHERE question LIKE ? OR answer LIKE ?
            ORDER BY LENGTH(answer) DESC
            LIMIT 1
        ''', (f'%{q}%', f'%{q}%'))
        
        result = cursor.fetchone()
        conn.close()
        
        if result:
            return {
                "question": q,
                "answer": result[1],
                "category": result[2],
                "source": "memory",
                "confidence": "high"
            }
        else:
            return {
                "question": q,
                "answer": "🧠 لم أجد إجابة محددة في الذاكرة. جرب سؤالاً مختلفاً.",
                "source": "fallback", 
                "confidence": "low"
            }
            
    except Exception as e:
        return {
            "question": q,
            "answer": "⚠️ حدث خطأ في البحث. جرب مرة أخرى.",
            "error": str(e),
            "source": "error"
        }

@app.get("/stats")
def stats():
    try:
        conn = get_db()
        cursor = conn.cursor()
        
        cursor.execute("SELECT COUNT(*) FROM ai_memory")
        total = cursor.fetchone()[0]
        
        cursor.execute('''
            SELECT category, COUNT(*) 
            FROM ai_memory 
            GROUP BY category 
            ORDER BY COUNT(*) DESC
        ''')
        categories = {row[0]: row[1] for row in cursor.fetchall()}
        
        conn.close()
        
        return {
            "total_entries": total,
            "categories": categories,
            "database_size": os.path.getsize(DB_PATH)
        }
    except Exception as e:
        return {"error": str(e)}

if __name__ == "__main__":
    import uvicorn
    uvicorn.run(app, host="0.0.0.0", port=8210, log_level="info")
