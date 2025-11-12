#!/usr/bin/env python3
# -*- coding: utf-8 -*-

"""
SmartFriend UNIFIED v8.0
- Memory-first AI Agent (continuous memory) + Full RAG pipeline
- Data: Data Sources → Bronze → Silver → Gold → Vector (FAISS/Qdrant) → Hybrid → Answer
- Mind: LLM-ish classification (mock + fallback) + IVS quality + de-dup + caching
- Exec: Intent → Risk → Authorization → Execute/Crawl/Cleanup (isolated)
- Awareness: Logging/Metrics + Telegram initiatives (token hunting) + Monitor
- FastAPI endpoints: /ask /memory/* /ingest /pre/* /factory/promote /vector/* /exec /status
"""

import os, sqlite3, json, re, time, math, hashlib, threading, pathlib, sys, random
from datetime import datetime
from typing import Dict, Any, List, Optional

# =========================
# Global Settings
# =========================
DB = os.getenv("SF_DB", "smartfriend_unified.db")

# LLM-ish placeholders (no remote calls required)
LLM_API_KEY   = os.getenv("LLM_API_KEY", "")
LLM_ENDPOINT  = os.getenv("LLM_ENDPOINT", "https://api.openai.com/v1")
LLM_MODEL     = os.getenv("LLM_MODEL", "gpt-4o-mini")

ROOT_USER_ID  = os.getenv("SF_ROOT_USER", "root_user_001")

# Vector settings
VECTOR_PROVIDER = os.getenv("SF_VECTOR_PROVIDER", "faiss")  # faiss | qdrant
VECTOR_INDEX    = os.getenv("SF_VECTOR_INDEX", "sf_kb_v1")
QDRANT_URL      = os.getenv("QDRANT_URL", "")
QDRANT_API_KEY  = os.getenv("QDRANT_API_KEY", "")

# Telegram (optional)
TELEGRAM_BOT_TOKEN = os.getenv("TELEGRAM_BOT_TOKEN", "")
TELEGRAM_CHAT_ID   = os.getenv("TELEGRAM_CHAT_ID", "")

# System awareness
SYSTEM_ENVIRONMENT = {
    "os": os.uname().sysname if hasattr(os, "uname") else "Linux",
    "hosting": os.getenv("HOSTING_PROVIDER", "Contabo"),
    "public_ip": os.getenv("PUBLIC_IP", "0.0.0.0"),
}
DB_CLEANUP_THRESHOLD_GB = float(os.getenv("DB_CLEANUP_THRESHOLD_GB", "20"))

# Canonical sources
SOURCES_CANON = [
    "https://lilianweng.github.io","https://huggingface.co/blog","https://haystack.deepset.ai/blog",
    "https://qdrant.tech/articles","https://engineering.atspotify.com","https://ai.googleblog.com",
    "https://cohere.com/blog","https://huyenchip.com","https://ruder.io","https://openai.com/research"
]

# =========================
# Utils
# =========================
def sha1(s: str) -> str:
    return hashlib.sha1(s.encode("utf-8")).hexdigest()

def now_ts() -> str:
    return datetime.now().strftime("%Y-%m-%d %H:%M:%S")

def connect():
    con = sqlite3.connect(DB)
    con.row_factory = sqlite3.Row
    return con

def domain_of(url: str) -> str:
    if not url: return ""
    m = re.search(r"https?://([^/]+)/?", url)
    return m.group(1).lower() if m else ""

def file_size_gb(path: str) -> float:
    return (os.path.getsize(path)/(1024**3)) if os.path.exists(path) else 0.0

# =========================
# DB Schema (+FTS + Memory)
# =========================
DDL = r"""
PRAGMA foreign_keys=ON;

CREATE TABLE IF NOT EXISTS users (
  user_id TEXT PRIMARY KEY,
  handle TEXT, platform TEXT,
  created_at DATETIME DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE IF NOT EXISTS interactions (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  session_id TEXT, user_id TEXT,
  user_input TEXT NOT NULL, ai_response TEXT,
  intent_type TEXT, latency_ms INTEGER, error_code TEXT,
  timestamp DATETIME DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE IF NOT EXISTS knowledge_base (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  title TEXT, raw_data TEXT NOT NULL, category TEXT NOT NULL,
  analysis_summary TEXT,
  confidence_score REAL DEFAULT 0.5,
  importance_score REAL DEFAULT 0.5,
  source_link TEXT, tags TEXT, page_title TEXT,
  checksum TEXT UNIQUE,
  date_learned DATETIME DEFAULT CURRENT_TIMESTAMP,
  deleted_at DATETIME
);

CREATE TABLE IF NOT EXISTS data_sources (
  source_id TEXT PRIMARY KEY,
  name TEXT NOT NULL,
  kind TEXT NOT NULL,
  dsn TEXT,
  auth_json TEXT,
  enabled INTEGER DEFAULT 1,
  created_at DATETIME DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE IF NOT EXISTS staging_raw (
  batch_id TEXT,
  source_id TEXT, table_name TEXT,
  row_json TEXT NOT NULL,
  ingested_at DATETIME DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE IF NOT EXISTS staging_clean (
  batch_id TEXT,
  source_id TEXT, table_name TEXT,
  row_json TEXT NOT NULL,
  cleaned_at DATETIME DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE IF NOT EXISTS etl_runs (
  run_id TEXT PRIMARY KEY,
  source_id TEXT, table_name TEXT,
  batch_id TEXT, phase TEXT,
  rows_in INTEGER, rows_out INTEGER, errors INTEGER DEFAULT 0,
  metrics_json TEXT,
  started_at DATETIME DEFAULT CURRENT_TIMESTAMP,
  finished_at DATETIME
);

CREATE TABLE IF NOT EXISTS vector_status (
  kb_id INTEGER PRIMARY KEY,
  provider TEXT NOT NULL,
  index_name TEXT NOT NULL,
  chunk_count INTEGER DEFAULT 0,
  indexed_at DATETIME DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE IF NOT EXISTS faiss_map (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  index_name TEXT NOT NULL,
  kb_id INTEGER NOT NULL,
  chunk_no INTEGER NOT NULL,
  title TEXT, category TEXT, tags TEXT
);

CREATE TABLE IF NOT EXISTS system_metrics(
  metric_name TEXT PRIMARY KEY,
  metric_value INTEGER DEFAULT 0,
  last_updated DATETIME DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE IF NOT EXISTS executive_decisions(
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  user_id TEXT, command TEXT NOT NULL,
  intent_classified TEXT, risk_assessment TEXT,
  decision_taken TEXT, reasoning TEXT,
  timestamp DATETIME DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE IF NOT EXISTS authorization_log(
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  user_id TEXT, action_type TEXT, authorized INTEGER, reason TEXT,
  timestamp DATETIME DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE IF NOT EXISTS classification_cache(
  text_hash TEXT PRIMARY KEY,
  category TEXT NOT NULL,
  tags TEXT NOT NULL,
  created_at DATETIME DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE IF NOT EXISTS query_cache(
  query_hash TEXT PRIMARY KEY,
  answer_json TEXT NOT NULL,
  context_count INTEGER DEFAULT 0,
  created_at DATETIME DEFAULT CURRENT_TIMESTAMP
);

-- Continuous Memory
CREATE TABLE IF NOT EXISTS memories(
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  user_id TEXT NOT NULL,
  mem_type TEXT NOT NULL,              -- episodic | semantic | preference | task
  content TEXT NOT NULL,
  source TEXT,
  tags TEXT,
  importance REAL DEFAULT 0.5,
  decay REAL DEFAULT 1.0,
  embedding TEXT,
  first_seen DATETIME DEFAULT CURRENT_TIMESTAMP,
  last_accessed DATETIME DEFAULT CURRENT_TIMESTAMP,
  UNIQUE(user_id, mem_type, content) ON CONFLICT IGNORE
);

CREATE TABLE IF NOT EXISTS memory_links(
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  src_id INTEGER NOT NULL,
  dst_id INTEGER NOT NULL,
  relation TEXT,
  weight REAL DEFAULT 0.5,
  created_at DATETIME DEFAULT CURRENT_TIMESTAMP,
  UNIQUE(src_id, dst_id, relation) ON CONFLICT IGNORE
);

CREATE INDEX IF NOT EXISTS idx_mem_user ON memories(user_id, mem_type);
CREATE INDEX IF NOT EXISTS idx_mem_access ON memories(last_accessed);

-- Helpful indexes
CREATE INDEX IF NOT EXISTS idx_staging_raw_batch ON staging_raw(batch_id);
CREATE INDEX IF NOT EXISTS idx_staging_clean_batch ON staging_clean(batch_id);
CREATE INDEX IF NOT EXISTS idx_kb_checksum ON knowledge_base(checksum);
CREATE INDEX IF NOT EXISTS idx_interactions_ts ON interactions(timestamp);
"""

def init_db():
    con = connect()
    con.executescript(DDL)
    con.commit(); con.close()

    # register canonical sources
    for s in SOURCES_CANON:
        try:
            ds_register(domain_of(s), "web", s, None)
        except Exception:
            pass

    # FTS (if available)
    con = connect()
    try:
        con.execute("""
        CREATE VIRTUAL TABLE IF NOT EXISTS kb_fts
        USING fts5(
          title, text, category, tags,
          content='knowledge_base', content_rowid='id',
          tokenize='unicode61'
        );
        """)
        con.execute("""
        CREATE TRIGGER IF NOT EXISTS kb_ai AFTER INSERT ON knowledge_base BEGIN
          INSERT INTO kb_fts(rowid,title,text,category,tags)
          VALUES (new.id, COALESCE(new.title,''), COALESCE(new.raw_data,''), COALESCE(new.category,''), COALESCE(new.tags,''));
        END;
        """)
        con.execute("""
        CREATE TRIGGER IF NOT EXISTS kb_au AFTER UPDATE ON knowledge_base BEGIN
          INSERT INTO kb_fts(kb_fts,rowid,title,text,category,tags)
          VALUES('delete', old.id, old.title, old.raw_data, old.category, old.tags);
          INSERT INTO kb_fts(rowid,title,text,category,tags)
          VALUES (new.id, COALESCE(new.title,''), COALESCE(new.raw_data,''), COALESCE(new.category,''), COALESCE(new.tags,''));
        END;
        """)
    except Exception as e:
        print("⚠️ FTS5 unavailable:", e)
    con.commit(); con.close()

# =========================
# Embeddings (local)
# =========================
_EMBED_MODEL = None
_FAISS_IDX = {}
_qdrant = None

def get_embedder():
    global _EMBED_MODEL
    if _EMBED_MODEL is None:
        try:
            from sentence_transformers import SentenceTransformer
            _EMBED_MODEL = SentenceTransformer("sentence-transformers/all-MiniLM-L6-v2")
        except Exception:
            _EMBED_MODEL = None
    return _EMBED_MODEL

def embed_texts(texts:List[str]) -> List[List[float]]:
    m = get_embedder()
    if m is None:
        return [[0.0]*384 for _ in texts]
    vecs = m.encode(texts, normalize_embeddings=True, show_progress_bar=False)
    return [v.tolist() for v in vecs]

# =========================
# Classification (mock + fallback)
# =========================
CLASSIFICATION_CATEGORIES = [
    "التقنية والبرمجة","الذكاء الاصطناعي","قواعد البيانات","الأمن السيبراني","التعلم الآلي",
    "البحث العلمي","التطوير الوظيفي","أدوات المطورين","القواعد والتعليمات",
    "المشكلات والأخطاء","التحليلات والإحصائيات","التقنية العامة"
]

def mock_llm_classification(text: str) -> Dict[str, str]:
    time.sleep(0.05)
    t = text.lower()
    def has(*words): return any(w in t for w in words)
    if has('ai','llm','gpt','transformer'): return {"category":"الذكاء الاصطناعي","tags":"ai,llm,transformers"}
    if has('database','sql','index','table'): return {"category":"قواعد البيانات","tags":"database,sql,index"}
    if has('security','encrypt','firewall','vulnerability'): return {"category":"الأمن السيبراني","tags":"security,encryption"}
    if has('machine learning','model','neural','ml'): return {"category":"التعلم الآلي","tags":"ml,models,neural"}
    if has('bug','error','fix','debug','crash'): return {"category":"المشكلات والأخطاء","tags":"bugs,debugging"}
    if has('tutorial','guide','how to','step by step'): return {"category":"القواعد والتعليمات","tags":"guide,how-to"}
    if has('python','javascript','coding','code'): return {"category":"التقنية والبرمجة","tags":"programming,code"}
    if has('paper','research','study','academic'): return {"category":"البحث العلمي","tags":"research,paper"}
    return {"category": random.choice(CLASSIFICATION_CATEGORIES), "tags": "general,auto"}

def fallback_classification(text: str) -> Dict[str, str]:
    t = text.lower()
    def has(*words): return any(w in t for w in words)
    if has('python','javascript','code'): return {"category":"التقنية والبرمجة","tags":"programming,code"}
    if has('research','paper'): return {"category":"البحث العلمي","tags":"research"}
    if has('data','stats'): return {"category":"التحليلات والإحصائيات","tags":"data,stats"}
    return {"category":"التقنية العامة","tags":"general"}

def llm_classify_text_enhanced(text: str) -> Dict[str, str]:
    text_hash = sha1(text[:1000])
    con = connect()
    row = con.execute("SELECT category,tags FROM classification_cache WHERE text_hash=?", (text_hash,)).fetchone()
    con.close()
    if row: return {"category":row["category"], "tags":row["tags"]}

    res = mock_llm_classification(text) if LLM_API_KEY else fallback_classification(text)

    con = connect()
    con.execute("INSERT OR REPLACE INTO classification_cache VALUES (?,?,?,CURRENT_TIMESTAMP)",
                (text_hash, res["category"], res["tags"]))
    con.commit(); con.close()
    return res

# =========================
# IVS + De-dup
# =========================
SOURCE_AUTH_PRIOR = {
    "lilianweng.github.io":0.9,"huggingface.co":0.85,"haystack.deepset.ai":0.8,"qdrant.tech":0.8,
    "engineering.atspotify.com":0.75,"ai.googleblog.com":0.8,"cohere.com":0.75,"huyenchip.com":0.8,
    "ruder.io":0.8,"openai.com":0.85
}

def recency_half_life_days(days: float, half=90.0) -> float:
    return max(0.0, min(1.0, 0.5 ** (days/half)))

def jaccard(a: str, b: str) -> float:
    sa, sb = set(a.lower().split()), set(b.lower().split())
    inter, uni = len(sa & sb), len(sa | sb) or 1
    return inter/uni

def estimate_authority(src_link: str) -> float:
    return SOURCE_AUTH_PRIOR.get(domain_of(src_link), 0.6)

def nearest_jaccard(con, text: str) -> float:
    rows = con.execute("SELECT raw_data FROM knowledge_base ORDER BY id DESC LIMIT 200").fetchall()
    best = 0.0
    for r in rows: best = max(best, jaccard(text, r["raw_data"]))
    return best

def demand_from_interactions(con, text: str) -> float:
    toks = [t for t in re.findall(r"\w+", text.lower()) if len(t)>=4]
    if not toks: return 0.0
    q = " OR ".join(f"user_input LIKE '%{t}%'" for t in toks[:5])
    try:
        cnt = con.execute(f"SELECT COUNT(*) c FROM interactions WHERE timestamp > datetime('now','-7 days') AND ({q})").fetchone()["c"]
    except: cnt = 0
    return min(1.0, cnt/50.0)

def ivs(authority, recency, novelty, consistency, demand) -> float:
    return 0.35*authority + 0.25*recency + 0.20*novelty + 0.10*consistency + 0.10*demand

def insert_knowledge(title: str, text: str, category: str, tags: str, source_link: str) -> Dict[str,Any]:
    con = connect()
    try:
        if not text or len(text.strip())<200 or not source_link:
            return {"ok":False,"reason":"REJECTED_INPUT_QUALITY"}
        cs = sha1((title or "") + text[:200] + (category or ""))
        exist = con.execute("SELECT id FROM knowledge_base WHERE checksum=?", (cs,)).fetchone()
        if exist:
            return {"ok":False,"reason":"DUPLICATE_CONTENT","existing_id":exist["id"]}

        R = recency_half_life_days(0); A = estimate_authority(source_link)
        N = 1.0 - nearest_jaccard(con, text); C = 0.8; D = demand_from_interactions(con, text)
        score = ivs(A,R,N,C,D)
        if score < 0.62:
            return {"ok":False,"reason":"REJECTED_LOW_IVS","ivs":round(score,3)}

        con.execute("""
          INSERT OR IGNORE INTO knowledge_base
          (title,raw_data,category,analysis_summary,confidence_score,importance_score,source_link,tags,page_title,checksum)
          VALUES (?,?,?,?,?,?,?,?,?,?)
        """,(title,text,category,None,0.7,score,source_link,tags,title,cs))
        con.commit()
        return {"ok":True,"ivs":round(score,3),"layer":"GOLD"}
    finally:
        con.close()

# =========================
# ETL helpers
# =========================
def calculate_row_checksum(row_dict: dict, primary_keys: list = None) -> str:
    if primary_keys:
        data = ''.join(str(row_dict.get(pk,'')) for pk in primary_keys)
    else:
        important = ['title','text','content','description','name','body']
        data = ''.join(str(row_dict.get(f,'')) for f in important) or str(row_dict)
    return sha1(data)

def ds_register(name:str, kind:str, dsn:str, auth:dict|None=None) -> dict:
    sid = "src_"+sha1(name+kind)[:8]
    con = connect()
    con.execute("""INSERT OR REPLACE INTO data_sources(source_id,name,kind,dsn,auth_json,enabled)
                   VALUES(?,?,?,?,?,1)""",(sid,name,kind,dsn,json.dumps(auth or {})))
    con.commit(); con.close()
    return {"ok":True,"source_id":sid}

def ds_snapshot_table(source_id:str, table:str, where:str|None=None, limit:int|None=5000) -> dict:
    try:
        from sqlalchemy import create_engine
        import pandas as pd
    except ImportError:
        return {"ok":False,"reason":"SQLALCHEMY_OR_PANDAS_MISSING"}

    con = connect()
    ds = con.execute("SELECT * FROM data_sources WHERE source_id=? AND enabled=1",(source_id,)).fetchone()
    con.close()
    if not ds: return {"ok":False,"reason":"SOURCE_NOT_FOUND"}

    try:
        engine = create_engine(ds["dsn"])
        q = f"SELECT * FROM {table}"
        if where: q += f" WHERE {where}"
        if limit: q += f" LIMIT {int(limit)}"
        import pandas as pd
        df = pd.read_sql(q, engine)
    except Exception as e:
        return {"ok":False,"reason":f"SOURCE_QUERY_FAILED: {str(e)}"}

    batch_id = sha1(f"{source_id}:{table}:{now_ts()}")
    con = connect()
    rows, skipped_dupes = 0, 0
    try:
        for _, row in df.iterrows():
            rd = row.to_dict()
            rcs = calculate_row_checksum(rd)
            if con.execute("SELECT 1 FROM knowledge_base WHERE checksum=?", (rcs,)).fetchone():
                skipped_dupes += 1; continue
            con.execute("INSERT INTO staging_raw(batch_id,source_id,table_name,row_json) VALUES(?,?,?,?)",
                        (batch_id, source_id, table, json.dumps(rd, ensure_ascii=False)))
            rows += 1
        con.execute("""INSERT INTO etl_runs(run_id,source_id,table_name,batch_id,phase,rows_in,rows_out,metrics_json)
                       VALUES(?,?,?,?,?,?,?,?)""",
                    (sha1(batch_id)[:12],source_id,table,batch_id,"SNAPSHOT",len(df),rows,
                     json.dumps({"skipped_duplicates":skipped_dupes})))
        con.commit()
        return {"ok":True,"batch_id":batch_id,"rows":rows,"skipped_duplicates":skipped_dupes,"layer":"BRONZE"}
    finally:
        con.close()

def ds_clean_batch(batch_id:str, recipe:dict) -> dict:
    con = connect()
    raw = con.execute("SELECT source_id,table_name,row_json FROM staging_raw WHERE batch_id=?",(batch_id,)).fetchall()
    con.close()
    if not raw: return {"ok":False,"reason":"BATCH_NOT_FOUND"}

    con = connect(); rows_out = 0
    try:
        for r in raw:
            obj = json.loads(r["row_json"])
            if recipe.get("select"):
                obj = {k:obj.get(k) for k in recipe["select"]}
            for a,b in (recipe.get("rename") or {}).items():
                if a in obj: obj[b] = obj.pop(a)
            if any(obj.get(k) in (None,"") for k in (recipe.get("drop_if_null_any") or [])):
                continue
            for k,v in (recipe.get("map") or {}).items():
                obj[k] = v
            con.execute("INSERT INTO staging_clean(batch_id,source_id,table_name,row_json) VALUES(?,?,?,?)",
                        (batch_id, r["source_id"], r["table_name"], json.dumps(obj, ensure_ascii=False)))
            rows_out += 1
        con.execute("""UPDATE etl_runs SET phase='CLEAN', rows_out=?, finished_at=CURRENT_TIMESTAMP
                       WHERE batch_id=? AND phase='SNAPSHOT'""",(rows_out,batch_id))
        con.commit()
        return {"ok":True,"rows_out":rows_out,"layer":"SILVER"}
    finally:
        con.close()

def promote_to_factory(batch_id:str, mapping:dict, default_category="General", default_tags=""):
    con = connect()
    clean = con.execute("SELECT row_json FROM staging_clean WHERE batch_id=?",(batch_id,)).fetchall()
    con.close()
    if not clean: return {"ok":False,"reason":"CLEAN_BATCH_EMPTY"}

    imported, rejected = 0, 0
    for r in clean:
        obj = json.loads(r["row_json"])
        title = str(obj.get(mapping.get("title","title"), "")).strip()
        text  = str(obj.get(mapping.get("text","text"), "")).strip()
        src   = str(obj.get(mapping.get("source_link","source_link"), "")).strip()
        # AI classification
        llm_res = llm_classify_text_enhanced(text)
        cat, tags = llm_res["category"] or default_category, llm_res["tags"] or default_tags
        res = insert_knowledge(title,text,cat,tags,src)
        if res.get("ok"): imported += 1
        else: rejected += 1

    con = connect()
    con.execute("""INSERT INTO etl_runs(run_id,batch_id,phase,rows_in,rows_out,metrics_json,finished_at)
                   VALUES(?,?,?,?,?,?,CURRENT_TIMESTAMP)""",
                (sha1(batch_id+"G")[:12], batch_id, "PROMOTE", len(clean), imported,
                 json.dumps({"rejected":rejected,"classification_used":True})))
    con.commit(); con.close()
    return {"ok":True,"gold_imported":imported,"rejected":rejected,"layer":"GOLD"}

# =========================
# Vector Index (FAISS/Qdrant)
# =========================
def _chunk_text(txt:str, max_chars:int=1200) -> List[str]:
    txt = (txt or "").strip()
    if not txt: return []
    return [txt[i:i+max_chars] for i in range(0, len(txt), max_chars)]

def _get_qdrant():
    global _qdrant
    if _qdrant is None and QDRANT_URL:
        try:
            from qdrant_client import QdrantClient
            _qdrant = QdrantClient(url=QDRANT_URL, api_key=QDRANT_API_KEY or None, timeout=20)
        except Exception:
            _qdrant = None
    return _qdrant

def _faiss_path(index_name:str):
    base = pathlib.Path("vector_indexes"); base.mkdir(exist_ok=True)
    return base / f"{index_name}.faiss"

def _get_faiss_index(index_name:str, dim:int):
    import faiss
    cache = _FAISS_IDX.get(index_name)
    if cache is not None: return cache
    path = _faiss_path(index_name)
    if path.exists():
        idx = faiss.read_index(str(path))
    else:
        idx = faiss.IndexFlatIP(dim)
    _FAISS_IDX[index_name] = idx
    return idx

def _save_faiss(index_name:str):
    import faiss
    path = _faiss_path(index_name)
    faiss.write_index(_FAISS_IDX[index_name], str(path))

def vector_build(provider:str|None=None, index_name:str|None=None, limit:int|None=3000):
    provider = (provider or VECTOR_PROVIDER).lower()
    index_name = index_name or VECTOR_INDEX
    con = connect()
    rows = con.execute("""
      SELECT k.id, k.title, k.raw_data, k.category, COALESCE(k.tags,'') AS tags
      FROM knowledge_base k
      LEFT JOIN vector_status v ON v.kb_id=k.id
      WHERE v.kb_id IS NULL OR v.provider!=?
      ORDER BY k.id DESC LIMIT ?
    """,(provider, limit or 3000)).fetchall()
    con.close()
    if not rows: return {"ok":True,"indexed":0}

    docs, meta = [], []
    for r in rows:
        chunks = _chunk_text(f"{r['title']}\n\n{r['raw_data']}", 1200) or [r['title']]
        for i,ch in enumerate(chunks):
            docs.append(ch)
            meta.append({"kb_id":int(r["id"]), "chunk_no":i, "title":r["title"], "category":r["category"], "tags":r["tags"]})
    vecs = embed_texts(docs); dim = len(vecs[0]) if vecs else 384

    if provider == "qdrant":
        cli = _get_qdrant()
        if not cli:
            return {"ok":False,"reason":"QDRANT_NOT_AVAILABLE"}
        from qdrant_client.http import models as qm
        cli.recreate_collection(collection_name=index_name,
            vectors_config=qm.VectorParams(size=dim, distance=qm.Distance.COSINE))
        points = [qm.PointStruct(id=None, vector=v, payload=m) for v,m in zip(vecs,meta)]
        cli.upsert(collection_name=index_name, points=points)
        _mark_vector_status(meta, provider, index_name)
        return {"ok":True,"provider":"qdrant","indexed":len(points)}
    else:
        import numpy as np
        idx = _get_faiss_index(index_name, dim)
        arr = np.array(vecs, dtype="float32")
        idx.add(arr); _save_faiss(index_name)
        con = connect()
        for m in meta:
            con.execute("""INSERT INTO faiss_map(index_name,kb_id,chunk_no,title,category,tags)
                           VALUES(?,?,?,?,?,?)""",(index_name,m["kb_id"],m["chunk_no"],m["title"],m["category"],m["tags"]))
        _mark_vector_status(meta, provider, index_name, con=con)
        con.commit(); con.close()
        return {"ok":True,"provider":"faiss","indexed":len(meta)}

def _mark_vector_status(meta:list[dict], provider:str, index_name:str, con=None):
    from collections import Counter
    cc = Counter([m["kb_id"] for m in meta])
    need_close=False
    if con is None:
        con = connect(); need_close=True
    for kb_id, ch in cc.items():
        con.execute("""INSERT OR REPLACE INTO vector_status(kb_id,provider,index_name,chunk_count,indexed_at)
                       VALUES(?,?,?,?,CURRENT_TIMESTAMP)""",(kb_id,provider,index_name,int(ch)))
    if need_close: con.commit(); con.close()

def vector_search(query:str, top_k:int=8, provider:str|None=None, index_name:str|None=None,
                  filter_category:str|None=None, filter_tag:str|None=None):
    provider = (provider or VECTOR_PROVIDER).lower()
    index_name = index_name or VECTOR_INDEX
    emb = embed_texts([query])[0]
    res=[]
    if provider == "qdrant":
        cli = _get_qdrant()
        if not cli: return []
        from qdrant_client.http import models as qm
        must=[]
        if filter_category: must.append(qm.FieldCondition(key="category", match=qm.MatchValue(value=filter_category)))
        if filter_tag: must.append(qm.FieldCondition(key="tags", match=qm.MatchText(text=filter_tag)))
        flt = qm.Filter(must=must) if must else None
        hits = cli.search(collection_name=index_name, query_vector=emb, limit=top_k, query_filter=flt)
        for h in hits:
            p = h.payload or {}
            res.append({"kb_id":p.get("kb_id"),"chunk_no":p.get("chunk_no"),"score":float(h.score)})
    else:
        try:
            import numpy as np
            idx = _get_faiss_index(index_name, dim=len(emb))
            x = np.array([emb], dtype="float32")
            scores, ids = idx.search(x, top_k)
            scores = scores[0].tolist(); ids = ids[0].tolist()
            con = connect()
            for i, sc in zip(ids, scores):
                row = con.execute("SELECT kb_id,chunk_no FROM faiss_map WHERE index_name=? AND id=?",(index_name,i+1)).fetchone()
                if row: res.append({"kb_id":row["kb_id"],"chunk_no":row["chunk_no"],"score":sc})
            con.close()
        except Exception:
            return []
    return res

# =========================
# Hybrid search + Answer
# =========================
def fts_search(query:str, top_k:int=12, filter_category:str|None=None, filter_tag:str|None=None):
    con=connect()
    try:
        rows = con.execute("""
          SELECT k.id, k.title, k.raw_data, k.category, k.tags, k.source_link, bm25(kb_fts) AS rank
          FROM kb_fts JOIN knowledge_base k ON k.id = kb_fts.rowid
          WHERE kb_fts MATCH ?
            AND (? IS NULL OR k.category = ?)
            AND (? IS NULL OR k.tags LIKE '%'||?||'%')
          ORDER BY rank LIMIT ?;
        """,(query, filter_category, filter_category, filter_tag, filter_tag, top_k)).fetchall()
        return [{"id":r["id"],"title":r["title"],"text":r["raw_data"],"category":r["category"],
                 "tags":r["tags"],"source":r["source_link"],"rank":r["rank"]} for r in rows]
    except Exception:
        return []
    finally:
        con.close()

def hybrid_search(query:str, k_vec:int=8, k_fts:int=12, top_final:int=8,
                  filter_category:str|None=None, filter_tag:str|None=None,
                  provider:str|None=None, index_name:str|None=None):
    vec = vector_search(query, k_vec, provider, index_name, filter_category, filter_tag)
    fts = fts_search(query, k_fts, filter_category, filter_tag)
    by_id = {}
    con = connect()
    for v in vec:
        row = con.execute("SELECT * FROM knowledge_base WHERE id=?",(v["kb_id"],)).fetchone()
        if row:
            by_id[row["id"]] = {
                "id": row["id"], "title": row["title"], "text": row["raw_data"],
                "category": row["category"], "tags": row["tags"], "source": row["source_link"],
                "score": v["score"], "_source":"vec"
            }
    con.close()
    for c in fts:
        if c["id"] not in by_id:
            c["_source"]="fts"; by_id[c["id"]] = c
    cands = list(by_id.values())
    def _key(c): return (0 if c.get("_source")=="vec" else 1, -c.get("score",0) if c.get("_source")=="vec" else c.get("rank",1e9))
    cands.sort(key=_key)
    return cands[:top_final]

def split_sents(text:str):
    if not text: return []
    parts = re.split(r'(?<=[\.\!\؟\!])\s+|\n+', text)
    return [p.strip() for p in parts if len(p.strip())>=6]

def synth_answer(query:str, contexts:list[dict], max_sents:int=6):
    all_sents=[]; meta=[]
    for di,doc in enumerate(contexts):
        sents = split_sents(doc.get("text",""))
        for si,s in enumerate(sents):
            all_sents.append(s); meta.append({"di":di,"si":si})
    if not all_sents:
        return {"answer":"لا توجد مقاطع كافية.","evidence":[]}
    qs = embed_texts([query])[0]; ss = embed_texts(all_sents)
    import numpy as np
    qv = np.array(qs, dtype="float32"); sv = np.array(ss, dtype="float32")
    sims = sv @ qv
    idxs = sims.argsort()[-max_sents:][::-1]
    selected=[]; evidence=[]
    kws = [k for k in re.findall(r"[\w\u0600-\u06FF]+", query) if len(k)>=3][:8]
    for i in idxs:
        sent = all_sents[i]
        for k in kws:
            sent = re.sub(rf"({re.escape(k)})", r"<mark>\1</mark>", sent, flags=re.IGNORECASE)
        selected.append(sent)
        # guard
        d = contexts[meta[i]["di"]] if meta[i]["di"] < len(contexts) else {"title":"", "source":""}
        evidence.append({"title": d.get("title",""), "source": d.get("source",""), "excerpt": sent})
    return {"answer":" ".join(selected).strip(), "evidence":evidence}

# =========================
# Continuous Memory
# =========================
class ContinuousMemory:
    def __init__(self): pass

    def _estimate_importance(self, text: str, mem_type: str) -> float:
        score = 0.4
        if mem_type == "preference": score += 0.2
        if re.search(r"(سأ|سوف|موعد|ذكّرني|deadline|غداً|غدًا)", text): score += 0.2
        if len(text) > 140: score += 0.1
        return max(0.1, min(1.0, score))

    def _embedding(self, text: str):
        try: return embed_texts([text])[0]
        except Exception: return None

    def write(self, user_id: str, content: str, mem_type: str="episodic", tags: str="", source: str="interaction"):
        if not content or not user_id: 
            return {"ok": False, "reason": "BAD_INPUT"}
        imp = self._estimate_importance(content, mem_type)
        emb = self._embedding(content)
        con = connect()
        try:
            con.execute("""
              INSERT OR IGNORE INTO memories(user_id,mem_type,content,source,tags,importance,decay,embedding)
              VALUES(?,?,?,?,?,?,?,?)
            """,(user_id,mem_type,content,source,tags,float(imp),1.0,json.dumps(emb) if emb else None))
            con.execute("UPDATE memories SET last_accessed=CURRENT_TIMESTAMP WHERE user_id=? AND mem_type=? AND content=?",
                        (user_id,mem_type,content))
            con.commit()
            return {"ok": True, "importance": imp}
        finally:
            con.close()

    def _kw_score(self, q: str, t: str) -> float:
        qset = set(re.findall(r"[\w\u0600-\u06FF]+", q.lower()))
        tset = set(re.findall(r"[\w\u0600-\u06FF]+", t.lower()))
        if not qset or not tset: return 0.0
        inter = len(qset & tset)
        return inter / math.sqrt(len(qset) * len(tset))

    def recall(self, user_id: str, query: str, top_k: int=6) -> list:
        con = connect()
        rows = con.execute("""
          SELECT id, mem_type, content, tags, importance, decay, embedding
          FROM memories WHERE user_id=?
          ORDER BY last_accessed DESC LIMIT 1000
        """,(user_id,)).fetchall()
        con.close()
        if not rows: return []
        try: qv = embed_texts([query])[0]
        except Exception: qv = None

        scored=[]
        for r in rows:
            base = r["importance"] * r["decay"]
            if qv and r["embedding"]:
                import numpy as np
                try:
                    mv = np.array(json.loads(r["embedding"]), dtype="float32")
                    qn = np.array(qv, dtype="float32")
                    sim = float(mv @ qn)
                except Exception:
                    sim = self._kw_score(query, r["content"])
            else:
                sim = self._kw_score(query, r["content"])
            scored.append((sim*(0.7+0.3*base), r))
        scored.sort(key=lambda x:x[0], reverse=True)
        out=[]
        for s, r in scored[:top_k]:
            out.append({"id":r["id"],"title":f"Memory:{r['mem_type']}","text":r["content"],
                        "source":f"memory://{r['id']}","tags":r["tags"],"score":float(s)})
        # touch access time
        ids=[o["id"] for o in out]
        if ids:
            con=connect()
            con.execute(f"UPDATE memories SET last_accessed=CURRENT_TIMESTAMP WHERE id IN ({','.join('?'*len(ids))})", ids)
            con.commit(); con.close()
        return out

    def consolidate(self, user_id: str, sim_threshold: float=0.88, window: int=600) -> dict:
        con = connect()
        rows = con.execute("""
          SELECT id, content, mem_type, importance FROM memories
          WHERE user_id=? ORDER BY importance DESC, last_accessed DESC LIMIT ?
        """,(user_id, window)).fetchall()
        con.close()
        if len(rows)<2: return {"merged":0}
        merged, seen = 0, set()
        for i in range(len(rows)):
            if rows[i]["id"] in seen: continue
            ci = rows[i]["content"]
            for j in range(i+1, len(rows)):
                if rows[j]["id"] in seen: continue
                cj = rows[j]["content"]
                si = set(re.findall(r"[\w\u0600-\u06FF]+", ci.lower()))
                sj = set(re.findall(r"[\w\u0600-\u06FF]+", cj.lower()))
                jacc = len(si & sj)/max(1,len(si|sj))
                if jacc >= sim_threshold:
                    keep = rows[i] if rows[i]["importance"]>=rows[j]["importance"] else rows[j]
                    drop = rows[j] if keep["id"]==rows[i]["id"] else rows[i]
                    con = connect()
                    try:
                        con.execute("DELETE FROM memories WHERE id=?", (drop["id"],))
                        con.execute("""INSERT OR IGNORE INTO memory_links(src_id,dst_id,relation,weight)
                                       VALUES(?,?,?,?)""",(keep["id"],drop["id"],"same_as",1.0))
                        con.commit(); merged+=1; seen.add(drop["id"])
                    finally:
                        con.close()
        return {"merged":merged}

MEMORY = ContinuousMemory()

def maybe_autocapture_preference(user_id: str, text: str):
    if re.search(r"(بحب|أفضل|لا أحب|أكره|فضّل|dark mode|الوضع الداكن)", text, re.IGNORECASE):
        MEMORY.write(user_id, f"Preference: {text}", "preference", tags="user,preference", source="autocapture")
    if re.search(r"(ذكّرني|تذكير|موعد|deadline|غدًا|غدا|غداً)", text, re.IGNORECASE):
        MEMORY.write(user_id, f"Task: {text}", "task", tags="user,task", source="autocapture")

# =========================
# Query cache (hybrid)
# =========================
def cached_hybrid_search(query: str, k_vec: int=8, k_fts: int=12, top_final: int=8,
                         filter_category: str|None=None, filter_tag: str|None=None,
                         provider: str|None=None, index_name: str|None=None,
                         cache_ttl_minutes: int=60) -> List[Dict]:
    qh = sha1(f"{query}_{filter_category}_{filter_tag}_{top_final}")
    con = connect()
    row = con.execute("""
      SELECT answer_json FROM query_cache
      WHERE query_hash=? AND created_at > datetime('now', ?)
    """,(qh, f"-{cache_ttl_minutes} minutes")).fetchone()
    con.close()
    if row: return json.loads(row["answer_json"])

    res = hybrid_search(query, k_vec, k_fts, top_final, filter_category, filter_tag, provider, index_name)
    con = connect()
    con.execute("""INSERT OR REPLACE INTO query_cache(query_hash,answer_json,context_count,created_at)
                   VALUES(?,?,?,CURRENT_TIMESTAMP)""",(qh, json.dumps(res), len(res)))
    con.commit(); con.close()
    return res

# =========================
# Execution / Authorization / Crawler
# =========================
AUTHORIZED_USERS = {ROOT_USER_ID, "admin_user_002"}

def analyze_intent(text:str):
    tl = text.lower()
    if any(w in tl for w in ["نفذ","run code","execute","شغل الكود"]): return {"intent":"CODE_EXECUTION","risk":"HIGH"}
    if any(w in tl for w in ["نظف","cleanup","مسح الذاكرة"]):        return {"intent":"CLEANUP","risk":"MEDIUM"}
    if any(w in tl for w in ["اجمع","crawl","fetch","http://","https://"]): return {"intent":"CRAWL","risk":"MEDIUM"}
    return {"intent":"CONVERSATION","risk":"LOW"}

def check_authorization(user_id:str, action:str, risk:str):
    if risk in ("LOW","MEDIUM"): ok,reason=True,"مخاطرة مقبولة"
    elif risk=="HIGH" and user_id in AUTHORIZED_USERS: ok,reason=True,"مستخدم مفوض"
    else: ok,reason=False,"غير مفوض"
    con=connect()
    con.execute("""INSERT INTO authorization_log(user_id,action_type,authorized,reason)
                   VALUES(?,?,?,?)""",(user_id,action,int(ok),reason))
    con.commit(); con.close()
    return ok,reason

def exec_code_isolated(code:str) -> str:
    import subprocess
    try:
        p = subprocess.run([sys.executable,"-c",code], capture_output=True, text=True, timeout=6)
        if p.returncode==0: return f"✅ تم التنفيذ:\n{p.stdout}"
        return f"❌ فشل التنفيذ:\n{p.stderr}"
    except subprocess.TimeoutExpired:
        return "❌ Timeout"
    except Exception as e:
        return f"❌ Exception: {e}"

def start_spider(urls:List[str]):
    try:
        import requests
        from bs4 import BeautifulSoup
    except Exception:
        print("⚠️ السبايدر غير متاح (requests/bs4 غير مثبتة)."); return
    for url in urls:
        try:
            r = requests.get(url, timeout=12, headers={"User-Agent":"SF-Spider/1.0"})
            if r.status_code!=200: continue
            soup = BeautifulSoup(r.text, "html.parser")
            for tag in soup(["script","style","nav","header","footer"]): tag.decompose()
            text = re.sub(r"\s+"," ", soup.get_text(" ").strip())
            insert_knowledge(soup.title.string if soup.title else url, text, "web", "", url)
            print("🕷️ تم تغذية:", url)
        except Exception as e:
            print("🕷️ خطأ جمع:", e)

def auto_cleanup():
    con=connect()
    con.execute("""DELETE FROM interactions
                   WHERE id IN (SELECT id FROM interactions ORDER BY timestamp ASC LIMIT 200)""")
    con.execute("DELETE FROM query_cache WHERE created_at < datetime('now','-7 days')")
    con.execute("DELETE FROM classification_cache WHERE created_at < datetime('now','-30 days')")
    con.commit(); con.close()
    print("🧹 تم تنظيف السجلات والكاش القديم.")

# =========================
# Telegram & Initiatives
# =========================
def telegram_send(text:str):
    if not (TELEGRAM_BOT_TOKEN and TELEGRAM_CHAT_ID): return False
    try:
        import requests
        r = requests.post(f"https://api.telegram.org/bot{TELEGRAM_BOT_TOKEN}/sendMessage",
                          json={"chat_id":TELEGRAM_CHAT_ID,"text":text})
        return r.status_code==200
    except Exception:
        return False

def validate_telegram_token(token: str) -> bool:
    if not token or "DUMMY" in token: return False
    return re.match(r'^\d+:[A-Za-z0-9_-]+$', token or "") is not None

def search_for_telegram_token() -> Optional[str]:
    candidates = [
        os.getenv("TELEGRAM_BOT_TOKEN"),
        os.getenv("SF_BOT_TOKEN_ALT"),
        os.getenv("BOT_TOKEN"),
        os.getenv("SF_TELEGRAM_TOKEN"),
    ]
    for t in candidates:
        if validate_telegram_token(t): return t
    # could extend: read .env/config.json
    return None

def check_for_initiative(user_id: str="system"):
    found = search_for_telegram_token()
    if not found:
        msg = (
            "SYSTEM: مورد حرج مفقود (Telegram Bot Token).\n"
            f"SYSTEM: يلزم تفعيل التنبيهات للأمان/الأداء على {SYSTEM_ENVIRONMENT['hosting']}، ولا يمكن بدون التوكن.\n"
            "REQUEST: رجاءً وفّر TELEGRAM_BOT_TOKEN و TELEGRAM_CHAT_ID عبر متغيرات البيئة."
        )
        print("\n" + "="*66 + f"\n📢 مبادرة النظام ({user_id}):\n{msg}\n" + "="*66)
        return
    # DB size initiative
    if file_size_gb(DB) >= DB_CLEANUP_THRESHOLD_GB:
        initiative_msg = (f"⚠️ قاعدة البيانات بلغت {file_size_gb(DB):.1f}GB (العتبة {DB_CLEANUP_THRESHOLD_GB}GB). "
                          f"هل تريد تشغيل التنظيف الذكي الآن؟")
        print(f"\n✅ مبادرة المراقبة: {initiative_msg}")

def monitor_loop():
    while True:
        try:
            # size alert
            if os.path.exists(DB):
                size_mb = os.path.getsize(DB)/(1024*1024)
                if size_mb > 200:
                    telegram_send(f"🟠 حجم القاعدة {size_mb:.1f} MB")
            # memory consolidation (light)
            try:
                MEMORY.consolidate(user_id="user", sim_threshold=0.9, window=500)
            except Exception:
                pass
            # initiatives every round
            check_for_initiative("periodic_check")
        except Exception as e:
            print("Monitor error:", e)
        time.sleep(60)

# =========================
# FastAPI
# =========================
FASTAPI_OK = True
try:
    from fastapi import FastAPI, BackgroundTasks
    from pydantic import BaseModel
    import uvicorn
except Exception:
    FASTAPI_OK = False

if FASTAPI_OK:
    app = FastAPI(title="SmartFriend UNIFIED", version="8.0")

    class AskIn(BaseModel):
        user_id: str = "user"
        query: str
        top_k: int = 8
        category: str|None = None
        tag: str|None = None
        use_cache: bool = True

    class MemoryWriteIn(BaseModel):
        user_id: str = "user"
        content: str
        mem_type: str = "episodic"
        tags: str = ""
        source: str = "interaction"

    class MemoryRecallIn(BaseModel):
        user_id: str = "user"
        query: str
        top_k: int = 6

    class IngestIn(BaseModel):
        title: str
        text: str
        category: str = "General"
        tags: str = ""
        source_link: str

    class ExecIn(BaseModel):
        user_id: str
        command: str

    class SrcIn(BaseModel):
        name:str; kind:str; dsn:str
        auth:dict|None=None

    class SnapIn(BaseModel):
        source_id:str; table:str
        where:str|None=None; limit:int|None=5000

    class CleanIn(BaseModel):
        batch_id:str; recipe:dict

    class PromoteIn(BaseModel):
        batch_id:str; mapping:dict
        default_category:str="General"; default_tags:str=""

    class VecBuildIn(BaseModel):
        provider:str|None=None; index_name:str|None=None; limit:int|None=3000

    @app.get("/")
    def root():
        con=connect()
        kb=con.execute("SELECT COUNT(*) c FROM knowledge_base WHERE deleted_at IS NULL").fetchone()["c"]
        cache_entries=con.execute("SELECT COUNT(*) c FROM query_cache").fetchone()["c"]
        mem_cnt=con.execute("SELECT COUNT(*) c FROM memories").fetchone()["c"]
        con.close()
        return {"status":"ok","kb":kb,"cache_entries":cache_entries,"memories":mem_cnt,
                "db_gb":round(file_size_gb(DB),3),"version":"8.0"}

    @app.post("/ask")
    def api_ask(inp: AskIn):
        # memory context first
        mem_ctx = MEMORY.recall(inp.user_id, inp.query, top_k=min(4, inp.top_k))
        # KB context
        kb_ctx = cached_hybrid_search(inp.query, top_final=inp.top_k,
                                      filter_category=inp.category, filter_tag=inp.tag) if inp.use_cache \
                 else hybrid_search(inp.query, top_final=inp.top_k,
                                    filter_category=inp.category, filter_tag=inp.tag)
        ctx = (mem_ctx or []) + (kb_ctx or [])
        syn = synth_answer(inp.query, ctx, max_sents=6)
        # autocapture preferences/tasks
        maybe_autocapture_preference(inp.user_id, inp.query)
        return {"user_id":inp.user_id,"query":inp.query,"answer":syn["answer"],
                "evidence":syn["evidence"],"ctx_len":len(ctx),"mem_ctx":len(mem_ctx),"kb_ctx":len(kb_ctx)}

    @app.post("/memory/write")
    def api_memory_write(inp: MemoryWriteIn):
        return MEMORY.write(inp.user_id, inp.content, inp.mem_type, inp.tags, inp.source)

    @app.post("/memory/recall")
    def api_memory_recall(inp: MemoryRecallIn):
        return {"results": MEMORY.recall(inp.user_id, inp.query, inp.top_k)}

    @app.post("/ingest")
    def api_ingest(inp: IngestIn):
        return insert_knowledge(inp.title, inp.text, inp.category, inp.tags, inp.source_link)

    @app.post("/exec")
    def api_exec(inp: ExecIn, background_tasks: BackgroundTasks):
        analysis = analyze_intent(inp.command)
        ok, reason = check_authorization(inp.user_id, analysis["intent"], analysis["risk"])
        if not ok: return {"status":"DENIED","reason":reason}
        if analysis["intent"]=="CODE_EXECUTION":
            m = re.search(r"```(?:python)?\s*(.*?)```", inp.command, re.DOTALL)
            code = m.group(1).strip() if m else "print('no code')"
            res = exec_code_isolated(code)
            return {"status":"DONE","result":res}
        if analysis["intent"]=="CRAWL":
            url = re.search(r"https?://\S+", inp.command)
            if not url: return {"status":"ERROR","message":"no url"}
            background_tasks.add_task(start_spider, [url.group(0)])
            return {"status":"STARTED","message":"crawler started"}
        if analysis["intent"]=="CLEANUP":
            background_tasks.add_task(auto_cleanup)
            return {"status":"STARTED","message":"cleanup started"}
        # conversation mode → memory-aware RAG
        mem_ctx = MEMORY.recall(inp.user_id, inp.command, top_k=4)
        kb_ctx = hybrid_search(inp.command, top_final=6)
        ctx = (mem_ctx or []) + (kb_ctx or [])
        syn = synth_answer(inp.command, ctx, max_sents=5)
        return {"status":"DONE","answer":syn["answer"],"evidence":syn["evidence"]}

    @app.post("/pre/source")
    def api_src(inp: SrcIn): return ds_register(inp.name, inp.kind, inp.dsn, inp.auth)

    @app.post("/pre/snapshot")
    def api_snap(inp: SnapIn):
        return ds_snapshot_table(inp.source_id, inp.table, inp.where, inp.limit or 5000)

    @app.post("/pre/clean")
    def api_clean(inp: CleanIn):
        return ds_clean_batch(inp.batch_id, inp.recipe)

    @app.post("/factory/promote")
    def api_promote(inp: PromoteIn):
        return promote_to_factory(inp.batch_id, inp.mapping, inp.default_category, inp.default_tags)

    @app.post("/vector/build")
    def api_vec_build(inp: VecBuildIn):
        return vector_build(inp.provider, inp.index_name, inp.limit)

# =========================
# Main
# =========================
def main():
    init_db()
    # monitoring
    t = threading.Thread(target=monitor_loop, daemon=True); t.start()
    print("🚀 SmartFriend UNIFIED v8.0 ready")
    print(f"📍 http://0.0.0.0:8000")
    print(f"🏭 BRONZE → SILVER → GOLD → VECTOR → HYBRID → ANSWER + Memory")
    # quick initiative check
    check_for_initiative("boot")
    if FASTAPI_OK:
        uvicorn.run("smartfriend_unified_v8:app", host="0.0.0.0", port=8000, reload=False)
    else:
        print("⚠️ FastAPI غير مثبت. ثبّت الحزم بالأسفل وشغّل الملف.")

if __name__ == "__main__":
    main()
