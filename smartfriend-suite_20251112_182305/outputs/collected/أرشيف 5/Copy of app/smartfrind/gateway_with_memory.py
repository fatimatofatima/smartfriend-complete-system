#!/usr/bin/env python3
from fastapi import FastAPI, HTTPException, Request
import sqlite3
import os
from .simple_memory import simple_memory

app = FastAPI(title="SmartFrind Gateway with Memory")
VERSION = "7.0-memory-enabled"

def require_api_key(request: Request):
    api_key = os.getenv("SMARTFRIND_API_KEY", "")
    if not api_key:
        return
    
    provided_key = request.headers.get("X-API-Key", "")
    if provided_key != api_key:
        raise HTTPException(status_code=401, detail="API key required")

@app.get("/")
async def root():
    return {"service": "SmartFrind AI Gateway", "version": VERSION}

@app.get("/ping")
async def ping():
    return {"status": "ok", "version": VERSION}

@app.get("/health")
async def health():
    stats = simple_memory.get_stats()
    return {
        "status": "healthy", 
        "version": VERSION,
        "memory_system": "active",
        "total_memories": stats["total_memories"],
        "categories": stats["categories_count"]
    }

@app.post("/ai/learn")
async def learn_memory(
    request: Request,
    user_input: str,
    ai_response: str = "",
    category: str = "general"
):
    require_api_key(request)
    result = simple_memory.store_memory(user_input, ai_response, category)
    return {"status": "learned", "memory": result}

@app.get("/ai/recall")
async def recall_memory(query: str = "", limit: int = 10):
    result = simple_memory.recall_memory(query, limit)
    return result

@app.get("/ai/memory/stats")
async def memory_stats():
    return simple_memory.get_stats()

if __name__ == "__main__":
    import uvicorn
    uvicorn.run(app, host="127.0.0.1", port=8210)
