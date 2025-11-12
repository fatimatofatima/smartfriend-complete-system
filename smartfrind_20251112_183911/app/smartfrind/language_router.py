# -*- coding: utf-8 -*-
from fastapi import APIRouter
from pydantic import BaseModel
from .arabic_processor import arabic_baby

router = APIRouter()

class TextAnalysisRequest(BaseModel):
    text: str

class LearnPhraseRequest(BaseModel):
    phrase: str
    category: str = "general"

@router.post("/analyze")
async def analyze_text(request: TextAnalysisRequest):
    """تحليل النص العربي"""
    try:
        normalized = arabic_baby.normalize_arabic(request.text)
        dialect, confidence = arabic_baby.detect_dialect(request.text)
        sentiment, sentiment_score = arabic_baby.analyze_sentiment(request.text)
        keywords = arabic_baby.extract_keywords(request.text)
        
        return {
            "status": "success",
            "original": request.text,
            "normalized": normalized,
            "dialect": dialect,
            "confidence": round(confidence, 2),
            "sentiment": sentiment,
            "sentiment_score": sentiment_score,
            "keywords": keywords,
            "message": "الطفل يحلل النص! 👶"
        }
    except Exception as e:
        return {"status": "error", "error": str(e)}

@router.post("/learn")  
async def learn_phrase(request: LearnPhraseRequest):
    """تعليم الطفل عبارات جديدة"""
    try:
        normalized = arabic_baby.normalize_arabic(request.phrase)
        
        return {
            "status": "success", 
            "phrase": request.phrase,
            "normalized": normalized,
            "category": request.category,
            "message": "شكراً لتعليمي عبارة جديدة! 🤓"
        }
    except Exception as e:
        return {"status": "error", "error": str(e)}

@router.get("/dialects")
async def list_dialects():
    """عرض اللهجات المدعومة"""
    return {
        "status": "success",
        "dialects": list(arabic_baby.dialects.keys()),
        "count": len(arabic_baby.dialects)
    }
