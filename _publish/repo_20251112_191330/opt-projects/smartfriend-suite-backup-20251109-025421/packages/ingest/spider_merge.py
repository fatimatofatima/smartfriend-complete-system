#!/usr/bin/env python3
import glob, os, sqlite3, sys

ROOT="/opt/smartfriend-suite"
MASTER=f"{ROOT}/data/smartfriend_unified.db"
SHARDS=sorted(glob.glob(f"{ROOT}/data/spider_shards/worker_*.db"))

DDL="""
PRAGMA journal_mode=WAL;
PRAGMA busy_timeout=15000;
CREATE TABLE IF NOT EXISTS bronze_pages(
  url TEXT PRIMARY KEY,
  fetched_at TEXT NOT NULL,
  status_code INTEGER,
  content_hash TEXT,
  title TEXT,
  html TEXT,
  src_seed TEXT,
  depth INTEGER
);
CREATE TABLE IF NOT EXISTS silver_docs(
  url TEXT PRIMARY KEY,
  promoted_at TEXT NOT NULL,
  title TEXT,
  content_hash TEXT,
  text TEXT
);
"""

def main():
    m = sqlite3.connect(MASTER); m.executescript(DDL)
    up_b = up_s = seen = 0
    for shard in SHARDS:
        if not os.path.isfile(shard) or os.path.getsize(shard) == 0:
            continue
        seen += 1
        s = sqlite3.connect(shard)
        try:
            for tbl in ("bronze_pages","silver_docs"):
                cur = s.execute(f"SELECT name FROM sqlite_master WHERE type='table' AND name='{tbl}'")
                if not cur.fetchone():
                    continue
                rows = s.execute(f"SELECT * FROM {tbl}")
                cols = [d[0] for d in rows.description]
                placeholders = ",".join(["?"]*len(cols))
                collist = ",".join(cols)
                sql = f"INSERT INTO {tbl}({collist}) VALUES({placeholders}) " \
                      f"ON CONFLICT(url) DO UPDATE SET " + ",".join([f"{c}=excluded.{c}" for c in cols if c!="url"])
                batch = rows.fetchall()
                if tbl=="bronze_pages":
                    up_b += len(batch)
                else:
                    up_s += len(batch)
                m.executemany(sql, [tuple(r[c] for c in cols) for r in map(dict, map(lambda x: dict(zip(cols,x)), batch))])
            m.commit()
        finally:
            s.close()
    print(f"[MERGE] COMPLETE bronze={up_b} silver={up_s} shards_seen={seen}")
    m.close()

if __name__=="__main__":
    main()
