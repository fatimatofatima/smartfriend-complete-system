from fastapi import FastAPI, Request, HTTPException, Query, Response
from fastapi.middleware.cors import CORSMiddleware
import sqlite3
import time
import os
from .ask_compat import router as ask_router

# تكوين التطبيق
app = FastAPI(
    title="SmartFrind Unified Gateway",
    description="بوابة موحدة للذكاء الاصطناعي مع دعم الذاكرة",
    version="2.0.0"
)

# CORS
app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)

# إعدادات قاعدة البيانات
DB_PATH = "/var/lib/smartfrind/smart_memory.db"

def get_db_connection():
    """الحصول على اتصال قاعدة بيانات للقراءة فقط"""
    return sqlite3.connect(DB_PATH, check_same_thread=False)

# تضمين واجهة ask
app.include_router(ask_router)

@app.get("/")
async def root():
    """الصفحة الرئيسية"""
    return {
        "message": "مرحباً بك في SmartFrind API",
        "version": "2.0.0", 
        "endpoints": {
            "/ask": "البحث في الذاكرة (GET/POST)",
            "/docs": "التوثيق التفاعلي"
        }
    }

@app.get("/health")
async def health_check():
    """فحص صحة النظام"""
    try:
        conn = get_db_connection()
        cursor = conn.cursor()
        cursor.execute("SELECT COUNT(*) FROM ai_memory")
        memory_count = cursor.fetchone()[0]
        conn.close()
        
        return {
            "status": "healthy",
            "timestamp": time.time(),
            "memory_entries": memory_count,
            "database": "connected"
        }
    except Exception as e:
        return {
            "status": "degraded", 
            "timestamp": time.time(),
            "error": str(e),
            "database": "error"
        }

@app.get("/memory/stats")
async def memory_stats():
    """إحصائيات الذاكرة"""
    try:
        conn = get_db_connection()
        cursor = conn.cursor()
        
        # عدد المدخلات
        cursor.execute("SELECT COUNT(*) FROM ai_memory")
        total_entries = cursor.fetchone()[0]
        
        # التصنيفات
        cursor.execute("SELECT category, COUNT(*) FROM ai_memory GROUP BY category")
        categories = dict(cursor.fetchall())
        
        conn.close()
        
        return {
            "total_entries": total_entries,
            "categories": categories,
            "database_size": os.path.getsize(DB_PATH) if os.path.exists(DB_PATH) else 0
        }
    except Exception as e:
        return {"error": str(e)}

# تشغيل التطبيق مباشرة إذا كان الملف الرئيسي
if __name__ == "__main__":
    import uvicorn
    uvicorn.run(app, host="127.0.0.1", port=8210)
