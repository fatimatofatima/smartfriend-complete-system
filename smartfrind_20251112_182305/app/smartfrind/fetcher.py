import requests
UA="Mozilla/5.0 (X11; Linux x86_64) SmartFrind/4.0"
def fetch(url: str, timeout: int = 6) -> str:
    r = requests.get(url, headers={"User-Agent": UA}, timeout=timeout, allow_redirects=True)
    r.raise_for_status()
    ctype = r.headers.get("Content-Type","")
    if "text" not in ctype and "html" not in ctype: return ""
    return r.text
