# -*- coding: utf-8 -*-
from fastapi import FastAPI, HTTPException, Request
from fastapi.middleware.cors import CORSMiddleware
from pydantic import BaseModel
from typing import Optional, List, Dict, Any
import os, json, time, httpx

VERSION = "5.0-enhanced-compat"

# ---- Configuration ----
CORE_URL = os.getenv("CORE_URL", "http://127.0.0.1:8213")
ALLOW_ORIGINS = ["http://127.0.0.1", "http://localhost", "*"]

# ---- FastAPI App ----
app = FastAPI(title="SmartFrind Gateway", version=VERSION)

app.add_middleware(
    CORSMiddleware,
    allow_origins=ALLOW_ORIGINS,
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)

# ---- Models ----
class AskReq(BaseModel):
    question: str
    provider: Optional[str] = None
    force_fallback: Optional[bool] = False

class TrainReq(BaseModel):
    question: str
    expected_answer: str
    category: Optional[str] = "general"

class RefItem(BaseModel):
    title: str
    text: str
    url: Optional[str] = None
    tags: Optional[List[str]] = None

class RateReq(BaseModel):
    question: str
    answer: str
    rating: int
    notes: Optional[str] = None

# ---- Utility Functions ----
def try_core(endpoint: str, data: dict = None) -> Optional[Dict[str, Any]]:
    """محاولة الاتصال بالخدمة الأساسية"""
    try:
        with httpx.Client(timeout=10.0) as client:
            if data:
                response = client.post(f"{CORE_URL}{endpoint}", json=data)
            else:
                response = client.get(f"{CORE_URL}{endpoint}")
            
            if response.status_code == 200:
                return response.json()
    except Exception:
        return None
    return None

def save_memory(question: str, answer: str, category: str = "qa"):
    """حفظ في الذاكرة (تنفيذ مبسط)"""
    memory_file = "/var/lib/smartfrind/memory.jsonl"
    os.makedirs(os.path.dirname(memory_file), exist_ok=True)
    
    memory_entry = {
        "timestamp": int(time.time()),
        "question": question,
        "answer": answer,
        "category": category
    }
    
    with open(memory_file, "a", encoding="utf-8") as f:
        f.write(json.dumps(memory_entry, ensure_ascii=False) + "\n")

def load_memory(limit: int = 20) -> List[Dict[str, Any]]:
    """تحميل الذاكرة (تنفيذ مبسط)"""
    memory_file = "/var/lib/smartfrind/memory.jsonl"
    
    if not os.path.exists(memory_file):
        return []
    
    try:
        with open(memory_file, "r", encoding="utf-8") as f:
            lines = f.readlines()
        
        memories = [json.loads(line.strip()) for line in lines if line.strip()]
        return memories[-limit:]
    except Exception:
        return []

# ---- API Endpoints ----
@app.get("/")
async def root():
    return {"message": "SmartFrind Gateway", "version": VERSION}

@app.get("/health")
async def health():
    """فحص صحة الخدمة"""
    core_status = "unknown"
    try:
        with httpx.Client(timeout=3.0) as client:
            response = client.get(f"{CORE_URL}/health")
            core_status = "healthy" if response.status_code == 200 else "unhealthy"
    except Exception:
        core_status = "unreachable"
    
    return {
        "status": "healthy",
        "service": "gateway", 
        "version": VERSION,
        "core": core_status,
        "timestamp": int(time.time())
    }

@app.get("/memory")
async def get_memory(limit: int = 20):
    """استرجاع الذاكرة"""
    memories = load_memory(limit)
    return {
        "count": len(memories),
        "memory": memories
    }

@app.post("/ask")
async def ask_question(request: AskReq):
    """طرح سؤال"""
    if not request.question.strip():
        raise HTTPException(status_code=400, detail="السؤال لا يمكن أن يكون فارغاً")
    
    # محاولة الاتصال بالخدمة الأساسية أولاً
    core_response = try_core("/ask", {"question": request.question})
    
    if core_response and core_response.get("answer"):
        # حفظ في الذاكرة إذا كانت الإجابة من الخدمة الأساسية
        save_memory(request.question, core_response["answer"], "core")
        return {
            "answer": core_response["answer"],
            "source": "core",
            "timestamp": int(time.time())
        }
    
    # رد افتراضي إذا فشل الاتصال بالخدمة الأساسية
    default_answer = "أنا مساعد SmartFrind. حاليًا الخدمة الأساسية غير متاحة. يرجى المحاولة لاحقًا."
    
    # حفظ الرد الافتراضي في الذاكرة
    save_memory(request.question, default_answer, "fallback")
    
    return {
        "answer": default_answer,
        "source": "fallback",
        "timestamp": int(time.time())
    }

@app.post("/train")
async def train_model(request: TrainReq, req: Request):
    """تدريب النموذج"""
    # التحقق من العنوان للمساعدة في الأمان
    client_ip = req.client.host if req.client else "unknown"
    if client_ip not in ["127.0.0.1", "::1"]:
        raise HTTPException(status_code=403, detail="التدريب مسموح فقط من localhost")
    
    # محاولة إرسال بيانات التدريب للخدمة الأساسية
    core_response = try_core("/train", request.dict())
    
    if core_response:
        return {"status": "success", "message": "تم التدريب بنجاح", "source": "core"}
    
    # حفظ محلي إذا فشل الاتصال
    train_file = "/var/lib/smartfrind/training_data.jsonl"
    os.makedirs(os.path.dirname(train_file), exist_ok=True)
    
    training_entry = {
        "timestamp": int(time.time()),
        "question": request.question,
        "expected_answer": request.expected_answer,
        "category": request.category
    }
    
    with open(train_file, "a", encoding="utf-8") as f:
        f.write(json.dumps(training_entry, ensure_ascii=False) + "\n")
    
    return {"status": "success", "message": "تم حفظ بيانات التدريب محلياً", "source": "local"}

@app.post("/ingest")
async def ingest_reference(item: RefItem, req: Request):
    """إضافة مرجع جديد"""
    client_ip = req.client.host if req.client else "unknown"
    if client_ip not in ["127.0.0.1", "::1"]:
        raise HTTPException(status_code=403, detail="الإضافة مسموحة فقط من localhost")
    
    # حفظ المرجع
    refs_file = "/var/lib/smartfrind/references.jsonl"
    os.makedirs(os.path.dirname(refs_file), exist_ok=True)
    
    ref_entry = item.dict()
    ref_entry["timestamp"] = int(time.time())
    ref_entry["id"] = f"ref_{int(time.time())}"
    
    with open(refs_file, "a", encoding="utf-8") as f:
        f.write(json.dumps(ref_entry, ensure_ascii=False) + "\n")
    
    return {"status": "success", "message": "تم إضافة المرجع", "id": ref_entry["id"]}

@app.post("/rate")
async def rate_answer(request: RateReq):
    """تقييم الإجابة"""
    ratings_file = "/var/lib/smartfrind/ratings.jsonl"
    os.makedirs(os.path.dirname(ratings_file), exist_ok=True)
    
    rating_entry = request.dict()
    rating_entry["timestamp"] = int(time.time())
    
    with open(ratings_file, "a", encoding="utf-8") as f:
        f.write(json.dumps(rating_entry, ensure_ascii=False) + "\n")
    
    return {"status": "success", "message": "تم حفظ التقييم"}

@app.get("/status")
async def system_status():
    """حالة النظام"""
    memory_usage = "unknown"
    try:
        import psutil
        process = psutil.Process()
        memory_usage = f"{process.memory_info().rss / 1024 / 1024:.1f} MB"
    except ImportError:
        pass
    
    return {
        "status": "operational",
        "version": VERSION,
        "core_url": CORE_URL,
        "memory_usage": memory_usage,
        "timestamp": int(time.time())
    }

# تشغيل التطبيق
if __name__ == "__main__":
    import uvicorn
    uvicorn.run(app, host="127.0.0.1", port=8210)

@app.get("/ask")
@app.post("/ask")
def ask_endpoint(q: str = None, data: dict = None):
    """واجهة /ask المتوافقة"""
    try:
        # استخلاص السؤال
        question = q
        if not question and data:
            question = data.get('question') or data.get('q', '')
        
        if not question:
            return {"ok": False, "error": "لم يتم تقديم سؤال"}
        
        # استخدام الذاكرة الواعية
        from .memory_aware import memory
        results = memory.search(question, limit=3)
        
        if results:
            answer = results[0].get('ai_response') or results[0].get('user_input', '')
            return {
                "ok": True,
                "answer": answer[:500],
                "source": "memory",
                "results_count": len(results)
            }
        else:
            return {
                "ok": True,
                "answer": "لم أجد معلومات عن هذا السؤال في ذاكرتي.",
                "source": "fallback",
                "results_count": 0
            }
            
    except Exception as e:
        return {
            "ok": False,
            "error": f"حدث خطأ: {str(e)}"
        }
