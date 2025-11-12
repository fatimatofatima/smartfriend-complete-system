# -*- coding: utf-8 -*-
import os, time, json, sqlite3, threading
from typing import List, Dict, Any, Optional
from .memory_v31 import DB_PATH, store

_SQL_EXTRA = r"""
CREATE TABLE IF NOT EXISTS interactions(
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  user_id TEXT NOT NULL,
  ts INTEGER NOT NULL,
  prompt TEXT NOT NULL,
  answer TEXT NOT NULL,
  used_ids TEXT,            -- JSON list of memory ids
  tags TEXT,                -- JSON list (merged)
  quality INTEGER DEFAULT 0 -- -1/0/1 (dislike/neutral/like)
);

CREATE TABLE IF NOT EXISTS feedback(
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  interaction_id INTEGER NOT NULL,
  score INTEGER NOT NULL,   -- -1/0/1
  note TEXT,
  ts INTEGER NOT NULL,
  FOREIGN KEY(interaction_id) REFERENCES interactions(id)
);
"""

class _DB:
    def __init__(self, path: str):
        self.path = path
        self._lock = threading.RLock()
        self._conn = sqlite3.connect(self.path, check_same_thread=False, timeout=10)
        self._conn.row_factory = sqlite3.Row
        self._init()
    def _init(self):
        with self._lock, self._conn as cx:
            for stmt in _SQL_EXTRA.split(";\n"):
                s = stmt.strip()
                if s: cx.execute(s)
    @staticmethod
    def _now() -> int: return int(time.time())

    def record_interaction(self, user_id: str, prompt: str, answer: str,
                           used_mems: List[Dict[str,Any]]) -> int:
        used_ids = [int(m["id"]) for m in used_mems if "id" in m]
        # دمج الوسوم
        merged_tags: List[str] = []
        for m in used_mems:
            try:
                t = json.loads(m.get("tags") or "[]")
                if isinstance(t, list): merged_tags += t
            except Exception: pass
        # unique
        merged_tags = sorted(set(merged_tags))
        with self._lock, self._conn as cx:
            cx.execute("""INSERT INTO interactions(user_id,ts,prompt,answer,used_ids,tags)
                          VALUES(?,?,?,?,?,?)""",
                       (user_id, self._now(), prompt, answer,
                        json.dumps(used_ids, ensure_ascii=False),
                        json.dumps(merged_tags, ensure_ascii=False)))
            rid = cx.execute("SELECT last_insert_rowid()").fetchone()[0]
        return int(rid)

    def set_feedback(self, interaction_id: int, score: int, note: Optional[str]):
        if score not in (-1,0,1):
            raise ValueError("score must be -1/0/1")
        with self._lock, self._conn as cx:
            cx.execute("""INSERT INTO feedback(interaction_id,score,note,ts)
                          VALUES(?,?,?,?)""",
                       (interaction_id, score, note or "", self._now()))
            cx.execute("UPDATE interactions SET quality=? WHERE id=?", (score, interaction_id))

    def summarize_recent(self, user_id: str, days: int = 1) -> Dict[str,Any]:
        since = self._now() - days*86400
        with self._lock, self._conn as cx:
            # نشاط الذاكرة
            mem_rows = cx.execute("""
              SELECT id, content, tags, importance, timestamp
              FROM user_memories WHERE user_id=? AND timestamp>=?
              ORDER BY timestamp DESC
            """, (user_id, since)).fetchall()

            # تكرارات الوسوم
            tag_freq: Dict[str,int] = {}
            for r in mem_rows:
                try:
                    t = json.loads(r["tags"] or "[]")
                    if isinstance(t, list):
                        for tag in t: tag_freq[tag]=tag_freq.get(tag,0)+1
                except Exception: pass

            # التفاعلات
            ia_rows = cx.execute("""
              SELECT id, prompt, answer, quality, ts
              FROM interactions WHERE user_id=? AND ts>=?
              ORDER BY ts DESC
            """, (user_id, since)).fetchall()

        total_mem = len(mem_rows)
        total_ia  = len(ia_rows)
        pos = sum(1 for x in ia_rows if (x["quality"] or 0) > 0)
        neg = sum(1 for x in ia_rows if (x["quality"] or 0) < 0)

        # نص ملخّص (استخلاص الكيف من الكم)
        top_tags = ", ".join([f"{k}×{v}" for k,v in sorted(tag_freq.items(), key=lambda kv:-kv[1])[:10]]) or "—"
        bullets = []
        bullets.append(f"إجمالي الذواكر: {total_mem}, التفاعلات: {total_ia}, تقييمات إيجابية: {pos}, سلبية: {neg}.")
        bullets.append(f"أكثر الوسوم تكرارًا: {top_tags}.")
        bullets.append("ملاحظة تشغيلية: الاستمرار بعامل واحد وWAL لتجنّب قفل SQLite تحت الحمل.")

        summary = "ملخّص يومي:\n- " + "\n- ".join(bullets)
        # تخزين كـ insight
        rid = store.write(user_id, "insight", summary, importance=2, tags=["daily","summary"])["id"]
        return {"summary_id": rid, "mem_count": total_mem, "ia_count": total_ia, "tags": tag_freq}

    def user_metrics(self, user_id: str) -> Dict[str,Any]:
        with self._lock, self._conn as cx:
            m = cx.execute("SELECT COUNT(*) c FROM user_memories WHERE user_id=?", (user_id,)).fetchone()["c"]
            i = cx.execute("SELECT COUNT(*) c FROM interactions WHERE user_id=?", (user_id,)).fetchone()["c"]
            f = cx.execute("""SELECT SUM(score=1) pos, SUM(score=-1) neg FROM feedback
                              WHERE interaction_id IN (SELECT id FROM interactions WHERE user_id=?)""",
                           (user_id,)).fetchone()
        return {"user_id": user_id, "memories": m, "interactions": i,
                "likes": int(f["pos"] or 0), "dislikes": int(f["neg"] or 0)}

db = _DB(DB_PATH)
