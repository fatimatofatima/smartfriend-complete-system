#!/usr/bin/env python3
import os, time, json, threading
from typing import Optional, Dict, Any, List
from fastapi import FastAPI, HTTPException, Request, Query, Response
from pydantic import BaseModel, Field
from .simple_memory import simple_memory

VERSION = "8.1-secure-fts5"

# ---------- Security ----------
def require_api_key(req: Request):
    # السماح للصحة والمقاييس دائماً
    if req.url.path in ("/ping","/health","/metrics"): return
    # السماح للاتصالات المحلية بلا مفاتيح
    try:
        ch = (req.client.host if req.client else None)
    except Exception:
        ch = None
    if ch in ("127.0.0.1","::1"): return
    # إن وُضع مفتاح في البيئة نتحقق، وإن لم يوجد نسمح
    api_key = os.getenv("SMARTFRIND_API_KEY", "")
    if not api_key: return
    if req.headers.get("X-API-Key","") != api_key:
        raise HTTPException(status_code=401, detail="API key invalid")
# ---------- Rate Limit (per-IP / per-minute) ----------
RATE = int(os.getenv("SF_RATE_PER_MIN", "120"))  # default 120 req/min/IP
POST_RATE = int(os.getenv("SF_POST_RATE_PER_MIN", "60"))
_rlock = threading.Lock()
_bucket: Dict[str, Dict[str, Any]] = {}

def rate_limit(req: Request, is_post: bool=False):
    if req.url.path in ("/ping","/health","/metrics"):
        return
    ip = req.client.host if req.client else "unknown"
    cap = POST_RATE if is_post else RATE
    now = int(time.time()//60)
    with _rlock:
        rec = _bucket.get(ip)
        if not rec or rec["min"] != now:
            _bucket[ip] = {"min": now, "count": 1}
            return
        if rec["count"] >= cap:
            raise HTTPException(status_code=429, detail="rate_limited")
        rec["count"] += 1

# ---------- Metrics (minimal Prometheus format) ----------
_metrics = {
    "requests_total": 0,
    "errors_total": 0,
    "by_path": {},   # path -> count
    "latency_buckets": {  # seconds upper bounds
        0.005:0, 0.01:0, 0.025:0, 0.05:0, 0.1:0, 0.25:0, 0.5:0, 1.0:0, 2.0:0, 5.0:0, 10.0:0, float("inf"):0
    }
}
_mlock = threading.Lock()

def _observe(path: str, dur: float, ok: bool=True):
    with _mlock:
        _metrics["requests_total"] += 1
        _metrics["by_path"][path] = _metrics["by_path"].get(path,0) + 1
        if not ok: _metrics["errors_total"] += 1
        for b in _metrics["latency_buckets"]:
            if dur <= b:
                _metrics["latency_buckets"][b] += 1
                break

# ---------- JSON Access Log ----------
def access_log(ip: str, method: str, path: str, status: int, dur_ms: int, extra: Dict[str,Any]=None):
    rec = {
        "ts": int(time.time()),
        "ip": ip,
        "method": method,
        "path": path,
        "status": status,
        "dur_ms": dur_ms,
        "version": VERSION
    }
    if extra: rec.update(extra)
    print(json.dumps(rec, ensure_ascii=False))

# ---------- Schemas ----------
class LearnItem(BaseModel):
    user_input: str = Field(..., min_length=1)
    ai_response: Optional[str] = ""
    category: Optional[str] = ""
    importance: Optional[int] = 1

class LearnBatch(BaseModel):
    items: List[LearnItem] = Field(..., min_items=1, max_items=1000)

# ---------- App ----------
app = FastAPI(title="SmartFrind Gateway", version=VERSION)

@app.middleware("http")
async def _mw(request: Request, call_next):
    t0 = time.time()
    ip = request.client.host if request.client else "unknown"
    path = request.url.path
    ok = True
    status = 200
    try:
        response = await call_next(request)
        status = response.status_code
        ok = 200 <= status < 400
        return response
    except HTTPException as he:
        status = he.status_code
        ok = False
        raise
    except Exception:
        status = 500
        ok = False
        raise
    finally:
        dur = time.time()-t0
        _observe(path, dur, ok)
        access_log(ip, request.method, path, status, int(dur*1000))

@app.get("/ping")
async def ping():
    return {"status": "ok", "version": VERSION, "memory_system": "active"}

@app.get("/health")
async def health():
    s = simple_memory.stats()
    return { "status":"healthy", "version":VERSION, "memory_system":"active",
             "total_memories": s["total_memories"], "categories": s["categories_count"],
             "db_status":"connected" }

@app.get("/metrics")
async def metrics():
    # minimal exposition
    lines = []
    with _mlock:
        lines.append(f'# HELP sf_requests_total Total requests.')
        lines.append(f'# TYPE sf_requests_total counter')
        lines.append(f'sf_requests_total {_metrics["requests_total"]}')
        lines.append(f'# HELP sf_errors_total Total errors.')
        lines.append(f'# TYPE sf_errors_total counter')
        lines.append(f'sf_errors_total {_metrics["errors_total"]}')
        for p,c in _metrics["by_path"].items():
            lines.append(f'sf_path_requests_total{{path="{p}"}} {c}')
        # latency histogram
        cum = 0
        for b in sorted(_metrics["latency_buckets"].keys()):
            cum += _metrics["latency_buckets"][b]
            ub = "+Inf" if b == float("inf") else f'{b}'
            lines.append(f'sf_request_duration_seconds_bucket{{le="{ub}"}} {cum}')
    return Response("\n".join(lines)+"\n", media_type="text/plain; version=0.0.4")

@app.post("/learn")
async def learn(item: LearnItem, request: Request):
    require_api_key(request); rate_limit(request, is_post=True)
    mid = simple_memory.add_memory(item.user_input, item.ai_response or "", item.category or "", int(item.importance or 1))
    return {"status":"success","id":mid}

@app.post("/learn-batch")
async def learn_batch(payload: LearnBatch, request: Request):
    require_api_key(request); rate_limit(request, is_post=True)
    # حد أقصى إجمالي 1MB
    if int(request.headers.get("content-length","0")) > 1_000_000:
        raise HTTPException(status_code=413, detail="payload_too_large")
    inserted = simple_memory.import_rows([i.model_dump() for i in payload.items], max_items=1000)
    return {"status":"success","inserted":inserted}

@app.get("/recall")
async def recall(limit: int = Query(10, ge=1, le=200), request: Request = None):
    require_api_key(request); rate_limit(request)
    data = simple_memory.recall(limit=limit)
    return {"status":"success","query":"","results_found":len(data),"results":data}

@app.get("/search")
async def search(q: str = Query(..., min_length=1), limit: int = Query(10, ge=1, le=200), request: Request = None):
    require_api_key(request); rate_limit(request)
    data = simple_memory.search(q=q, limit=limit)
    return {"status":"success","query":q,"results_found":len(data),"results":data}

@app.get("/stats")
async def stats(request: Request):
    require_api_key(request); rate_limit(request)
    return {"status":"success","stats": simple_memory.stats()}

@app.get("/export")
async def export(fmt: str = Query("jsonl"), limit: int = Query(1000, ge=1, le=10000),
                 offset: int = Query(0, ge=0), request: Request = None):
    require_api_key(request); rate_limit(request)
    rows = simple_memory.export_rows(limit=limit, offset=offset)
    if fmt == "jsonl":
        data = "\n".join([json.dumps(r, ensure_ascii=False) for r in rows]) + ("\n" if rows else "")
        return Response(data, media_type="application/x-ndjson",
                        headers={"Content-Disposition": f'attachment; filename="mem_{offset}_{limit}.jsonl"'})
    return {"status":"success","data":rows}

@app.post("/import")
async def import_(payload: Dict[str,Any], request: Request):
    require_api_key(request); rate_limit(request, is_post=True)
    if int(request.headers.get("content-length","0")) > 2_000_000:
        raise HTTPException(status_code=413, detail="payload_too_large")
    items = payload.get("items") if isinstance(payload, dict) else None
    if not isinstance(items, list) or not items:
        raise HTTPException(status_code=400, detail="invalid_items")
    try:
        ins = simple_memory.import_rows(items, max_items=1000)
        return {"status":"success","inserted":ins}
    except ValueError as ve:
        if str(ve) == "too_many_items":
            raise HTTPException(status_code=400, detail="too_many_items")
        raise
