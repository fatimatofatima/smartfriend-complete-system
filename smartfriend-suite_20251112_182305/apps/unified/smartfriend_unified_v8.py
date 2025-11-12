#!/usr/bin/env python3
# -*- coding: utf-8 -*-
import os, sys, json, sqlite3, hashlib, re, time, threading
from typing import List, Dict, Optional
from fastapi import FastAPI, HTTPException, BackgroundTasks
from pydantic import BaseModel

# إعدادات المسار
BASE_DIR = "/opt/smartfriend-suite"
DB_PATH = os.path.join(BASE_DIR, "data/smartfriend_unified.db")

# تطبيق FastAPI
app = FastAPI(title="SmartFriend UNIFIED v8", version="8.0")

# نماذج البيانات الأساسية
class AskIn(BaseModel):
    user_id: str = "user"
    query: str
    top_k: int = 8

class IngestIn(BaseModel):
    title: str
    text: str
    category: str = "General"
    tags: str = ""
    source_link: str = ""

# وظائف مساعدة أساسية
def sha1(text: str) -> str:
    return hashlib.sha1(text.encode('utf-8')).hexdigest()

def connect():
    return sqlite3.connect(DB_PATH)

def init_db():
    """تهيئة قاعدة البيانات الأساسية"""
    conn = connect()
    conn.execute("""
        CREATE TABLE IF NOT EXISTS knowledge_base (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            title TEXT NOT NULL,
            raw_data TEXT NOT NULL,
            category TEXT DEFAULT 'General',
            tags TEXT DEFAULT '',
            source_link TEXT DEFAULT '',
            confidence_score REAL DEFAULT 0.7,
            importance_score REAL DEFAULT 0.5,
            checksum TEXT UNIQUE,
            created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
        )
    """)
    conn.commit()
    conn.close()

# نقاط النهاية الأساسية
@app.get("/")
async def root():
    conn = connect()
    kb_count = conn.execute("SELECT COUNT(*) FROM knowledge_base").fetchone()[0]
    conn.close()
    return {
        "status": "ok", 
        "service": "SmartFriend UNIFIED v8",
        "knowledge_base_items": kb_count,
        "version": "8.0"
    }

@app.get("/health")
async def health():
    return {"status": "healthy", "service": "unified_v8"}

@app.post("/ingest")
async def api_ingest(inp: IngestIn):
    """إدخال معرفة جديدة"""
    try:
        conn = connect()
        checksum = sha1(f"{inp.title}{inp.text}")
        
        # التحقق من التكرار
        existing = conn.execute(
            "SELECT id FROM knowledge_base WHERE checksum = ?", 
            (checksum,)
        ).fetchone()
        
        if existing:
            return {"ok": False, "reason": "DUPLICATE_CONTENT"}
        
        # إدخال جديد
        conn.execute("""
            INSERT INTO knowledge_base 
            (title, raw_data, category, tags, source_link, checksum)
            VALUES (?, ?, ?, ?, ?, ?)
        """, (inp.title, inp.text, inp.category, inp.tags, inp.source_link, checksum))
        
        conn.commit()
        conn.close()
        return {"ok": True, "message": "تم الإدخال بنجاح"}
        
    except Exception as e:
        return {"ok": False, "reason": str(e)}

@app.post("/ask")
async def api_ask(inp: AskIn):
    """بحث بسيط وإجابة"""
    try:
        conn = connect()
        
        # بحث بسيط في العنوان والمحتوى
        results = conn.execute("""
            SELECT title, raw_data, category, source_link 
            FROM knowledge_base 
            WHERE title LIKE ? OR raw_data LIKE ?
            ORDER BY importance_score DESC 
            LIMIT ?
        """, (f"%{inp.query}%", f"%{inp.query}%", inp.top_k)).fetchall()
        
        conn.close()
        
        if not results:
            return {
                "user_id": inp.user_id,
                "query": inp.query,
                "answer": "عذراً، لم أجد معلومات كافية للإجابة على سؤالك.",
                "results": []
            }
        
        # بناء الإجابة البسيطة
        answer_parts = []
        for title, content, category, source in results:
            excerpt = content[:200] + "..." if len(content) > 200 else content
            answer_parts.append(f"{title}: {excerpt}")
        
        answer = " ".join(answer_parts)
        
        return {
            "user_id": inp.user_id,
            "query": inp.query,
            "answer": answer,
            "results_count": len(results)
        }
        
    except Exception as e:
        return {"ok": False, "error": str(e)}

# تهيئة قاعدة البيانات عند التحميل
init_db()

if __name__ == "__main__":
    import uvicorn
    uvicorn.run(app, host="0.0.0.0", port=8220, log_level="info")
