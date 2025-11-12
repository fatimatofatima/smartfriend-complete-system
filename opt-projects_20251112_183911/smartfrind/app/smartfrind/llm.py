import requests
from .config import LLM_API_KEY, LLM_ENDPOINT, LLM_MODEL
def llm_answer(question:str, ctx:list)->str:
    if not LLM_API_KEY:
        return (ctx[0]["text"][:250].strip().replace("\n"," ")+" [1]") if ctx else "لا تتوفر معلومة موثوقة."
    headers={"Authorization":f"Bearer {LLM_API_KEY}","Content-Type":"application/json"}
    ctx_txt="\n".join([f"[{i+1}] {c['text'][:800]} (src: {c['src']})" for i,c in enumerate(ctx)])
    system="أجب بدقة وباختصار. لا تختلق حقائق. أدرج أرقام المراجع فقط."
    user=f"السؤال: {question}\n\nالسياق:\n{ctx_txt if ctx else '(لا سياق)'}"
    r=requests.post(f"{LLM_ENDPOINT}/chat/completions",
        json={"model":LLM_MODEL,"messages":[{"role":"system","content":system},{"role":"user","content":user}],"temperature":0.2},
        timeout=60, headers=headers)
    if r.status_code!=200: return "تعذّر الاتصال بالنموذج."
    return r.json()["choices"][0]["message"]["content"]
