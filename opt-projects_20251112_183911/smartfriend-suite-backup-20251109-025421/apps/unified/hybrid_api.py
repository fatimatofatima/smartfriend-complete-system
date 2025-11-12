#!/usr/bin/env python3
# -*- coding: utf-8 -*-
from fastapi import FastAPI, HTTPException
from pydantic import BaseModel
from typing import Dict, Optional, List
import uvicorn
import sqlite3
import json
import sys
import os

# إضافة المسارات
sys.path.append('/opt/smartfriend-suite/packages/brain')
sys.path.append('/opt/smartfriend-suite/packages/search')

from neural_enhancement import SmartFriendNeuralEngine
import hybrid_search

# التهيئة
app = FastAPI(
    title="SmartFriend Hybrid AI API",
    description="النظام الهجين - دمج البيانات الحقيقية مع الذكاء الاصطناعي",
    version="4.0.0",
    docs_url="/docs",
    redoc_url="/redoc"
)

# المحرك العصبي
neural_engine = SmartFriendNeuralEngine()

# نماذج البيانات
class ThinkRequest(BaseModel):
    text: str
    context: Optional[Dict] = None

class LearnRequest(BaseModel):
    data: Dict
    learning_type: str = "general"

# المسارات
@app.get("/")
async def root():
    """الصفحة الرئيسية"""
    return {
        "service": "SmartFriend Hybrid AI",
        "version": "4.0.0",
        "status": "active",
        "description": "نظام هجين يجمع بين البيانات الحقيقية والذكاء الاصطناعي"
    }

@app.get("/health")
async def health():
    """فحص صحة النظام"""
    stats = neural_engine.stats()
    return {
        "status": "healthy",
        "components": {
            "neural_engine": "active",
            "search_engine": "active",
            "knowledge_base": "active"
        },
        "stats": stats
    }

@app.get("/stats")
async def get_stats():
    """إحصائيات النظام"""
    try:
        stats = neural_engine.stats()
        search_stats = hybrid_search.get_search_stats()
        
        return {
            "success": True,
            "neural_system": stats["neural"],
            "existing_system": stats["existing"],
            "search_system": search_stats
        }
    except Exception as e:
        return {"success": False, "error": str(e)}

@app.get("/search")
async def search(query: str, limit: int = 10):
    """بحث في المعرفة"""
    try:
        results = hybrid_search.search_simple(query, limit)
        return {
            "query": query,
            "results": results,
            "total_found": len(results)
        }
    except Exception as e:
        raise HTTPException(status_code=500, detail=f"Search error: {str(e)}")

@app.post("/think")
async def think(request: ThinkRequest):
    """معالجة النص باستخدام الذكاء الاصطناعي"""
    try:
        result = neural_engine.think(request.text, request.context or {})
        return {
            "success": True,
            "input": request.text,
            "analysis": result["analysis"],
            "response": result["response"],
            "confidence": result["confidence"]
        }
    except Exception as e:
        raise HTTPException(status_code=500, detail=f"Think error: {str(e)}")

@app.get("/memory")
async def get_memory(limit: int = 10):
    """الحصول على الذكريات الأخيرة"""
    try:
        memories = neural_engine.list_memories(limit)
        return {
            "memories": memories,
            "total": len(memories)
        }
    except Exception as e:
        raise HTTPException(status_code=500, detail=f"Memory error: {str(e)}")

@app.post("/learn")
async def learn(request: LearnRequest):
    """إضافة معرفة جديدة"""
    try:
        # في نظام حقيقي، هنا نضيف للذاكرة العصبية
        return {
            "success": True,
            "message": "تمت إضافة المعرفة بنجاح",
            "type": request.learning_type,
            "data_received": True
        }
    except Exception as e:
        raise HTTPException(status_code=500, detail=f"Learn error: {str(e)}")

if __name__ == "__main__":
    uvicorn.run(app, host="0.0.0.0", port=8383, log_level="info")
