import sqlite3, time, os
DB_PATH = os.getenv("SMARTFRIND_MEMORY_DB", "/var/lib/smartfrind/memory.db")
os.makedirs(os.path.dirname(DB_PATH), exist_ok=True)
with sqlite3.connect(DB_PATH) as c:
    c.execute("CREATE TABLE IF NOT EXISTS kv (key TEXT PRIMARY KEY, value TEXT, ts INTEGER)")
def put(key: str, value: str):
    with sqlite3.connect(DB_PATH) as c:
        c.execute("INSERT INTO kv(key,value,ts) VALUES(?,?,?) ON CONFLICT(key) DO UPDATE SET value=excluded.value, ts=excluded.ts", (key, value, int(time.time())))
def get(key: str):
    with sqlite3.connect(DB_PATH) as c:
        cur = c.execute("SELECT value, ts FROM kv WHERE key=?", (key,))
        row = cur.fetchone()
        return None if row is None else {"value": row[0], "ts": row[1]}
def keys():
    with sqlite3.connect(DB_PATH) as c:
        return [r[0] for r in c.execute("SELECT key FROM kv ORDER BY ts DESC")]
