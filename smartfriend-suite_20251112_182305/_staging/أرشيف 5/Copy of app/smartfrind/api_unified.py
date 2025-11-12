# API الموحد - يا ابن المتناكة
from fastapi import FastAPI, HTTPException, Depends
from fastapi.security import HTTPBearer, HTTPAuthorizationCredentials
from pydantic import BaseModel
import jwt
from datetime import datetime, timedelta
from config_unified import UnifiedConfig as config
from memory_system import TripleMemorySystem
from ai_model import EmotionalIntelligence

app = FastAPI(title="SmartFrind Unified API", version="2.0.0")
security = HTTPBearer()
memory_system = TripleMemorySystem()
emotion_ai = EmotionalIntelligence()

# نماذج البيانات
class UserMessage(BaseModel):
    text: str
    user_id: str

class TokenResponse(BaseModel):
    token: str
    expires_at: str

def verify_token(credentials: HTTPAuthorizationCredentials = Depends(security)):
    """التحقق من التوكن - يا ابن الزنا"""
    try:
        payload = jwt.decode(credentials.credentials, config.SECRET_KEY, algorithms=[config.ALGORITHM])
        return payload
    except jwt.ExpiredSignatureError:
        raise HTTPException(status_code=401, detail="Token expired")
    except jwt.InvalidTokenError:
        raise HTTPException(status_code=401, detail="Invalid token")

@app.get("/ping")
async def ping():
    """فحص الصحة - يا ابن العرص"""
    return {"ok": True, "message": "System is running", "timestamp": datetime.now().isoformat()}

@app.post("/auth/token")
async def get_token():
    """الحصول على توكن - يا ابن المتناكة"""
    expires = datetime.utcnow() + timedelta(minutes=config.ACCESS_TOKEN_EXPIRE_MINUTES)
    token_data = {
        "sub": "system",
        "exp": expires,
        "role": "operator"
    }
    token = jwt.encode(token_data, config.SECRET_KEY, algorithm=config.ALGORITHM)
    return TokenResponse(token=token, expires_at=expires.isoformat())

@app.post("/chat")
async def chat(message: UserMessage, token: dict = Depends(verify_token)):
    """الدردشة الذكية - يا ابن الزنا"""
    try:
        # تحليل المشاعر
        sentiment, confidence = emotion_ai.analyze_sentiment(message.text)
        
        # تحديد الفئة
        category = "general"
        if any(word in message.text for word in ["مشكلة", "خطأ", "لا يعمل"]):
            category = "problems"
        elif any(word in message.text for word in ["تعلم", "كيف", "طريقة"]):
            category = "learning"
        
        # حفظ في الذاكرة
        importance = 3 if sentiment == "positive" else 2
        memory_system.add_memory(message.user_id, message.text, category, importance)
        
        # جلب الذكريات ذات الصلة
        memories = memory_system.get_user_memories(message.user_id, category)
        
        return {
            "response": f"فهمت رسالتك: {message.text}",
            "sentiment": sentiment,
            "confidence": confidence,
            "category": category,
            "related_memories": memories,
            "status": "success"
        }
    
    except Exception as e:
        raise HTTPException(status_code=500, detail=f"Error processing message: {str(e)}")

@app.get("/user/memories/{user_id}")
async def get_user_memories(user_id: str, token: dict = Depends(verify_token)):
    """جلب ذكريات المستخدم - يا ابن العرص"""
    memories = memory_system.get_user_memories(user_id)
    return {
        "user_id": user_id,
        "memories_count": len(memories),
        "memories": memories
    }

@app.get("/system/health")
async def system_health(token: dict = Depends(verify_token)):
    """صحة النظام - يا ابن المتناكة"""
    return {
        "status": "healthy",
        "version": "2.0.0",
        "timestamp": datetime.now().isoformat(),
        "components": {
            "memory_system": "active",
            "emotion_ai": "active",
            "api": "active"
        }
    }
