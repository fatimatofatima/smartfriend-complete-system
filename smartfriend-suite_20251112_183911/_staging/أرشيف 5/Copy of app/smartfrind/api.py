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
