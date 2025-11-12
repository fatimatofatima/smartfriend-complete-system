#!/usr/bin/env python3
# -*- coding: utf-8 -*-
import os, sqlite3, re, unicodedata
from typing import List, Dict, Any

DB_PATH = os.getenv("SMARTFRIND_DB", "/var/lib/smartfrind/smart_memory.db")

_AR_MAP = str.maketrans({
    "أ":"ا","إ":"ا","آ":"ا","ى":"ي","ؤ":"و","ئ":"ي",
    "ة":"ه","ـ":"",
    "٠":"0","١":"1","٢":"2","٣":"3","٤":"4","٥":"5",
    "٦":"6","٧":"7","٨":"8","٩":"9"
})

def _norm(s: str) -> str:
    s = s or ""
    s = unicodedata.normalize("NFKD", s)
    s = "".join(ch for ch in s if unicodedata.category(ch) != "Mn")
    s = s.translate(_AR_MAP).lower()
    s = re.sub(r"\s+", " ", s).strip()
    return s

def _fts_sanitize(q: str) -> str:
    tokens = re.findall(r"[\w]+", _norm(q))
    return " ".join(tokens)

def _conn():
    os.makedirs(os.path.dirname(DB_PATH), exist_ok=True)
    conn = sqlite3.connect(DB_PATH)
    conn.row_factory = sqlite3.Row
    conn.execute("PRAGMA journal_mode=WAL;")
    conn.execute("PRAGMA synchronous=NORMAL;")
    return conn

def _init():
    with _conn() as c:
        x = c.cursor()
        x.execute("""CREATE TABLE IF NOT EXISTS ai_memory(
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          user_id TEXT DEFAULT 'default',
          user_input TEXT NOT NULL,
          ai_response TEXT,
          category TEXT,
          importance INTEGER DEFAULT 1,
          created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
        )""")
        x.execute("""CREATE VIRTUAL TABLE IF NOT EXISTS ai_memory_fts
          USING fts5(user_input, ai_response, category,
                     content='ai_memory', content_rowid='id',
                     tokenize='unicode61')""")
        x.executescript("""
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
        c.commit()

_init()

class AwareMemory:
    def learn(self, user_input: str, ai_response: str = "", category: str = "general",
              importance: int = 1, user_id: str = "default") -> int:
        with _conn() as c:
            cur = c.execute(
                "INSERT INTO ai_memory(user_id,user_input,ai_response,category,importance) VALUES(?,?,?,?,?)",
                (user_id, user_input, ai_response, category, int(importance))
            )
            c.commit()
            return int(cur.lastrowid)

    def learn_batch(self, items: List[Dict[str, Any]]) -> int:
        n = 0
        for it in items:
            self.learn(
                it.get("user_input",""), 
                it.get("ai_response",""), 
                it.get("category","general"),
                int(it.get("importance",1)), 
                it.get("user_id","default")
            )
            n += 1
        return n

    def recall(self, limit: int = 20):
        with _conn() as c:
            rows = c.execute(
                "SELECT id,user_input,ai_response,category,importance,created_at FROM ai_memory ORDER BY id DESC LIMIT ?",
                (int(limit),)
            ).fetchall()
            return [dict(r) for r in rows]

    def search(self, q: str, limit: int = 20):
        if not (q or "").strip(): 
            return self.recall(limit)
        s = _fts_sanitize(q)
        with _conn() as c:
            rows = c.execute(
                "SELECT m.id,m.user_input,m.ai_response,m.category,m.importance,m.created_at "
                "FROM ai_memory m JOIN ai_memory_fts f ON m.id=f.rowid WHERE f MATCH ? "
                "ORDER BY m.id DESC LIMIT ?", 
                (s, int(limit))
            ).fetchall()
            return [dict(r) for r in rows]

    def stats(self):
        with _conn() as c:
            t = c.execute("SELECT COUNT(*) FROM ai_memory").fetchone()[0]
            k = c.execute("SELECT COUNT(DISTINCT COALESCE(category,'')) FROM ai_memory").fetchone()[0]
            return {"total_memories": int(t), "categories_count": int(k), "status": "active"}

memory = AwareMemory()
