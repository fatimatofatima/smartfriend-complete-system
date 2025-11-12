# -*- coding: utf-8 -*-
from fastapi import FastAPI, Request, Response
from fastapi.routing import APIRoute
import httpx, os, json

CORE=os.environ.get("SF_CORE","http://127.0.0.1:8213")
QA=os.environ.get("SF_QA","http://127.0.0.1:8212")

app=FastAPI(title="SmartFrind Gateway",version="v4.2.2")

@app.get("/health")
async def health():
    async with httpx.AsyncClient() as cl:
        try:
            h_core = (await cl.get(f"{CORE}/health", timeout=3)).json()
        except Exception:
            h_core = {"status":"down"}
        try:
            h_qa = (await cl.get(f"{QA}/health", timeout=3)).json()
        except Exception:
            h_qa = {"status":"down"}
    return {"status":"ok","gateway":"up","core":h_core,"qa":h_qa}

# Smart /ask: try CORE then fallback to QA if empty/weak
@app.post("/ask")
async def ask(req: Request):
    data = await req.json()
    async with httpx.AsyncClient() as cl:
        try:
            r = await cl.post(f"{CORE}/ask", json=data, timeout=10)
            j = r.json()
            txt = (j.get("answer") or "").strip()
            cites = j.get("citations") or []
            weak = (not txt) or ("لا تتوفر معلومة موثوقة" in txt) or (len(cites)==0)
        except Exception:
            weak = True
            j = {}
        if weak:
            try:
                rq = await cl.post(f"{QA}/qa/ask", json={"question": data.get("question","")}, timeout=10)
                qj = rq.json()
                return qj
            except Exception:
                pass
        return j or {"answer":"لا تتوفر معلومة."}

# Generic proxy for other routes (GET/POST)
@app.api_route("/{path:path}", methods=["GET","POST","PUT","DELETE","PATCH","OPTIONS"])
async def proxy(path: str, request: Request):
    url=f"{CORE}/{path}"
    headers={k:v for k,v in request.headers.items() if k.lower()!='host'}
    method=request.method.upper()
    content=await request.body()
    async with httpx.AsyncClient() as cl:
        resp = await cl.request(method, url, headers=headers, content=content, timeout=30)
        return Response(content=resp.content, status_code=resp.status_code, headers=resp.headers)
