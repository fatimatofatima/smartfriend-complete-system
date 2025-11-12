from fastapi import FastAPI, Request, Response
import httpx, os

CORE_URL = os.getenv("SF_CORE_URL", "http://127.0.0.1:8213")
app = FastAPI(title="SmartFrind Gateway", version="2.0.0")

@app.get("/health")
@app.get("/compat/health")
async def health():
    try:
        async with httpx.AsyncClient(timeout=5.0) as cli:
            r = await cli.get(f"{CORE_URL}/health")
            if r.status_code == 200:
                return {"status":"healthy","service":"gateway","core":"ok"}
    except Exception:
        pass
    return {"status":"healthy","service":"gateway","core":"unknown"}

@app.get("/")
async def root():
    return {"message":"SmartFrind Gateway"}

@app.api_route("/compat/{path:path}", methods=["GET","POST","PUT","DELETE","PATCH","OPTIONS"])
async def proxy(path: str, request: Request):
    url = f"{CORE_URL}/{path}"
    method = request.method
    headers = dict(request.headers)
    body = await request.body()
    async with httpx.AsyncClient(timeout=30.0) as cli:
        resp = await cli.request(method, url, content=body, headers=headers)
    return Response(content=resp.content, status_code=resp.status_code, headers=resp.headers)
