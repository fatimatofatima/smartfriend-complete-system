# minimal safe ASGI app
from fastapi import FastAPI
app = FastAPI(title="SF Safe")
@app.get("/ping")
async def ping(): return {"ok": True, "mode": "safe"}
@app.get("/health")
async def health(): return {"status":"ok","mode":"safe"}
