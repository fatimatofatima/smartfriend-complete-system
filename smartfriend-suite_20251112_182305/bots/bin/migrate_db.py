import os, sqlite3, sys, glob
CANDS = [
  "/opt/smartfrind/data/smart_friend_v2.db",
  "/opt/smartfrind/var/smart_friend_v2.db",
  "/opt/smartfrind/smart_friend_v2.db",
]
# لو مش لاقي، جرّب أي db تحت /opt/smartfrind
if not any(os.path.exists(p) for p in CANDS):
    CANDS.extend(glob.glob("/opt/smartfrind/**/*.db", recursive=True))
seen=set()
for path in CANDS:
    if not os.path.exists(path): continue
    if path in seen: continue
    seen.add(path)
    print(f"[i] مهاجرة {path}")
    con=sqlite3.connect(path); c=con.cursor()
    def addcol(tbl,col,defn):
        try:
            c.execute(f"ALTER TABLE {tbl} ADD COLUMN {col} {defn}")
            print(f"[+] أُضيف العمود {tbl}.{col}")
        except sqlite3.OperationalError as e:
            if "duplicate column name" in str(e): pass
            else: print(f"[!] {e}")
    # جداول أساسية
    c.execute("""CREATE TABLE IF NOT EXISTS knowledge_base(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      raw_data TEXT NOT NULL,
      category TEXT NOT NULL,
      analysis_summary TEXT,
      confidence_score REAL DEFAULT 0.5,
      source_link TEXT,
      importance_score REAL DEFAULT 0.5,
      tags TEXT,
      embedding_hash TEXT,
      access_count INTEGER DEFAULT 0,
      date_learned TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
      last_accessed TIMESTAMP DEFAULT CURRENT_TIMESTAMP
    );""")
    c.execute("""CREATE TABLE IF NOT EXISTS user_long_term_memory(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      user_id TEXT NOT NULL,
      raw_text TEXT NOT NULL,
      summary TEXT,
      category TEXT NOT NULL,
      tags TEXT,
      importance INTEGER DEFAULT 1,
      personal_level INTEGER DEFAULT 1,
      is_active BOOLEAN DEFAULT 1,
      created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
      last_accessed TIMESTAMP DEFAULT CURRENT_TIMESTAMP
    );""")
    c.execute("""CREATE TABLE IF NOT EXISTS recent_interactions(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      session_id TEXT NOT NULL,
      user_id TEXT NOT NULL,
      user_input TEXT NOT NULL,
      ai_response TEXT,
      intent_type TEXT,
      sentiment TEXT,
      timestamp TIMESTAMP DEFAULT CURRENT_TIMESTAMP
    );""")
    c.execute("""CREATE TABLE IF NOT EXISTS usage_stats(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      user_id TEXT NOT NULL,
      interaction_count INTEGER DEFAULT 0,
      knowledge_items INTEGER DEFAULT 0,
      memory_items INTEGER DEFAULT 0,
      last_active TIMESTAMP DEFAULT CURRENT_TIMESTAMP
    );""")
    # أعمدة إضافية (idempotent)
    addcol('user_long_term_memory','embedding','TEXT')
    addcol('knowledge_base','embedding','TEXT')
    addcol('user_long_term_memory','personal_level','INTEGER DEFAULT 1')
    addcol('user_long_term_memory','is_active','BOOLEAN DEFAULT 1')
    con.commit(); con.close()
print("[✓] مهاجرة/تهيئة القاعدة تمت")
