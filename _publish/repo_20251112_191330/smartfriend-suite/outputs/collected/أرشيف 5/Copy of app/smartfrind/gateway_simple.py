#!/usr/bin/env python3
# -*- coding: utf-8 -*-
from fastapi import FastAPI, HTTPException
import sqlite3
import os
from datetime import datetime

app = FastAPI(title="SmartFrind Simple Gateway")
VERSION = "7.0-stable-simple"

class SimpleMemory:
    def __init__(self, db_path: str = "/var/lib/smartfrind/smart_memory.db"):
        self.db_path = db_path
        
    def _get_conn(self):
        return sqlite3.connect(self.db_path)
    
    def learn(self, user_input: str, ai_response: str = "", category: str = "general"):
        try:
            conn = self._get_conn()
            c = conn.cursor()
            c.execute(
                "INSERT INTO ai_memory (user_input, ai_response, category) VALUES (?, ?, ?)",
                (user_input, ai_response, category)
            )
            conn.commit()
            return {"status": "success", "id": c.lastrowid}
        except Exception as e:
            return {"status": "error", "message": str(e)}
        finally:
            conn.close()
    
    def recall(self, query: str = "", limit: int = 10):
        try:
            conn = self._get_conn()
            c = conn.cursor()
            
            if query:
                c.execute(
                    "SELECT user_input, ai_response, category, created_at FROM ai_memory WHERE user_input LIKE ? OR ai_response LIKE ? ORDER BY created_at DESC LIMIT ?",
                    (f'%{query}%', f'%{query}%', limit)
                )
            else:
                c.execute(
                    "SELECT user_input, ai_response, category, created_at FROM ai_memory ORDER BY created_at DESC LIMIT ?",
                    (limit,)
                )
            
            results = []
            for row in c.fetchall():
                results.append({
                    "input": row[0],
                    "response": row[1],
                    "category": row[2],
                    "timestamp": row[3]
                })
            
            return results
        except Exception as e:
            return []
        finally:
            conn.close()
    
    def stats(self):
        try:
            conn = self._get_conn()
            c = conn.cursor()
            c.execute("SELECT COUNT(*) FROM ai_memory")
            memory_count = c.fetchone()[0]
            c.execute("SELECT COUNT(*) FROM knowledge_base")
            knowledge_count = c.fetchone()[0]
            conn.close()
            return {
                "total_memories": memory_count,
                "knowledge_items": knowledge_count,
                "status": "active"
            }
        except:
            return {"total_memories": 0, "knowledge_items": 0, "status": "error"}

memory = SimpleMemory()

@app.get("/")
async def root():
    return {"status": "ok", "service": "SmartFrind", "version": VERSION}

@app.get("/ping")
async def ping():
    return {"status": "ok", "version": VERSION, "timestamp": datetime.now().isoformat()}

@app.get("/health")
async def health():
    stats = memory.stats()
    return {
        "status": "healthy",
        "version": VERSION,
        "memory_count": stats["total_memories"],
        "knowledge_count": stats["knowledge_items"],
        "db_status": stats["status"]
    }

@app.post("/ai/learn")
async def learn_memory(user_input: str, ai_response: str = "", category: str = "general"):
    result = memory.learn(user_input, ai_response, category)
    return result

@app.get("/ai/recall")
async def recall_memory(query: str = "", limit: int = 10):
    results = memory.recall(query, limit)
    return {"results": results, "count": len(results)}

@app.get("/ai/memory/stats")
async def memory_stats():
    return memory.stats()

if __name__ == "__main__":
    import uvicorn
    uvicorn.run(app, host="127.0.0.1", port=8210)
