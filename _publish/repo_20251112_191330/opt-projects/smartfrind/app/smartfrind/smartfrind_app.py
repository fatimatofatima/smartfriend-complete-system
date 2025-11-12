import os, json, time, threading
from typing import Optional, List, Dict, Any
from fastapi import FastAPI, BackgroundTasks
from pydantic import BaseModel
import uvicorn

from .core import init_db, connect, now, MemoryType
from .vector import vector_build, hybrid_search, synth_answer
from .etl import ds_register, ds_snapshot_table, ds_clean_batch, promote_to_factory, insert_knowledge
from .security import analyze_intent, check_authorization, exec_code_isolated

DB = os.getenv("SMARTFRIND_DB","/opt/smartfrind/smartfrind.db")
BOT = os.getenv("SMARTFRIND_TELEGRAM_BOT_TOKEN","")
CHAT= os.getenv("SMARTFRIND_TELEGRAM_CHAT_ID","")

app=FastAPI(title="smartfrind", version="1.0")
init_db()

class AskIn(BaseModel): query:str; top_k:int=8
class IngestIn(BaseModel): title:str; text:str; category:str="General"; tags:str=""; source_link:str
class ExecIn(BaseModel): user_id:str; command:str
class SrcIn(BaseModel): name:str; kind:str; dsn:str; auth:dict=None
class SnapIn(BaseModel): source_id:str; table:str; where:Optional[str]=None; limit:int=5000
class CleanIn(BaseModel): batch_id:str; recipe:dict
class PromoteIn(BaseModel): batch_id:str; mapping:dict; default_category:str="General"; default_tags:str=""
class VecBuildIn(BaseModel): provider:Optional[str]=None; index_name:Optional[str]=None; limit:int=3000

def _send_telegram(t):
    if not (BOT and CHAT): return
    try:
        import requests; requests.post(f"https://api.telegram.org/bot{BOT}/sendMessage", json={"chat_id":CHAT,"text":t})
    except Exception: pass

@app.get("/")
def root():
    con=connect()
    kb=con.execute("SELECT COUNT(*) c FROM knowledge_base WHERE deleted_at IS NULL").fetchone()["c"]
    cm=con.execute("SELECT COUNT(*) c FROM conscious_memory WHERE is_active=1").fetchone()["c"]
    con.close()
    return {"status":"ok","kb":kb,"memories":cm,"version":"1.0"}

@app.get("/status")
def status():
    con=connect()
    tables=["knowledge_base","conscious_memory","staging_raw","staging_clean","etl_runs","faiss_map"]
    stats={t: con.execute(f"SELECT COUNT(*) c FROM {t}").fetchone()["c"] for t in tables}
    con.close()
    return {"db":DB, "tables":stats, "time":now()}

@app.post("/ask")
def api_ask(inp:AskIn):
    ctx=hybrid_search(inp.query, top_final=inp.top_k)
    syn=synth_answer(inp.query, ctx, max_sents=6)
    return {"query":inp.query, "answer":syn["answer"], "evidence":syn["evidence"], "ctx_len":len(ctx)}

@app.post("/ingest")
def api_ingest(inp:IngestIn):
    return insert_knowledge(inp.title, inp.text, inp.category, inp.tags, inp.source_link)

@app.post("/exec")
def api_exec(inp:ExecIn, background_tasks:BackgroundTasks):
    info=analyze_intent(inp.command); ok,reason=check_authorization(inp.user_id, info["intent"], info["risk"])
    if not ok: return {"status":"DENIED","reason":reason}
    if info["intent"]=="CODE_EXECUTION":
        m=__import__("re").search(r"```(?:python)?\s*(.*?)```", inp.command, __import__("re").DOTALL)
        code=m.group(1).strip() if m else "print('no code')"
        return {"status":"DONE","result":exec_code_isolated(code)}
    elif info["intent"]=="CLEANUP":
        def task():
            con=connect()
            con.execute("DELETE FROM query_cache WHERE created_at < datetime('now','-7 days')")
            con.execute("DELETE FROM classification_cache WHERE created_at < datetime('now','-30 days')")
            con.commit(); con.close()
        background_tasks.add_task(task); return {"status":"STARTED","message":"cleanup started"}
    else:
        ctx=hybrid_search(inp.command, top_final=6); syn=synth_answer(inp.command, ctx, max_sents=5)
        return {"status":"DONE","answer":syn["answer"],"evidence":syn["evidence"]}

@app.post("/pre/source")
def api_src(inp:SrcIn): return ds_register(inp.name, inp.kind, inp.dsn, inp.auth)

@app.post("/pre/snapshot")
def api_snap(inp:SnapIn): return ds_snapshot_table(inp.source_id, inp.table, inp.where, inp.limit)

@app.post("/pre/clean")
def api_clean(inp:CleanIn): return ds_clean_batch(inp.batch_id, inp.recipe)

@app.post("/factory/promote")
def api_promote(inp:PromoteIn): return promote_to_factory(inp.batch_id, inp.mapping, inp.default_category, inp.default_tags)

@app.post("/vector/build")
def api_vec_build(inp:VecBuildIn): return vector_build(inp.provider, inp.index_name, inp.limit)

def main():
    uvicorn.run("smartfrind.smartfrind_app:app", host="0.0.0.0", port=8000, reload=False)

if __name__=="__main__": main()
