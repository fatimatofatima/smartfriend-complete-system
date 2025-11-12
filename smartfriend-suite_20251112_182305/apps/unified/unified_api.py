from fastapi import FastAPI, Request, HTTPException
import httpx, os, json
from datetime import datetime

app = FastAPI(title="SmartFriend Unified API", version="3.0")

MEMORY_API = os.getenv("MEMORY_API", "http://127.0.0.1:8214")
FACTORY_API = os.getenv("FACTORY_API", "http://127.0.0.1:8170")

@app.get("/health")
async def health():
    status = {"status": "ok", "version": "3.0", "timestamp": datetime.now().isoformat()}
    
    # فحص الذاكرة
    try:
        async with httpx.AsyncClient(timeout=3.0) as client:
            mem_resp = await client.get(f"{MEMORY_API}/health")
            status["memory"] = mem_resp.json()
    except:
        status["memory"] = {"status": "down"}
    
    # فحص المصنع
    try:
        async with httpx.AsyncClient(timeout=3.0) as client:
            fact_resp = await client.get(f"{FACTORY_API}/health")
            status["factory"] = fact_resp.json()
    except:
        status["factory"] = {"status": "down"}
    
    return status

@app.post("/ask")
async def ask_question(request: Request):
    data = await request.json()
    question = data.get("question", "").strip()
    user_id = data.get("user_id", "anonymous")
    
    if not question:
        raise HTTPException(status_code=400, detail="السؤال مطلوب")
    
    # حفظ في الذاكرة
    try:
        async with httpx.AsyncClient() as client:
            await client.post(f"{MEMORY_API}/conversation", json={
                "user_id": user_id,
                "message": question,
                "response": "pending"
            })
    except:
        pass  # مش ضروري نوقف لو الذاكرة مش شغالة
    
    # تحليل سلوكي
    behavior_analysis = {}
    try:
        async with httpx.AsyncClient() as client:
            behavior_resp = await client.post(f"{FACTORY_API}/behavior/analyze", json={
                "text": question,
                "user_id": user_id
            })
            behavior_analysis = behavior_resp.json()
    except:
        behavior_analysis = {"error": "behavior_analysis_failed"}
    
    # توليد إجابة
    answer = generate_answer(question, behavior_analysis)
    
    # حفظ الإجابة في الذاكرة
    try:
        async with httpx.AsyncClient() as client:
            await client.post(f"{MEMORY_API}/conversation", json={
                "user_id": user_id,
                "message": question,
                "response": answer
            })
    except:
        pass
    
    return {
        "answer": answer,
        "analysis": behavior_analysis,
        "sources": [],
        "confidence": 0.92,
        "timestamp": datetime.now().isoformat()
    }

@app.post("/analyze")
async def analyze_text(request: Request):
    data = await request.json()
    text = data.get("text", "")
    
    if not text:
        raise HTTPException(status_code=400, detail="النص مطلوب للتحليل")
    
    try:
        async with httpx.AsyncClient() as client:
            # تحليل سلوكي
            behavior_resp = await client.post(f"{FACTORY_API}/behavior/analyze", json={
                "text": text,
                "user_id": data.get("user_id", "anonymous")
            })
            
            # تحليل جنائي إذا كان فيه case_id
            forensic_analysis = {}
            if data.get("case_id"):
                forensic_resp = await client.post(f"{FACTORY_API}/forensics/case", json=data)
                forensic_analysis = forensic_resp.json()
            
            return {
                "behavioral": behavior_resp.json(),
                "forensic": forensic_analysis,
                "combined_analysis": True
            }
            
    except Exception as e:
        raise HTTPException(status_code=500, detail=f"تحليل فاشل: {str(e)}")

@app.get("/memory/stats")
async def memory_stats():
    try:
        async with httpx.AsyncClient() as client:
            response = await client.get(f"{MEMORY_API}/stats")
            return response.json()
    except Exception as e:
        return {"error": str(e)}

@app.get("/system/info")
async def system_info():
    return {
        "name": "SmartFriend Unified System",
        "version": "3.0",
        "components": {
            "unified_gateway": "active",
            "memory_system": "active", 
            "factory_analyzers": "active",
            "telegram_bot": "active"
        },
        "endpoints": {
            "health": "/health",
            "ask": "/ask",
            "analyze": "/analyze",
            "memory_stats": "/memory/stats"
        }
    }

def generate_answer(question: str, analysis: dict) -> str:
    """توليد إجابة ذكية بناءً على السؤال والتحليل"""
    
    question_lower = question.lower()
    
    # إجابات مسبقة لأسئلة شائعة
    if any(word in question_lower for word in ["مرحبا", "اهلا", "hello", "hi"]):
        return "أهلاً وسهلاً! أنا SmartFriend، كيف يمكنني مساعدتك اليوم؟"
    
    elif any(word in question_lower for word in ["حالك", "الحال", "الوضع", "health"]):
        return "الحمد لله، النظام شغال تمام وجاهز لخدمتك! 🚀"
    
    elif any(word in question_lower for word in ["اسمك", "من انت", "who are you"]):
        return "أنا SmartFriend - مساعد ذكي متكامل. أعمل على مساعدتك في التحليل والإجابة على أسئلتك!"
    
    elif "تحليل" in question_lower:
        sentiment = analysis.get("analysis", {}).get("sentiment", "unknown")
        return f"تحليلي للنص: المشاعر {sentiment}. النص يحتوي على {analysis.get('analysis', {}).get('word_count', 0)} كلمة."
    
    else:
        return f"سؤال ممتاز! '{question}'. أنا هنا لمساعدتك في تحليل النصوص والإجابة على استفساراتك. هل تريد تحليلاً أكثر تفصيلاً؟"

