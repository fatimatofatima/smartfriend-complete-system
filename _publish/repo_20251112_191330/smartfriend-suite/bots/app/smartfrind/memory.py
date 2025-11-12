import os, sqlite3
DB=os.getenv("SF_DB_PATH","/var/lib/smartfrind/smartfrind.db")
os.makedirs(os.path.dirname(DB),exist_ok=True)
def _conn(): return sqlite3.connect(DB, check_same_thread=False)
def migrate():
    with _conn() as c:
        c.execute("""CREATE TABLE IF NOT EXISTS user_long_term_memory(
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          user_id TEXT, raw_text TEXT, category TEXT,
          created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP)""")
def store(user_id,text,category="General"):
    with _conn() as c: c.execute(
      "INSERT INTO user_long_term_memory(user_id,raw_text,category) VALUES(?,?,?)",
      (user_id,text,category))
def list_recent(limit=20):
    with _conn() as c:
        cur=c.execute("SELECT id,user_id,raw_text,category,created_at FROM user_long_term_memory ORDER BY id DESC LIMIT ?",(limit,))
        return [dict(zip([c[0] for c in cur.description], r)) for r in cur.fetchall()]
migrate()
