import os, sqlite3, re, unicodedata, threading
from typing import List, Dict, Any, Iterable

DEFAULT_DB = os.getenv("SMARTFRIND_DB", "/var/lib/smartfrind/smart_memory.db")

_AR_MAP = str.maketrans({
    "أ":"ا","إ":"ا","آ":"ا","ى":"ي","ؤ":"و","ئ":"ي","ة":"ه","ـ":"",
    "٠":"0","١":"1","٢":"2","٣":"3","٤":"4","٥":"5","٦":"6","٧":"7","٨":"8","٩":"9",
})

def _norm(s: str) -> str:
    s = s or ""
    s = unicodedata.normalize("NFKD", s)
    s = "".join(ch for ch in s if unicodedata.category(ch) != "Mn")
    s = s.translate(_AR_MAP).lower()
    s = re.sub(r"\s+", " ", s).strip()
    return s

def _fts_sanitize(q: str) -> str:
    # يسمح فقط بكلمات آمنة لـ MATCH
    toks = re.findall(r"[0-9A-Za-z_\u0621-\u064A]+", _norm(q))
    return " ".join(toks)

class SimpleMemorySystem:
    def __init__(self, db_path: str = DEFAULT_DB) -> None:
        self.db_path = db_path
        os.makedirs(os.path.dirname(self.db_path), exist_ok=True)
        self._lock = threading.RLock()
        self._init_db()

    def _connect(self):
        conn = sqlite3.connect(self.db_path, check_same_thread=False)
        conn.row_factory = sqlite3.Row
        return conn

    def _init_db(self):
        with self._connect() as c:
            c.executescript("""
            PRAGMA journal_mode=WAL;
            CREATE TABLE IF NOT EXISTS ai_memory (
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              user_input   TEXT NOT NULL,
              ai_response  TEXT,
              category     TEXT,
              importance   INTEGER DEFAULT 1,
              created_at   TIMESTAMP DEFAULT CURRENT_TIMESTAMP
            );
            """)
            # FTS5 اختياري مع مزامنة آلية
            try:
                c.executescript("""
                CREATE VIRTUAL TABLE IF NOT EXISTS ai_memory_fts
                  USING fts5(user_input, ai_response, category, content='ai_memory', content_rowid='id', tokenize='unicode61');
                CREATE TRIGGER IF NOT EXISTS ai_mem_ai AFTER INSERT ON ai_memory BEGIN
                  INSERT INTO ai_memory_fts(rowid,user_input,ai_response,category)
                  VALUES (new.id,new.user_input,new.ai_response,new.category);
                END;
                CREATE TRIGGER IF NOT EXISTS ai_mem_au AFTER UPDATE ON ai_memory BEGIN
                  INSERT INTO ai_memory_fts(ai_memory_fts,rowid,user_input,ai_response,category) VALUES('delete',old.id,old.user_input,old.ai_response,old.category);
                  INSERT INTO ai_memory_fts(rowid,user_input,ai_response,category) VALUES (new.id,new.user_input,new.ai_response,new.category);
                END;
                CREATE TRIGGER IF NOT EXISTS ai_mem_ad AFTER DELETE ON ai_memory BEGIN
                  INSERT INTO ai_memory_fts(ai_memory_fts,rowid,user_input,ai_response,category) VALUES('delete',old.id,old.user_input,old.ai_response,old.category);
                END;
                """)
            except sqlite3.OperationalError:
                # SQLite بدون FTS5
                pass

    # ---------- عمليات ----------
    def learn(self, user_input:str, ai_response:str="", category:str="general", importance:int=1) -> int:
        with self._lock, self._connect() as c:
            cur = c.execute("INSERT INTO ai_memory(user_input,ai_response,category,importance) VALUES(?,?,?,?)",
                            (user_input, ai_response, category, int(importance)))
            return int(cur.lastrowid)

    def learn_batch(self, items: Iterable[Dict[str,Any]]) -> int:
        inserted = 0
        with self._lock, self._connect() as c:
            for it in items:
                c.execute("INSERT INTO ai_memory(user_input,ai_response,category,importance) VALUES(?,?,?,?)",
                          (it.get("user_input",""), it.get("ai_response",""), it.get("category","general"), int(it.get("importance",1))))
                inserted += 1
        return inserted

    def recall(self, limit:int=20) -> List[Dict[str,Any]]:
        with self._connect() as c:
            rows = c.execute("SELECT * FROM ai_memory ORDER BY id DESC LIMIT ?", (int(limit),)).fetchall()
            return [dict(r) for r in rows]

    def search(self, q:str, limit:int=20) -> List[Dict[str,Any]]:
        q = q or ""
        with self._connect() as c:
            # جرّب FTS5 أولاً
            try:
                mq = _fts_sanitize(q)
                if mq:
                    rows = c.execute("""
                      SELECT m.* FROM ai_memory m
                      JOIN ai_memory_fts f ON f.rowid=m.id
                      WHERE ai_memory_fts MATCH ? 
                      ORDER BY m.id DESC LIMIT ?;
                    """, (mq, int(limit))).fetchall()
                    if rows:
                        return [dict(r) for r in rows]
            except sqlite3.OperationalError:
                pass
            # رجوع LIKE بسيط
            like = f"%{q}%"
            rows = c.execute("""
              SELECT * FROM ai_memory
              WHERE user_input LIKE ? OR ai_response LIKE ? OR category LIKE ?
              ORDER BY id DESC LIMIT ?;
            """, (like,like,like,int(limit))).fetchall()
            return [dict(r) for r in rows]

    def stats(self) -> Dict[str,int]:
        with self._connect() as c:
            tot = c.execute("SELECT COUNT(*) FROM ai_memory").fetchone()[0]
            cats = c.execute("SELECT COUNT(DISTINCT category) FROM ai_memory").fetchone()[0]
            return {"total_memories": int(tot), "categories_count": int(cats), "status": "active"}

simple_memory = SimpleMemorySystem()
