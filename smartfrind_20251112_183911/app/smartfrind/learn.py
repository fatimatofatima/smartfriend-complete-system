import hashlib, time
from typing import Dict, Any, List
from .web_rag import fetch_page_plain
from .ingest import insert_knowledge
SOURCES_CANON = [
  "https://lilianweng.github.io",
  "https://huggingface.co/blog",
  "https://haystack.deepset.ai/blog",
  "https://qdrant.tech/articles",
  "https://engineering.atspotify.com",
  "https://ai.googleblog.com",
  "https://cohere.com/blog",
  "https://huyenchip.com",
  "https://ruder.io",
  "https://openai.com/research"
]
def run_canon_learn(limit_each:int=2)->Dict[str,Any]:
    imported=0; errors=0
    for base in SOURCES_CANON:
        pg = fetch_page_plain(base)
        if len(pg.get("content",""))>=200:
            r = insert_knowledge(pg.get("title") or base[:80], pg["content"], "Learning", "ai,blog", base)
            if r.get("ok"): imported+=1
    return {"imported":imported,"errors":errors}
