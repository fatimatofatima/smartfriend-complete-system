# -*- coding: utf-8 -*-
"""
SmartFrind — Net Learner (Incremental Web→KB Ingest)
- زحف خفيف من مصادر موثوقة + Seeds مخصّصة
- فلترة جودة + IVS (Authority/Recency/Novelty/Consistency/Demand)
- إدراج مباشر في knowledge_base (+FTS) مع اجتناب التكرار
- آمن: لا يلمس أي خدمة قائمة، لا يحذف من المصدر
"""
import os, re, time, math, hashlib, sqlite3, requests, traceback
from datetime import datetime, timezone
from bs4 import BeautifulSoup
from urllib.parse import urlparse, urljoin

ROOT = "/opt/smartfrind"
DB   = os.getenv("SF_DB", f"{ROOT}/data/memory.sqlite")
LOGF = os.getenv("SF_LEARN_LOG", f"/var/log/smartfrind/learner.log")
LEARN_DIR = f"{ROOT}/learner"
SEEDS = os.path.join(LEARN_DIR, "seeds.txt")
ALLOW = os.path.join(LEARN_DIR, "allowlist_domains.txt")
DENY  = os.path.join(LEARN_DIR, "denylist_patterns.txt")

MAX_PAGES = int(os.getenv("SF_LEARN_MAX_PAGES", "60"))
PER_DOMAIN_LIMIT = int(os.getenv("SF_LEARN_PER_DOMAIN", "8"))
TIMEOUT = int(os.getenv("SF_LEARN_HTTP_TIMEOUT", "15"))

UA = "Mozilla/5.0 (NetLearner/4.1; +smartfrind)"
S_AUTH = {
  "lilianweng.github.io": 0.9,
  "huggingface.co": 0.85,
  "haystack.deepset.ai": 0.8,
  "qdrant.tech": 0.8,
  "engineering.atspotify.com": 0.75,
  "ai.googleblog.com": 0.8,
  "cohere.com": 0.75,
  "huyenchip.com": 0.8,
  "ruder.io": 0.8,
  "openai.com": 0.85
}

def log(msg):
    try:
        with open(LOGF, "a", encoding="utf-8") as f:
            f.write(f"[{datetime.now().isoformat(timespec='seconds')}] {msg}\n")
    except Exception:
        pass

def sha1(s:str)->str:
    return hashlib.sha1((s or "").encode("utf-8","ignore")).hexdigest()

def domain_of(url:str)->str:
    try:
        return urlparse(url).netloc.lower()
    except: return ""

def fetch(url:str)->tuple[str,str]:
    try:
        r = requests.get(url, timeout=TIMEOUT, headers={"User-Agent":UA})
        if r.status_code!=200 or not r.text: return "", ""
        soup = BeautifulSoup(r.text, "lxml")
        title = (soup.title.text.strip() if soup.title else url[:80])
        ps = [p.get_text(" ", strip=True) for p in soup.find_all("p")]
        text = "\n".join([t for t in ps if len(t)>=20])[:20000]
        return title, text
    except Exception as e:
        log(f"fetch_error {url}: {e}")
        return "", ""

def ensure_schema():
    con = sqlite3.connect(DB)
    con.executescript("""
    PRAGMA foreign_keys=ON;
    CREATE TABLE IF NOT EXISTS interactions(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      session_id TEXT, user_id TEXT, user_input TEXT, ai_response TEXT,
      intent_type TEXT, latency_ms INTEGER, error_code TEXT,
      timestamp DATETIME DEFAULT CURRENT_TIMESTAMP
    );
    """)
    con.commit(); con.close()

def jaccard(a:str,b:str)->float:
    sa, sb = set(a.lower().split()), set(b.lower().split())
    inter = len(sa & sb); uni = len(sa | sb) or 1
    return inter/uni

def nearest_jaccard(text:str, limit:int=200)->float:
    con = sqlite3.connect(DB)
    con.row_factory = sqlite3.Row
    try:
        rows = con.execute("SELECT raw_data FROM knowledge_base WHERE deleted_at IS NULL ORDER BY id DESC LIMIT ?", (limit,)).fetchall()
        best=0.0
        for r in rows:
            best=max(best, jaccard(text, r["raw_data"] or "" ))
        return best
    finally:
        con.close()

def demand_signal(text:str)->float:
    toks = [t for t in re.findall(r"[A-Za-z]{4,}", text.lower())][:5]
    if not toks: return 0.0
    q = " OR ".join([f"user_input LIKE '%{t}%'" for t in toks])
    con = sqlite3.connect(DB); con.row_factory=sqlite3.Row
    try:
        cnt = con.execute(f"SELECT COUNT(*) c FROM interactions WHERE timestamp > datetime('now','-7 days') AND ({q})").fetchone()["c"]
        return min(1.0, cnt/50.0)
    except: return 0.0
    finally: con.close()

def recency_weight(days:float, half=90.0)->float:
    return max(0.0, min(1.0, 0.5 ** (days/half)))

def estimate_authority(url:str)->float:
    d = domain_of(url)
    return S_AUTH.get(d, 0.6)

def accept_record(title:str, text:str, url:str)->bool:
    return bool(url) and len((text or "").strip()) >= 400

def ivs(authority, recency, novelty, consistency, demand)->float:
    return 0.35*authority + 0.25*recency + 0.20*novelty + 0.10*consistency + 0.10*demand

def insert_kb(title:str, text:str, url:str, tags:str, importance:float):
    con = sqlite3.connect(DB)
    try:
        cs = sha1((title or "") + (text[:200] or "") + (url or ""))
        con.execute("""
        INSERT OR IGNORE INTO knowledge_base
          (title, raw_data, category, analysis_summary, confidence_score, importance_score, source_link, tags, page_title, checksum)
        VALUES (?,?,?,?,?,?,?,?,?,?)
        """, (title, text, "Learning", None, 0.7, importance, url, tags, title, cs))
        con.commit()
    finally:
        con.close()

def load_lines(path:str)->list[str]:
    try:
        with open(path, "r", encoding="utf-8") as f:
            return [l.strip() for l in f if l.strip() and not l.strip().startswith("#")]
    except: return []

def should_skip(url:str, deny:list[str])->bool:
    u = url.lower()
    for p in deny:
        if p in u: return True
    return False

def crawl():
    ensure_schema()
    seeds = load_lines(SEEDS) or [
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
    allow = set(load_lines(ALLOW))
    deny  = load_lines(DENY)

    seen=set()
    per_dom={}
    Q=list(seeds)

    added=0; scanned=0
    while Q and scanned < MAX_PAGES:
        url = Q.pop(0)
        if url in seen: continue
        seen.add(url)
        d = domain_of(url)
        if allow and d not in allow: 
            continue
        if per_dom.get(d,0) >= PER_DOMAIN_LIMIT:
            continue
        if should_skip(url, deny):
            continue

        scanned += 1
        title, text = fetch(url)
        if not text: continue

        A = estimate_authority(url)
        R = recency_weight(0.0)     # بدون تاريخ موثّق: نعتبرها حديثة
        N = 1.0 - nearest_jaccard(text)
        C = 0.8
        D = demand_signal(text)
        score = ivs(A,R,N,C,D)

        if accept_record(title, text, url) and score >= 0.62:
            insert_kb(title, text, url, f"web,learn,{d}", score)
            added += 1
            log(f"ACCEPT [{score:.3f}] {url} :: {title[:80]}")
        else:
            log(f"REJECT [{score:.3f}] {url} :: {title[:80]}")

        # توسّع خفيف بالروابط الداخلية
        try:
            r = requests.get(url, timeout=TIMEOUT, headers={"User-Agent":UA})
            if r.status_code==200:
                soup = BeautifulSoup(r.text, "lxml")
                links = [a["href"] for a in soup.select("a[href]")][:200]
                for href in links:
                    nxt = urljoin(url, href)
                    if nxt.startswith("http"):
                        nd = domain_of(nxt)
                        if allow and nd not in allow: 
                            continue
                        if should_skip(nxt, deny):
                            continue
                        # لا نسمح بانفجار الدومين
                        if per_dom.get(nd,0) < PER_DOMAIN_LIMIT and nxt not in seen:
                            Q.append(nxt)
                per_dom[d] = per_dom.get(d,0) + 1
        except Exception as e:
            log(f"expand_error {url}: {e}")

    log(f"SUMMARY scanned={scanned} added={added} max={MAX_PAGES} per_dom_limit={PER_DOMAIN_LIMIT}")

if __name__=="__main__":
    t0=time.time()
    try:
        crawl()
    except Exception:
        log("FATAL:\n"+traceback.format_exc())
    finally:
        dt=int((time.time()-t0)*1000)
        log(f"RUN_DONE in {dt}ms")
