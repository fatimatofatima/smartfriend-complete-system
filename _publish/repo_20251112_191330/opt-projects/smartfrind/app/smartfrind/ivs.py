import re, math, hashlib
from .db import connect
SOURCE_AUTH_PRIOR = {
  "lilianweng.github.io": 0.9, "huggingface.co": 0.85, "haystack.deepset.ai": 0.8,
  "qdrant.tech": 0.8, "engineering.atspotify.com": 0.75, "ai.googleblog.com": 0.8,
  "cohere.com": 0.75, "huyenchip.com": 0.8, "ruder.io": 0.8, "openai.com": 0.85
}
def sha1(s:str)->str: return hashlib.sha1(s.encode("utf-8")).hexdigest()
def domain_of(url:str)->str:
    if not url: return ""
    m=re.search(r"https?://([^/]+)/?", url); return m.group(1).lower() if m else ""
def estimate_authority(url:str)->float: return SOURCE_AUTH_PRIOR.get(domain_of(url), 0.6)
def recency_half_life_days(days: float, half=90.0)->float: return max(0.0, min(1.0, 0.5 ** (days/half)))
def jaccard(a:str,b:str)->float:
    sa=set(a.lower().split()); sb=set(b.lower().split())
    inter=len(sa & sb); union=len(sa | sb) or 1; return inter/union
def nearest_jaccard(text:str)->float:
    con=connect()
    try:
        rows=con.execute("SELECT raw_data FROM knowledge_base WHERE deleted_at IS NULL ORDER BY id DESC LIMIT 200").fetchall()
        best=0.0
        for r in rows: best=max(best, jaccard(text, r["raw_data"]))
        return best
    finally: con.close()
def demand_from_interactions(text:str)->float:
    toks=[t for t in re.findall(r"\w+", text.lower()) if len(t)>=4]
    if not toks: return 0.0
    q=" OR ".join([f"user_input LIKE '%{t}%'" for t in toks[:5]])
    con=connect()
    try:
        cnt=con.execute(f"SELECT COUNT(*) c FROM interactions WHERE timestamp > datetime('now','-7 days') AND ({q})").fetchone()["c"]
        return min(1.0, cnt/50.0)
    except: return 0.0
    finally: con.close()
def consistency_dummy(_:str)->float: return 0.8
def ivs(authority, recency, novelty, consistency, demand)->float:
    return 0.35*authority + 0.25*recency + 0.20*novelty + 0.10*consistency + 0.10*demand
