# -*- coding: utf-8 -*-
import sqlite3, json, math, hashlib, struct, time
from typing import Any, Dict, List, Tuple

DDL = r"""
PRAGMA foreign_keys=ON;

CREATE TABLE IF NOT EXISTS knowledge_base(
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  raw_data TEXT,
  category TEXT,
  analysis_summary TEXT,
  confidence_score REAL,
  source_link TEXT,
  importance_score REAL,
  tags TEXT,
  embedding BLOB
);

CREATE TABLE IF NOT EXISTS user_long_term_memory(
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  user_id TEXT,
  raw_text TEXT,
  summary TEXT,
  category TEXT,
  tags TEXT,
  importance INTEGER,
  personal_level INTEGER,
  embedding BLOB,
  is_active INTEGER DEFAULT 1,
  last_accessed TEXT DEFAULT (datetime('now'))
);

CREATE TABLE IF NOT EXISTS semantic_index(
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  memory_id INTEGER,
  memory_type TEXT,      -- 'knowledge' | 'user_memory'
  embedding BLOB
);

CREATE TABLE IF NOT EXISTS recent_interactions(
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  session_id TEXT,
  user_id TEXT,
  user_input TEXT,
  ai_response TEXT,
  intent_type TEXT,
  sentiment TEXT,
  timestamp TEXT DEFAULT (datetime('now'))
);

CREATE TABLE IF NOT EXISTS usage_stats(
  user_id TEXT PRIMARY KEY,
  memory_items INTEGER DEFAULT 0,
  interaction_count INTEGER DEFAULT 0,
  last_active TEXT
);

-- FTS5 على قاعدة المعرفة + محفزات
CREATE VIRTUAL TABLE IF NOT EXISTS kb_fts USING fts5(
  title, text, category, tags,
  content='knowledge_base', content_rowid='id',
  tokenize='unicode61'
);

CREATE TRIGGER IF NOT EXISTS kb_ai AFTER INSERT ON knowledge_base BEGIN
  INSERT INTO kb_fts(rowid,title,text,category,tags)
  VALUES (new.id, COALESCE(new.category,''), COALESCE(new.raw_data,''),
          COALESCE(new.category,''), COALESCE(new.tags,''));
END;

CREATE TRIGGER IF NOT EXISTS kb_au AFTER UPDATE ON knowledge_base BEGIN
  INSERT INTO kb_fts(kb_fts,rowid,title,text,category,tags)
  VALUES('delete', old.id, old.category, old.raw_data, old.category, old.tags);
  INSERT INTO kb_fts(rowid,title,text,category,tags)
  VALUES (new.id, COALESCE(new.category,''), COALESCE(new.raw_data,''),
          COALESCE(new.category,''), COALESCE(new.tags,''));
END;

CREATE TRIGGER IF NOT EXISTS kb_ad AFTER DELETE ON knowledge_base BEGIN
  INSERT INTO kb_fts(kb_fts,rowid,title,text,category,tags)
  VALUES('delete', old.id, old.category, old.raw_data, old.category, old.tags);
END;
"""

class MemoryStore:
    def __init__(self, db_path: str):
        self.db_path = db_path
        self._init_db()

    def _con(self):
        con = sqlite3.connect(self.db_path)
        con.row_factory = sqlite3.Row
        return con

    def _init_db(self):
        con = self._con()
        con.executescript(DDL)
        con.commit(); con.close()

    # ---- Embedding utils (بسيطة محلياً) ----
    def text_to_embedding(self, text: str, dim: int = 128) -> List[float]:
        h = hashlib.sha256(text.encode('utf-8')).digest()
        # repeat bytes to fill dim
        vals = list(h) * ((dim + len(h) - 1)//len(h))
        return [(b/255.0) for b in vals[:dim]]

    def embedding_to_blob(self, emb: List[float]) -> bytes:
        return struct.pack(f"{len(emb)}f", *emb)

    def blob_to_embedding(self, blob: bytes) -> List[float]:
        n = len(blob)//4
        return list(struct.unpack(f"{n}f", blob))

    def cosine_similarity(self, a: List[float], b: List[float]) -> float:
        dot = sum(x*y for x,y in zip(a,b))
        na = math.sqrt(sum(x*x for x in a)) or 1.0
        nb = math.sqrt(sum(x*x for x in b)) or 1.0
        return dot/(na*nb)

    # ---- تخزين معرفة عامة ----
    def store_knowledge_item(self, raw_data: str, category: str,
                             analysis_summary: str, confidence_score: float,
                             source_link: str) -> int:
        importance = min(1.0, max(0.0, confidence_score))  # تبسيط
        tags = category
        emb = self.text_to_embedding(raw_data)
        emb_blob = self.embedding_to_blob(emb)

        con = self._con(); c = con.cursor()
        c.execute("""
          INSERT INTO knowledge_base
          (raw_data, category, analysis_summary, confidence_score, source_link,
           importance_score, tags, embedding)
          VALUES (?,?,?,?,?,?,?,?)
        """, (raw_data, category, analysis_summary, confidence_score,
              source_link, importance, tags, emb_blob))
        memory_id = c.lastrowid
        c.execute("INSERT INTO semantic_index (memory_id, memory_type, embedding) VALUES (?, 'knowledge', ?)",
                  (memory_id, emb_blob))
        con.commit(); con.close()
        return memory_id

    # ---- تخزين ذاكرة مستخدم ----
    def store_user_memory(self, user_id: str, text: str, category: str,
                          importance: int = 3, summary: str | None = None,
                          personal_level: int = 1) -> int:
        tags = category
        emb = self.text_to_embedding(text)
        emb_blob = self.embedding_to_blob(emb)

        con = self._con(); c = con.cursor()
        c.execute("""
          INSERT INTO user_long_term_memory
          (user_id, raw_text, summary, category, tags, importance, personal_level, embedding)
          VALUES (?, ?, ?, ?, ?, ?, ?, ?)
        """, (user_id, text, summary, category, tags, importance, personal_level, emb_blob))
        memory_id = c.lastrowid
        c.execute("INSERT INTO semantic_index (memory_id, memory_type, embedding) VALUES (?, 'user_memory', ?)",
                  (memory_id, emb_blob))
        c.execute("""
          INSERT OR REPLACE INTO usage_stats
          (user_id, memory_items, last_active)
          VALUES (?, COALESCE((SELECT memory_items FROM usage_stats WHERE user_id=?),0)+1, CURRENT_TIMESTAMP)
        """, (user_id, user_id))
        con.commit(); con.close()
        return memory_id

    # ---- بحث دلالي مبسط ----
    def semantic_search(self, query: str, memory_type: str, limit: int = 5,
                        threshold: float = 0.2) -> List[Dict[str,Any]]:
        q_emb = self.text_to_embedding(query)
        con = self._con(); c = con.cursor()
        c.execute("SELECT memory_id, embedding FROM semantic_index WHERE memory_type=?", (memory_type,))
        rows = c.fetchall()
        results: List[Dict[str,Any]] = []
        for r in rows:
            mid = r["memory_id"]; emb_blob = r["embedding"]
            sim = self.cosine_similarity(q_emb, self.blob_to_embedding(emb_blob))
            if sim >= threshold:
                if memory_type == "knowledge":
                    c.execute("SELECT raw_data, analysis_summary, category, importance_score FROM knowledge_base WHERE id=?", (mid,))
                    row = c.fetchone()
                    if row:
                        results.append({"type":"knowledge","id":mid,"data":row[0],"summary":row[1],
                                        "category":row[2],"importance":row[3],"similarity":sim})
                else:
                    c.execute("SELECT raw_text, summary, category, importance FROM user_long_term_memory WHERE id=?", (mid,))
                    row = c.fetchone()
                    if row:
                        results.append({"type":"personal","id":mid,"data":row[0],"summary":row[1],
                                        "category":row[2],"importance":row[3],"similarity":sim})
        con.close()
        results.sort(key=lambda x: x["similarity"], reverse=True)
        return results[:limit]

    # ---- سجل التفاعلات ----
    def log_interaction(self, session_id: str, user_id: str,
                        user_input: str, ai_response: str = "",
                        intent_type: str = "", sentiment: str = "") -> None:
        con = self._con(); c = con.cursor()
        c.execute("""
          INSERT INTO recent_interactions
          (session_id, user_id, user_input, ai_response, intent_type, sentiment)
          VALUES (?,?,?,?,?,?)
        """, (session_id, user_id, user_input, ai_response, intent_type, sentiment))
        c.execute("""
          INSERT OR REPLACE INTO usage_stats
          (user_id, interaction_count, last_active)
          VALUES (?, COALESCE((SELECT interaction_count FROM usage_stats WHERE user_id=?),0)+1, CURRENT_TIMESTAMP)
        """, (user_id, user_id))
        c.execute("""
          DELETE FROM recent_interactions
          WHERE id NOT IN (
            SELECT id FROM recent_interactions WHERE user_id=? ORDER BY timestamp DESC LIMIT 100
          )
        """, (user_id,))
        con.commit(); con.close()

    # ---- سياق ذكي مجمع ----
    def get_smart_context(self, user_id: str, current_query: str,
                          session_id: str, limit: int = 5) -> Dict[str,Any]:
        sem_k = self.semantic_search(current_query, "knowledge", limit=3)
        sem_p = self.semantic_search(current_query, "user_memory", limit=2)

        con = self._con(); c = con.cursor()
        c.execute("""
          SELECT raw_text, summary, category, importance, personal_level
          FROM user_long_term_memory
          WHERE user_id=? AND is_active=1
          ORDER BY importance DESC, personal_level DESC, last_accessed DESC
          LIMIT ?
        """, (user_id, limit))
        personal_top = [
            {"text":row[0], "summary":row[1], "category":row[2],
             "importance":row[3], "personal_level":row[4], "similarity":0.0, "type":"personal"}
            for row in c.fetchall()
        ]
        con.close()

        return {
            "semantic_knowledge": sem_k,
            "semantic_personal": sem_p,
            "personal_top": personal_top,
        }
