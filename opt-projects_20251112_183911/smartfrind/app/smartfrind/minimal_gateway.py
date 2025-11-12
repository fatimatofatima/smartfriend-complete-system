from fastapi import FastAPI
app = FastAPI()

@app.get("/health")
async def health():
    return {"status": "healthy", "service": "gateway"}

@app.get("/compat/health")  
async def compat_health():
    return {"status": "healthy", "service": "gateway"}

@app.get("/")
async def root():
    return {"message": "SmartFrind Gateway"}
