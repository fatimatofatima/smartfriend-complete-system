from fastapi import FastAPI
from pydantic import BaseModel
import subprocess, tempfile, os, json

app = FastAPI(title="SmartFrind Runner", version="1.0")

class CodeReq(BaseModel):
    code: str

@app.get("/health")
def health(): return {"ok": True}

@app.post("/run")
def run(req: CodeReq):
    code=req.code
    with tempfile.NamedTemporaryFile("w",suffix=".py",delete=False) as f:
        f.write(code); path=f.name
    try:
        p=subprocess.run(["/usr/bin/env","python3",path], capture_output=True, text=True, timeout=5)
        return {"stdout":p.stdout, "stderr":p.stderr, "returncode":p.returncode}
    except subprocess.TimeoutExpired:
        return {"stdout":"","stderr":"timeout","returncode":124}
    finally:
        try: os.unlink(path)
        except: pass
