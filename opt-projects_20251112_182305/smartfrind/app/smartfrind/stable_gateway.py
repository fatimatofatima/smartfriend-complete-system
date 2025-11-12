from fastapi import FastAPI, Query, HTTPException
import sqlite3
import random
import os
from typing import Optional

app = FastAPI(title="SmartFrind Upgraded", version="2.1.0")

DB_PATH = "/var/lib/smartfrind/smart_memory.db"

# ============ الوظائف الحالية (محفوظة) ============
@app.get("/")
def root():
    return {"message": "SmartFrind API - النسخة المحدثة", "status": "active", "version": "2.1.0"}

@app.get("/health")
def health():
    conn = sqlite3.connect(DB_PATH)
    count = conn.execute("SELECT COUNT(*) FROM ai_memory").fetchone()[0]
    conn.close()
    return {"status": "ok", "memory_entries": count, "upgrade": "completed"}

@app.get("/ask")
def ask(q: str = Query(..., description="السؤال")):
    """البحث في الذاكرة مع تحسينات"""
    conn = sqlite3.connect(DB_PATH)
    cursor = conn.cursor()
    
    # بحث محسن مع تطابق أفضل
    cursor.execute('''
        SELECT question, answer, category FROM ai_memory 
        WHERE question LIKE ? OR answer LIKE ? OR category LIKE ?
        ORDER BY 
            CASE WHEN question LIKE ? THEN 1
                 WHEN answer LIKE ? THEN 2
                 ELSE 3
            END
        LIMIT 3
    ''', (f'%{q}%', f'%{q}%', f'%{q}%', f'%{q}%', f'%{q}%'))
    
    results = cursor.fetchall()
    conn.close()
    
    if results:
        # اختيار أفضل نتيجة
        question, answer, category = random.choice(results)
        return {
            "answer": answer,
            "source": "memory",
            "category": category,
            "confidence": "high",
            "results_count": len(results)
        }
    else:
        return {
            "answer": "🧠 أبحث عن إجابة أفضل لسؤالك... جرب صياغة أخرى أو اسأل عن موضوع مختلف",
            "source": "fallback", 
            "confidence": "low",
            "suggestion": "جرب: بايثون، ذكاء اصطناعي، MLOps, Linux"
        }

# ============ وظائف جديدة مضافة ============
@app.get("/memory/stats")
def memory_stats():
    """إحصائيات الذاكرة المحسنة"""
    conn = sqlite3.connect(DB_PATH)
    cursor = conn.cursor()
    
    # عدد السجلات
    cursor.execute("SELECT COUNT(*) FROM ai_memory")
    total = cursor.fetchone()[0]
    
    # التصنيفات
    cursor.execute("SELECT category, COUNT(*) FROM ai_memory GROUP BY category")
    categories = dict(cursor.fetchall())
    
    conn.close()
    
    return {
        "total_entries": total,
        "categories": categories,
        "database_size": os.path.getsize(DB_PATH) if os.path.exists(DB_PATH) else 0,
        "status": "healthy"
    }

@app.get("/search")
def search(query: str = Query(..., description="بحث في الذاكرة"), limit: int = 10):
    """بحث متقدم في الذاكرة"""
    conn = sqlite3.connect(DB_PATH)
    cursor = conn.cursor()
    
    cursor.execute('''
        SELECT question, answer, category FROM ai_memory 
        WHERE question LIKE ? OR answer LIKE ? OR category LIKE ?
        LIMIT ?
    ''', (f'%{query}%', f'%{query}%', f'%{query}%', limit))
    
    results = [
        {"question": q, "answer": a, "category": c}
        for q, a, c in cursor.fetchall()
    ]
    
    conn.close()
    
    return {
        "query": query,
        "results": results,
        "count": len(results)
    }

@app.get("/categories")
def list_categories():
    """قائمة جميع التصنيفات"""
    conn = sqlite3.connect(DB_PATH)
    cursor = conn.cursor()
    
    cursor.execute("SELECT DISTINCT category FROM ai_memory WHERE category IS NOT NULL")
    categories = [row[0] for row in cursor.fetchall()]
    
    conn.close()
    
    return {
        "categories": categories,
        "count": len(categories)
    }

if __name__ == "__main__":
    import uvicorn
    uvicorn.run(app, host="127.0.0.1", port=8210)
