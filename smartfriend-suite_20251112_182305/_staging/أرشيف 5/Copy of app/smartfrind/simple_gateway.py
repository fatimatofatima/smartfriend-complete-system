from fastapi import FastAPI

app = FastAPI(
    title="SmartFrind Gateway",
    description="Gateway Service - Simple & Reliable",
    version="2.0.0"
)

@app.get("/health")
@app.get("/compat/health")
async def health_check():
    return {
        "status": "healthy", 
        "service": "gateway",
        "port": 8210,
        "version": "2.0.0"
    }

@app.get("/")
async def root():
    return {"message": "SmartFrind Gateway Service"}

@app.get("/compat/version")
async def version():
    return {"version": "5.0-compat", "mode": "gateway"}

@app.api_route("/compat/{path:path}", methods=["GET", "POST", "PUT", "DELETE", "PATCH", "OPTIONS"])
async def compat_proxy(path: str):
    return {
        "status": "proxy",
        "path": path,
        "service": "gateway",
        "message": "Request routed through gateway"
    }
