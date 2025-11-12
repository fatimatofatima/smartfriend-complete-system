from .aware_routes import router as aware_router
from fastapi import FastAPI
from pydantic import BaseModel
from typing import List, Dict, Any
from .db import connect, size_mb, scalar, incr_metric
from .retrieve import retrieve
from .llm import llm_answer
from .ingest import insert_knowledge
from .exec_agent import exec_decide
from .importer import import_csvs
from . import router as cmd_router
from .mems import add_memory, find_memories
from .learn import run_canon_learn

app = FastAPI(title="SmartFrind API", version="v4.2")
app.include_router(aware_router, prefix="/v2")


from .aware_routes import router as _aware_router
app.include_router(_aware_router)
class AskIn(BaseModel):
    user_id: str = "user"
    question: str

class IngestIn(BaseModel):
    title: str
    text: str
    category: str = "General"
    tags: str = ""
    source_link: str

class ExecIn(BaseModel):
    user_id: str
    command: str

class ImportIn(BaseModel):
    paths: List[str]

class ResolveIn(BaseModel):
    text: str

class MemAddIn(BaseModel):
    user_id: str
    mem_type: str
    content: str
    importance: float = 0.5

@app.get("/health")
def health():
    kb = scalar("SELECT COUNT(*) FROM knowledge_base") or 0
    it = scalar("SELECT COUNT(*) FROM interactions") or 0
    return {"status":"ok","ready":True,"db_size_mb":round(size_mb(),2),"kb_items":kb,"interactions":it,"version":"v4.2"}

@app.get("/status")
def status():
    con=connect()
    try:
        return {
            "kb": con.execute("SELECT COUNT(*) c FROM knowledge_base WHERE deleted_at IS NULL").fetchone()["c"],
            "today_ingested": con.execute("SELECT COUNT(*) c FROM knowledge_base WHERE date_learned >= date('now')").fetchone()["c"],
            "interactions_24h": con.execute("SELECT COUNT(*) c FROM interactions WHERE timestamp > datetime('now','-1 day')").fetchone()["c"],
        }
    finally: con.close()

@app.post("/ask")
def api_ask(inp: AskIn):
    ctx = retrieve(inp.question, top_k=5)
    ans = llm_answer(inp.question, ctx)
    cites=[{"i":i+1,"src":c["src"]} for i,c in enumerate(ctx)]
    con=connect()
    try:
        con.execute("""INSERT INTO interactions(session_id,user_id,user_input,ai_response,intent_type,latency_ms,error_code)
                       VALUES(?,?,?,?,?,?,?)""",("auto",inp.user_id,inp.question,ans,"QUERY_RETRIEVE",0,None))
        con.commit()
        incr_metric("total_interactions")
    finally: con.close()
    return {"answer": ans, "citations": cites}

@app.post("/ingest")
def api_ingest(inp: IngestIn):
    return insert_knowledge(inp.title, inp.text, inp.category, inp.tags, inp.source_link)

@app.post("/exec")
def api_exec(inp: ExecIn):
    return exec_decide(inp.user_id, inp.command)

@app.post("/import/csv")
def api_import_csv(inp: ImportIn):
    return import_csvs(inp.paths)

# Router
@app.get("/router/commands")
def list_commands(q: str = ""):
    return {"items": cmd_router.commands(q)}

@app.get("/router/endpoints")
def list_endpoints(q: str = ""):
    return {"items": cmd_router.endpoints(q)}

@app.post("/router/resolve")
def resolve(inp: ResolveIn):
    return cmd_router.resolve(inp.text)

# KB helpers
@app.get("/kb/search")
def kb_search(q: str, k: int = 8):
    return {"items": retrieve(q, top_k=k)}

@app.post("/kb/upsert")
def kb_upsert(inp: IngestIn):
    return insert_knowledge(inp.title, inp.text, inp.category, inp.tags, inp.source_link)

# Memory
@app.post("/mem/add")
def mem_add(inp: MemAddIn):
    return add_memory(inp.user_id, inp.mem_type, inp.content, inp.importance)

@app.get("/mem/find")
def mem_find(user_id: str, q: str = "", limit: int = 20):
    return {"items": find_memories(user_id, q, limit)}

# Canon learn
@app.post("/learn/canon")
def learn_canon():
    return run_canon_learn(limit_each=2)

# === دمج الذاكرة الواعية من الأرشيف 5 ===
from memory_aware import memory as aware_memory

@app.post("/v2/learn")
def learn_v2(item: dict):
    """إصدار محسن من التعلم مع الذاكرة الواعية"""
    memory_id = aware_memory.learn(
        user_input=item.get("user_input", ""),
        ai_response=item.get("ai_response", ""),
        category=item.get("category", "general"),
        importance=item.get("importance", 1)
    )
    return {"status": "success", "memory_id": memory_id, "version": "aware-v2"}

@app.get("/v2/search")
def search_v2(q: str, limit: int = 20):
    """بحث محسن مع الذاكرة الواعية"""
    results = aware_memory.search(q, limit)
    return {"status": "success", "query": q, "results": results, "version": "aware-v2"}

# === تحسينات الأمان من الأرشيف 5 ===
from fastapi import Request
import time

REQUEST_COUNTER = 0

@app.middleware("http")
async def enhanced_security_middleware(request: Request, call_next):
    global REQUEST_COUNTER
    REQUEST_COUNTER += 1
    
    # تحقق من API key للطلبات الخارجية
    client_host = request.client.host if request.client else "unknown"
    if client_host not in ["127.0.0.1", "::1"]:
        api_key = request.headers.get("X-API-Key")
        expected_key = os.getenv("SMARTFRIND_API_KEY")
        if expected_key and api_key != expected_key:
            return JSONResponse(
                status_code=401,
                content={"error": "Invalid API key"}
            )
    
    # توقيت الأداء
    start_time = time.time()
    response = await call_next(request)
    process_time = time.time() - start_time
    
    response.headers["X-Process-Time"] = str(process_time)
    response.headers["X-Request-ID"] = str(REQUEST_COUNTER)
    
    return response

# ====== AWARE_INJECT_START ======
try:
    from .aware_router import router as _aware_router
    # اسم التطبيق يُفترض "app" وهو نمطنا في ملفات API
    app.include_router(_aware_router, prefix="/v2", tags=["aware"])
except Exception as _e:
    # لا نفشل تشغيل الخدمة لو تعذر التحميل
    import warnings; warnings.warn(f"AWARE inject skipped: {_e}")
# ====== AWARE_INJECT_END ======
