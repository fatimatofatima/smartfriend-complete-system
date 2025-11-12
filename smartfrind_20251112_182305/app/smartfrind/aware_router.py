# -*- coding: utf-8 -*-
from fastapi import APIRouter, Query
from pydantic import BaseModel
from .memory_aware import memory

router = APIRouter()

class LearnItem(BaseModel):
    user_input: str
    ai_response: str = ""
    category: str = "general"
    importance: int = 1
    user_id: str = "default"

@router.post("/learn")
def learn_v2(it: LearnItem):
    mid = memory.learn(**it.dict())
    return {"status":"success","memory_id": mid, "version":"aware-v2"}

@router.get("/search")
def search_v2(q: str = Query(""), limit: int = Query(20, ge=1, le=1000)):
    res = memory.search(q, limit)
    return {"status":"success","query":q,"results_found":len(res),"results":res,"version":"aware-v2"}

@router.get("/stats")
def stats_v2():
    return {"status":"success","stats": memory.stats(),"version":"aware-v2"}

@router.get("/health")
def health_v2():
    return {"status":"healthy", "memory_stats": memory.stats(), "version": "aware-v2"}
