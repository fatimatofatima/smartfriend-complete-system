# -*- coding: utf-8 -*-
import os, textwrap
from typing import List, Optional, Dict, Any
from fastapi import FastAPI, Query, HTTPException
from pydantic import BaseModel, Field

from .memory_v31 import store

# محاولة استخدام مزوّد LLM القائم إن وُجد
try:
    from .llm import provider as llm_provider  # يجب أن يعرّف chat()/get_stats()
except Exception:
    class _DummyLLM:
        def get_stats(self) -> Dict[str, Any]:
            return {"provider":"dummy","status":"ok"}
        def chat(self, prompt: str, temperature: float = 0.2) -> str:
            return "DUMMY:\n" + prompt[:2000]
    llm_provider = _DummyLLM()

app = FastAPI(title="SmartFrind API v3.1", version="3.1", docs_url=None, redoc_url=None)

# ======== نماذج الإدخال/الإخراج ========
class MemoryIn(BaseModel):
    user_id: str = Field(..., min_length=1)
    memory_type: str = Field(..., min_length=1)   # note/fact/task/…
    content: str = Field(..., min_length=1)
    importance: int = 0
    tags: List[str] = []

class MemoryOut(BaseModel):
    id: int
    hash: str
    timestamp: int

class AskIn(BaseModel):
    user_id: str = "admin"
    prompt: str
    use_memory: bool = True
    top_k: int = 8
    temperature: float = 0.2
    query: Optional[str] = None   # إن أردت نص بحث مختلف عن prompt

class AskOut(BaseModel):
    answer: str
    used_memories: List[Dict[str, Any]] = []
    stats: Dict[str, Any] = {}

# ======== أدوات داخلية ========
def get_user_stats(user_id: str) -> Dict[str, Any]:
    return store.get_user_stats(user_id)

def _compose_context(mems: List[Dict[str, Any]]) -> str:
    lines = []
    for m in mems:
        tag_str = ""
        try:
            # tags مخزنة كسلسلة JSON
            import json
            t = json.loads(m.get("tags") or "[]")
            if isinstance(t, list) and t: tag_str = f" [tags: {','.join(t)}]"
        except Exception:
            pass
        content = (m.get("content") or "").strip().replace("\n"," ")
        lines.append(f"- {content}{tag_str}")
    return "\n".join(lines)

def _final_prompt(user_prompt: str, mem_context: str) -> str:
    sys = (
        "أنت مساعد برمجي احترافي. أجب بالعربية باختصار، وبمصطلحات أعمال، وبدون حشو. "
        "إن وُجد سياق ذاكرة، استخدمه بدقة دون اختلاق."
    )
    return textwrap.dedent(f"""
    [SYSTEM]
    {sys}

    [MEMORY CONTEXT]
    {mem_context if mem_context else "(لا سياق)"}

    [USER PROMPT]
    {user_prompt}
    """).strip()

# ======== المسارات ========
@app.get("/health")
def health():
    return {
        "status":"healthy",
        "version":"3.1",
        "components":{
            "api":"ok",
            "memory":"ok",
            "llm": ("ok" if llm_provider else "na")
        }
    }

@app.get("/")
def root():
    return {"name":"SmartFrind","version":"3.1","endpoints":["/health","/memory","/user/{user_id}/memories","/ask","/llm/stats"]}

# --- الذاكرة ---
@app.post("/memory", response_model=MemoryOut)
def post_memory(mem: MemoryIn):
    try:
        res = store.write(mem.user_id, mem.memory_type, mem.content, mem.importance, mem.tags)
        return res
    except Exception as e:
        raise HTTPException(500, f"db_error: {e}")

@app.get("/user/{user_id}/memories")
def get_memories(user_id: str,
                 q: Optional[str] = Query(None, description="نص بحث FTS5 (اختياري)"),
                 limit: int = Query(20, ge=1, le=100)):
    try:
        rows = store.search(user_id, q, limit)
        return rows
    except Exception as e:
        raise HTTPException(500, f"db_error: {e}")

# --- توافق رجعي لمسارات قديمة ---
@app.post("/memory/write", response_model=MemoryOut)
def compat_write(mem: MemoryIn):
    return post_memory(mem)

@app.post("/memory/recall")
def compat_recall(user_id: str, q: Optional[str] = None, limit: int = 20):
    return get_memories(user_id=user_id, q=q, limit=limit)

@app.post("/vector/build")
@app.get("/vector/build")
def compat_reindex():
    try:
        store.reindex()
        return {"status":"ok","op":"reindex"}
    except Exception as e:
        raise HTTPException(500, f"db_error: {e}")

# --- LLM ---
@app.get("/llm/stats")
def llm_stats():
    try:
        return getattr(llm_provider, "get_stats", lambda: {"provider":"unknown"})()
    except Exception:
        return {"provider":"unknown"}

@app.get("/llm/providers")
def llm_providers():
    return [{"name":"default","status":"ok"}]

@app.get("/llm/cache")
def llm_cache():
    return {}

# --- ASK (مع RAG مبسط على الذاكرة) ---
@app.post("/ask", response_model=AskOut)
def ask(body: AskIn):
    q = body.query or body.prompt
    mems = store.search(body.user_id, q, body.top_k) if body.use_memory else []
    context = _compose_context(mems)
    prompt = _final_prompt(body.prompt, context)
    try:
        if hasattr(llm_provider, "chat"):
            ans = llm_provider.chat(prompt, temperature=body.temperature)
        elif hasattr(llm_provider, "generate"):
            ans = llm_provider.generate(prompt, temperature=body.temperature)
        else:
            ans = "N/A"
    except Exception as e:
        # fallback: لا نفشل الرد؛ نرجع السياق المجمّع
        ans = f"(fallback)\n{prompt[:2000]}"
    return AskOut(answer=ans, used_memories=mems, stats={"user":get_user_stats(body.user_id)})
