#!/usr/bin/env python3
# -*- coding: utf-8 -*-
import os, json, socket, time, subprocess
from typing import Optional
import httpx, psutil
from fastapi import FastAPI, HTTPException, Query
from pydantic import BaseModel

ROOT="/opt/smartfriend-suite"
DB=os.getenv("SF_DB", f"{ROOT}/mem/smartfriend.db")
SERVICES=json.load(open("/etc/smartfriend/services.json"))
app=FastAPI(title="SmartFriend Unified API", version="1.0")

def _has(mod:str)->bool:
    try: __import__(mod); return True
    except Exception: return False

def _systemctl_is_active(unit:str)->str:
    try:
        out=subprocess.check_output(["systemctl","is-active",unit], text=True, timeout=3).strip()
        return out
    except Exception:
        return "unknown"

def _health(url:str)->str:
    try:
        with httpx.Client(timeout=2.5) as c:
            r=c.get(url); return "ok" if r.status_code==200 else f"http:{r.status_code}"
    except Exception as e:
        return f"fail:{type(e).__name__}"

@app.get("/health")
def health():
    status={}
    for name,meta in SERVICES.items():
        status[name]={
            "unit": meta.get("unit"),
            "unit_state": _systemctl_is_active(meta.get("unit","")),
            "health": _health(meta.get("health",""))
        }
    providers={m:_has(m) for m in ("cv2","pytesseract","ultralytics","torch","torchvision")}
    return {
        "status":"healthy",
        "host": socket.gethostname(),
        "cpu": psutil.cpu_percent(0.2),
        "mem": psutil.virtual_memory().percent,
        "providers": providers,
        "services": status,
        "ts": int(time.time())
    }

# ذاكرة
from importlib import import_module
mem=import_module("core.memory")
class MemReq(BaseModel):
    kind: str
    content: str
    importance: float = 0.5

@app.post("/mem/put")
def mem_put(req: MemReq):
    mem.put_memory(req.kind, req.content, req.importance)
    return {"ok": True}

@app.get("/mem/list")
def mem_list(limit:int=100):
    return {"items": mem.list_mem(limit)}

# فحص خدمة واحدة
@app.get("/service/check/{name}")
def svc_check(name:str):
    if name not in SERVICES: raise HTTPException(404,"service not registered")
    meta=SERVICES[name]
    return {
        "unit": meta.get("unit"),
        "unit_state": _systemctl_is_active(meta.get("unit","")),
        "health": _health(meta.get("health",""))
    }

# OCR مبسّط اختياري
class OCRReq(BaseModel):
    image_path: str
    min_mean_conf: float = 0.70

@app.post("/vision/ocr")
def ocr(req: OCRReq):
    if not _has("pytesseract"): raise HTTPException(503,"pytesseract missing")
    if not os.path.isfile(req.image_path): raise HTTPException(400,"image not found")
    import pytesseract, pandas as pd
    from PIL import Image
    df=pytesseract.image_to_data(Image.open(req.image_path), output_type=pytesseract.Output.DATAFRAME)
    df=df[pd.to_numeric(df['conf'], errors='coerce')>=0]
    mean=float(df['conf'].mean()/100.0) if len(df) else 0.0
    text=pytesseract.image_to_string(Image.open(req.image_path)) if mean>=req.min_mean_conf else ""
    return {"accepted":mean>=req.min_mean_conf,"mean_conf":mean,"text":text}

if __name__=="__main__":
    import uvicorn
    uvicorn.run(app, host="0.0.0.0", port=8383)
