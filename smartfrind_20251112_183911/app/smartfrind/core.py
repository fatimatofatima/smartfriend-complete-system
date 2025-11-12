"""
SmartFrind Core API - الإصدار المصحح
"""
from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware
import os

# إنشاء التطبيق - يجب أن يكون متغير 'app' موجود دائماً
app = FastAPI(
    title="SmartFrind Core API",
    description="Backend service for SmartFrind",
    version="2.0-stable"
)

# CORS middleware
app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)

@app.get("/")
async def root():
    """الصفحة الرئيسية"""
    return {
        "message": "SmartFrind Core API is running",
        "status": "active", 
        "version": "2.0-stable"
    }

@app.get("/health")
async def health_check():
    """فحص الصحة"""
    return {
        "status": "ok",
        "service": "core",
        "port": 8213,
        "version": "2.0-stable"
    }

@app.get("/info")
async def service_info():
    """معلومات الخدمة"""
    return {
        "name": "SmartFrind Core",
        "version": "2.0-stable",
        "status": "running",
        "endpoints": ["/", "/health", "/info"]
    }

# استيراد إعدادات السجلات المصححة
try:
    from smartfrind.logging_conf import setup_logging
    setup_logging()
except ImportError:
    # إذا فشل الاستيراد، نستخدم سجلات بسيطة
    import logging
    logging.basicConfig(level=logging.INFO)

if __name__ == "__main__":
    import uvicorn
    uvicorn.run(app, host="127.0.0.1", port=8213)
