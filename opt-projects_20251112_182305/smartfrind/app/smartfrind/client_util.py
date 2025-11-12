import requests
DEFAULT_URL="http://127.0.0.1:8210/ask"
def ask_smartfrind(question: str, url: str = DEFAULT_URL, timeout: int = 10) -> str:
    try:
        r = requests.post(url, json={"q": question}, timeout=timeout)
        if r.status_code in (405,415):
            r = requests.get(url, params={"q": question}, timeout=timeout)
        r.raise_for_status()
        ct=(r.headers.get("content-type","").lower())
        data = r.json() if "json" in ct else {"answer": r.text}
        return data.get("answer") or data.get("message") or "لا جواب."
    except Exception as e:
        return f"تعذّر الاتصال: {e}"
