from fastapi import FastAPI, Query, Request
from fastapi.middleware.cors import CORSMiddleware
from pydantic import BaseModel
import sqlite3, requests, os

APP_DB = "/var/lib/smartfrind/smart_memory.db"
OLLAMA_URL = os.environ.get("OLLAMA_URL", "http://127.0.0.1:11434/api/generate")
OLLAMA_MODEL = os.environ.get("OLLAMA_MODEL", "llama3:8b")

app = FastAPI(title="SmartFrind Ask API v2")
app.add_middleware(CORSMiddleware, allow_origins=["*"], allow_methods=["*"], allow_headers=["*"])

def db(): return sqlite3.connect(APP_DB, timeout=10)

def ensure_schema():
    con = db(); c = con.cursor()
    c.execute("""CREATE TABLE IF NOT EXISTS ai_memory(
        id INTEGER PRIMARY KEY,
        source TEXT,                 -- ملف/رابط
        section TEXT,                -- قسم/عنوان
        question TEXT,
        answer TEXT,
        category TEXT,
        quality REAL DEFAULT 0.75
    )""")
    c.execute("""CREATE VIRTUAL TABLE IF NOT EXISTS ai_memory_fts
                 USING fts5(question, answer, content='ai_memory', content_rowid='id')""")
    con.commit(); con.close()

def search_memory(q: str):
    ensure_schema()
    con = db(); c = con.cursor()
    c.execute("""SELECT m.id,m.answer,m.category,m.quality,m.source,m.section
                 FROM ai_memory_fts f
                 JOIN ai_memory m ON m.id=f.rowid
                 WHERE ai_memory_fts MATCH ?
                 ORDER BY rank LIMIT 1""", (q,))
    row = c.fetchone()
    if not row:
        c.execute("""SELECT id,answer,category,quality,source,section
                     FROM ai_memory
                     WHERE question LIKE ? OR answer LIKE ?
                     ORDER BY quality DESC LIMIT 1""", (f"%{q}%", f"%{q}%"))
        row = c.fetchone()
    con.close()
    if not row: return None
    doc_id, ans, cat, qual, src, sec = row
    return {"answer": ans, "category": cat or "memory", "confidence": float(qual or 0.6),
            "doc_id": int(doc_id), "source": src or "", "section": sec or ""}

def ask_ollama(q: str) -> str:
    try:
        r = requests.post(OLLAMA_URL, json={
            "model": OLLAMA_MODEL,
            "prompt": f"أجب بالعربية باختصار واضح وبنقاط مرتبة عن: {q}",
            "stream": False, "temperature": 0.2
        }, timeout=25)
        r.raise_for_status()
        return (r.json().get("response") or "").strip() or "لا أملك إجابة الآن."
    except Exception:
        return "الخدمة اللغوية غير متاحة حالياً."

def build_answer(q: str):
    mem = search_memory(q)
    if mem and mem["confidence"] >= 0.72:
        return {"mode":"memory", "question": q, **mem, "found": True}
    return {"mode":"llm", "question": q, "answer": ask_ollama(q),
            "found": True, "confidence": 0.65}

class AskBody(BaseModel):
    q: str

@app.get("/")           ;   @app.get("/health")
def root_health():      return {"status":"healthy","service":"ask_api_v2"}

@app.get("/stats")
def stats():
    con=db(); c=con.cursor(); c.execute("SELECT COUNT(*) FROM ai_memory"); n=c.fetchone()[0]; con.close()
    return {"total_entries": n}

@app.get("/ask")
def ask_get(q: str = Query(..., min_length=1)): return build_answer(q)

@app.post("/ask")
async def ask_post(request: Request):
    q=None
    try:
        data=await request.json()
        if isinstance(data,dict): q=data.get("q")
    except Exception: pass
    if not q:
        try:
            form=await request.form(); q=form.get("q")
        except Exception: pass
    if not q: q=request.query_params.get("q")
    if not q: return {"error":"missing q"}
    return build_answer(q)
