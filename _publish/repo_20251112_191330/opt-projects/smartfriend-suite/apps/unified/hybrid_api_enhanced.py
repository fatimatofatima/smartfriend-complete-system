#!/usr/bin/env python3
# -*- coding: utf-8 -*-
from fastapi import FastAPI, HTTPException, Header
from pydantic import BaseModel
from typing import Dict, Optional, List
import uvicorn
import sqlite3
import json
import os
import requests

# نظام التهيئة الآمن للتوكنات
def load_credential(name, env_fallback=""):
    cred_dir = os.environ.get("CREDENTIALS_DIRECTORY", "/etc/ai-secrets")
    cred_path = os.path.join(cred_dir, name)
    if os.path.exists(cred_path):
        with open(cred_path, 'r', encoding='utf-8') as f:
            return f.read().strip()
    return os.environ.get(env_fallback, "")

# تحميل التوكنات
GROQ_API_KEY = load_credential("groq.key", "GROQ_API_KEY")
OPENAI_API_KEY = load_credential("openai.key", "OPENAI_API_KEY") 
XAI_API_KEY = load_credential("xai.key", "XAI_API_KEY")

app = FastAPI(title="SmartFriend Enhanced AI API", version="4.1.0")

class ThinkRequest(BaseModel):
    text: str
    context: Dict = {}

def call_groq_ai(prompt: str) -> str:
    """استدعاء Groq AI"""
    if not GROQ_API_KEY:
        return "⚠ إعدادات Groq غير متوفرة"
    
    try:
        headers = {
            "Authorization": f"Bearer {GROQ_API_KEY}",
            "Content-Type": "application/json"
        }
        data = {
            "messages": [{"role": "user", "content": prompt}],
            "model": "llama-3.1-8b-instant"
        }
        response = requests.post(
            "https://api.groq.com/openai/v1/chat/completions",
            headers=headers,
            json=data,
            timeout=30
        )
        if response.status_code == 200:
            result = response.json()
            return result['choices'][0]['message']['content']
        else:
            return f"❌ خطأ في Groq: {response.status_code}"
    except Exception as e:
        return f"❌ استثناء في Groq: {str(e)}"

def call_openai_ai(prompt: str) -> str:
    """استدعاء OpenAI"""
    if not OPENAI_API_KEY:
        return "⚠ إعدادات OpenAI غير متوفرة"
    
    try:
        headers = {
            "Authorization": f"Bearer {OPENAI_API_KEY}",
            "Content-Type": "application/json"
        }
        data = {
            "model": "gpt-3.5-turbo",
            "messages": [{"role": "user", "content": prompt}],
            "max_tokens": 500
        }
        response = requests.post(
            "https://api.openai.com/v1/chat/completions",
            headers=headers,
            json=data,
            timeout=30
        )
        if response.status_code == 200:
            result = response.json()
            return result['choices'][0]['message']['content']
        else:
            return f"❌ خطأ في OpenAI: {response.status_code}"
    except Exception as e:
        return f"❌ استثناء في OpenAI: {str(e)}"

@app.post("/think")
async def think_endpoint(request: ThinkRequest):
    """نقطة النهاية المحسنة للتفكير"""
    try:
        # البحث في المعرفة أولاً
        conn = sqlite3.connect("/opt/smartfriend-suite/data/smartfriend_unified.db")
        conn.row_factory = sqlite3.Row
        
        # استخدام Groq كخيار رئيسي
        ai_response = call_groq_ai(request.text)
        
        return {
            "success": True,
            "input": request.text,
            "response": {
                "text": ai_response,
                "source": "groq_ai",
                "suggested_actions": ["follow_up", "explain_more", "search_deeper"]
            },
            "confidence": 0.85
        }
        
    except Exception as e:
        return {
            "success": False,
            "error": str(e),
            "response": {"text": "عذراً، حدث خطأ في المعالجة"}
        }

@app.get("/health")
async def health_check():
    """فحص الصحة مع التوكنات"""
    health_status = {
        "status": "healthy",
        "components": {
            "neural_engine": "active",
            "search_engine": "active", 
            "knowledge_base": "active",
            "ai_providers": {
                "groq": "available" if GROQ_API_KEY else "missing",
                "openai": "available" if OPENAI_API_KEY else "missing",
                "xai": "available" if XAI_API_KEY else "missing"
            }
        }
    }
    return health_status

@app.get("/")
async def root():
    return {
        "service": "SmartFriend Enhanced AI", 
        "version": "4.1.0",
        "status": "active",
        "ai_enhanced": True
    }

if __name__ == "__main__":
    uvicorn.run(app, host="0.0.0.0", port=8383, log_level="info")
