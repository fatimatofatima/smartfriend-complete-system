from fastapi import FastAPI, HTTPException
from pydantic import BaseModel
import os, time
from typing import Optional
from .memory import memory_system, add_memory, get_user_memories, get_user_context
from .llm_provider import llm_provider

app = FastAPI(title="SmartFriend AI Pro", version="3.0", docs_url="/docs", redoc_url="/redoc")

class AskRequest(BaseModel):
    question: str
    user_id: str = "anonymous"
    use_context: bool = True

class MemoryRequest(BaseModel):
    user_id: str
    content: str
    memory_type: str = "note"
    importance: int = 1
    tags: str = ""

class SearchRequest(BaseModel):
    user_id: str
    query: str
    limit: int = 10

@app.get("/")
def root():
    return {"message":"SmartFriend AI Pro","version":"3.0",
            "features":["ذاكرة دائمة","LLM متعدد","Fallback","بحث","إحصائيات"]}

@app.get("/health")
def health():
    providers = llm_provider.get_available_providers()
    return {"status":"healthy","version":"3.0","ts":time.time(),
            "components":{"api":"ok","memory":"ok","llm":f"ok ({len(providers)} providers)"}}

@app.post("/ask")
def ask(req: AskRequest):
    t0=time.time()
    q=req.question.strip(); uid=req.user_id
    if q.startswith("/remember ") or q.startswith("احفظ "):
        content=q.split(" ",1)[1].strip()
        ok=memory_system.add_memory(uid,"note",content,2)
        return {"success":ok,"answer":"✅ تم حفظ المعلومة" if ok else "❌ فشل الحفظ","processing_time":round(time.time()-t0,2)}
    if q in ("/whoami","/memory","مين انا","من أنا","ذاكرتي"):
        stats=memory_system.get_user_stats(uid)
        mems=memory_system.get_user_memories(uid,"note",10)
        ans=f"📊 إحصائياتك:\n• ذكريات: {stats.get('total_memories',0)}\n• أيام نشطة: {stats.get('active_days',0)}\n• آخر نشاط: {stats.get('last_activity','Never')}\n\n"
        ans+=("📝 آخر الذكريات:\n"+"\n".join("• "+m["content"] for m in mems[:5])) if mems else "📝 لا توجد ذكريات بعد. استخدم /remember"
        return {"success":True,"answer":ans,"processing_time":round(time.time()-t0,2)}
    if q.startswith("/search "):
        term=q.split(" ",1)[1].strip()
        res=memory_system.search_memories(uid,term,5)
        ans = f"🔍 نتائج '{term}':\n"+"\n".join("• "+r['content'] for r in res) if res else f"🔍 لا نتائج لـ '{term}'"
        return {"success":True,"answer":ans,"processing_time":round(time.time()-t0,2)}
    if q == "/stats":
        u=memory_system.get_user_stats(uid); s=llm_provider.get_stats()
        ans=(f"📈 LLM: req={s['total_requests']} success={s['success_rate_percent']}% avg={s['avg_response_time_seconds']}s "
             f"providers={','.join(s['active_providers'])}\n👤 أنت: ذكريات={u.get('total_memories',0)} أيام نشطة={u.get('active_days',0)}")
        return {"success":True,"answer":ans,"processing_time":round(time.time()-t0,2)}
    if q.startswith("/cleanup"):
        days=30
        try:
            if " " in q: days=int(q.split(" ")[1])
        except: pass
        ok=memory_system.cleanup_old_memories(uid,days)
        return {"success":ok,"answer":(f"🧹 تم تنظيف ما قبل {days} يوم" if ok else "❌ فشل التنظيف")}
    ctx = memory_system.get_user_context(uid,q) if req.use_context else ""
    memory_system.add_memory(uid,"chat","س: "+q)
    out=llm_provider.generate_response(q,ctx)
    memory_system.add_memory(uid,"chat","ج: "+out["response"])
    return {"success":True,"answer":out["response"],"provider":out["provider"],"context_used":out["context_used"],
            "processing_time":round(time.time()-t0,2)}

@app.get("/user/{user_id}/memories")
def get_memories(user_id: str, memory_type: Optional[str]=None, limit: int=20):
    mem=memory_system.get_user_memories(user_id, memory_type, limit)
    return {"user_id":user_id,"memories":mem,"total_count":len(mem)}

@app.post("/memory")
def add_mem(req: MemoryRequest):
    ok = memory_system.add_memory(req.user_id, req.memory_type, req.content, req.importance, req.tags)
    if ok: return {"success":True,"message":"تمت الإضافة"}
    raise HTTPException(500,"فشل في إضافة الذاكرة")

@app.post("/search")
def search(req: SearchRequest):
    res = memory_system.search_memories(req.user_id, req.query, req.limit)
    return {"user_id":req.user_id,"query":req.query,"results":res,"total_found":len(res)}

@app.get("/llm/stats")
def llm_stats(): return llm_provider.get_stats()

@app.get("/llm/providers")
def llm_providers():
    return {"available_providers": llm_provider.get_available_providers(), "current_provider": llm_provider.provider}

@app.delete("/llm/cache")
def clear_cache(): return llm_provider.clear_cache()
