import os, requests, time, hashlib, random
from typing import Dict, Any, Optional, List
from datetime import datetime, timedelta

class AdvancedLLMProvider:
    def __init__(self):
        self.provider = os.getenv("LLM_PROVIDER", "openai").lower()
        self.request_cache = {}
        self.stats = {"total_requests":0,"successful_requests":0,"failed_requests":0,"fallback_used":0,
                      "providers_used":{},"response_times":[],"tokens_used":0}
        self.fallback_responses = [
            "أقدر أساعدك بخطوات عملية مبدئية.",
            "جرّب التحقق من الأساسيات أولًا، وبعدها نكمّل.",
            "أحتاج تفاصيل أكثر لرد أدق، لكن إليك مسار مبدئي.",
            "دعنا نحلل المشكلة خطوة بخطوة."
        ]

    def _get_cache_key(self, prompt: str, context: str) -> str:
        return hashlib.md5(f"{prompt}|{context}|{self.provider}".encode()).hexdigest()[:16]

    def _call_openai(self, prompt: str, context: str="")->Dict[str,Any]:
        api_key=os.getenv("LLM_API_KEY"); base=os.getenv("LLM_BASE_URL","https://api.openai.com/v1").rstrip("/")
        model=os.getenv("LLM_MODEL","gpt-4o-mini")
        messages=[{"role":"system","content":("أنت SmartFriend عربي. استخدم السياق للإجابة بدقة.\n"+(context or "لا سياق."))},
                  {"role":"user","content":prompt}]
        t0=time.time()
        r=requests.post(f"{base}/chat/completions",
            headers={"Authorization":f"Bearer {api_key}","Content-Type":"application/json"},
            json={"model":model,"messages":messages,"temperature":float(os.getenv("LLM_TEMPERATURE","0.7")),"max_tokens":int(os.getenv("LLM_MAX_TOKENS","2000"))},
            timeout=45)
        self.stats["response_times"].append(time.time()-t0)
        r.raise_for_status(); data=r.json()
        self.stats["tokens_used"]+=data.get("usage",{}).get("total_tokens",0)
        return data

    def _call_anthropic(self,prompt:str,context:str="")->Dict[str,Any]:
        api_key=os.getenv("ANTHROPIC_API_KEY"); model=os.getenv("ANTHROPIC_MODEL","claude-3-haiku-20240307")
        t0=time.time()
        r=requests.post("https://api.anthropic.com/v1/messages",
            headers={"X-API-Key":api_key,"Content-Type":"application/json","anthropic-version":"2023-06-01"},
            json={"model":model,"max_tokens":2000,"temperature":0.7,"system":("استخدم السياق:\n"+(context or "لا سياق.")),
                  "messages":[{"role":"user","content":prompt}]}, timeout=45)
        self.stats["response_times"].append(time.time()-t0)
        r.raise_for_status(); return r.json()

    def _call_gemini(self,prompt:str,context:str="")->Dict[str,Any]:
        api_key=os.getenv("GEMINI_API_KEY"); model=os.getenv("GEMINI_MODEL","gemini-pro")
        t0=time.time()
        r=requests.post(f"https://generativelanguage.googleapis.com/v1/models/{model}:generateContent?key={api_key}",
            headers={"Content-Type":"application/json"},
            json={"contents":[{"parts":[{"text": (f"{context}\n\nالسؤال: {prompt}" if context else prompt)}]}],
                  "generationConfig":{"temperature":0.7,"maxOutputTokens":2000,"topP":0.9}}, timeout=45)
        self.stats["response_times"].append(time.time()-t0)
        r.raise_for_status(); return r.json()

    def _call_ollama(self,prompt:str,context:str="")->Dict[str,Any]:
        base=os.getenv("OLLAMA_BASE_URL","http://localhost:11434").rstrip("/"); model=os.getenv("OLLAMA_MODEL","llama3.1:8b")
        t0=time.time()
        r=requests.post(f"{base}/api/generate", json={"model":model,"prompt":(f"{context}\n\n{prompt}" if context else prompt),"stream":False,
                      "options":{"temperature":0.7,"num_predict":2000,"top_p":0.9}}, timeout=120)
        self.stats["response_times"].append(time.time()-t0)
        r.raise_for_status(); return r.json()

    def _extract(self, provider:str, data:Dict)->str:
        if provider=="openai":   return data["choices"][0]["message"]["content"].strip()
        if provider=="anthropic":return data["content"][0]["text"].strip()
        if provider=="gemini":   return data["candidates"][0]["content"]["parts"][0]["text"].strip()
        if provider=="ollama":   return data["response"].strip()
        return str(data)

    def get_available_providers(self)->List[str]:
        avail=["fallback"]
        if os.getenv("LLM_API_KEY"):       avail.insert(0,"openai")
        if os.getenv("ANTHROPIC_API_KEY"): avail.insert(0,"anthropic")
        if os.getenv("GEMINI_API_KEY"):    avail.insert(0,"gemini")
        if os.getenv("OLLAMA_BASE_URL"):   avail.insert(0,"ollama")
        return avail

    def generate_response(self, prompt:str, context:str="")->Dict[str,Any]:
        self.stats["total_requests"]+=1
        key=self._get_cache_key(prompt,context)
        cached=self.request_cache.get(key)
        if cached and (datetime.now()-cached["timestamp"])<timedelta(hours=1):
            self.stats["successful_requests"]+=1
            return cached["response"]

        providers=self.get_available_providers()
        pref=self.provider
        if pref in providers: providers=[pref]+[p for p in providers if p not in (pref,"fallback")]
        else: providers=[p for p in providers if p!="fallback"]

        last_error=None; used=None; text=None
        for p in providers:
            try:
                if p=="openai":   data=self._call_openai(prompt,context)
                elif p=="anthropic": data=self._call_anthropic(prompt,context)
                elif p=="gemini": data=self._call_gemini(prompt,context)
                elif p=="ollama": data=self._call_ollama(prompt,context)
                else: continue
                text=self._extract(p,data); used=p
                self.stats["successful_requests"]+=1
                self.stats["providers_used"][p]=self.stats["providers_used"].get(p,0)+1
                break
            except Exception as e:
                last_error=str(e); self.stats["failed_requests"]+=1; continue

        if not used:
            text=random.choice(self.fallback_responses); used="fallback"; self.stats["fallback_used"]+=1

        res={"response":text,"provider":used,"timestamp":datetime.now().isoformat(),"context_used":bool(context),
             "response_time": self.stats["response_times"][-1] if self.stats["response_times"] else 0}
        self.request_cache[key]={"response":res,"timestamp":datetime.now()}
        # تنظيف بسيط
        for k,v in list(self.request_cache.items()):
            if (datetime.now()-v["timestamp"])>timedelta(hours=24): self.request_cache.pop(k,None)
        return res

    def get_stats(self):
        total=max(1,self.stats["total_requests"])
        avg=sum(self.stats["response_times"])/len(self.stats["response_times"]) if self.stats["response_times"] else 0
        return {**self.stats,
                "success_rate_percent": round(self.stats["successful_requests"]/total*100,2),
                "fallback_rate_percent": round(self.stats["fallback_used"]/total*100,2),
                "avg_response_time_seconds": round(avg,2),
                "cache_size": len(self.request_cache),
                "active_providers": list(self.stats["providers_used"].keys()),
                "available_providers": self.get_available_providers(),
                "preferred_provider": self.provider}

    def clear_cache(self):
        self.request_cache.clear()
        return {"message":"تم مسح الكاش"}

llm_provider = AdvancedLLMProvider()
