#!/usr/bin/env python3
# -*- coding: utf-8 -*-
import os
import requests
import json
from typing import Dict, Any

class AIProviderManager:
    def __init__(self):
        self.telegram_token = os.getenv("TELEGRAM_BOT_TOKEN", "")
        self.groq_key = os.getenv("GROQ_API_KEY", "")
        self.openai_key = os.getenv("OPENAI_API_KEY", "")
        self.xai_key = os.getenv("XAI_API_KEY", "")
        self.ollama_host = os.getenv("OLLAMA_HOST", "http://localhost:11434")
        self.ollama_model = os.getenv("OLLAMA_MODEL", "llama2")
    
    async def groq_chat(self, message: str, context: str = "") -> Dict[str, Any]:
        """استخدام Groq API (مجاني)"""
        if not self.groq_key:
            return {"error": "Groq API key not configured"}
        
        try:
            headers = {
                "Authorization": f"Bearer {self.groq_key}",
                "Content-Type": "application/json"
            }
            
            payload = {
                "messages": [
                    {
                        "role": "system",
                        "content": f"أنت مساعد ذكي. Context: {context}"
                    },
                    {
                        "role": "user",
                        "content": message
                    }
                ],
                "model": "llama3-8b-8192",
                "temperature": 0.7,
                "max_tokens": 1000
            }
            
            response = requests.post(
                "https://api.groq.com/openai/v1/chat/completions",
                headers=headers,
                json=payload,
                timeout=30
            )
            
            if response.status_code == 200:
                result = response.json()
                return {
                    "provider": "groq",
                    "content": result["choices"][0]["message"]["content"],
                    "usage": result.get("usage", {})
                }
            else:
                return {"error": f"Groq API error: {response.text}"}
                
        except Exception as e:
            return {"error": f"Groq request failed: {str(e)}"}
    
    async def openai_chat(self, message: str, context: str = "") -> Dict[str, Any]:
        """استخدام OpenAI API"""
        if not self.openai_key:
            return {"error": "OpenAI API key not configured"}
        
        try:
            headers = {
                "Authorization": f"Bearer {self.openai_key}",
                "Content-Type": "application/json"
            }
            
            payload = {
                "model": "gpt-3.5-turbo",
                "messages": [
                    {
                        "role": "system",
                        "content": f"أنت مساعد ذكي. Context: {context}"
                    },
                    {
                        "role": "user",
                        "content": message
                    }
                ],
                "temperature": 0.7,
                "max_tokens": 1000
            }
            
            response = requests.post(
                "https://api.openai.com/v1/chat/completions",
                headers=headers,
                json=payload,
                timeout=30
            )
            
            if response.status_code == 200:
                result = response.json()
                return {
                    "provider": "openai",
                    "content": result["choices"][0]["message"]["content"],
                    "usage": result.get("usage", {})
                }
            else:
                return {"error": f"OpenAI API error: {response.text}"}
                
        except Exception as e:
            return {"error": f"OpenAI request failed: {str(e)}"}
    
    async def ollama_chat(self, message: str, context: str = "") -> Dict[str, Any]:
        """استخدام Ollama محلي"""
        try:
            payload = {
                "model": self.ollama_model,
                "prompt": f"Context: {context}\n\nUser: {message}",
                "stream": False,
                "options": {
                    "temperature": 0.7,
                    "num_predict": 1000
                }
            }
            
            response = requests.post(
                f"{self.ollama_host}/api/generate",
                json=payload,
                timeout=60
            )
            
            if response.status_code == 200:
                result = response.json()
                return {
                    "provider": "ollama",
                    "content": result.get("response", ""),
                    "model": result.get("model", "")
                }
            else:
                return {"error": f"Ollama API error: {response.text}"}
                
        except Exception as e:
            return {"error": f"Ollama request failed: {str(e)}"}
    
    async def smart_chat(self, message: str, context: str = "", preferred_provider: str = "auto") -> Dict[str, Any]:
        """دردشة ذكية مع fallback تلقائي"""
        providers = []
        
        # تحديد ترتيب المحاولة
        if preferred_provider == "auto":
            # محاولة Groq أولاً (مجاني)
            providers = ["groq", "openai", "ollama"]
        else:
            providers = [preferred_provider, "groq", "openai", "ollama"]
        
        for provider in providers:
            if provider == "groq":
                result = await self.groq_chat(message, context)
                if "error" not in result:
                    return result
            elif provider == "openai":
                result = await self.openai_chat(message, context)
                if "error" not in result:
                    return result
            elif provider == "ollama":
                result = await self.ollama_chat(message, context)
                if "error" not in result:
                    return result
        
        return {"error": "All AI providers failed", "providers_tried": providers}

# إنشاء نسخة عامة
ai_manager = AIProviderManager()
