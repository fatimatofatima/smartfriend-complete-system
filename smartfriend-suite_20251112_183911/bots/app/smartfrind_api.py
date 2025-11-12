from typing import Any, List, Dict
import os, sqlite3
from datetime import datetime
from fastapi import FastAPI
from fastapi.responses import JSONResponse

APP_ENV=os.getenv("APP_ENV","production")
DB_PATH=os.getenv("DB_PATH","/var/lib/smartfrind/smartfrind.db")
app=FastAPI(title="SmartFrind API",version="1.0")

def init_db():
  os.makedirs(os.path.dirname(DB_PATH), exist_ok=True)
  con=sqlite3.connect(DB_PATH)
  con.executescript("""PRAGMA journal_mode=WAL;
    CREATE TABLE IF NOT EXISTS system_logs(id INTEGER PRIMARY KEY, level TEXT, message TEXT, ts DATETIME DEFAULT CURRENT_TIMESTAMP);
  """); con.commit(); con.close()

@app.get("/") 
def root(): return {"status":"ok","env":APP_ENV,"time":datetime.now().isoformat()}

@app.get("/health")
def health():
  try: init_db(); return {"ok":True,"db":os.path.exists(DB_PATH)}
  except Exception as e: return JSONResponse(status_code=500, content={"ok":False,"error":str(e)})

# إضافة استيرادات الـ Typing في الأعلى (تحل مشكلة Any)
from typing import Dict, List, Any, Optional

# === hotfix: /ask endpoint (if missing) ===
try:
    from fastapi import FastAPI
    from pydantic import BaseModel
except Exception:
    raise SystemExit("FastAPI/Pydantic غير مثبتين")

if 'app' not in globals():
    app = FastAPI(title="SmartFrind API")

class AskIn(BaseModel):
    question: str

@app.post("/ask")
def ask(payload: AskIn):
    # رد بسيط حالياً — بس يشيل 404
    q = payload.question.strip()
    return {"ok": True, "answer": f"سؤالك: {q}", "source": "hotfix"}
