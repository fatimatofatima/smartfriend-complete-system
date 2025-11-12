from fastapi import FastAPI

app = FastAPI(title="SmartFrind Advanced Gateway", version="1.0")

@app.get("/")
async def root():
    return {"message": "SmartFrind Advanced Gateway", "status": "active"}

@app.get("/health")
async def health():
    return {"status": "healthy", "service": "advanced_gateway"}

@app.get("/status")
async def status():
    return {
        "service": "advanced_gateway", 
        "status": "running",
        "version": "1.0"
    }

if __name__ == "__main__":
    import uvicorn
    uvicorn.run(app, host="127.0.0.1", port=8212)
