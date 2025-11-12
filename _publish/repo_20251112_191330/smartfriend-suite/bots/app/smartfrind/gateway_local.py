#!/usr/bin/env python3
# -*- coding: utf-8 -*-
import os, time, threading
from typing import List
from fastapi import FastAPI, Request, HTTPException, Query, Response
from pydantic import BaseModel
from .memory_aware import memory

APP_VER = "9.1-aware-local"
STARTED = time.time()
RATE = int(os.getenv("SF_RATE_PER_MIN","120"))
POST_RATE = int(os.getenv("SF_POST_RATE_PER_MIN","60"))
_bucket = {}; _lock = threading.Lock()

def require_key(req: Request):
    if req.url.path in ("/ping","/health","/metrics"): return
    host = (req.client.host if req.client else None)
    if host in ("127.0.0.1","::1"): return
    api_key = os.getenv("SMARTFRIND_API_KEY","")
    if api_key and req.headers.get("X-API-Key","") != api_key:
        raise HTTPException(401, "API key invalid")

def rate_limit(req: Request, is_post: bool=False):
    cap = POST_RATE if is_post else RATE
    key = (req.client.host if req.client else "unknown")
    now = int(time.time()/60)
    with _lock:
        cnt, ts = _bucket.get(key,(0,now))
        if ts != now: cnt, ts = 0, now
        cnt += 1
        _bucket[key] = (cnt, ts)
        if cnt > cap: raise HTTPException(429, "rate limit")

class LearnItem(BaseModel):
    user_input: str
    ai_response: str = ""
    category: str = "general"
    importance: int = 1
    user_id: str = "default"

class LearnBatch(BaseModel):
    items: List[LearnItem]

REQS=0; ERRS=0; PATHS={}
app = FastAPI(title="SmartFrind Aware Local", version=APP_VER, docs_url="/docs", redoc_url=None)

@app.middleware("http")
async def _mw(req: Request, call_next):
    global REQS, ERRS
    REQS += 1; PATHS[req.url.path] = PATHS.get(req.url.path,0)+1
    try:
        require_key(req); rate_limit(req, is_post=(req.method=="POST"))
        return await call_next(req)
    except HTTPException:
        ERRS += 1; raise
    except Exception:
        ERRS += 1; raise

@app.get("/ping")
def ping(): return {"status":"ok","version":APP_VER,"uptime_sec": int(time.time()-STARTED)}

@app.get("/health")
def health(): return {"status":"healthy","version":APP_VER,"memory":memory.stats()}

@app.post("/learn")
def learn(it: LearnItem): return {"status":"success","id": memory.learn(**it.dict())}

@app.post("/learn-batch")
def learn_batch(batch: LearnBatch): return {"status":"success","inserted": memory.learn_batch([i.dict() for i in batch.items])}

@app.get("/recall")
def recall(limit: int = Query(20, ge=1, le=1000)):
    res = memory.recall(limit)
    return {"status":"success","query":"","results_found":len(res),"results":res}

@app.get("/search")
def search(q: str = Query(""), limit: int = Query(20, ge=1, le=1000)):
    res = memory.search(q, limit)
    return {"status":"success","query":q,"results_found":len(res),"results":res}

@app.get("/stats")
def stats(): return {"status":"success","stats":memory.stats()}

@app.get("/metrics")
def metrics():
    lines = [
        "# HELP sf_requests_total Total requests.",
        "# TYPE sf_requests_total counter",
        f"sf_requests_total {REQS}",
        "# HELP sf_errors_total Total errors.",
        "# TYPE sf_errors_total counter",
        f"sf_errors_total {ERRS}",
    ]
    for p,c in PATHS.items():
        lines.append(f'sf_path_requests_total{{path="{p}"}} {c}')
    return Response("\n".join(lines), media_type="text/plain; version=0.0.4")
