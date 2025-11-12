#!/usr/bin/env python3
import os, time, threading
from typing import List, Dict, Any
from fastapi import FastAPI, HTTPException, Request, Query, Depends
from fastapi.responses import PlainTextResponse
from pydantic import BaseModel
from .simple_memory import simple_memory

VERSION = "8.1-secure-fts5-fixed"

# ---- أمان مرن: المحلي بدون مفتاح، الباقي بمفتاح إن وُجد ----
def require_api_key(req: Request):
    if req.url.path in ("/ping", "/health", "/metrics"):
        return
    # اسمح للاتصال المحلي دائماً
    client_ip = None
    try:
        client_ip = req.client.host if req.client else None
    except Exception:
        client_ip = None
    if client_ip in ("127.0.0.1", "::1"):
        return
    api_key = os.getenv("SMARTFRIND_API_KEY", "")
    if not api_key:
        return  # لا يوجد مفتاح محدد -> السماح
    if req.headers.get("X-API-Key","") != api_key:
        raise HTTPException(status_code=401, detail="API key invalid")

# ---- عدّادات بسيطة للمقاييس ----
_req_lock = threading.Lock()
total_requests = 0
path_counts: Dict[str,int] = {}
error_counts = 0

app = FastAPI(title="SmartFrind Gateway", version=VERSION)

@app.middleware("http")
async def _metrics_mid(request: Request, call_next):
    global total_requests, error_counts
    with _req_lock:
        total_requests += 1
        path_counts[request.url.path] = path_counts.get(request.url.path, 0) + 1
    try:
        resp = await call_next(request)
        return resp
    except Exception:
        with _req_lock:
            error_counts += 1
        raise

class LearnItem(BaseModel):
    user_input: str
    ai_response: str = ""
    category: str = "general"
    importance: int = 1

class LearnBatch(BaseModel):
    items: List[LearnItem]

@app.get("/ping")
def ping():
    return {"status":"ok","version":VERSION,"memory_system":"active"}

@app.get("/health")
def health():
    st = simple_memory.stats()
    return {"status":"healthy","version":VERSION,"memory_system":"active",
            "total_memories":st["total_memories"],"categories":st["categories_count"],"db_status":"connected"}

@app.post("/learn", dependencies=[Depends(require_api_key)])
def learn(item: LearnItem):
    rid = simple_memory.learn(item.user_input, item.ai_response, item.category, item.importance)
    return {"status":"success","id":rid}

@app.post("/learn-batch", dependencies=[Depends(require_api_key)])
def learn_batch(body: LearnBatch):
    ins = simple_memory.learn_batch([i.model_dump() for i in body.items])
    return {"status":"success","inserted": ins}

@app.get("/recall", dependencies=[Depends(require_api_key)])
def recall(limit: int = Query(20, ge=1, le=100)):
    res = simple_memory.recall(limit)
    return {"status":"success","query":"","results_found":len(res),"results":res}

@app.get("/search", dependencies=[Depends(require_api_key)])
def search(q: str = Query(""), limit: int = Query(20, ge=1, le=100)):
    res = simple_memory.search(q, limit)
    return {"status":"success","q":q,"results_found":len(res),"results":res}

@app.get("/stats", dependencies=[Depends(require_api_key)])
def stats():
    return {"status":"success","stats": simple_memory.stats()}

@app.get("/metrics", response_class=PlainTextResponse)
def metrics():
    # تنسيق Prometheus نصي
    lines = ["# HELP sf_requests_total Total requests.","# TYPE sf_requests_total counter",
             f"sf_requests_total {total_requests}",
             "# HELP sf_errors_total Total errors.","# TYPE sf_errors_total counter",
             f"sf_errors_total {error_counts}"]
    for p,c in sorted(path_counts.items()):
        lines.append(f'sf_path_requests_total{{path="{p}"}} {c}')
    return "\n".join(lines) + "\n"
