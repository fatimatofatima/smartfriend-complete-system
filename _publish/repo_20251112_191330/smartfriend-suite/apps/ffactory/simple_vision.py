#!/usr/bin/env python3
from fastapi import FastAPI
import uvicorn

app = FastAPI(title="FFactory Vision API")

@app.get("/health")
def health():
    return {
        "status": "healthy", 
        "message": "FFactory API is running",
        "version": "1.0.0"
    }

@app.get("/")
def root():
    return {"message": "FFactory Vision API"}

if __name__ == "__main__":
    print("🚀 بدء تشغيل FFactory API على منفذ 8210...")
    uvicorn.run(app, host="127.0.0.1", port=8210, log_level="info")
