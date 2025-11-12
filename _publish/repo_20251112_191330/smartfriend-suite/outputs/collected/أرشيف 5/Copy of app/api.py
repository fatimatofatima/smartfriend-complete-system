# -*- coding: utf-8 -*-
import os, json, re, math
from datetime import datetime
from typing import List, Dict
from fastapi import FastAPI, Request
from pydantic import BaseModel
import sqlite3

from .core import connect, init_db, sha1, now_ts, log

APP_VERSION = "SmartFrind API v1.0"
ENV = {key: os.getenv(key, "") for key in [
  "SF_DB","SF_VECTOR_PROVIDER","SF_VECTOR_INDEX","LLM_API_KEY","LLM_ENDPOINT","LLM_MODEL",
  "TELEGRAM_BOT_TOKEN","TELEGRAM_CHAT_ID","TZ"
]}

app = FastAPI(title="SmartFrind", version="1.0")

@app.on_event("startup")
def on_start():
    init_db()
    log.info("DB initialized")

class MemoryWriteIn(BaseModel):
    user_id: str
    session_id: str = "session_auto"
    content: str
    memory_type: str = "semantic"
    importance: float = 0.6
    tags: List[str] = []
    category: str = "التقنية العامة"

class MemoryRecallIn(BaseModel):
    user_id: str
    query: str
    depth: int = 5

class IngestIn(BaseModel):
    title: str
    text: str
    category: str = "General"
    tags: str = ""
    source_link: str = ""

class VectorBuildIn(BaseModel):
    provider: str = None
    index_name: str = None
    limit: int = 3000

@app.get("/healthz")
def health():
    con = connect()
    dbsize = os.path.getsize(os.getenv("SF_DB") or "/opt/smartfrind/data/smartfrind.db") if os.path.exists(os.getenv("SF_DB") or "/opt/smartfrind/data/smartfrind.db") else 0
    con.close()
    return {
        "status":"ok",
        "version":APP_VERSION,
        "db_size_mb": round(dbsize/1024/1024,2),
        "vector_provider": os.getenv("SF_VECTOR_PROVIDER","faiss"),
        "ts": now_ts()
    }

@app.post("/memory/write")
def memory_write(inp: MemoryWriteIn):
    con = connect()
    cur = con.cursor()
    cur.execute("""
      INSERT INTO conscious_memory (user_id, session_id, memory_type, content, importance, confidence, category, tags_json, entities_json, metadata_json)
      VALUES (?,?,?,?,?,?,?,?,?,?)
    """,(inp.user_id, inp.session_id, inp.memory_type, inp.content, inp.importance, 0.7, inp.category, json.dumps(inp.tags, ensure_ascii=False), "[]", json.dumps({"source":"api"}, ensure_ascii=False)))
    con.commit()
    mid = cur.lastrowid
    con.close()
    return {"ok":True, "memory_id": mid}

@app.post("/memory/recall")
def memory_recall(inp: MemoryRecallIn):
    con = connect()
    q = f"%{inp.query}%"
    rows = con.execute("""
      SELECT id, user_id, content, importance, category, tags_json, created_at
      FROM conscious_memory
      WHERE user_id=? AND is_active=1 AND (content LIKE ? OR category LIKE ? OR tags_json LIKE ?)
      ORDER BY importance DESC, last_accessed DESC
      LIMIT ?
    """,(inp.user_id, q, q, q, inp.depth)).fetchall()
    ids = [r["id"] for r in rows]
    if ids:
        con.execute(f"UPDATE conscious_memory SET access_count=access_count+1, last_accessed=CURRENT_TIMESTAMP WHERE id IN ({','.join('?'*len(ids))})", ids)
        con.commit()
    con.close()
    return {"ok":True, "items":[dict(r) for r in rows]}

@app.post("/ingest")
def ingest(inp: IngestIn):
    if not inp.text or len(inp.text.strip())<50:
        return {"ok":False, "reason":"SHORT_TEXT"}
    cs = sha1((inp.title or "")+inp.text[:200]+(inp.category or ""))
    con = connect()
    ex = con.execute("SELECT id FROM knowledge_base WHERE checksum=?",(cs,)).fetchone()
    if ex:
        con.close()
        return {"ok":False, "reason":"DUP", "id":ex["id"]}
    con.execute("""
      INSERT INTO knowledge_base (title, raw_data, category, analysis_summary, confidence_score, importance_score, source_link, tags, page_title, checksum)
      VALUES (?,?,?,?,?,?,?,?,?,?)
    """, (inp.title, inp.text, inp.category, None, 0.7, 0.7, inp.source_link, inp.tags, inp.title, cs))
    con.commit()
    con.close()
    return {"ok":True}

@app.get("/search")
def search(q:str, top:int=10, category:str=None, tag:str=None):
    con = connect()
    try:
        rows = con.execute("""
          SELECT k.id, k.title, k.raw_data, k.category, k.tags, k.source_link, bm25(kb_fts) AS rank
          FROM kb_fts JOIN knowledge_base k ON k.id = kb_fts.rowid
          WHERE kb_fts MATCH ?
          AND (? IS NULL OR k.category = ?)
          AND (? IS NULL OR k.tags LIKE '%' || ? || '%')
          ORDER BY rank LIMIT ?
        """,(q, category, category, tag, tag, top)).fetchall()
        con.close()
        return {"ok":True, "hits":[dict(r) for r in rows]}
    except Exception as e:
        con.close()
        return {"ok":False, "error":str(e)}

@app.post("/vector/build")
def vector_build(inp: VectorBuildIn):
    import numpy as np
    try:
        from sentence_transformers import SentenceTransformer
        import faiss
    except Exception as e:
        return {"ok":False,"reason":f"DEPS_MISSING: {e}"}
    provider = (inp.provider or os.getenv("SF_VECTOR_PROVIDER","faiss")).lower()
    index_name = inp.index_name or os.getenv("SF_VECTOR_INDEX","sf_kb_v1")
    con = connect()
    rows = con.execute("""
      SELECT id, title, raw_data, COALESCE(tags,'') AS tags, COALESCE(category,'') as category
      FROM knowledge_base
      WHERE deleted_at IS NULL
      ORDER BY id DESC LIMIT ?
    """,(inp.limit or 3000,)).fetchall()
    docs, meta = [], []
    for r in rows:
        text = (r["title"] or "") + "\n\n" + (r["raw_data"] or "")
        chunks = [text[i:i+1200] for i in range(0, len(text), 1200)] or [text]
        for i,ch in enumerate(chunks):
            docs.append(ch)
            meta.append({"kb_id":int(r["id"]), "chunk_no":i, "title":r["title"], "category":r["category"], "tags":r["tags"]})
    if not docs: 
        con.close()
        return {"ok":True,"indexed":0}
    model = SentenceTransformer("sentence-transformers/all-MiniLM-L6-v2")
    vecs = model.encode(docs, normalize_embeddings=True, show_progress_bar=False)
    dim = len(vecs[0])
    idx = faiss.IndexFlatIP(dim)
    arr = np.array(vecs, dtype="float32")
    idx.add(arr)
    vec_dir = "/opt/smartfrind/vector"
    os.makedirs(vec_dir, exist_ok=True)
    faiss.write_index(idx, f"{vec_dir}/{index_name}.faiss")
    for m in meta:
        con.execute("INSERT INTO faiss_map(index_name, kb_id, chunk_no, title, category, tags) VALUES(?,?,?,?,?,?)",
                    (index_name, m["kb_id"], m["chunk_no"], m["title"], m["category"], m["tags"]))
        con.execute("INSERT OR REPLACE INTO vector_status(kb_id, provider, index_name, chunk_count, indexed_at) VALUES(?,?,?,?,CURRENT_TIMESTAMP)",
                    (m["kb_id"], "faiss", index_name, m["chunk_no"]+1))
    con.commit()
    con.close()
    return {"ok":True,"provider":"faiss","indexed":len(meta)}

@app.get("/ask")
def ask(q:str, top:int=6):
    # بسيط: استرجاع عبر FTS أولاً
    ft = search(q=q, top=top)
    if ft.get("ok") and ft.get("hits"):
        sents=[]
        for h in ft["hits"]:
            text = (h["raw_data"] or "")
            sents.append(text[:300])
        return {"ok":True,"answer":" ".join(sents)[:1200], "source":"fts","ctx":len(ft["hits"])}
    return {"ok":False,"reason":"NO_CONTEXT"}
