# -*- coding: utf-8 -*-
import sqlite3, hashlib, argparse, os, sys, time, re
def sha1(s:str)->str: 
    return hashlib.sha1((s or "").encode('utf-8','ignore')).hexdigest()

SCHEMA = r"""
PRAGMA journal_mode=WAL;
CREATE TABLE IF NOT EXISTS cma_kb(
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  title TEXT, body TEXT NOT NULL, tags TEXT, src TEXT,
  checksum TEXT UNIQUE
);
CREATE VIRTUAL TABLE IF NOT EXISTS cma_kb_fts USING fts5(
  title, body, tags, content='cma_kb', content_rowid='id', tokenize='unicode61'
);
CREATE TRIGGER IF NOT EXISTS cma_ai AFTER INSERT ON cma_kb BEGIN
  INSERT INTO cma_kb_fts(rowid,title,body,tags) VALUES(new.id,new.title,new.body,new.tags);
END;
CREATE TRIGGER IF NOT EXISTS cma_au AFTER UPDATE ON cma_kb BEGIN
  UPDATE cma_kb_fts SET title=new.title, body=new.body, tags=new.tags WHERE rowid=new.id;
END;
CREATE TRIGGER IF NOT EXISTS cma_ad AFTER DELETE ON cma_kb BEGIN
  DELETE FROM cma_kb_fts WHERE rowid=old.id;
END;
"""

def ensure_schema(dst_path:str):
    con = sqlite3.connect(dst_path)
    try:
        con.executescript(SCHEMA)
        con.commit()
    finally:
        con.close()

def upsert_kb(dst, title, body, tags, src):
    if not body or not str(body).strip(): return 0
    cs = sha1(f"{title}|{body[:200]}|{tags}|{src}")
    dst.execute("""INSERT OR IGNORE INTO cma_kb(title,body,tags,src,checksum) VALUES(?,?,?,?,?)""",
                (title, body, tags, src, cs))
    return 1 if dst.total_changes else 0

def rows(conn, q, args=()):
    cur = conn.execute(q, args)
    for r in cur: yield r

def time_filter(col, days):
    if days is None: return "", ()
    return f" AND {col} >= datetime('now',?)", (f"-{int(days)} days",)

def sync(src_path, dst_path, since_days=None, limit=None):
    if not os.path.exists(src_path):
        print(f"[SYNC] Source not found: {src_path}", file=sys.stderr); return 0
    ensure_schema(dst_path)
    src = sqlite3.connect(f"file:{src_path}?mode=ro", uri=True)
    src.row_factory = sqlite3.Row
    dst = sqlite3.connect(dst_path)
    dst.row_factory = sqlite3.Row
    dst.execute("PRAGMA journal_mode=WAL;")
    added=0
    try:
        # 1) knowledge_base
        ok = src.execute("SELECT name FROM sqlite_master WHERE type='table' AND name='knowledge_base'").fetchone()
        if ok:
            tf, ar = time_filter("date_learned", since_days)
            q = ("SELECT title, raw_data, tags, source_link, deleted_at "
                 "FROM knowledge_base WHERE (deleted_at IS NULL OR deleted_at='')")+tf+" ORDER BY id DESC"
            cnt=0
            for r in rows(src, q, ar):
                added += upsert_kb(dst, r["title"], r["raw_data"], r["tags"], r["source_link"])
                cnt+=1
                if limit and cnt>=limit: break
        # 2) spider_items
        ok = src.execute("SELECT name FROM sqlite_master WHERE type='table' AND name='spider_items'").fetchone()
        if ok:
            tf, ar = time_filter("discovered_at", since_days)
            q = "SELECT title, content, tags, url FROM spider_items WHERE 1=1"+tf+" ORDER BY item_id DESC"
            cnt=0
            for r in rows(src, q, ar):
                added += upsert_kb(dst, r["title"], r["content"], r["tags"], r["url"])
                cnt+=1
                if limit and cnt>=limit: break
        # 3) channel_items
        ok = src.execute("SELECT name FROM sqlite_master WHERE type='table' AND name='channel_items'").fetchone()
        if ok:
            tf, ar = time_filter("discovered_at", since_days)
            q = "SELECT title, content, tags, uri FROM channel_items WHERE 1=1"+tf+" ORDER BY item_id DESC"
            cnt=0
            for r in rows(src, q, ar):
                added += upsert_kb(dst, r["title"], r["content"], r["tags"], r["uri"])
                cnt+=1
                if limit and cnt>=limit: break
        dst.commit()
    finally:
        src.close(); dst.close()
    return added

if __name__=="__main__":
    import argparse, time
    ap = argparse.ArgumentParser()
    ap.add_argument("--src", default=os.getenv("SRC_DB","/opt/smartfrind/data/memory.sqlite"))
    ap.add_argument("--dst", default=os.getenv("DST_DB","/opt/smartfrind/cma/cma.sqlite"))
    ap.add_argument("--since-days", type=int, default=30)
    ap.add_argument("--limit", type=int, default=5000)
    a = ap.parse_args()
    t0=time.time()
    n = sync(a.src, a.dst, a.since_days, a.limit)
    print(f"[SYNC] added={n} src={a.src} -> dst={a.dst} in {int((time.time()-t0)*1000)}ms")
