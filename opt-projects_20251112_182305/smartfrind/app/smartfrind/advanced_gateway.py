#!/usr/bin/env python3
# -*- coding: utf-8 -*-
from fastapi import FastAPI, Request
from pydantic import BaseModel
from typing import List, Dict
from .simple_memory import simple_memory

APP_VER = "8.0-advanced-min-nokey"
app = FastAPI(title="SmartFrind Advanced", version=APP_VER, docs_url="/v2/docs", redoc_url=None)

class LearnReq(BaseModel):
    user_input: str
    ai_response: str = ""
    category: str = "general"
    importance: int = 1

@app.get("/v2/ping")
def v2_ping(): return {"status":"ok","version":APP_VER}

@app.get("/v2/health")
def v2_health():
    st = simple_memory.stats()
    return {"status":"healthy","version":APP_VER,"memory":st}

@app.post("/v2/learn")
def v2_learn(body: LearnReq):
    rid = simple_memory.learn(body.user_input, body.ai_response, body.category, body.importance)
    return {"status":"ok","id":rid}

@app.get("/v2/recall")
def v2_recall(limit: int = 10, min_importance: int = 1):
    rows = simple_memory.recall(limit=limit, min_importance=min_importance)
    return {"status":"ok","items":rows}

@app.get("/v2/search")
def v2_search(q: str, limit: int = 10):
    rows = simple_memory.search(q=q, limit=limit)
    seen=set(); out=[]
    for r in rows:
        k=(r.get("user_input","")[:64], r.get("ai_response","")[:64])
        if k in seen: continue
        seen.add(k); out.append(r)
    return {"status":"ok","items":out}
