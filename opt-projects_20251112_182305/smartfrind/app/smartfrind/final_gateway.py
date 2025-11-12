from fastapi import FastAPI, Query
from fastapi.middleware.cors import CORSMiddleware
import sqlite3
import time
import os
import urllib.parse

app = FastAPI(title="SmartFrind Final", version="3.0.0")

app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_methods=["*"],
    allow_headers=["*"],
)

DB_PATH = "/var/lib/smartfrind/smart_memory.db"

def get_db():
    return sqlite3.connect(DB_PATH, timeout=10.0)

@app.get("/")
def root():
    return {
        "message": "🚀 SmartFrind - الإصدار النهائي",
        "status": "نشط",
        "endpoints": {
            "/health": "فحص الصحة",
            "/ask?q=سؤال": "اسأل أي سؤال",
            "/stats": "إحصائيات الذاكرة"
        }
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
            "service": "final_gateway"
        }
    except Exception as e:
        return {"status": "degraded", "error": str(e)}

@app.get("/ask")
def ask_question(q: str = Query(..., description="السؤال")):
    try:
        conn = get_db()
        cursor = conn.cursor()
        
        # البحث في الذاكرة
        cursor.execute('''
            SELECT question, answer, category 
            FROM ai_memory 
            WHERE question LIKE ? OR answer LIKE ?
            LIMIT 1
        ''', (f'%{q}%', f'%{q}%'))
        
        result = cursor.fetchone()
        conn.close()
        
        if result:
            return {
                "question": q,
                "answer": result[1],
                "category": result[2],
                "found": True,
                "confidence": "high"
            }
        else:
            return {
                "question": q,
                "answer": "🧠 لم أجد إجابة محددة في الذاكرة. جرب سؤالاً مختلفاً.",
                "found": False,
                "confidence": "low"
            }
            
    except Exception as e:
        return {
            "question": q,
            "answer": "⚠️ حدث خطأ في البحث. جرب مرة أخرى.",
            "error": str(e),
            "found": False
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
            LIMIT 10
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
