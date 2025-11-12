#!/usr/bin/env python3
import argparse
from fastapi import FastAPI, HTTPException
import httpx

app = FastAPI(title="SmartFrind Gateway")

# إعدادات ال upstream
UPSTREAM_URL = "http://127.0.0.1:8220"

@app.get("/")
async def root():
    return {"message": "SmartFrind Gateway", "status": "active"}

@app.get("/health")
async def health():
    try:
        async with httpx.AsyncClient() as client:
            response = await client.get(f"{UPSTREAM_URL}/health", timeout=5.0)
            return {
                "status": "healthy",
                "service": "gateway",
                "upstream_status": response.status_code
            }
    except Exception as e:
        raise HTTPException(status_code=503, detail=f"Upstream unreachable: {e}")

@app.get("/status")
async def status():
    return {
        "service": "gateway",
        "status": "running",
        "upstream": UPSTREAM_URL,
        "version": "1.0.0"
    }

if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--host", default="127.0.0.1")
    parser.add_argument("--port", type=int, default=8213)
    parser.add_argument("--upstream", default="http://127.0.0.1:8220")
    args = parser.parse_args()
    
    UPSTREAM_URL = args.upstream
    
    import uvicorn
    uvicorn.run(app, host=args.host, port=args.port)
