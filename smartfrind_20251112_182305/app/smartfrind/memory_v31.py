# -*- coding: utf-8 -*-
import os, time, json, sqlite3, hashlib, threading
from typing import List, Optional, Dict, Any

DB_PATH = os.getenv("MEMORY_DB", "/opt/smartfrind/data/memory.sqlite")
JOURNAL = os.getenv("MEMORY_JOURNAL_MODE", "WAL")

_SQL_INIT = r"""
PRAGMA journal_mode={journal};
PRAGMA synchronous=NORMAL;
PRAGMA temp_store=MEMORY;
PRAGMA foreign_keys=ON;

CREATE TABLE IF NOT EXISTS user_memories(
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  user_id TEXT NOT NULL,
  memory_type TEXT NOT NULL,
  content TEXT NOT NULL,
  timestamp INTEGER NOT NULL,
  importance INTEGER DEFAULT 0,
  access_count INTEGER DEFAULT 0,
  last_accessed INTEGER,
  tags TEXT,
  embedding_hash TEXT,
  hash TEXT
);

CREATE INDEX IF NOT EXISTS idx_user_memories       ON user_memories(user_id);
CREATE INDEX IF NOT EXISTS idx_mem_user_type       ON user_memories(user_id, memory_type);
CREATE INDEX IF NOT EXISTS idx_memory_importance   ON user_memories(importance);
CREATE INDEX IF NOT EXISTS idx_memory_access       ON user_memories(last_accessed);
CREATE INDEX IF NOT EXISTS idx_mem_hash            ON user_memories(hash);

-- FTS5 للفهرسة النصية
CREATE VIRTUAL TABLE IF NOT EXISTS user_memories_fts
USING fts5(content, tags, user_id, memory_type, content='user_memories', content_rowid='id');

-- Triggers مزامنة FTS5
CREATE TRIGGER IF NOT EXISTS um_ai AFTER INSERT ON user_memories BEGIN
  INSERT INTO user_memories_fts(rowid, content, tags, user_id, memory_type)
  VALUES (new.id, new.content, COALESCE(new.tags,''), new.user_id, new.memory_type);
END;

CREATE TRIGGER IF NOT EXISTS um_ad AFTER DELETE ON user_memories BEGIN
  INSERT INTO user_memories_fts(user_memories_fts, rowid, content)
  VALUES ('delete', old.id, '');
END;

CREATE TRIGGER IF NOT EXISTS um_au AFTER UPDATE ON user_memories BEGIN
  INSERT INTO user_memories_fts(user_memories_fts, rowid, content, tags, user_id, memory_type)
  VALUES ('delete', old.id, '');
  INSERT INTO user_memories_fts(rowid, content, tags, user_id, memory_type)
  VALUES (new.id, new.content, COALESCE(new.tags,''), new.user_id, new.memory_type);
END;
"""

class MemoryStore:
    def __init__(self, path: str):
        self.path = path
        self._lock = threading.RLock()
        self._conn = self._connect()
        self._init()

    def _connect(self):
        conn = sqlite3.connect(self.path, check_same_thread=False, timeout=10)
        conn.row_factory = sqlite3.Row
        return conn

    def _init(self):
        with self._lock, self._conn as cx:
            sql = _SQL_INIT.format(journal=JOURNAL)
            for stmt in sql.split(";\n"):
                s = stmt.strip()
                if s:
                    cx.execute(s)

    @staticmethod
    def _now() -> int:
        return int(time.time())

    @staticmethod
    def _to_json_tags(tags: Optional[List[str]]) -> str:
        if not tags: return "[]"
        return json.dumps(tags, ensure_ascii=False, separators=(",",":"))

    @staticmethod
    def _hash(user_id: str, memory_type: str, content: str) -> str:
        h = hashlib.sha256()
        h.update((user_id + "\x1f" + memory_type + "\x1f" + content).encode("utf-8"))
        return h.hexdigest()

    def write(self, user_id: str, memory_type: str, content: str,
              importance: int = 0, tags: Optional[List[str]] = None) -> Dict[str, Any]:
        ts = self._now()
        h = self._hash(user_id, memory_type, content)
        tags_json = self._to_json_tags(tags)
        with self._lock, self._conn as cx:
            cx.execute("""
                INSERT INTO user_memories(user_id, memory_type, content, timestamp,
                    importance, access_count, last_accessed, tags, embedding_hash, hash)
                VALUES (?,?,?,?,?,?,?, ?, ?, ?)
            """, (user_id, memory_type, content, ts, importance, 0, ts, tags_json, "0", h))
            rid = cx.execute("SELECT last_insert_rowid()").fetchone()[0]
        return {"id": rid, "hash": h, "timestamp": ts}

    def get_user_stats(self, user_id: str) -> Dict[str, Any]:
        with self._lock, self._conn as cx:
            row = cx.execute("SELECT COUNT(*) AS c FROM user_memories WHERE user_id=?", (user_id,)).fetchone()
            return {"user_id": user_id, "total": row["c"] if row else 0}

    def search(self, user_id: str, q: Optional[str], limit: int = 20) -> List[Dict[str, Any]]:
        with self._lock, self._conn as cx:
            if q:
                # FTS5 match
                rows = cx.execute("""
                    SELECT m.*
                    FROM user_memories_fts f
                    JOIN user_memories m ON m.id = f.rowid
                    WHERE f.user_id=? AND user_memories_fts MATCH ?
                    ORDER BY m.last_accessed DESC
                    LIMIT ?
                """, (user_id, q, limit)).fetchall()
            else:
                rows = cx.execute("""
                    SELECT * FROM user_memories
                    WHERE user_id=?
                    ORDER BY last_accessed DESC
                    LIMIT ?
                """, (user_id, limit)).fetchall()
            # تحديث access_count/last_accessed
            now = self._now()
            ids = [r["id"] for r in rows]
            if ids:
                qmarks = ",".join(["?"]*len(ids))
                cx.execute(f"UPDATE user_memories SET access_count=access_count+1,last_accessed=? WHERE id IN ({qmarks})", (now, *ids))
        return [dict(r) for r in rows]

    def reindex(self):
        with self._lock, self._conn as cx:
            cx.execute("INSERT INTO user_memories_fts(user_memories_fts) VALUES ('rebuild')")

store = MemoryStore(DB_PATH)
