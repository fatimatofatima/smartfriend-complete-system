#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
SmartFriend ULTIMATE v6.1
- فحص + تهيئة + تنفيذ + مصنع معرفة + استرجاع هجيني + تركيب إجابات
- خط البيانات: Data Sources → Bronze → Silver → Gold → Vector → Hybrid → Answer
- خط التنفيذ: Intent → Risk → Authorization → Execute/Crawl/Cleanup
- خط الوعي: Logging + Metrics + Telegram-ready
"""

import os, sqlite3, json, re, time, math, hashlib, threading, pathlib, sys
from datetime import datetime
from typing import Dict, Any, List, Optional

# =========== إعدادات عامة ===========
DB = os.getenv("SF_DB", "smartfriend_ultimate.db")
LLM_API_KEY = os.getenv("LLM_API_KEY", "DUMMY_SECRET_KEY_REPLACE_ME")
LLM_ENDPOINT = os.getenv("LLM_ENDPOINT", "https://api.openai.com/v1")
LLM_MODEL = os.getenv("LLM_MODEL", "gpt-4o-mini")
ROOT_USER_ID = os.getenv("SF_ROOT_USER", "root_user_001")

VECTOR_PROVIDER = os.getenv("SF_VECTOR_PROVIDER", "faiss")
VECTOR_INDEX = os.getenv("SF_VECTOR_INDEX", "sf_kb_v1")

TELEGRAM_BOT_TOKEN = os.getenv("TELEGRAM_BOT_TOKEN", "")
TELEGRAM_CHAT_ID = os.getenv("TELEGRAM_CHAT_ID", "")

QDRANT_URL = os.getenv("QDRANT_URL", "")
QDRANT_API_KEY = os.getenv("QDRANT_API_KEY", "")

# مصادر “مُعلّمة” مسبقاً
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

# =========== أدوات بسيطة ===========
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

# =========== إنشاء القاعدة ===========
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

CREATE INDEX IF NOT EXISTS idx_staging_raw_batch ON staging_raw(batch_id);
CREATE INDEX IF NOT EXISTS idx_staging_clean_batch ON staging_clean(batch_id);
"""

def init_db():
    con = connect()
    con.executescript(DDL)
    # basic nodes (من غير جدول للعقد – تبسيط)
    con.commit()
    con.close()

    # نحفظ المصادر المعيارية كمصادر بيانات
    for s in SOURCES_CANON:
        ds_register(domain_of(s), "web", s, None)

    # إنشاء FTS إن أمكن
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
        # triggers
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
        print("⚠️ FTS5 غير متاح:", e)
    con.commit(); con.close()

# =========== IVS ===========
SOURCE_AUTH_PRIOR = {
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

def recency_half_life_days(days: float, half=90.0) -> float:
    return max(0.0, min(1.0, 0.5 ** (days/half)))

def jaccard(a: str, b: str) -> float:
    sa, sb = set(a.lower().split()), set(b.lower().split())
    inter = len(sa & sb); union = len(sa | sb) or 1
    return inter/union

def estimate_authority(src_link: str) -> float:
    return SOURCE_AUTH_PRIOR.get(domain_of(src_link), 0.6)

def nearest_jaccard(con, text: str) -> float:
    rows = con.execute("SELECT raw_data FROM knowledge_base ORDER BY id DESC LIMIT 200").fetchall()
    best = 0.0
    for r in rows:
        best = max(best, jaccard(text, r["raw_data"]))
    return best

def demand_from_interactions(con, text: str) -> float:
    toks = [t for t in re.findall(r"\w+", text.lower()) if len(t) >= 4]
    if not toks: return 0.0
    q = " OR ".join(f"user_input LIKE '%{t}%'" for t in toks[:5])
    try:
        cnt = con.execute(f"""
          SELECT COUNT(*) c FROM interactions
          WHERE timestamp > datetime('now','-7 days') AND ({q})
        """).fetchone()["c"]
    except:
        cnt = 0
    return min(1.0, cnt/50.0)

def ivs(authority: float, recency: float, novelty: float, consistency: float, demand: float) -> float:
    return 0.35*authority + 0.25*recency + 0.20*novelty + 0.10*consistency + 0.10*demand

def insert_knowledge(title: str, text: str, category: str, tags: str, source_link: str) -> Dict[str,Any]:
    con = connect()
    try:
        if not text or len(text.strip()) < 200 or not source_link:
            return {"ok":False,"reason":"REJECTED_INPUT_QUALITY"}
        cs = sha1((title or "") + text[:200] + (category or ""))
        R = recency_half_life_days(0)
        A = estimate_authority(source_link)
        N = 1.0 - nearest_jaccard(con, text)
        C = 0.8
        D = demand_from_interactions(con, text)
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

# =========== ETL Helpers ===========
def ds_register(name:str, kind:str, dsn:str, auth:dict|None=None) -> dict:
    sid = "src_"+sha1(name+kind)[:8]
    con = connect()
    con.execute("""INSERT OR REPLACE INTO data_sources(source_id,name,kind,dsn,auth_json,enabled)
                   VALUES(?,?,?,?,?,1)""",(sid,name,kind,dsn,json.dumps(auth or {})))
    con.commit(); con.close()
    return {"ok":True,"source_id":sid}

def ds_snapshot_table(source_id:str, table:str, where:str|None=None, limit:int=5000) -> dict:
    # يستلزم sqlalchemy + pandas
    try:
        from sqlalchemy import create_engine
        import pandas as pd
    except ImportError:
        return {"ok":False,"reason":"SQLALCHEMY_OR_PANDAS_MISSING"}
    con = connect()
    ds = con.execute("SELECT * FROM data_sources WHERE source_id=? AND enabled=1",(source_id,)).fetchone()
    con.close()
    if not ds: return {"ok":False,"reason":"SOURCE_NOT_FOUND"}
    engine = create_engine(ds["dsn"])
    q = f"SELECT * FROM {table}"
    if where: q += f" WHERE {where}"
    if limit: q += f" LIMIT {int(limit)}"
    df = pd.read_sql(q, engine)
    batch_id = sha1(f"{source_id}:{table}:{now_ts()}")
    con = connect()
    rows = 0
    for _, row in df.iterrows():
        con.execute("INSERT INTO staging_raw(batch_id,source_id,table_name,row_json) VALUES(?,?,?,?)",
                    (batch_id, source_id, table, json.dumps(row.to_dict(), ensure_ascii=False)))
        rows += 1
    con.execute("""INSERT INTO etl_runs(run_id,source_id,table_name,batch_id,phase,rows_in,rows_out)
                   VALUES(?,?,?,?,?,?,?)""",
                (sha1(batch_id)[:12], source_id, table, batch_id, "SNAPSHOT", rows, rows))
    con.commit(); con.close()
    return {"ok":True,"batch_id":batch_id,"rows":rows,"layer":"BRONZE"}

def ds_clean_batch(batch_id:str, recipe:dict) -> dict:
    con = connect()
    raw = con.execute("SELECT source_id,table_name,row_json FROM staging_raw WHERE batch_id=?",(batch_id,)).fetchall()
    con.close()
    if not raw: return {"ok":False,"reason":"BATCH_NOT_FOUND"}
    con = connect()
    rows_out = 0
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
    con.commit(); con.close()
    return {"ok":True,"rows_out":rows_out,"layer":"SILVER"}

def promote_to_factory(batch_id:str, mapping:dict, default_category="General", default_tags=""):
    con = connect()
    clean = con.execute("SELECT row_json FROM staging_clean WHERE batch_id=?",(batch_id,)).fetchall()
    con.close()
    if not clean: return {"ok":False,"reason":"CLEAN_BATCH_EMPTY"}
    imported = 0; rejected = 0
    for r in clean:
        obj = json.loads(r["row_json"])
        title = str(obj.get(mapping.get("title","title"), "")).strip()
        text  = str(obj.get(mapping.get("text","text"), "")).strip()
        src   = str(obj.get(mapping.get("source_link","source_link"), "")).strip()
        cat   = str(obj.get(mapping.get("category",""), "") or default_category)
        res = insert_knowledge(title,text,cat,default_tags,src)
        if res.get("ok"): imported += 1
        else: rejected += 1
    con = connect()
    con.execute("""INSERT INTO etl_runs(run_id,batch_id,phase,rows_in,rows_out,metrics_json,finished_at)
                   VALUES(?,?,?,?,?,?,CURRENT_TIMESTAMP)""",
                (sha1(batch_id+"G")[:12], batch_id, "PROMOTE", len(clean), imported,
                 json.dumps({"rejected":rejected})))
    con.commit(); con.close()
    return {"ok":True,"gold_imported":imported,"rejected":rejected,"layer":"GOLD"}

# =========== المتجهات (FAISS / Qdrant) ===========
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
    if index_name in _FAISS_IDX:
        return _FAISS_IDX[index_name]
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

def _mark_vector_status(meta:List[dict], provider:str, index_name:str):
    from collections import Counter
    con = connect()
    cnt = Counter([m["kb_id"] for m in meta])
    for kb_id, ch in cnt.items():
        con.execute("""INSERT OR REPLACE INTO vector_status(kb_id,provider,index_name,chunk_count,indexed_at)
                       VALUES(?,?,?,?,CURRENT_TIMESTAMP)""",
                    (kb_id, provider, index_name, ch))
    con.commit(); con.close()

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
    if not rows:
        return {"ok":True,"indexed":0}

    docs=[]; meta=[]
    for r in rows:
        chunks = _chunk_text(f"{r['title']}\n\n{r['raw_data']}", 1200) or [r['title']]
        for i,ch in enumerate(chunks):
            docs.append(ch)
            meta.append({
                "kb_id": int(r["id"]),
                "chunk_no": i,
                "title": r["title"],
                "category": r["category"],
                "tags": r["tags"]
            })
    vecs = embed_texts(docs)
    dim = len(vecs[0]) if vecs else 384

    if provider == "qdrant":
        cli = _get_qdrant()
        if not cli:
            return {"ok":False,"reason":"QDRANT_NOT_AVAILABLE"}
        from qdrant_client.http import models as qm
        cli.recreate_collection(
            collection_name=index_name,
            vectors_config=qm.VectorParams(size=dim, distance=qm.Distance.COSINE)
        )
        points = [qm.PointStruct(id=None, vector=v, payload=m) for v,m in zip(vecs,meta)]
        cli.upsert(collection_name=index_name, points=points)
        _mark_vector_status(meta, provider, index_name)
        return {"ok":True,"provider":"qdrant","indexed":len(points)}

    else:  # faiss
        import numpy as np
        idx = _get_faiss_index(index_name, dim)
        arr = np.array(vecs, dtype="float32")
        idx.add(arr)
        _save_faiss(index_name)
        con = connect()
        for m in meta:
            con.execute("""INSERT INTO faiss_map(index_name,kb_id,chunk_no,title,category,tags)
                           VALUES(?,?,?,?,?,?)""",
                        (index_name,m["kb_id"],m["chunk_no"],m["title"],m["category"],m["tags"]))
        con.commit(); con.close()
        _mark_vector_status(meta, provider, index_name)
        return {"ok":True,"provider":"faiss","indexed":len(meta)}

def vector_search(query:str, top_k:int=8, provider:str|None=None, index_name:str|None=None,
                  filter_category:str|None=None, filter_tag:str|None=None):
    provider = (provider or VECTOR_PROVIDER).lower()
    index_name = index_name or VECTOR_INDEX
    emb = embed_texts([query])[0]
    results=[]
    if provider == "qdrant":
        cli = _get_qdrant()
        if not cli:
            return []
        from qdrant_client.http import models as qm
        flt = None
        must=[]
        if filter_category:
            must.append(qm.FieldCondition(key="category", match=qm.MatchValue(value=filter_category)))
        if filter_tag:
            must.append(qm.FieldCondition(key="tags", match=qm.MatchText(text=filter_tag)))
        if must: flt = qm.Filter(must=must)
        hits = cli.search(collection_name=index_name, query_vector=emb, limit=top_k, query_filter=flt)
        for h in hits:
            p = h.payload or {}
            results.append({"kb_id":p.get("kb_id"),"chunk_no":p.get("chunk_no"),"score":float(h.score)})
    else:
        # faiss
        try:
            import numpy as np
            idx = _get_faiss_index(index_name, dim=len(emb))
            x = np.array([emb], dtype="float32")
            scores, ids = idx.search(x, top_k)
            scores = scores[0].tolist(); ids = ids[0].tolist()
            con = connect()
            for i, sc in zip(ids, scores):
                row = con.execute("SELECT kb_id,chunk_no FROM faiss_map WHERE index_name=? AND id=?",
                                  (index_name, i+1)).fetchone()
                if not row: continue
                results.append({"kb_id":row["kb_id"],"chunk_no":row["chunk_no"],"score":sc})
            con.close()
        except Exception:
            return []
    return results

# =========== FTS / Hybrid / Synthesis ===========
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
    # vec → نحوله ل KB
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
            c["_source"] = "fts"
            by_id[c["id"]] = c
    cands = list(by_id.values())
    # ترتيب بسيط
    def _key(c):
        if c.get("_source")=="vec":
            return (0, -c.get("score",0))
        return (1, c.get("rank",1e9))
    cands.sort(key=_key)
    return cands[:top_final]

def split_sents(text:str):
    if not text: return []
    parts = re.split(r'(?<=[\.\!\؟\!])\s+|\n+', text)
    return [p.strip() for p in parts if len(p.strip())>=6]

def synth_answer(query:str, contexts:list[dict], max_sents:int=6):
    # استخراجية بسيطة + highlight
    all_sents=[]
    meta=[]
    for di,doc in enumerate(contexts):
        sents = split_sents(doc.get("text",""))
        for si,s in enumerate(sents):
            all_sents.append(s)
            meta.append({"di":di,"si":si})
    if not all_sents:
        return {"answer":"لا توجد مقاطع كافية.","evidence":[]}
    qs = embed_texts([query])[0]
    ss = embed_texts(all_sents)
    import numpy as np
    qv = np.array(qs, dtype="float32")
    sv = np.array(ss, dtype="float32")
    sims = sv @ qv
    idxs = sims.argsort()[-max_sents:][::-1]
    selected=[]
    evidence=[]
    kws = [k for k in re.findall(r"[\w\u0600-\u06FF]+", query) if len(k)>=3][:8]
    for i in idxs:
        sent = all_sents[i]
        for k in kws:
            sent = re.sub(rf"({re.escape(k)})", r"<mark>\1</mark>", sent, flags=re.IGNORECASE)
        selected.append(sent)
        d = contexts[meta[i]["di"]]
        evidence.append({"title": d.get("title"), "source": d.get("source"), "excerpt": sent})
    return {"answer":" ".join(selected).strip(), "evidence":evidence}

# =========== التنفيذ / التفويض ===========
AUTHORIZED_USERS = {ROOT_USER_ID, "admin_user_002"}

def check_authorization(user_id:str, action:str, risk:str):
    if risk in ("LOW","MEDIUM"):
        ok=True; reason="مخاطرة مقبولة"
    elif risk=="HIGH" and user_id in AUTHORIZED_USERS:
        ok=True; reason="مستخدم مفوض"
    else:
        ok=False; reason="غير مفوض"
    con = connect()
    con.execute("""INSERT INTO authorization_log(user_id,action_type,authorized,reason)
                   VALUES(?,?,?,?)""",(user_id,action,int(ok),reason))
    con.commit(); con.close()
    return ok, reason

def analyze_intent(text:str):
    tl = text.lower()
    if any(w in tl for w in ["نفذ","run code","execute","شغل الكود"]):
        return {"intent":"CODE_EXECUTION","risk":"HIGH"}
    if any(w in tl for w in ["نظف","cleanup","مسح الذاكرة"]):
        return {"intent":"CLEANUP","risk":"MEDIUM"}
    if any(w in tl for w in ["اجمع","crawl","fetch","url"]):
        return {"intent":"CRAWL","risk":"MEDIUM"}
    return {"intent":"CONVERSATION","risk":"LOW"}

def exec_code_isolated(code:str) -> str:
    import subprocess
    try:
        p = subprocess.run([sys.executable, "-c", code],
                           capture_output=True, text=True, timeout=6)
        if p.returncode == 0:
            return f"✅ تم التنفيذ:\n{p.stdout}"
        else:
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
        print("⚠️ السبايدر غير متاح (requests/bs4 غير مثبتة).")
        return
    for url in urls:
        try:
            r = requests.get(url, timeout=10, headers={"User-Agent":"SF-Spider/1.0"})
            if r.status_code!=200: continue
            soup = BeautifulSoup(r.text, "html.parser")
            for tag in soup(["script","style","nav","header","footer"]): tag.decompose()
            text = re.sub(r"\s+"," ", soup.get_text(" ").strip())
            insert_knowledge(soup.title.string if soup.title else url, text, "web", "", url)
            print("🕷️ تم تغذية:", url)
        except Exception as e:
            print("🕷️ خطأ جمع:", e)

def auto_cleanup():
    con = connect()
    # مثال بسيط: حذف أقدم 200 تفاعل
    con.execute("""
      DELETE FROM interactions
      WHERE id IN (
        SELECT id FROM interactions ORDER BY timestamp ASC LIMIT 200
      )
    """)
    con.commit(); con.close()
    print("🧹 تم تنظيف بعض السجلات القديمة.")

# =========== Telegram Monitor (اختياري) ===========
def telegram_send(text:str):
    if not (TELEGRAM_BOT_TOKEN and TELEGRAM_CHAT_ID):
        return False
    try:
        import requests
        r = requests.post(f"https://api.telegram.org/bot{TELEGRAM_BOT_TOKEN}/sendMessage",
                          json={"chat_id":TELEGRAM_CHAT_ID,"text":text})
        return r.status_code==200
    except Exception:
        return False

def monitor_loop():
    while True:
        try:
            if os.path.exists(DB):
                size_mb = os.path.getsize(DB)/(1024*1024)
                if size_mb > 200:
                    telegram_send(f"🟠 حجم القاعدة {size_mb:.1f} MB")
        except Exception:
            pass
        time.sleep(60)

# =========== FastAPI (اختياري) ===========
FASTAPI_OK = True
try:
    from fastapi import FastAPI, BackgroundTasks
    from pydantic import BaseModel
    import uvicorn
except Exception:
    FASTAPI_OK = False

if FASTAPI_OK:
    app = FastAPI(title="SmartFriend ULTIMATE", version="6.1")

    class AskIn(BaseModel):
        query: str
        top_k: int = 8
        category: str|None = None
        tag: str|None = None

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
        con.close()
        return {"status":"ok","kb":kb,"version":"6.1"}

    @app.post("/ask")
    def api_ask(inp: AskIn):
        ctx = hybrid_search(inp.query, top_final=inp.top_k,
                            filter_category=inp.category, filter_tag=inp.tag)
        syn = synth_answer(inp.query, ctx, max_sents=6)
        return {"query":inp.query, "answer":syn["answer"], "evidence":syn["evidence"], "ctx_len":len(ctx)}

    @app.post("/ingest")
    def api_ingest(inp: IngestIn):
        return insert_knowledge(inp.title, inp.text, inp.category, inp.tags, inp.source_link)

    @app.post("/exec")
    def api_exec(inp: ExecIn, background_tasks: BackgroundTasks):
        analysis = analyze_intent(inp.command)
        ok, reason = check_authorization(inp.user_id, analysis["intent"], analysis["risk"])
        if not ok:
            return {"status":"DENIED","reason":reason}
        # تنفيذ
        if analysis["intent"]=="CODE_EXECUTION":
            # نحاول نجيب الكود من ```...```
            m = re.search(r"```(?:python)?\s*(.*?)```", inp.command, re.DOTALL)
            code = m.group(1).strip() if m else "print('no code')"
            res = exec_code_isolated(code)
            return {"status":"DONE","result":res}
        elif analysis["intent"]=="CRAWL":
            url = re.search(r"https?://\S+", inp.command)
            if url:
                background_tasks.add_task(start_spider, [url.group(0)])
                return {"status":"STARTED","message":"crawler started"}
            return {"status":"ERROR","message":"no url"}
        elif analysis["intent"]=="CLEANUP":
            background_tasks.add_task(auto_cleanup)
            return {"status":"STARTED","message":"cleanup started"}
        else:
            # سؤال عادي
            ctx = hybrid_search(inp.command, top_final=6)
            syn = synth_answer(inp.command, ctx, max_sents=5)
            return {"status":"DONE","answer":syn["answer"],"evidence":syn["evidence"]}

    @app.post("/pre/source")
    def api_src(inp: SrcIn):
        return ds_register(inp.name, inp.kind, inp.dsn, inp.auth)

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

# =========== main ===========
def main():
    init_db()
    # تشغيل المونيتور لو فيه تليجرام
    if TELEGRAM_BOT_TOKEN and TELEGRAM_CHAT_ID:
        t = threading.Thread(target=monitor_loop, daemon=True)
        t.start()
    print("🚀 SmartFriend ULTIMATE v6.1 جاهز")
    if FASTAPI_OK:
        print("📍 http://0.0.0.0:8000")
        uvicorn.run("smartfriend_ultimate:app", host="0.0.0.0", port=8000, reload=False)
    else:
        print("⚠️ FastAPI غير مثبت. شغّل: pip install fastapi uvicorn requests sqlalchemy pandas sentence-transformers faiss-cpu")
        print("✅ القاعدة جاهزة ويمكنك استيراده من بايثون.")

if __name__ == "__main__":
    main()
