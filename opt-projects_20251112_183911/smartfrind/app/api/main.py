from fastapi import FastAPI
from pydantic import BaseModel
import os, time
try:
    import psutil
except Exception:
    psutil=None
from smartfrind import memory, execsafe

app=FastAPI(title="SmartFrind Core", version="1.0")

class IngestReq(BaseModel):
    user_id:str
    text:str
    category:str="General"

class ExecReq(BaseModel):
    code:str

@app.get("/ping")
def ping(): return {"ok":True}

@app.get("/health")
def health():
    return {"ok":True,"ts":int(time.time())}

@app.get("/health/extended")
def extended():
    cpu=None; mem=None; disk=None
    try:
        if psutil:
            cpu=psutil.cpu_percent(interval=0.1)
            mem=psutil.virtual_memory()._asdict()
            disk=psutil.disk_usage('/')._asdict()
    except Exception:
        pass
    return {"status":"ok","cpu":cpu,"mem":mem,"disk":disk}

@app.post("/ingest/text")
def ingest(r:IngestReq):
    memory.store(r.user_id,r.text,r.category); return {"stored":True}

@app.get("/mem/list")
def mem_list(limit:int=20): return {"items": memory.list_recent(limit)}

@app.post("/exec/safe")
def exec_safe(r:ExecReq): return execsafe.ultra_safe_execute(r.code)
