import re
from bs4 import BeautifulSoup
def clean(html: str) -> str:
    soup = BeautifulSoup(html or "", "lxml")
    for t in soup(["script","style","noscript","header","footer","nav","form","aside"]): t.decompose()
    txt = soup.get_text(" ", strip=True)
    return re.sub(r"\s+"," ", txt).strip()
def chunk(text: str, size: int = 800, overlap: int = 80, cap:int=20):
    if not text: return []
    words=text.split(); out=[]; i=0; step=max(1, size-overlap)
    while i < len(words) and len(out) < cap: out.append(" ".join(words[i:i+size])); i+=step
    return out
