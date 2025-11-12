#!/usr/bin/env python3
from fastapi import FastAPI, HTTPException, Depends, Query
from fastapi.staticfiles import StaticFiles
from pydantic import BaseModel
import os, sqlite3, sys
from typing import Optional

DB = "/opt/smartfriend-suite/data/smartfriend_unified.db"
ADMIN_STATIC = "/opt/smartfriend-suite/apps/admin-ui"
sys.path.insert(0, "/opt/smartfriend-suite/packages")
from search.hybrid_search import HybridSearch  # type: ignore

def _conn():
    c = sqlite3.connect(DB)
    c.row_factory = sqlite3.Row
    return c

def _init_db():
    con=_conn()
    con.executescript("""
    PRAGMA journal_mode=WAL;
    PRAGMA busy_timeout=15000;
    CREATE TABLE IF NOT EXISTS knowledge_base(url TEXT PRIMARY KEY, title TEXT, content TEXT);
    CREATE TABLE IF NOT EXISTS memories(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      content TEXT, importance REAL DEFAULT 1.0, created_at TEXT DEFAULT (datetime('now'))
    );
    CREATE VIRTUAL TABLE IF NOT EXISTS kb_fts USING fts5(url, title, content, tokenize='porter unicode61');
    """)
    # إن كانت kb_fts فارغة، عبئها
    if con.execute("SELECT COUNT(*) FROM kb_fts").fetchone()[0]==0:
        con.execute("INSERT INTO kb_fts(url,title,content) SELECT url,title,content FROM knowledge_base")
    con.commit(); con.close()

# حارس مفتاح API اختياري
def guard(x_api_key: Optional[str] = None):
    required = os.environ.get("SMARTFRIEND_API_KEY")
    if not required:
        return
    if x_api_key != required:
        raise HTTPException(403, "Forbidden")

_init_db()
hs = HybridSearch(DB)
app = FastAPI(title="SmartFriend Unified API", version="2.0.0")
if os.path.isdir(ADMIN_STATIC):
    app.mount("/static", StaticFiles(directory=ADMIN_STATIC), name="static")

@app.get("/")
def root():
    return {"message":"SmartFriend API جاهزة","status":"active"}

@app.get("/health")
def health():
    try:
        _conn().execute("SELECT 1").close()
        return {"status":"healthy","db_ready":True,"service":"smartfriend_api"}
    except Exception:
        return {"status":"degraded","db_ready":False,"service":"smartfriend_api"}

@app.get("/stats")
def stats(_=Depends(guard)):
    con=_conn(); out={}
    for t in ["ingest_runs","bronze_pages","silver_docs","knowledge_base","memories","kb_fts"]:
        try:
            out[t]=con.execute(f"SELECT COUNT(*) FROM {t}").fetchone()[0]
        except sqlite3.OperationalError:
            out[t]=0
    con.close(); return out

class SearchReq(BaseModel):
    query: str
    limit: int | None = 10

@app.get("/search/simple")
def search_simple(query: str = Query(...), limit: int = Query(10), _=Depends(guard)):
    return hs.simple(query, limit)

@app.post("/search")
def search_post(req: SearchReq, _=Depends(guard)):
    return hs.simple(req.query, req.limit or 10)

@app.get("/memory")
def memory(limit: int = 10, _=Depends(guard)):
    con=_conn()
    try:
        rows=con.execute("SELECT content, importance, created_at FROM memories ORDER BY id DESC LIMIT ?", (limit,)).fetchall()
        return [dict(r) for r in rows]
    except sqlite3.OperationalError:
        return []
    finally:
        con.close()
