#!/usr/bin/env python3
from fastapi import FastAPI, HTTPException, Query
from pydantic import BaseModel
from typing import Optional, List
from datetime import datetime
import sqlite3, json, os

DB_PATH = os.environ.get("SF_DB_PATH", "/opt/smartfriend-suite/data/smartfriend_unified.db")

def db():
    c = sqlite3.connect(DB_PATH, timeout=10, isolation_level=None)
    c.row_factory = sqlite3.Row
    return c

app = FastAPI(title="SmartFriend Memory API", version="1.2")

class DeleteReq(BaseModel):
    id: int

@app.get("/health")
def health():
    try:
        c = db()
        try:
            total = c.execute("SELECT COUNT(1) FROM memories").fetchone()[0]
        except Exception:
            total = 0
        return {"status":"healthy","identity_configured":True,"memory_items":int(total),"timestamp":datetime.utcnow().isoformat()}
    except Exception as e:
        return {"status":"down","error":str(e)}

@app.get("/whoami")
def whoami():
    # نحاول قراءة تعريف الهوية. إن لم توجد جداول نرجع افتراضات آمنة.
    out = {"name":"SmartFriend","version":"2.0","capabilities":["memory","search","vision","reasoning"],
           "description":"AI assistant with unified memory and identity"}
    try:
        c = db()
        row = c.execute("SELECT name,version,capabilities,description FROM system_identity WHERE id=1").fetchone()
        if row:
            out["name"] = row["name"] or out["name"]
            out["version"] = row["version"] or out["version"]
            try:
                out["capabilities"] = json.loads(row["capabilities"]) if row["capabilities"] else out["capabilities"]
            except Exception:
                pass
            out["description"] = row["description"] or out["description"]
    except Exception:
        pass
    out["system_health"] = {"status":"healthy","memory_items":health().get("memory_items",0),
                            "unique_users":0,"timestamp":datetime.utcnow().isoformat()}
    return out

@app.get("/stats")
def stats():
    try:
        c = db()
        total = c.execute("SELECT COUNT(1) FROM memories").fetchone()[0]
        try:
            unique_users = c.execute("SELECT COUNT(DISTINCT user_id) FROM memories").fetchone()[0]
        except Exception:
            unique_users = 0
        by_type = {}
        try:
            for t, cnt in c.execute("SELECT type, COUNT(1) FROM memories GROUP BY type"):
                by_type[t or "unknown"] = cnt
        except Exception:
            pass
        return {"total_memories":int(total),"unique_users":int(unique_users),"by_type":by_type,"ts":datetime.utcnow().isoformat()}
    except Exception as e:
        raise HTTPException(status_code=500, detail=str(e))

@app.get("/memory/search")
def memory_search(q: str = Query(..., min_length=1), limit: int = 50):
    try:
        c = db()
        try:
            rows = c.execute("SELECT id, user_id, type, content, ts FROM memories WHERE content LIKE ? ORDER BY ts DESC LIMIT ?",
                             (f"%{q}%", int(limit))).fetchall()
        except Exception:
            rows = []
        return {"user_id":"search","count":len(rows),
                "memories":[dict(r) for r in rows]}
    except Exception as e:
        raise HTTPException(status_code=500, detail=str(e))

@app.post("/memory/delete")
def memory_delete(req: DeleteReq):
    try:
        c = db()
        cur = c.execute("DELETE FROM memories WHERE id=?", (req.id,))
        return {"deleted":cur.rowcount}
    except Exception as e:
        raise HTTPException(status_code=500, detail=str(e))

if __name__ == "__main__":
    import uvicorn
    uvicorn.run("memory_api:app", host="0.0.0.0", port=8214)
