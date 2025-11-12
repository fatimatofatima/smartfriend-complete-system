import os, sys
from importlib import import_module

# جرّب التطبيق الأصلي إن وُجد
try:
    mod = import_module("smartfrind.core")
    app = getattr(mod, "app")
except Exception as e:
    from fastapi import FastAPI
    app = FastAPI(title="SmartFrind Core API", version="2.0-safe")
    @app.get("/health")
    async def health(): return {"status":"healthy","service":"core","fallback":True,"err":str(e)}
    @app.get("/")
    async def root(): return {"service":"core","mode":"fallback"}
