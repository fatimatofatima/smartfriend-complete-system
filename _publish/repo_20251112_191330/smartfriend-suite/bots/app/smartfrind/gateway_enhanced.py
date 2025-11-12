#!/usr/bin/env python3
# -*- coding: utf-8 -*-
from fastapi import FastAPI, HTTPException, Request
import os
import sqlite3
from datetime import datetime

app = FastAPI(title="SmartFrind AI Enhanced Gateway")
VERSION = "7.0-ai-enhanced"

# استيراد نظام الذاكرة المتقدم
from .enhanced_memory_fixed import enhanced_memory

# دالة التحقق من API Key
def _require_api_key(req: Request):
    cfg = os.getenv("SMARTFRIND_API_KEY", "")
    if not cfg:
        return  # لا توجد حماية إذا لم يتم تعيين المفتاح
    got = req.headers.get("X-API-Key", "")
    if got != cfg:
        raise HTTPException(status_code=401, detail="api key required")

# ======== Endpoints الذكية ========
@app.get("/")
async def root():
    return {"status": "ok", "service": "SmartFrind AI", "version": VERSION}

@app.get("/ping")
async def ping():
    return {"status": "ok", "version": VERSION, "timestamp": datetime.now().isoformat()}

@app.get("/health")
async def health():
    stats = enhanced_memory.get_enhanced_stats()
    return {
        "status": "healthy",
        "version": VERSION,
        "memory_system": "enhanced",
        "stats": stats
    }

@app.post("/ai/learn/smart")
async def learn_smart_memory(
    request: Request,
    user_input: str,
    ai_response: str = "",
    category: str = "auto",
    importance: int = 3
):
    _require_api_key(request)
    result = enhanced_memory.store_enhanced_memory(
        user_id="gateway_user",
        text=user_input,
        ai_response=ai_response,
        category=category,
        importance=importance
    )
    return result

@app.get("/ai/recall/smart")
async def recall_smart_memory(
    request: Request,
    query: str = "",
    category: str = "",
    limit: int = 10
):
    _require_api_key(request)
    results = enhanced_memory.smart_recall(query, category, limit)
    return {
        "query": query,
        "category_filter": category,
        "results": results,
        "count": len(results)
    }

@app.get("/ai/analyze/text")
async def analyze_text(request: Request, text: str):
    _require_api_key(request)
    analysis = enhanced_memory._smart_classify(text)
    return {
        "text": text,
        "analysis": analysis,
        "suggested_category": analysis["category"],
        "confidence": analysis["confidence"],
        "tags": analysis["tags"]
    }

@app.get("/system/analytics")
async def system_analytics(request: Request):
    _require_api_key(request)
    stats = enhanced_memory.get_enhanced_stats()
    
    return {
        "system_analytics": {
            "performance": stats,
            "timestamp": datetime.now().isoformat()
        }
    }

# التوافق مع الـ endpoints القديمة (بدون حماية API للقراءة فقط)
@app.get("/ai/memory/stats")
async def legacy_stats():
    return enhanced_memory.get_enhanced_stats()

@app.get("/ai/recall")
async def legacy_recall(query: str = "", limit: int = 5):
    results = enhanced_memory.smart_recall(query, "", limit)
    return {"results": results, "count": len(results)}

if __name__ == "__main__":
    import uvicorn
    uvicorn.run(app, host="127.0.0.1", port=8211)
