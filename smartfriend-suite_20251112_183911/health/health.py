from fastapi import FastAPI

app = FastAPI(title="SmartFriend Health Gate")

@app.get("/")
async def root():
    return {"message": "SmartFriend Health Gate", "status": "active"}

@app.get("/health")
async def health():
    return {"status": "healthy", "service": "health_gate"}

@app.get("/status")
async def status():
    return {
        "service": "health_gate",
        "status": "running",
        "version": "1.0.0"
    }

if __name__ == "__main__":
    import uvicorn
    import os
    host = os.getenv("HOST", "127.0.0.1")
    port = int(os.getenv("PORT", "8210"))
    uvicorn.run(app, host=host, port=port)
