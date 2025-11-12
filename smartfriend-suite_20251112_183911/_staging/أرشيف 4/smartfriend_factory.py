#!/usr/bin/env python3
# -*- coding: utf-8 -*-

"""
SmartFriend FACTORY v5.0.1
- BRONZE → SILVER → GOLD → RETRIEVAL
- IVS quality gate
- Executive agent
- FastAPI endpoints
"""

import os, sqlite3, hashlib, time, json, math, re, threading, traceback
from datetime import datetime
from typing import Dict, Any, List, Optional

# ====== إعدادات عامة ======
DB = os.getenv("SF_DB", "smartfriend_factory.db")
LLM_API_KEY = os.getenv("LLM_API_KEY", "")
LLM_ENDPOINT = os.getenv("LLM_ENDPOINT", "https://api.openai.com/v1")
LLM_MODEL = os.getenv("LLM_MODEL", "gpt-4o-mini")
TELEGRAM_BOT_TOKEN = os.getenv("TELEGRAM_BOT_TOKEN", "")
TELEGRAM_CHAT_ID = os.getenv("TELEGRAM_CHAT_ID", "")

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

def sha1(s: str) -> str:
    import hashlib
    return hashlib.sha1(s.encode("utf-8")).hexdigest()

def now_ts() -> str:
    from datetime import datetime
    return datetime.now().strftime("%Y-%m-%d %H:%M:%S")

def connect():
    con = sqlite3.connect(DB)
    con.row_factory = sqlite3.Row
    return con

DDL = r"""
PRAGMA foreign_keys=ON;

CREATE TABLE IF NOT EXISTS users(
  user_id TEXT PRIMARY KEY,
  handle TEXT, platform TEXT,
  created_at DATETIME DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE IF NOT EXISTS interactions(
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  session_id TEXT, user_id TEXT,
  user_input TEXT NOT NULL, ai_response TEXT,
  intent_type TEXT, latency_ms INTEGER, error_code TEXT,
  timestamp DATETIME DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE IF NOT EXISTS knowledge_base(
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

CREATE VIRTUAL TABLE IF NOT EXISTS kb_fts USING fts5(
  title, raw_data, category, tags,
  content='knowledge_base', content_rowid='id',
  tokenize='unicode61'
);

CREATE TABLE IF NOT EXISTS data_sources (
  source_id TEXT PRIMARY KEY,
  name TEXT NOT NULL,
  kind TEXT NOT NULL,
  dsn TEXT,
  auth_json TEXT,
  enabled INTEGER DEFAULT 1 CHECK(enabled IN (0,1)),
  created_at DATETIME DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE IF NOT EXISTS source_tables (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  source_id TEXT NOT NULL,
  table_name TEXT NOT NULL,
  pk TEXT, updated_col TEXT,
  schema_json TEXT,
  UNIQUE(source_id, table_name),
  FOREIGN KEY(source_id) REFERENCES data_sources(source_id) ON DELETE CASCADE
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
  batch_id TEXT,
  phase TEXT,
  rows_in INTEGER, rows_out INTEGER, errors INTEGER DEFAULT 0,
  metrics_json TEXT,
  started_at DATETIME DEFAULT CURRENT_TIMESTAMP,
  finished_at DATETIME
);

CREATE TABLE IF NOT EXISTS factory_nodes(
  node_id TEXT PRIMARY KEY,
  name TEXT, node_type TEXT,
  level INTEGER, owner TEXT, enabled INTEGER DEFAULT 1
);

CREATE TABLE IF NOT EXISTS node_edges(
  parent_id TEXT, child_id TEXT,
  UNIQUE(parent_id, child_id)
);

CREATE INDEX IF NOT EXISTS idx_staging_raw_batch ON staging_raw(batch_id);
CREATE INDEX IF NOT EXISTS idx_staging_clean_batch ON staging_clean(batch_id);

CREATE TRIGGER IF NOT EXISTS kb_ai AFTER INSERT ON knowledge_base BEGIN
  INSERT INTO kb_fts(rowid,title,raw_data,category,tags)
  VALUES (new.id,new.title,new.raw_data,new.category,new.tags);
END;

CREATE TRIGGER IF NOT EXISTS kb_au AFTER UPDATE ON knowledge_base BEGIN
  UPDATE kb_fts SET title=new.title, raw_data=new.raw_data, category=new.category, tags=new.tags
  WHERE rowid=new.id;
END;

CREATE TRIGGER IF NOT EXISTS kb_ad AFTER DELETE ON knowledge_base BEGIN
  DELETE FROM kb_fts WHERE rowid=old.id;
END;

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
"""

def init_db():
    con = connect()
    con.executescript(DDL)
    base_nodes = [
        ("bronze_layer", "طبقة البرونز", "BRONZE", 1, "system"),
        ("silver_layer", "طبقة الفضة", "SILVER", 2, "system"),
        ("gold_layer", "طبقة الذهب", "GOLD", 3, "system"),
        ("retrieval_node", "عقدة الاسترجاع", "RETRIEVAL", 4, "system")
    ]
    for node_id, name, node_type, level, owner in base_nodes:
        con.execute("INSERT OR IGNORE INTO factory_nodes VALUES (?,?,?,?,?,1)",
                    (node_id, name, node_type, level, owner))
    edges = [
        ("bronze_layer", "silver_layer"),
        ("silver_layer", "gold_layer"),
        ("gold_layer", "retrieval_node")
    ]
    for p, c in edges:
        con.execute("INSERT OR IGNORE INTO node_edges VALUES (?,?)", (p, c))
    con.commit()
    con.close()

# ===== quality helpers =====
SOURCE_AUTH_PRIOR = {
    "lilianweng.github.io": 0.9, "huggingface.co": 0.85, "haystack.deepset.ai": 0.8,
    "qdrant.tech": 0.8, "engineering.atspotify.com": 0.75, "ai.googleblog.com": 0.8,
    "cohere.com": 0.75, "huyenchip.com": 0.8, "ruder.io": 0.8, "openai.com": 0.85
}

def domain_of(url: str) -> str:
    m = re.search(r"https?://([^/]+)/?", url or "")
    return m.group(1).lower() if m else ""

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
        cnt = con.execute(
            f"SELECT COUNT(*) c FROM interactions WHERE timestamp > datetime('now','-7 days') AND ({q})"
        ).fetchone()["c"]
    except:
        cnt = 0
    return min(1.0, cnt / 50.0)

def consistency_dummy(text: str) -> float:
    return 0.8

def ivs(authority: float, recency: float, novelty: float, consistency: float, demand: float) -> float:
    return 0.35*authority + 0.25*recency + 0.20*novelty + 0.10*consistency + 0.10*demand

def accept_record(title: str, text: str, source_link: str) -> bool:
    return bool(source_link) and len((text or "").strip()) >= 200

def insert_knowledge(title: str, text: str, category: str, tags: str, source_link: str) -> Dict[str, Any]:
    con = connect()
    try:
        if not accept_record(title, text, source_link):
            return {"ok": False, "reason": "REJECTED_INPUT_QUALITY"}
        cs = sha1((title or "") + (text[:200] or "") + (category or ""))
        R = recency_half_life_days(0)
        A = estimate_authority(source_link)
        N = 1.0 - nearest_jaccard(con, text)
        C = consistency_dummy(text)
        D = demand_from_interactions(con, text)
        score = ivs(A, R, N, C, D)
        if score < 0.62:
            return {"ok": False, "reason": "REJECTED_LOW_IVS", "ivs": round(score, 3)}
        con.execute("""
            INSERT OR IGNORE INTO knowledge_base
            (title, raw_data, category, analysis_summary, confidence_score, importance_score,
             source_link, tags, page_title, checksum)
            VALUES (?,?,?,?,?,?,?,?,?,?)
        """, (title, text, category, None, 0.7, score, source_link, tags, title, cs))
        con.commit()
        return {"ok": True, "ivs": round(score, 3), "layer": "GOLD"}
    finally:
        con.close()

# ====== BRONZE/SILVER/GOLD helpers ======
def ds_register(name:str, kind:str, dsn:str, auth:dict=None) -> dict:
    sid = "src_" + sha1(name+kind)[:8]
    con = connect()
    try:
        con.execute("""INSERT OR REPLACE INTO data_sources(source_id,name,kind,dsn,auth_json,enabled)
                       VALUES(?,?,?,?,?,1)""", (sid, name, kind, dsn, json.dumps(auth or {})))
        con.commit()
        return {"ok": True, "source_id": sid}
    finally:
        con.close()

def ds_snapshot_table(source_id:str, table:str, where:str=None, limit:int=5000) -> dict:
    # نفس اللي عندك مع حماية الاستيراد
    try:
        from sqlalchemy import create_engine
        import pandas as pd
    except ImportError:
        return {"ok": False, "reason": "SQLALCHEMY_OR_PANDAS_MISSING"}
    con = connect()
    ds = con.execute("SELECT * FROM data_sources WHERE source_id=? AND enabled=1", (source_id,)).fetchone()
    con.close()
    if not ds:
        return {"ok": False, "reason": "SOURCE_NOT_FOUND"}
    engine = create_engine(ds["dsn"])
    q = f"SELECT * FROM {table}"
    if where:
        q += f" WHERE {where}"
    if limit:
        q += f" LIMIT {int(limit)}"
    df = pd.read_sql(q, engine)
    batch_id = sha1(f"{source_id}:{table}:{now_ts()}")
    con = connect()
    rows = 0
    try:
        for _, row in df.iterrows():
            con.execute("INSERT INTO staging_raw(batch_id,source_id,table_name,row_json) VALUES(?,?,?,?)",
                        (batch_id, source_id, table, json.dumps(row.to_dict(), ensure_ascii=False)))
            rows += 1
        con.execute("""INSERT INTO etl_runs(run_id,source_id,table_name,batch_id,phase,rows_in,rows_out)
                       VALUES(?,?,?,?,?,?,?)""",
                    (sha1(batch_id)[:12], source_id, table, batch_id, "SNAPSHOT", rows, rows))
        con.commit()
    finally:
        con.close()
    return {"ok": True, "batch_id": batch_id, "rows": rows, "layer": "BRONZE"}

def ds_clean_batch(batch_id:str, recipe:dict) -> dict:
    con = connect()
    raw = con.execute("SELECT source_id, table_name, row_json FROM staging_raw WHERE batch_id=?", (batch_id,)).fetchall()
    con.close()
    if not raw:
        return {"ok": False, "reason": "BATCH_NOT_FOUND"}
    rows_out = 0
    con = connect()
    try:
        for r in raw:
            obj = json.loads(r["row_json"])
            if recipe.get("select"):
                obj = {k: obj.get(k) for k in recipe["select"]}
            for a, b in (recipe.get("rename") or {}).items():
                if a in obj: obj[b] = obj.pop(a)
            if any(obj.get(k) in (None, "") for k in (recipe.get("drop_if_null_any") or [])):
                continue
            for k, v in (recipe.get("map") or {}).items():
                obj[k] = v
            con.execute("INSERT INTO staging_clean(batch_id,source_id,table_name,row_json) VALUES(?,?,?,?)",
                        (batch_id, r["source_id"], r["table_name"], json.dumps(obj, ensure_ascii=False)))
            rows_out += 1
        con.execute("""UPDATE etl_runs SET phase='CLEAN', rows_out=?, finished_at=CURRENT_TIMESTAMP
                       WHERE batch_id=? AND phase='SNAPSHOT'""", (rows_out, batch_id))
        con.commit()
        return {"ok": True, "rows_out": rows_out, "layer": "SILVER"}
    finally:
        con.close()

def promote_to_factory(batch_id:str, mapping:dict, default_category="General", default_tags=""):
    con = connect()
    clean = con.execute("SELECT row_json FROM staging_clean WHERE batch_id=?", (batch_id,)).fetchall()
    con.close()
    if not clean:
        return {"ok": False, "reason": "CLEAN_BATCH_EMPTY"}
    imported = 0; rejected = 0
    for r in clean:
        obj = json.loads(r["row_json"])
        title = str(obj.get(mapping.get("title","title"), "")).strip()
        text  = str(obj.get(mapping.get("text","text"), "")).strip()
        src   = str(obj.get(mapping.get("source_link","source_link"), "")).strip()
        cat   = str(obj.get(mapping.get("category",""), "") or default_category)
        res = insert_knowledge(title, text, cat, default_tags, src)
        if res.get("ok"): imported += 1
        else: rejected += 1
    con = connect()
    try:
        con.execute("""INSERT INTO etl_runs(run_id,batch_id,phase,rows_in,rows_out,metrics_json,finished_at)
                       VALUES(?,?,?,?,?,?,CURRENT_TIMESTAMP)""",
                    (sha1(batch_id+"G")[:12], batch_id, "PROMOTE", len(clean), imported,
                     json.dumps({"rejected": rejected})))
        con.commit()
    finally:
        con.close()
    return {"ok": True, "gold_imported": imported, "rejected": rejected, "layer": "GOLD"}

# ===== retrieval =====
def ft_search(q: str, k: int=18) -> List[Dict[str,Any]]:
    con = connect()
    try:
        rows = con.execute("""
            SELECT kb.id, kb.title, kb.source_link AS src, kb.raw_data,
                   bm25(kb_fts) AS rank
            FROM kb_fts JOIN knowledge_base kb ON kb_fts.rowid = kb.id
            WHERE kb.deleted_at IS NULL AND kb_fts MATCH ?
            ORDER BY rank LIMIT ?;
        """, (q, k)).fetchall()
        out = []
        for r in rows:
            out.append({
                "id": r["id"],
                "title": r["title"],
                "src": r["src"] or "",
                "text": r["raw_data"][:1200],
                "bm25": -float(r["rank"])
            })
        return out
    finally:
        con.close()

def cosine_mock(q: str, texts: List[str]) -> List[float]:
    qset = set(re.findall(r"\w+", q.lower()))
    scores = []
    for t in texts:
        tset = set(re.findall(r"\w+", t.lower()))
        inter = len(qset & tset)
        denom = math.sqrt((len(qset) or 1)*(len(tset) or 1))
        scores.append(inter/denom)
    return scores

def retrieve(q: str, top_k:int=5) -> List[Dict[str,Any]]:
    cands = ft_search(q, k=24)
    cos = cosine_mock(q, [c["text"] for c in cands])
    for c,s in zip(cands, cos): c["cos"] = s
    for c in cands: c["score"] = 0.6*c["bm25"] + 0.4*c["cos"]
    acc=[]; by_src={}
    for c in sorted(cands, key=lambda x:x["score"], reverse=True):
        if (c["cos"] < 0.22 and c["bm25"] < 8): continue
        if by_src.get(c["src"],0)/max(1,len(acc)+1) > 0.6: continue
        acc.append(c); by_src[c["src"]] = by_src.get(c["src"],0)+1
        if len(acc) >= top_k: break
    return acc

def llm_answer(question: str, ctx: List[Dict[str,Any]]) -> str:
    if not LLM_API_KEY:
        if not ctx: return "لا تتوفر معلومة موثوقة."
        return ctx[0]["text"][:250].strip()
    import requests
    headers = {"Authorization": f"Bearer {LLM_API_KEY}", "Content-Type":"application/json"}
    ctx_txt = "\n".join([f"[{i+1}] {c['text']}" for i,c in enumerate(ctx)])
    payload = {
        "model": LLM_MODEL,
        "messages": [
            {"role":"system","content":"أجب بدقة من السياق فقط."},
            {"role":"user","content":f"السؤال: {question}\nالسياق:\n{ctx_txt}"}
        ],
        "temperature": 0.2
    }
    try:
        r = requests.post(f"{LLM_ENDPOINT}/chat/completions", headers=headers, json=payload, timeout=45)
        if r.status_code != 200:
            return "تعذر الاتصال بالنموذج."
        return r.json()["choices"][0]["message"]["content"]
    except Exception:
        return "خطأ في استدعاء النموذج."

def log_interaction(session_id, user_id, inp, out, intent, latency, err):
    con = connect()
    try:
        con.execute("""INSERT INTO interactions(session_id,user_id,user_input,ai_response,intent_type,latency_ms,error_code)
                       VALUES(?,?,?,?,?,?,?)""",(session_id,user_id,inp,out,intent,latency,err))
        con.commit()
    finally:
        con.close()

def answer(question: str) -> Dict[str,Any]:
    t0 = time.time()
    ctx = retrieve(question, top_k=5)
    if not ctx:
        out = "لا توجد معرفة حالياً بهذا الشكل."
        lat = int((time.time()-t0)*1000)
        log_interaction("auto","user",question,out,"QUERY_RETRIEVE",lat,None)
        return {"answer": out, "citations": [], "latency_ms": lat}
    out = llm_answer(question, ctx)
    cites = [{"i":i+1,"src":c["src"]} for i,c in enumerate(ctx)]
    lat = int((time.time()-t0)*1000)
    log_interaction("auto","user",question,out,"QUERY_RETRIEVE",lat,None)
    return {"answer": out, "citations": cites, "latency_ms": lat}

# ====== التفويض والتنفيذ ======
AUTHORIZED_USERS = {"root_user_001","admin_user_002"}

def check_authorization(user_id: str, action_type: str, risk_level: str) -> Dict[str,Any]:
    if risk_level in ("LOW","MEDIUM"):
        authorized=True; reason="مخاطرة مقبولة"
    elif risk_level=="HIGH" and user_id in AUTHORIZED_USERS:
        authorized=True; reason="مستخدم مفوض"
    elif risk_level=="CRITICAL" and user_id=="root_user_001":
        authorized=True; reason="المالك"
    else:
        authorized=False; reason="غير مفوض"
    con=connect()
    con.execute("""INSERT INTO authorization_log(user_id,action_type,authorized,reason)
                   VALUES(?,?,?,?)""",(user_id,action_type,int(authorized),reason))
    con.commit(); con.close()
    return {"authorized":authorized,"reason":reason,"requires_approval": risk_level in ("HIGH","CRITICAL")}

def analyze_command(user_id: str, command: str) -> Dict[str,Any]:
    cl = command.lower()
    if any(w in cl for w in ["نفذ","execute","run code","شغّل"]):
        return {"intent":"CODE_EXECUTION","risk":"HIGH"}
    if any(w in cl for w in ["تنظيف","clean","مسح"]):
        return {"intent":"SYSTEM_CLEANUP","risk":"MEDIUM"}
    if any(w in cl for w in ["إحصائيات","stats","تقرير"]):
        return {"intent":"SYSTEM_REPORT","risk":"LOW"}
    return {"intent":"GENERAL_QUERY","risk":"LOW"}

def exec_decide(user_id: str, command: str) -> Dict[str,Any]:
    analysis = analyze_command(user_id, command)
    auth = check_authorization(user_id, analysis["intent"], analysis["risk"])
    if not auth["authorized"]:
        decision = {"action":"REJECTED","reason":"❌ "+auth["reason"]}
    else:
        if auth["requires_approval"]:
            decision = {"action":"AWAITING_APPROVAL","reason":"⚠️ يتطلب موافقة إضافية"}
        else:
            decision = {"action":"APPROVED","reason":"✅ سيتم التنفيذ"}
    con=connect()
    con.execute("""INSERT INTO executive_decisions(user_id,command,intent_classified,risk_assessment,decision_taken,reasoning)
                   VALUES(?,?,?,?,?,?)""",
                (user_id,command,analysis["intent"],analysis["risk"],decision["action"],decision["reason"]))
    con.commit(); con.close()
    return {"analysis":analysis,"authorization":auth,"decision":decision,"timestamp":now_ts()}

# ====== API ======
try:
    from fastapi import FastAPI
    from pydantic import BaseModel
    import uvicorn
    FASTAPI_OK = True
except Exception:
    FASTAPI_OK = False

if FASTAPI_OK:
    app = FastAPI(title="SmartFriend FACTORY", version="5.0.1")

    class AskIn(BaseModel):
        user_id: str = "user"
        question: str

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

    @app.get("/")
    def root():
        con=connect()
        kb=con.execute("SELECT COUNT(*) c FROM knowledge_base WHERE deleted_at IS NULL").fetchone()["c"]
        bronze=con.execute("SELECT COUNT(*) c FROM staging_raw").fetchone()["c"]
        silver=con.execute("SELECT COUNT(*) c FROM staging_clean").fetchone()["c"]
        con.close()
        return {"status":"ok","kb_gold":kb,"bronze":bronze,"silver":silver,"version":"5.0.1"}

    @app.post("/ask")
    def api_ask(inp: AskIn):
        return answer(inp.question)

    @app.post("/ingest")
    def api_ingest(inp: IngestIn):
        return insert_knowledge(inp.title, inp.text, inp.category, inp.tags, inp.source_link)

    @app.post("/exec")
    def api_exec(inp: ExecIn):
        return exec_decide(inp.user_id, inp.command)

    @app.post("/pre/source")
    def api_register_source(inp: SrcIn):
        return ds_register(inp.name, inp.kind, inp.dsn, inp.auth)

    @app.post("/pre/snapshot")
    def api_snapshot(inp: SnapIn):
        return ds_snapshot_table(inp.source_id, inp.table, inp.where, inp.limit or 5000)

    @app.post("/pre/clean")
    def api_clean(inp: CleanIn):
        return ds_clean_batch(inp.batch_id, inp.recipe)

    @app.post("/factory/promote")
    def api_promote(inp: PromoteIn):
        return promote_to_factory(inp.batch_id, inp.mapping, inp.default_category, inp.default_tags)

def bootstrap_canon_sources():
    # الإصلاح هنا: استخدم ds_register بدل INSERT بأعمدة مش موجودة
    for url in SOURCES_CANON:
        name = domain_of(url)
        ds_register(name=name, kind="web", dsn=url, auth=None)

def start_monitor():
    if not (TELEGRAM_BOT_TOKEN and TELEGRAM_CHAT_ID):
        return
    import requests
    def loop():
        while True:
            try:
                con=connect()
                size_mb = os.path.getsize(DB)/(1024*1024) if os.path.exists(DB) else 0
                imp = con.execute("""
                  SELECT title, importance_score, source_link FROM knowledge_base
                  WHERE importance_score >= 0.8
                  ORDER BY date_learned DESC LIMIT 1
                """).fetchone()
                con.close()
                if size_mb > 200:
                    requests.post(f"https://api.telegram.org/bot{TELEGRAM_BOT_TOKEN}/sendMessage",
                                  json={"chat_id":TELEGRAM_CHAT_ID,"text":f"🟠 DB size ~ {size_mb:.1f} MB"})
                if imp:
                    requests.post(f"https://api.telegram.org/bot{TELEGRAM_BOT_TOKEN}/sendMessage",
                                  json={"chat_id":TELEGRAM_CHAT_ID,
                                        "text":f"🔍 Gold item: {imp['title']} ({imp['importance_score']:.2f})\n{imp['source_link']}"})
            except Exception:
                pass
            time.sleep(60)
    t = threading.Thread(target=loop, daemon=True)
    t.start()

def main():
    init_db()
    bootstrap_canon_sources()
    start_monitor()
    print("🚀 SmartFriend FACTORY v5.0.1 على 0.0.0.0:8000")
    if FASTAPI_OK:
        uvicorn.run("smartfriend_factory:app", host="0.0.0.0", port=8000, reload=False)
    else:
        print("⚠️ FastAPI غير متاح. ثبّت fastapi و uvicorn لتشغيل الـ API.")

if __name__ == "__main__":
    main()
