import os,sqlite3,json
DB=os.getenv("SMARTFRIND_DB","/var/lib/smartfrind/smart_memory.db")
con=sqlite3.connect(DB); cur=con.cursor()
cur.executescript("""
PRAGMA journal_mode=WAL;
PRAGMA synchronous=NORMAL;

CREATE TABLE IF NOT EXISTS ai_memory(
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  user_id TEXT DEFAULT 'default',
  user_input TEXT NOT NULL,
  ai_response TEXT,
  category TEXT,
  importance INTEGER DEFAULT 1,
  created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
);

CREATE VIRTUAL TABLE IF NOT EXISTS ai_memory_fts
USING fts5(user_input, ai_response, category, content='ai_memory', content_rowid='id', tokenize='unicode61');

CREATE TRIGGER IF NOT EXISTS ai_memory_ai AFTER INSERT ON ai_memory BEGIN
  INSERT INTO ai_memory_fts(rowid,user_input,ai_response,category)
  VALUES (new.id, new.user_input, COALESCE(new.ai_response,''), COALESCE(new.category,''));
END;

CREATE TRIGGER IF NOT EXISTS ai_memory_ad AFTER DELETE ON ai_memory BEGIN
  INSERT INTO ai_memory_fts(ai_memory_fts,rowid,user_input,ai_response,category)
  VALUES('delete', old.id, old.user_input, COALESCE(old.ai_response,''), COALESCE(old.category,''));
END;

CREATE TRIGGER IF NOT EXISTS ai_memory_au AFTER UPDATE ON ai_memory BEGIN
  INSERT INTO ai_memory_fts(ai_memory_fts,rowid,user_input,ai_response,category)
  VALUES('delete', old.id, old.user_input, COALESCE(old.ai_response,''), COALESCE(old.category,''));
  INSERT INTO ai_memory_fts(rowid,user_input,ai_response,category)
  VALUES (new.id, new.user_input, COALESCE(new.ai_response,''), COALESCE(new.category,''));
END;
""")
con.commit()
print(json.dumps({"db":DB,"fts":"ok","wal":"ok"}))
