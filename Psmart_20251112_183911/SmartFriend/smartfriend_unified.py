#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
SmartFriend Unified – v15.0
دمج v14 (Conscious Memory) + v8 (ETL/Hybrid Retrieval) في ملف واحد.
لا خدمات تلقائية. تشغيل يدوي فقط.
"""

import os, re, sys, math, json, time, sqlite3, hashlib, logging, logging.handlers, pathlib, threading
from datetime import datetime, timedelta
from typing import List, Dict, Any, Optional, Tuple
from collections import Counter, defaultdict

# ======================= الإعدادات =======================
DB = os.getenv("SF_DB", "smartfriend_unified.db")
SF_MODE = os.getenv("SF_MODE", "production")  # development|production|maintenance
VECTOR_PROVIDER = os.getenv("SF_VECTOR_PROVIDER", "faiss")  # faiss|qdrant|none
VECTOR_INDEX = os.getenv("SF_VECTOR_INDEX", "sf_kb_v1")
QDRANT_URL = os.getenv("QDRANT_URL", "")
QDRANT_API_KEY = os.getenv("QDRANT_API_KEY", "")
TELEGRAM_BOT_TOKEN = os.getenv("TELEGRAM_BOT_TOKEN", "")
TELEGRAM_CHAT_ID = os.getenv("TELEGRAM_CHAT_ID", "")
PORT = int(os.getenv("SF_PORT", "8000"))

LOG_FILE = "smartfriend_unified.log"
logging.basicConfig(
    level=logging.INFO,
    format="%(asctime)s [%(levelname)s] %(name)s: %(message)s",
    handlers=[
        logging.StreamHandler(),
        logging.FileHandler(LOG_FILE, encoding="utf-8"),
        logging.handlers.RotatingFileHandler("smartfriend_unified_debug.log", maxBytes=10*1024*1024, backupCount=5)
    ],
)
log = logging.getLogger("SF.Unified")

# ======================= أدوات أساسية =======================
def now_ts() -> str:
    return datetime.now().strftime("%Y-%m-%d %H:%M:%S")

def sha1(s: str) -> str:
    return hashlib.sha1(s.encode("utf-8")).hexdigest()

def connect():
    con = sqlite3.connect(DB)
    con.row_factory = sqlite3.Row
    return con

def safe_get(d: dict, k: str, default=None):
    return d.get(k, default) if isinstance(d, dict) else default

# ======================= فحص مسبق ذكي =======================
def preflight() -> Dict[str, Any]:
    res: Dict[str, Any] = {"ok": True, "checks": []}
    # Python
    ver_ok = sys.version_info >= (3, 9)
    res["checks"].append({"python": f"{sys.version.split()[0]}", "ok": ver_ok})
    res["ok"] &= ver_ok
    # مساحة القرص
    try:
        st = os.statvfs(".")
        free_gb = (st.f_bavail * st.f_frsize) / (1024**3)
        disk_ok = free_gb >= 1.0
        res["checks"].append({"disk_gb_free": round(free_gb, 2), "ok": disk_ok})
        res["ok"] &= disk_ok
    except Exception as e:
        res["checks"].append({"disk": f"error:{e}", "ok": False}); res["ok"] = False
    # ذاكرة تقريبية
    try:
        import psutil
        mem = psutil.virtual_memory()
        mem_ok = mem.percent < 92
        res["checks"].append({"mem_used_%": mem.percent, "ok": mem_ok})
        res["ok"] &= mem_ok
    except Exception:
        res["checks"].append({"mem_check": "psutil not installed", "ok": True})
    # منافذ
    import socket
    s = socket.socket(); port_ok = True
    try:
        s.bind(("0.0.0.0", PORT))
    except OSError:
        port_ok = False
    finally:
        s.close()
    res["checks"].append({"port": PORT, "ok": port_ok})
    res["ok"] &= port_ok
    # مكتبات اختيارية
    opt = {}
    for name in ["fastapi", "uvicorn", "pydantic", "sentence_transformers", "faiss", "qdrant_client", "pandas", "sqlalchemy", "beautifulsoup4", "requests"]:
        try:
            __import__(name if name != "sentence_transformers" else "sentence_transformers")
            opt[name] = True
        except Exception:
            opt[name] = False
    res["optional_libs"] = opt
    return res

# ======================= مخطط قاعدة البيانات (موحّد) =======================
DDL = r"""
PRAGMA foreign_keys=ON;
PRAGMA journal_mode=WAL;
PRAGMA synchronous=NORMAL;

-- ذاكرة واعية (v14)
CREATE TABLE IF NOT EXISTS conscious_memory(
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  user_id TEXT NOT NULL,
  session_id TEXT NOT NULL,
  memory_type TEXT NOT NULL,
  content TEXT NOT NULL,
  embedding BLOB,
  importance REAL DEFAULT 0.5,
  confidence REAL DEFAULT 0.5,
  sentiment REAL DEFAULT 0.0,
  urgency REAL DEFAULT 0.0,
  category TEXT,
  tags_json TEXT,
  entities_json TEXT,
  metadata_json TEXT,
  access_count INTEGER DEFAULT 0,
  created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
  last_accessed TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
  is_active INTEGER DEFAULT 1
);
CREATE INDEX IF NOT EXISTS idx_cm_user ON conscious_memory(user_id, memory_type);
CREATE INDEX IF NOT EXISTS idx_cm_imp ON conscious_memory(importance DESC);
CREATE INDEX IF NOT EXISTS idx_cm_active ON conscious_memory(is_active, last_accessed);

CREATE TABLE IF NOT EXISTS user_analytics(
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  user_id TEXT NOT NULL,
  metric_name TEXT NOT NULL,
  metric_value REAL NOT NULL,
  period TEXT NOT NULL,
  recorded_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
  UNIQUE(user_id, metric_name, period)
);

CREATE TABLE IF NOT EXISTS behavior_patterns(
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  user_id TEXT NOT NULL,
  pattern_type TEXT NOT NULL,
  pattern_data TEXT NOT NULL,
  confidence REAL DEFAULT 0.5,
  first_observed TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
  last_observed TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
  observation_count INTEGER DEFAULT 1
);

-- إدارة معرفة/ETL (v8)
CREATE TABLE IF NOT EXISTS knowledge_base(
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  title TEXT,
  raw_data TEXT NOT NULL,
  category TEXT NOT NULL,
  analysis_summary TEXT,
  confidence_score REAL DEFAULT 0.5,
  importance_score REAL DEFAULT 0.5,
  source_link TEXT,
  tags TEXT,
  page_title TEXT,
  checksum TEXT UNIQUE,
  date_learned TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
  deleted_at TIMESTAMP
);

CREATE TABLE IF NOT EXISTS data_sources(
  source_id TEXT PRIMARY KEY,
  name TEXT NOT NULL,
  kind TEXT NOT NULL,
  dsn TEXT,
  auth_json TEXT,
  enabled INTEGER DEFAULT 1,
  created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE IF NOT EXISTS staging_raw(
  batch_id TEXT, source_id TEXT, table_name TEXT, row_json TEXT NOT NULL,
  ingested_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE IF NOT EXISTS staging_clean(
  batch_id TEXT, source_id TEXT, table_name TEXT, row_json TEXT NOT NULL,
  cleaned_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE IF NOT EXISTS etl_runs(
  run_id TEXT PRIMARY KEY, source_id TEXT, table_name TEXT, batch_id TEXT, phase TEXT,
  rows_in INTEGER, rows_out INTEGER, errors INTEGER DEFAULT 0, metrics_json TEXT,
  started_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP, finished_at TIMESTAMP
);

CREATE TABLE IF NOT EXISTS vector_status(
  kb_id INTEGER PRIMARY KEY, provider TEXT NOT NULL, index_name TEXT NOT NULL,
  chunk_count INTEGER DEFAULT 0, indexed_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE IF NOT EXISTS faiss_map(
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  index_name TEXT NOT NULL, kb_id INTEGER NOT NULL, chunk_no INTEGER NOT NULL,
  title TEXT, category TEXT, tags TEXT
);

-- سجلات/أداء
CREATE TABLE IF NOT EXISTS system_logs(
  id INTEGER PRIMARY KEY AUTOINCREMENT, level TEXT, module TEXT, message TEXT, metadata TEXT,
  timestamp TIMESTAMP DEFAULT CURRENT_TIMESTAMP
);
CREATE TABLE IF NOT EXISTS interactions(
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  session_id TEXT, user_id TEXT, user_input TEXT NOT NULL,
  ai_response TEXT, intent_type TEXT, latency_ms INTEGER, error_code TEXT,
  timestamp TIMESTAMP DEFAULT CURRENT_TIMESTAMP
);
CREATE TABLE IF NOT EXISTS query_cache(
  query_hash TEXT PRIMARY KEY, answer_json TEXT NOT NULL,
  context_count INTEGER DEFAULT 0, created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
);
CREATE TABLE IF NOT EXISTS classification_cache(
  text_hash TEXT PRIMARY KEY, category TEXT NOT NULL, tags TEXT NOT NULL,
  created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
);

-- FTS
CREATE VIRTUAL TABLE IF NOT EXISTS kb_fts USING fts5(
  title, text, category, tags,
  content='knowledge_base', content_rowid='id', tokenize='unicode61'
);
"""

def init_db():
    con = connect()
    con.executescript(DDL)
    # تريجرات FTS
    try:
        con.executescript("""
        CREATE TRIGGER IF NOT EXISTS kb_ai AFTER INSERT ON knowledge_base BEGIN
          INSERT INTO kb_fts(rowid, title, text, category, tags)
          VALUES (new.id, COALESCE(new.title,''), COALESCE(new.raw_data,''), COALESCE(new.category,''), COALESCE(new.tags,''));
        END;
        CREATE TRIGGER IF NOT EXISTS kb_au AFTER UPDATE ON knowledge_base BEGIN
          INSERT INTO kb_fts(kb_fts, rowid, title, text, category, tags)
          VALUES ('delete', old.id, old.title, old.raw_data, old.category, old.tags);
          INSERT INTO kb_fts(rowid, title, text, category, tags)
          VALUES (new.id, COALESCE(new.title,''), COALESCE(new.raw_data,''), COALESCE(new.category,''), COALESCE(new.tags,''));
        END;
        """)
    except Exception as e:
        log.warning(f"FTS triggers not created: {e}")
    con.commit(); con.close()

# ======================= تحليل نص بسيط/فعال =======================
TECH_TERMS = {"python","java","c#","kotlin","sql","api","model","neural","transformer","llm","gpt","faiss","qdrant","ocr","opencv","tesseract","uvicorn","fastapi"}
POS = {"ممتاز","رائع","مذهل","جيد"}; NEG={"سيء","مشكل","خطأ","كارثي","مزعج"}

def sentiment_score(text: str) -> float:
    t = text.lower()
    p = sum(1 for w in POS if w in t); n=sum(1 for w in NEG if w in t)
    if p+n==0: return 0.0
    return max(-1.0, min(1.0, (p - n) / (p + n)))

def categorize(text: str) -> Tuple[str,float,List[str]]:
    tl = text.lower()
    if any(k in tl for k in ["ai","llm","تعلم آلي","شبكة عصبية","transformer","gpt"]):
        return "الذكاء الاصطناعي", 0.8, ["ai","llm","transformer"]
    if any(k in tl for k in ["database","sql","index","query","sqlite","postgres"]):
        return "قواعد البيانات", 0.7, ["sql","index"]
    if any(k in tl for k in ["security","تشفير","vuln","حماية","firewall"]):
        return "الأمن السيبراني", 0.6, ["security"]
    if any(k in tl for k in ["python","javascript","java","c#","kotlin","api","fastapi"]):
        return "التقنية والبرمجة", 0.6, ["programming"]
    return "التقنية العامة", 0.3, []

# ======================= ذاكرة واعية (مختصرة) =======================
def gen_embedding_light(text: str, dim: int = 384) -> List[float]:
    # بديل خفيف: تكرار كلمات + تطبيع
    toks = re.findall(r"[\w\u0600-\u06FF]+", text.lower())
    vec = [0.0]*dim
    for i, w in enumerate(sorted(set(toks))[:min(dim, 128)]):
        vec[i] = min(1.0, toks.count(w)/5.0)
    norm = math.sqrt(sum(x*x for x in vec)) or 1.0
    return [x/norm for x in vec]

def cm_store(user_id: str, session_id: str, content: str, mtype: str, category: str, keywords: List[str]) -> int:
    emb = json.dumps(gen_embedding_light(content))
    sent = sentiment_score(content)
    imp = min(1.0, 0.5 + 0.2*abs(sent))
    con = connect()
    cur = con.cursor()
    cur.execute("""INSERT INTO conscious_memory
      (user_id, session_id, memory_type, content, embedding, importance, confidence, sentiment, urgency, category, tags_json, entities_json, metadata_json)
      VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?)""",
      (user_id, session_id, mtype, content, emb, imp, 0.7, sent, 0.0, category, json.dumps(keywords, ensure_ascii=False), "[]", "{}")
    )
    mid = cur.lastrowid
    # analytics
    today = datetime.now().strftime("%Y-%m-%d")
    cur.execute("""INSERT OR REPLACE INTO user_analytics(user_id, metric_name, metric_value, period)
                   VALUES(?, 'daily_memories', COALESCE((SELECT metric_value+1 FROM user_analytics WHERE user_id=? AND metric_name='daily_memories' AND period=?),1), ?)""",
                (user_id, user_id, today, today))
    con.commit(); con.close()
    return mid

def cm_recall(user_id: str, query: str, depth: int = 5) -> List[sqlite3.Row]:
    qv = gen_embedding_light(query)
    con = connect()
    rows = con.execute("""SELECT * FROM conscious_memory WHERE user_id=? AND is_active=1 ORDER BY importance DESC, last_accessed DESC LIMIT 80""",(user_id,)).fetchall()
    # cosine مع embedding المخزن كـ JSON
    def score(row):
        try:
            mv = json.loads(row["embedding"])
            s = sum(a*b for a,b in zip(mv, qv))
        except Exception:
            s = 0.0
        # حداثة
        try:
            age_h = max(0.0, (datetime.now() - datetime.fromisoformat(row["created_at"])).total_seconds()/3600.0)
        except Exception:
            age_h = 9999
        rec = 1.0 if age_h<1 else (0.8 if age_h<24 else 0.4 if age_h<168 else 0.2)
        return 0.6*s + 0.4*rec
    ranked = sorted(rows, key=score, reverse=True)
    ids = [r["id"] for r in ranked[:depth]]
    if ids:
        con.execute(f"UPDATE conscious_memory SET access_count=access_count+1, last_accessed=CURRENT_TIMESTAMP WHERE id IN ({','.join('?'*len(ids))})", ids)
        con.commit()
    con.close()
    return ranked[:depth]

# ======================= إدارة المعرفة / ETL =======================
SOURCES_CANON = [
  "https://lilianweng.github.io","https://huggingface.co/blog","https://haystack.deepset.ai/blog",
  "https://qdrant.tech/articles","https://engineering.atspotify.com","https://ai.googleblog.com","https://openai.com/research"
]
AUTH_PRI = {"lilianweng.github.io":0.9, "huggingface.co":0.85, "haystack.deepset.ai":0.8, "qdrant.tech":0.8, "engineering.atspotify.com":0.75, "ai.googleblog.com":0.8, "openai.com":0.85}

def domain_of(url: str) -> str:
    m = re.search(r"https?://([^/]+)/?", url or "")
    return m.group(1).lower() if m else ""

def recency(days: float, half=90.0) -> float:
    return max(0.0, min(1.0, 0.5 ** (days/half)))

def ivs(authority: float, recency_v: float, novelty: float, consistency: float, demand: float) -> float:
    return 0.35*authority + 0.25*recency_v + 0.20*novelty + 0.10*consistency + 0.10*demand

def kb_insert(title: str, text: str, category: str, tags: str, source_link: str) -> Dict[str, Any]:
    if not text or len(text.strip()) < 200 or not source_link:
        return {"ok": False, "reason":"REJECTED_INPUT_QUALITY"}
    con = connect()
    cs = sha1((title or "") + text[:256] + (category or ""))
    ex = con.execute("SELECT id FROM knowledge_base WHERE checksum=?", (cs,)).fetchone()
    if ex:
        con.close(); return {"ok": False, "reason":"DUPLICATE_CONTENT", "existing_id": ex["id"]}
    # IVS مبسّط
    auth = AUTH_PRI.get(domain_of(source_link), 0.6)
    nov = 1.0
    rcy = recency(0)
    score = ivs(auth, rcy, nov, 0.8, 0.0)
    if score < 0.62:
        con.close(); return {"ok": False, "reason":"REJECTED_LOW_IVS", "ivs": round(score,3)}
    con.execute("""INSERT INTO knowledge_base(title, raw_data, category, analysis_summary, confidence_score, importance_score, source_link, tags, page_title, checksum)
                   VALUES(?,?,?,?,?,?,?,?,?,?)""",
                (title, text, category, None, 0.7, score, source_link, tags, title, cs))
    con.commit(); con.close()
    return {"ok": True, "ivs": round(score,3)}

def ds_register(name: str, kind: str, dsn: str, auth: dict=None) -> dict:
    sid = "src_" + sha1(name+kind)[:8]
    con = connect()
    con.execute("""INSERT OR REPLACE INTO data_sources(source_id, name, kind, dsn, auth_json, enabled)
                   VALUES(?,?,?,?,?,1)""",(sid, name, kind, dsn, json.dumps(auth or {})))
    con.commit(); con.close()
    return {"ok": True, "source_id": sid}

def ds_snapshot_table(source_id: str, table: str, where: str=None, limit: int=5000) -> dict:
    try:
        from sqlalchemy import create_engine
        import pandas as pd
    except Exception:
        return {"ok": False, "reason":"SQLALCHEMY_OR_PANDAS_MISSING"}
    con = connect()
    ds = con.execute("SELECT * FROM data_sources WHERE source_id=? AND enabled=1",(source_id,)).fetchone()
    con.close()
    if not ds: return {"ok": False, "reason":"SOURCE_NOT_FOUND"}
    try:
        eng = create_engine(ds["dsn"])
        q = f"SELECT * FROM {table}" + (f" WHERE {where}" if where else "") + (f" LIMIT {int(limit)}" if limit else "")
        df = pd.read_sql(q, eng)
    except Exception as e:
        return {"ok": False, "reason": f"SOURCE_QUERY_FAILED:{e}"}
    batch_id = sha1(f"{source_id}:{table}:{now_ts()}")
    con = connect(); rows=0; skipped=0
    try:
        for _, r in df.iterrows():
            obj = r.to_dict()
            con.execute("INSERT INTO staging_raw(batch_id, source_id, table_name, row_json) VALUES(?,?,?,?)",
                        (batch_id, source_id, table, json.dumps(obj, ensure_ascii=False)))
            rows += 1
        con.execute("""INSERT INTO etl_runs(run_id, source_id, table_name, batch_id, phase, rows_in, rows_out, metrics_json)
                       VALUES(?,?,?,?,?,?,?,?)""",
                    (sha1(batch_id)[:12], source_id, table, batch_id, "SNAPSHOT", len(df), rows, json.dumps({"skipped_duplicates":skipped})))
        con.commit(); return {"ok": True, "batch_id": batch_id, "rows": rows}
    finally:
        con.close()

def ds_clean_batch(batch_id: str, recipe: dict) -> dict:
    con = connect()
    raw = con.execute("SELECT source_id, table_name, row_json FROM staging_raw WHERE batch_id=?", (batch_id,)).fetchall()
    con.close()
    if not raw: return {"ok": False, "reason":"BATCH_NOT_FOUND"}
    con = connect(); out=0
    try:
        for r in raw:
            obj = json.loads(r["row_json"])
            if recipe.get("select"): obj = {k: obj.get(k) for k in recipe["select"]}
            for a,b in (recipe.get("rename") or {}).items():
                if a in obj: obj[b] = obj.pop(a)
            if any(obj.get(k) in ("", None) for k in (recipe.get("drop_if_null_any") or [])): continue
            for k,v in (recipe.get("map") or {}).items(): obj[k]=v
            con.execute("INSERT INTO staging_clean(batch_id, source_id, table_name, row_json) VALUES(?,?,?,?)",
                        (batch_id, r["source_id"], r["table_name"], json.dumps(obj, ensure_ascii=False)))
            out += 1
        con.execute("UPDATE etl_runs SET phase='CLEAN', rows_out=?, finished_at=CURRENT_TIMESTAMP WHERE batch_id=? AND phase='SNAPSHOT'", (out, batch_id))
        con.commit(); return {"ok": True, "rows_out": out}
    finally:
        con.close()

def promote_to_gold(batch_id: str, mapping: dict) -> dict:
    con = connect()
    clean = con.execute("SELECT row_json FROM staging_clean WHERE batch_id=?", (batch_id,)).fetchall()
    con.close()
    if not clean: return {"ok": False, "reason":"CLEAN_BATCH_EMPTY"}
    imported=0; rejected=0
    for r in clean:
        obj = json.loads(r["row_json"])
        title = str(obj.get(mapping.get("title","title"), "")).strip()
        text  = str(obj.get(mapping.get("text","text"), "")).strip()
        src   = str(obj.get(mapping.get("source_link","source_link"), "")).strip()
        cat, conf, kws = categorize(text)
        res = kb_insert(title, text, cat, ",".join(kws), src)
        if res.get("ok"): imported += 1
        else: rejected += 1
    con = connect()
    con.execute("""INSERT OR REPLACE INTO etl_runs(run_id, batch_id, phase, rows_in, rows_out, metrics_json, finished_at)
                   VALUES(?,?,?,?,?,?,CURRENT_TIMESTAMP)""",
                (sha1(batch_id+"G")[:12], batch_id, "PROMOTE", len(clean), imported, json.dumps({"rejected":rejected})))
    con.commit(); con.close()
    return {"ok": True, "gold_imported": imported, "rejected": rejected}

# ======================= متجهات / بحث هجيني =======================
def embed_texts(texts: List[str]) -> List[List[float]]:
    try:
        from sentence_transformers import SentenceTransformer
        model = SentenceTransformer("sentence-transformers/all-MiniLM-L6-v2")
        vecs = model.encode(texts, normalize_embeddings=True, show_progress_bar=False)
        return [v.tolist() for v in vecs]
    except Exception:
        return [gen_embedding_light(t) for t in texts]

_FAISS = {}
def _faiss_path(name: str) -> pathlib.Path:
    p = pathlib.Path("vector_indexes"); p.mkdir(exist_ok=True); return p / f"{name}.faiss"

def _faiss_get(name: str, dim: int):
    try:
        import faiss, numpy as np
    except Exception:
        return None
    if name in _FAISS: return _FAISS[name]
    p = _faiss_path(name)
    if p.exists():
        idx = faiss.read_index(str(p))
    else:
        idx = faiss.IndexFlatIP(dim)
    _FAISS[name] = idx
    return idx

def vector_build(provider: str=None, index_name: str=None, limit: int=3000) -> dict:
    provider = (provider or VECTOR_PROVIDER).lower()
    index_name = index_name or VECTOR_INDEX
    con = connect()
    rows = con.execute("SELECT id,title,raw_data,category,COALESCE(tags,'') AS tags FROM knowledge_base WHERE deleted_at IS NULL ORDER BY id DESC LIMIT ?", (limit,)).fetchall()
    con.close()
    if not rows: return {"ok": True, "indexed": 0}
    docs=[]; meta=[]
    for r in rows:
        text = f"{r['title'] or ''}\n\n{r['raw_data'] or ''}"
        # تقطيع بسيط
        chunks = [text[i:i+1200] for i in range(0, len(text), 1200)] or [text]
        for i,ch in enumerate(chunks):
            docs.append(ch); meta.append({"kb_id": int(r["id"]), "chunk_no": i, "title": r["title"], "category": r["category"], "tags": r["tags"]})
    vecs = embed_texts(docs); dim = len(vecs[0]) if vecs else 384
    if provider == "qdrant":
        try:
            from qdrant_client import QdrantClient
            from qdrant_client.http import models as qm
            cli = QdrantClient(url=QDRANT_URL, api_key=QDRANT_API_KEY or None, timeout=20)
            cli.recreate_collection(collection_name=index_name, vectors_config=qm.VectorParams(size=dim, distance=qm.Distance.COSINE))
            points = [qm.PointStruct(id=None, vector=v, payload=m) for v,m in zip(vecs, meta)]
            cli.upsert(collection_name=index_name, points=points)
            _mark_vector_status(meta, provider, index_name)
            return {"ok": True, "provider":"qdrant", "indexed": len(points)}
        except Exception as e:
            return {"ok": False, "reason": f"QDRANT_ERROR:{e}"}
    elif provider == "faiss":
        try:
            import numpy as np, faiss
            idx = _faiss_get(index_name, dim)
            if idx is None: return {"ok": False, "reason":"FAISS_NOT_AVAILABLE"}
            arr = np.array(vecs, dtype="float32"); idx.add(arr); faiss.write_index(idx, str(_faiss_path(index_name)))
            con = connect()
            for m in meta:
                con.execute("""INSERT INTO faiss_map(index_name,kb_id,chunk_no,title,category,tags) VALUES(?,?,?,?,?,?)""",
                            (index_name, m["kb_id"], m["chunk_no"], m["title"], m["category"], m["tags"]))
            con.commit(); con.close()
            _mark_vector_status(meta, provider, index_name)
            return {"ok": True, "provider":"faiss", "indexed": len(meta)}
        except Exception as e:
            return {"ok": False, "reason": f"FAISS_ERROR:{e}"}
    else:
        return {"ok": True, "provider":"none", "indexed": 0}

def _mark_vector_status(meta: List[dict], provider: str, index_name: str):
    con = connect()
    cnt: Dict[int,int] = {}
    for m in meta:
        cnt[m["kb_id"]] = cnt.get(m["kb_id"], 0) + 1
    for kb_id, ch in cnt.items():
        con.execute("""INSERT OR REPLACE INTO vector_status(kb_id, provider, index_name, chunk_count, indexed_at)
                       VALUES(?,?,?,?,CURRENT_TIMESTAMP)""", (kb_id, provider, index_name, ch))
    con.commit(); con.close()

def fts_search(query: str, k: int=12, category: str=None, tag: str=None) -> List[Dict]:
    con = connect()
    try:
        rows = con.execute("""
            SELECT k.id, k.title, k.raw_data, k.category, k.tags, k.source_link, bm25(kb_fts) AS rank
            FROM kb_fts JOIN knowledge_base k ON k.id=kb_fts.rowid
            WHERE kb_fts MATCH ?
              AND (? IS NULL OR k.category = ?)
              AND (? IS NULL OR k.tags LIKE '%'||?||'%')
            ORDER BY rank LIMIT ?
        """,(query, category, category, tag, tag, k)).fetchall()
        return [{"id":r["id"],"title":r["title"],"text":r["raw_data"],"category":r["category"],"tags":r["tags"],"source":r["source_link"],"rank":r["rank"]} for r in rows]
    except Exception:
        return []
    finally:
        con.close()

def vec_search(query: str, k: int=8, provider: str=None, index_name: str=None) -> List[Dict]:
    provider = (provider or VECTOR_PROVIDER).lower()
    index_name = index_name or VECTOR_INDEX
    qv = embed_texts([query])[0]
    if provider == "qdrant":
        try:
            from qdrant_client import QdrantClient
            cli = QdrantClient(url=QDRANT_URL, api_key=QDRANT_API_KEY or None, timeout=15)
            hits = cli.search(collection_name=index_name, query_vector=qv, limit=k)
            out=[]
            for h in hits:
                p = h.payload or {}
                out.append({"kb_id": p.get("kb_id"), "chunk_no": p.get("chunk_no"), "score": float(h.score)})
            return out
        except Exception:
            return []
    elif provider == "faiss":
        try:
            import numpy as np, faiss
            idx = _faiss_get(index_name, len(qv))
            if idx is None: return []
            x = np.array([qv], dtype="float32")
            scores, ids = idx.search(x, k)
            scores = scores[0].tolist(); ids = ids[0].tolist()
            con = connect(); out=[]
            for i, sc in zip(ids, scores):
                row = con.execute("SELECT kb_id, chunk_no FROM faiss_map WHERE index_name=? AND id=?", (index_name, i+1)).fetchone()
                if row: out.append({"kb_id": row["kb_id"], "chunk_no": row["chunk_no"], "score": sc})
            con.close(); return out
        except Exception:
            return []
    else:
        return []

def hybrid_search(query: str, k_vec: int=8, k_fts: int=12, top_final: int=8) -> List[Dict]:
    vec = vec_search(query, k_vec); fts = fts_search(query, k_fts)
    by_id = {}
    con = connect()
    for v in vec:
        row = con.execute("SELECT * FROM knowledge_base WHERE id=?", (v["kb_id"],)).fetchone()
        if row:
            by_id[row["id"]] = {"id":row["id"],"title":row["title"],"text":row["raw_data"],"category":row["category"],"tags":row["tags"],"source":row["source_link"],"score":v["score"],"_src":"vec"}
    con.close()
    for c in fts:
        if c["id"] not in by_id:
            c["_src"]="fts"; by_id[c["id"]] = c
    cands = list(by_id.values())
    cands.sort(key=lambda x: (0, -x.get("score",0)) if x.get("_src")=="vec" else (1, x.get("rank",1e9)))
    return cands[:top_final]

def synth_answer(query: str, ctx: List[dict], max_sents: int=6) -> Dict[str,Any]:
    def split_sents(text: str) -> List[str]:
        return [p.strip() for p in re.split(r'(?<=[.!?])\s+|\n+', text or "") if len(p.strip())>=6]
    sents=[]; meta=[]
    for di, d in enumerate(ctx):
        for si, s in enumerate(split_sents(d.get("text",""))):
            sents.append(s); meta.append({"di":di,"si":si})
    if not sents:
        return {"answer":"لا تتوفر سياقات كافية", "evidence":[]}
    qs = embed_texts([query])[0]; ss = embed_texts(sents)
    import numpy as np
    qv = np.array(qs, dtype="float32"); sv = np.array(ss, dtype="float32")
    sims = (sv @ qv)
    idx = sims.argsort()[-max_sents:][::-1]
    sel=[]; ev=[]
    kws = [k for k in re.findall(r"[\w\u0600-\u06FF]+", query) if len(k)>=3][:8]
    for i in idx:
        sent = sents[i]
        for k in kws:
            sent = re.sub(rf"({re.escape(k)})", r"<mark>\1</mark>", sent, flags=re.IGNORECASE)
        sel.append(sent)
        d = ctx[meta[i]["di"]]
        ev.append({"title": d.get("title"), "source": d.get("source"), "excerpt": sent})
    return {"answer":" ".join(sel).strip(), "evidence": ev}

# ======================= Telegram اختياري =======================
def tg_send(text: str) -> bool:
    if not (TELEGRAM_BOT_TOKEN and TELEGRAM_CHAT_ID): return False
    try:
        import requests
        r = requests.post(f"https://api.telegram.org/bot{TELEGRAM_BOT_TOKEN}/sendMessage", json={"chat_id": TELEGRAM_CHAT_ID,"text":text})
        return r.status_code==200
    except Exception:
        return False

# ======================= API =======================
FASTAPI_OK=True
try:
    from fastapi import FastAPI, BackgroundTasks
    from pydantic import BaseModel
    import uvicorn
except Exception:
    FASTAPI_OK=False

if FASTAPI_OK:
    app = FastAPI(title="SmartFriend Unified", version="15.0")

    class AskIn(BaseModel):
        query: str
        top_k: int = 8

    class IngestIn(BaseModel):
        title: str
        text: str
        source_link: str

    class SrcIn(BaseModel):
        name: str
        kind: str
        dsn: str
        auth: dict | None = None

    class SnapIn(BaseModel):
        source_id: str
        table: str
        where: str | None = None
        limit: int = 5000

    class CleanIn(BaseModel):
        batch_id: str
        recipe: dict

    class PromoteIn(BaseModel):
        batch_id: str
        mapping: dict

    class ConsciousIn(BaseModel):
        user_id: str
        session_id: str
        text: str

    @app.get("/")
    def root():
        pf = preflight()
        con = connect()
        kb = con.execute("SELECT COUNT(*) c FROM knowledge_base WHERE deleted_at IS NULL").fetchone()["c"]
        cm = con.execute("SELECT COUNT(*) c FROM conscious_memory WHERE is_active=1").fetchone()["c"]
        con.close()
        return {"status":"ok","mode":SF_MODE,"kb_count":kb,"cm_count":cm,"vector_provider":VECTOR_PROVIDER,"preflight_ok":pf["ok"]}

    @app.get("/health")
    def health():
        return {"time": now_ts(), "db_exists": os.path.exists(DB)}

    @app.get("/status")
    def status():
        con = connect()
        tables = {}
        for t in ["knowledge_base","conscious_memory","staging_raw","staging_clean","etl_runs"]:
            tables[t] = con.execute(f"SELECT COUNT(*) c FROM {t}").fetchone()["c"]
        con.close()
        return {"tables": tables, "port": PORT, "mode": SF_MODE}

    @app.post("/ask")
    def api_ask(inp: AskIn):
        ctx = hybrid_search(inp.query, top_final=inp.top_k)
        syn = synth_answer(inp.query, ctx, max_sents=6)
        return {"query": inp.query, "answer": syn["answer"], "evidence": syn["evidence"], "ctx_len": len(ctx)}

    @app.post("/ingest")
    def api_ingest(inp: IngestIn):
        cat, conf, kws = categorize(inp.text)
        return kb_insert(inp.title, inp.text, cat, ",".join(kws), inp.source_link)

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
        return promote_to_gold(inp.batch_id, inp.mapping)

    @app.post("/vector/build")
    def api_vec_build():
        return vector_build()

    @app.post("/conscious/process")
    def api_conscious(inp: ConsciousIn):
        cat, conf, kws = categorize(inp.text)
        mid = cm_store(inp.user_id, inp.session_id, inp.text, "semantic", cat, kws)
        rec = cm_recall(inp.user_id, inp.text, depth=5)
        return {"stored_id": mid, "recall": [{"id":r["id"],"content":r["content"][:160]} for r in rec]}

def main():
    pf = preflight()
    print("="*64)
    print("SmartFriend Unified v15.0")
    print("- وضع:", SF_MODE)
    print("- قاعدة:", DB)
    print("- مزود المتجهات:", VECTOR_PROVIDER)
    print("- فحص مسبق:", "OK" if pf["ok"] else "FAIL")
    for c in pf["checks"]:
        print("  •", c)
    init_db()
    if not FASTAPI_OK:
        print("FastAPI غير مثبت. ثبّت المتطلبات ثم شغّل يدويًا.")
        print("pip install fastapi uvicorn sentence-transformers faiss-cpu qdrant-client pandas sqlalchemy beautifulsoup4 requests psutil")
        return
    print(f"API على http://0.0.0.0:{PORT}")
    uvicorn.run("__main__:app", host="0.0.0.0", port=PORT, reload=False)

if __name__ == "__main__":
    main()
