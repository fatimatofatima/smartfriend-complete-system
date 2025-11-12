#!/usr/bin/env python3
from fastapi import FastAPI
from datetime import datetime

app = FastAPI(title="FFactory API", version="1.0")

@app.get("/")
def root():
    return {"service": "FFactory", "status": "active", "port": 8210}

@app.get("/health")
def health():
    return {"status": "healthy", "service": "ffactory", "timestamp": datetime.now().isoformat()}

@app.get("/info")
def info():
    return {"name": "FFactory", "version": "1.0", "description": "Simple factory service"}

if __name__ == "__main__":
    import uvicorn
    uvicorn.run(app, host="127.0.0.1", port=8210, log_level="info", workers=1)
