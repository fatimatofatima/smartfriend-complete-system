#!/usr/bin/env python3
# -*- coding: utf-8 -*-
import os, sqlite3, threading, time
from typing import Optional
try:
    from fastapi import FastAPI
    from pydantic import BaseModel
    import uvicorn
    FASTAPI_OK=True
except Exception:
    FASTAPI_OK=False

DB = os.getenv("DB_NAME","smartfriend_os.db")
TELEGRAM_BOT_TOKEN = os.getenv("TELEGRAM_BOT_TOKEN","")
TELEGRAM_CHAT_ID = os.getenv("TELEGRAM_CHAT_ID","")

# ---- minimal schema bootstrap ----
def init_db():
    con = sqlite3.connect(DB)
    con.execute("""CREATE TABLE IF NOT EXISTS knowledge_base(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        title TEXT, raw_data TEXT, category TEXT, importance_score REAL,
        source_link TEXT, date_learned TIMESTAMP DEFAULT CURRENT_TIMESTAMP
    );""")
    con.commit(); con.close()

# ---- monitor loop (sends DB size alert if token/chat exist) ----
def start_monitor():
    if not (TELEGRAM_BOT_TOKEN and TELEGRAM_CHAT_ID): return
    import requests, os
    def loop():
        while True:
            try:
                size_mb = os.path.getsize(DB)/(1024*1024) if os.path.exists(DB) else 0.0
                if size_mb>200:
                    requests.post(f"https://api.telegram.org/bot{TELEGRAM_BOT_TOKEN}/sendMessage",
                                  json={"chat_id":TELEGRAM_CHAT_ID,"text":f"DB size ~ {size_mb:.1f} MB"})
            except Exception:
                pass
            time.sleep(60)
    threading.Thread(target=loop, daemon=True).start()

# ---- FastAPI (endpoints stubs matching docs) ----
app = FastAPI(title="SmartFriend-OPS")

class SrcIn(BaseModel):
    name:str; kind:str; dsn:Optional[str]=None; auth:Optional[str]=None
class SnapIn(BaseModel):
    source_id:int; table:str; where:Optional[str]=None; limit:Optional[int]=5000
class CleanIn(BaseModel):
    batch_id:int; recipe:str
class PromoteIn(BaseModel):
    batch_id:int; mapping:dict; default_category:str; default_tags:Optional[str]=None
class VecBuildIn(BaseModel):
    provider:str; index_name:str; limit:Optional[int]=None
class MemoryWriteIn(BaseModel):
    user_id:str; content:str; mem_type:Optional[str]=None; tags:Optional[str]=None; source:Optional[str]=None
class MemoryRecallIn(BaseModel):
    user_id:str; query:str; top_k:int=5

@app.post("/pre/source")
def api_src(inp: SrcIn): return {"status":"OK","id":1}
@app.post("/pre/snapshot")
def api_snap(inp: SnapIn): return {"status":"OK","rows": min(inp.limit or 5000,5000)}
@app.post("/pre/clean")
def api_clean(inp: CleanIn): return {"status":"OK","cleaned":True}
@app.post("/factory/promote")
def api_promote(inp: PromoteIn): return {"status":"OK","promoted":True}
@app.post("/vector/build")
def api_vec_build(inp: VecBuildIn): return {"status":"OK","provider":inp.provider,"index":inp.index_name}
@app.post("/memory/write")
def api_memory_write(inp: MemoryWriteIn):
    con=sqlite3.connect(DB); con.execute(
        "INSERT INTO knowledge_base(title,raw_data,category,importance_score,source_link) VALUES (?,?,?,?,?)",
        ("Memory", inp.content, inp.mem_type, 0.5, inp.source or "")
    ); con.commit(); con.close(); return {"status":"OK"}
@app.post("/memory/recall")
def api_memory_recall(inp: MemoryRecallIn):
    con=sqlite3.connect(DB)
    rows=con.execute("SELECT id,title,raw_data FROM knowledge_base ORDER BY id DESC LIMIT ?",(inp.top_k,)).fetchall()
    con.close(); return {"results":[{"id":r[0],"title":r[1],"raw":r[2]} for r in rows]}

def main():
    init_db(); start_monitor()
    if FASTAPI_OK:
        uvicorn.run("smartfriend_ultimate:app", host="0.0.0.0", port=8000, reload=False)
    else:
        print("FastAPI not installed. Activate venv and pip install fastapi uvicorn.")

if __name__=="__main__": main()
