import os, requests
SEARXNG_URL = os.getenv("SEARXNG_URL","http://127.0.0.1:8080")
def search(q: str, max_results: int = 5, timeout: int = 8):
    r = requests.get(f"{SEARXNG_URL}/search", params={"q": q, "format":"json","language":"ar"}, timeout=timeout)
    r.raise_for_status()
    data = r.json(); out=[]
    for it in (data.get("results") or [])[:max_results]:
        url = it.get("url") or it.get("link")
        if url: out.append({"title": it.get("title",""), "url": url})
    return out
