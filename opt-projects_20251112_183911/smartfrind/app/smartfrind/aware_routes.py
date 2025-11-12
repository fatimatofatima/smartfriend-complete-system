# -*- coding: utf-8 -*-
from fastapi import APIRouter, HTTPException
from pydantic import BaseModel
from typing import List, Optional, Dict, Any
import requests, os, time

try:
    from .memory_aware import memory   # يفضل
except Exception:
    memory = None

router = APIRouter()

class AskIn(BaseModel):
    query: str
    top_k: int = 6
    min_importance: int = 1
    categories: Optional[List[str]] = None
    learn: bool = True

def _detect_backend() -> Optional[Dict[str, Any]]:
    ports = [8210,8212,8213,8001,8081]
    for p in ports:
        for path in ("/ping","/health"):
            try:
                r = requests.get(f"http://127.0.0.1:{p}{path}", timeout=1.5)
                if r.ok:
                    return {"port": p}
            except Exception:
                pass
    return None

def _search(q: str, limit: int) -> List[Dict[str, Any]]:
    if memory and hasattr(memory, "search"):
        try:
            return memory.search(q, limit) or []
        except Exception:
            return []
    return []

@router.post("/ask")
def ask(inp: AskIn) -> Dict[str, Any]:
    t0 = time.time()
    raw = _search(inp.query, inp.top_k*3)
    # فلترة حسب الفئة والأهمية + إزالة التكرار
    seen = set()
    filtered = []
    for m in raw:
        if inp.categories and m.get("category") not in inp.categories: 
            continue
        if int(m.get("importance",1)) < inp.min_importance: 
            continue
        key = (m.get("user_input","")[:64], m.get("ai_response","")[:64])
        if key in seen: 
            continue
        seen.add(key)
        filtered.append(m)
        if len(filtered) >= inp.top_k:
            break

    # بناء سياق مختصر
    ctx = "\n".join(
        f"- [{m.get('category','general')}] Q: {m.get('user_input','')}\n  A: {m.get('ai_response','')}"
        for m in filtered
    )

    # تمرير للباك-إند القائم (gateway/qa/api) إن وجد
    backend = _detect_backend()
    answer = None; used = None
    if backend:
        used = backend["port"]
        payload = {"query": inp.query, "context": ctx}
        for path in ("/ask","/qa","/complete"):
            try:
                r = requests.post(f"http://127.0.0.1:{used}{path}", json=payload, timeout=6)
                if r.ok:
                    j = r.json() if "application/json" in r.headers.get("content-type","") else {"text": r.text}
                    answer = j.get("answer") or j.get("text") or j
                    break
            except Exception:
                continue

    # تعلم تلقائي إذا توفر جواب
    if memory and inp.learn and answer:
        try:
            memory.learn(user_input=inp.query, ai_response=str(answer), category="ask", importance=2)
        except Exception:
            pass

    return {
        "status": "ok",
        "latency_ms": int((time.time()-t0)*1000),
        "used_port": used,
        "context_items": len(filtered),
        "answer": answer,
        "context": filtered
    }

@router.post("/learn")
def learn(item: Dict[str, Any]) -> Dict[str, Any]:
    if not memory or not hasattr(memory, "learn"):
        raise HTTPException(500, "memory not available")
    rid = memory.learn(
        user_input=item.get("user_input",""),
        ai_response=item.get("ai_response",""),
        category=item.get("category","general"),
        importance=int(item.get("importance",1)),
    )
    return {"status":"ok","memory_id":rid}

@router.get("/search")
def search(q: str, limit: int = 20) -> Dict[str, Any]:
    return {"status":"ok","results": _search(q, limit)}

@router.get("/stats")
def stats() -> Dict[str, Any]:
    if memory and hasattr(memory, "stats"):
        try:
            return {"status":"ok","stats": memory.stats()}
        except Exception:
            pass
    return {"status":"ok","stats":{}}
