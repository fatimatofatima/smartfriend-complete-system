import os, sqlite3, re, unicodedata
from typing import List, Dict, Any

DEFAULT_DB = "/var/lib/smartfrind/smart_memory.db"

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
    # كلمات آمنة للـ MATCH
    tokens = re.findall(r"[\w]+", _norm(q))
    return " ".join(tokens)

class SimpleMemorySystem:
    def __init__(self, db_path: str = DEFAULT_DB) -> None:
        self.db_path = db_path
        self._ensure_schema()

    def _conn(self):
        os.makedirs(os.path.dirname(self.db_path), exist_ok=True)
        conn = sqlite3.connect(self.db_path, timeout=15, isolation_level=None)
        conn.row_factory = sqlite3.Row
        return conn

    def _ensure_schema(self) -> None:
        with self._conn() as c:
            c.execute("""
            CREATE TABLE IF NOT EXISTS ai_memory (
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              user_input TEXT NOT NULL,
              ai_response TEXT,
              category TEXT,
              importance INTEGER DEFAULT 1,
              created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
            )
            """)
            # contentless FTS for normalized text
            c.execute("""
            CREATE VIRTUAL TABLE IF NOT EXISTS ai_memory_fts
            USING fts5(norm_text, content='')
            """)

    def _fts_upsert(self, rowid: int, text: str) -> None:
        norm_text = _norm(text)
        with self._conn() as c:
            c.execute("DELETE FROM ai_memory_fts WHERE rowid=?", (rowid,))
            c.execute("INSERT INTO ai_memory_fts(rowid, norm_text) VALUES(?,?)",
                      (rowid, norm_text))

    def rebuild_fts(self) -> int:
        cnt = 0
        with self._conn() as c:
            c.execute("DELETE FROM ai_memory_fts")
            rows = c.execute("SELECT id, user_input, ai_response, category FROM ai_memory").fetchall()
            for r in rows:
                text = f"{r['user_input']} {r['ai_response'] or ''} {r['category'] or ''}"
                c.execute("INSERT INTO ai_memory_fts(rowid, norm_text) VALUES(?,?)",
                          (int(r["id"]), _norm(text)))
                cnt += 1
        return cnt

    def add_memory(self, user_input: str, ai_response: str = "",
                   category: str = "", importance: int = 1) -> int:
        with self._conn() as c:
            cur = c.execute("""
              INSERT INTO ai_memory(user_input, ai_response, category, importance)
              VALUES(?,?,?,?)
            """, (user_input, ai_response, category, int(importance)))
            mid = int(cur.lastrowid)
        self._fts_upsert(mid, f"{user_input} {ai_response} {category}")
        return mid

    def recall(self, limit: int = 50) -> List[Dict[str, Any]]:
        with self._conn() as c:
            rows = c.execute("""
              SELECT id, user_input, ai_response, category, importance, created_at
              FROM ai_memory ORDER BY id DESC LIMIT ?
            """, (int(limit),)).fetchall()
        return [dict(r) for r in rows]

    def search(self, q: str, limit: int = 50) -> List[Dict[str, Any]]:
        match_q = _fts_sanitize(q)
        if not match_q:
            return []
        with self._conn() as c:
            ids = c.execute("""
              SELECT rowid FROM ai_memory_fts WHERE ai_memory_fts MATCH ?
              ORDER BY rowid DESC LIMIT ?
            """, (match_q, int(limit))).fetchall()
            if not ids: return []
            id_list = tuple(int(r["rowid"]) for r in ids)
            placeholders = ",".join("?" for _ in id_list)
            rows = c.execute(f"""
              SELECT id, user_input, ai_response, category, importance, created_at
              FROM ai_memory WHERE id IN ({placeholders})
              ORDER BY id DESC
            """, id_list).fetchall()
        return [dict(r) for r in rows]

    def stats(self) -> Dict[str, Any]:
        with self._conn() as c:
            total, cat = c.execute(
                "SELECT COUNT(*), COUNT(DISTINCT category) FROM ai_memory"
            ).fetchone()
            return {"total_memories": total, "categories_count": cat, "status": "active"}

    def export_rows(self, limit: int = 1000, offset: int = 0):
        with self._conn() as c:
            rows = c.execute("""
              SELECT id, user_input, ai_response, category, importance, created_at
              FROM ai_memory ORDER BY id ASC LIMIT ? OFFSET ?
            """, (int(limit), int(offset))).fetchall()
        return [dict(r) for r in rows]

    def import_rows(self, items: List[Dict[str, Any]], max_items: int = 1000) -> int:
        if len(items) > max_items:
            raise ValueError("too_many_items")
        inserted = 0
        with self._conn() as c:
            for it in items:
                ui = str(it.get("user_input","")).strip()
                if not ui: continue
                ar = str(it.get("ai_response",""))
                cg = str(it.get("category",""))
                imp = int(it.get("importance",1))
                cur = c.execute("""
                  INSERT INTO ai_memory(user_input, ai_response, category, importance)
                  VALUES(?,?,?,?)
                """, (ui, ar, cg, imp))
                mid = int(cur.lastrowid)
                txt = f"{ui} {ar} {cg}"
                c.execute("INSERT INTO ai_memory_fts(rowid, norm_text) VALUES(?,?)",
                          (mid, _norm(txt)))
                inserted += 1
        return inserted

simple_memory = SimpleMemorySystem()
