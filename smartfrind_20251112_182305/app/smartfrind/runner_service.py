import os
from fastapi import FastAPI
from pydantic import BaseModel, Field
from .logging_conf import setup_logging
from .sandbox import run_code
setup_logging()
app = FastAPI(title="SmartFrind Runner", version="1.0")
class RunRequest(BaseModel):
    code: str = Field(..., description="Python code to execute")
    timeout: float = Field(10.0, ge=0.5, le=60)
    max_mem_mb: int = Field(256, ge=64, le=1024)
@app.get("/health")
def health(): return {"ok": True}
@app.post("/run")
def run(req: RunRequest): return run_code(req.code, timeout=req.timeout, max_mem_mb=req.max_mem_mb)
if __name__ == "__main__":
    import uvicorn
    host = os.getenv("APP_HOST","0.0.0.0")
    port = int(os.getenv("RUNNER_PORT","8001"))
    uvicorn.run("smartfrind.runner_service:app", host=host, port=port, reload=False, workers=1)
