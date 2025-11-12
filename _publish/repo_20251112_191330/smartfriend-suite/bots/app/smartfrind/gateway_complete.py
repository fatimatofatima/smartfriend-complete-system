#!/usr/bin/env python3
from fastapi import FastAPI, HTTPException, Request, Query
import sqlite3
import os
from .simple_memory import simple_memory

app = FastAPI(title="SmartFrind AI Gateway with Memory")
VERSION = "8.0-complete-memory"

def require_api_key(request: Request):
    api_key = os.getenv("SMARTFRIND_API_KEY", "")
    if not api_key:
        return
    
    provided_key = request.headers.get("X-API-Key", "")
    if provided_key != api_key:
        raise HTTPException(status_code=401, detail="API key required")

@app.get("/")
async def root():
    return {
        "service": "SmartFrind AI Gateway", 
        "version": VERSION,
        "endpoints": [
            "/ping", "/health", 
            "/ai/learn", "/ai/recall", 
            "/ai/memory/stats", "/ai/memory/search"
        ]
    }

@app.get("/ping")
async def ping():
    return {"status": "ok", "version": VERSION, "memory_system": "active"}

@app.get("/health")
async def health():
    stats = simple_memory.get_stats()
    return {
        "status": "healthy", 
        "version": VERSION,
        "memory_system": "active",
        "total_memories": stats["total_memories"],
        "categories": stats["categories_count"],
        "db_status": "connected"
    }

@app.post("/ai/learn")
async def learn_memory(
    request: Request,
    user_input: str,
    ai_response: str = "",
    category: str = "general"
):
    require_api_key(request)
    try:
        result = simple_memory.store_memory(user_input, ai_response, category)
        return {
            "status": "learned", 
            "memory": result,
            "message": "تم تخزين الذاكرة بنجاح"
        }
    except Exception as e:
        raise HTTPException(status_code=500, detail=f"فشل في تخزين الذاكرة: {str(e)}")

@app.get("/ai/recall")
async def recall_memory(
    query: str = Query("", description="كلمة للبحث في الذاكرة"),
    limit: int = Query(10, description="عدد النتائج", ge=1, le=50)
):
    try:
        result = simple_memory.recall_memory(query, limit)
        return {
            "status": "success",
            "query": query,
            "results_found": len(result["results"]),
            "results": result["results"]
        }
    except Exception as e:
        raise HTTPException(status_code=500, detail=f"فشل في استرجاع الذكريات: {str(e)}")

@app.get("/ai/memory/stats")
async def memory_stats():
    try:
        stats = simple_memory.get_stats()
        return {
            "status": "success",
            "stats": stats
        }
    except Exception as e:
        raise HTTPException(status_code=500, detail=f"فشل في جلب الإحصائيات: {str(e)}")

@app.get("/ai/memory/search")
async def search_memory(
    q: str = Query(..., description="كلمة مفتاحية للبحث"),
    category: str = Query(None, description="تصنيف محدد"),
    limit: int = Query(10, description="عدد النتائج", ge=1, le=50)
):
    try:
        # بحث متقدم
        conn = sqlite3.connect("/var/lib/smartfrind/smart_memory.db")
        c = conn.cursor()
        
        if category:
            c.execute(
                "SELECT * FROM ai_memory WHERE (user_input LIKE ? OR ai_response LIKE ?) AND category = ? ORDER BY id DESC LIMIT ?",
                (f'%{q}%', f'%{q}%', category, limit)
            )
        else:
            c.execute(
                "SELECT * FROM ai_memory WHERE user_input LIKE ? OR ai_response LIKE ? ORDER BY id DESC LIMIT ?",
                (f'%{q}%', f'%{q}%', limit)
            )
        
        results = []
        for row in c.fetchall():
            results.append({
                "id": row[0],
                "input": row[1],
                "response": row[2],
                "category": row[3],
                "importance": row[4],
                "created_at": row[5]
            })
        conn.close()
        
        return {
            "status": "success",
            "query": q,
            "category_filter": category,
            "results_found": len(results),
            "results": results
        }
    except Exception as e:
        raise HTTPException(status_code=500, detail=f"فشل في البحث: {str(e)}")

@app.delete("/ai/memory/clear")
async def clear_memory(request: Request, confirm: bool = False):
    require_api_key(request)
    if not confirm:
        raise HTTPException(status_code=400, detail="يجب تأكيد عملية المسح")
    
    try:
        conn = sqlite3.connect("/var/lib/smartfrind/smart_memory.db")
        c = conn.cursor()
        c.execute("DELETE FROM ai_memory")
        conn.commit()
        count = c.rowcount
        conn.close()
        
        return {
            "status": "success",
            "message": f"تم مسح {count} ذاكرة",
            "cleared_count": count
        }
    except Exception as e:
        raise HTTPException(status_code=500, detail=f"فشل في مسح الذاكرة: {str(e)}")

if __name__ == "__main__":
    import uvicorn
    uvicorn.run(app, host="127.0.0.1", port=8210)
