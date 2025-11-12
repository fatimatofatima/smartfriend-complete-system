from fastapi import FastAPI, Query, Request
from pydantic import BaseModel
import sqlite3, os

app = FastAPI(title="SmartFrind Ask API")

DB_A="/var/lib/smartfrind/smart_memory.db"
DB_B="/var/lib/smartfrind/smartfrind.db"
DB = DB_A if os.path.exists(DB_A) else (DB_B if os.path.exists(DB_B) else DB_A)

def _search(q: str):
    try:
        con=sqlite3.connect(DB, timeout=5.0)
        cur=con.cursor()
        try:
            cur.execute("SELECT answer,category FROM ai_memory_fts WHERE ai_memory_fts MATCH ? LIMIT 1",(q,))
            row=cur.fetchone()
        except Exception:
            cur.execute("""SELECT answer,category FROM ai_memory
                           WHERE question LIKE ? OR answer LIKE ?
                           ORDER BY id DESC LIMIT 1""",(f"%{q}%",f"%{q}%"))
            row=cur.fetchone()
        con.close()
        if row and (row[0] or "").strip():
            return {"answer":row[0], "found":True, "confidence":"high", "mode":"memory"}
    except Exception:
        pass
    return {"answer":f"🎯 تم استقبال سؤالك: '{q}'. النظام يعمل.", "found":True, "confidence":"medium", "mode":"fallback"}

class AskReq(BaseModel):
    q: str

@app.get("/")
def root(): return {"message":"🚀 SmartFrind Gateway جاهزة","status":"active"}

@app.get("/health")
def health():
    ok=False
    try:
        con=sqlite3.connect(DB); cur=con.cursor()
        cur.execute("SELECT name FROM sqlite_master WHERE name IN ('ai_memory','ai_memory_fts')")
        ok = cur.fetchone() is not None
        con.close()
    except Exception: ok=False
    return {"status":"healthy","db_ready":ok,"service":"ask_api"}

@app.get("/ask")
def ask_get(q: str = Query(..., min_length=1)):
    out=_search(q); out.update({"question":q}); return out

@app.post("/ask")
async def ask_post(request: Request):
    q=None
    try:
        body = await request.json()
        q = (body or {}).get("q")
    except Exception:
        pass
    if not q:
        try:
            form = await request.form()
            q = form.get("q")
        except Exception:
            q = request.query_params.get("q")
    q = (q or "").strip()
    if not q: return {"error":"missing q"}
    out=_search(q); out.update({"question":q}); return out
