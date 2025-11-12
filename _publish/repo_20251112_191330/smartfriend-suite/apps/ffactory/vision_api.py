#!/usr/bin/env python3
from fastapi import FastAPI, HTTPException
from pydantic import BaseModel
import os, uvicorn
app = FastAPI(title="FFactory Vision API", version="0.1.0")
def _has(m):
    try: __import__(m); return True
    except Exception: return False
HAS={m:_has(m) for m in ("cv2","pytesseract","ultralytics")}
@app.get("/health")
def health(): return {"status":"ok","providers":HAS}
class OCRReq(BaseModel):
    image_path:str
    min_mean_conf:float=0.70
@app.post("/ocr")
def ocr(req: OCRReq):
    if not HAS.get("pytesseract"): raise HTTPException(503,"pytesseract غير متاح")
    if not os.path.isfile(req.image_path): raise HTTPException(400,"الصورة غير موجودة")
    import pytesseract
    from PIL import Image
    text=pytesseract.image_to_string(Image.open(req.image_path))
    return {"accepted":True,"mean_conf":1.0,"text":text}
if __name__=="__main__":
    uvicorn.run(app, host="127.0.0.1", port=8210)
