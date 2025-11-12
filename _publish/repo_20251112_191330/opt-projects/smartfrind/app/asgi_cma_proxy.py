# -*- coding: utf-8 -*-
import os, requests, anyio
from fastapi import APIRouter, Request, Response
from starlette.responses import JSONResponse

# استورد تطبيقك الأصلي ثم أضف الراوتر
from smartfrind.api import app as app  # لا تعديل في كودك الأصلي

CMA_BASE = os.getenv("CMA_BASE", "http://127.0.0.1:8321").rstrip("/")
router = APIRouter(prefix="/cma", tags=["cma-proxy"])
HOP = {"connection","keep-alive","proxy-authenticate","proxy-authorization","te","trailers","transfer-encoding","upgrade"}

async def _forward(req: Request, subpath: str) -> Response:
    if req.headers.get("x-use-cma","0") != "1":
        return JSONResponse({"error":"missing X-Use-CMA: 1"}, status_code=403)
    target = f"{CMA_BASE}/{subpath}".rstrip("/")
    q = str(req.query_params) or ""
    if q: target += "?" + q

    fwd_headers = {k:v for k,v in req.headers.items() if k.lower() not in HOP and k.lower()!="host"}
    body = await req.body()
    def _do():
        return requests.request(req.method, target, headers=fwd_headers, data=body, timeout=120)
    resp = await anyio.to_thread.run_sync(_do)

    out_headers = {}
    for k,v in resp.headers.items():
        if k.lower() in ("content-type","set-cookie","content-length","cache-control"):
            out_headers[k]=v
    return Response(content=resp.content, status_code=resp.status_code, headers=out_headers)

@router.api_route("/{subpath:path}", methods=["GET","POST","PUT","PATCH","DELETE","OPTIONS"])
async def proxy_all(subpath: str, request: Request):
    return await _forward(request, subpath)

@app.get("/cma/health")
async def cma_health():
    try:
        r = requests.get(f"{CMA_BASE}/health", timeout=5)
        return {"proxy":"ok","cma":r.json()}
    except Exception as e:
        return JSONResponse({"proxy":"ok","cma_error":str(e)}, status_code=502)

# اربط الراوتر
app.include_router(router)
