# -*- coding: utf-8 -*-
import sqlite3, json
from datetime import datetime, timedelta
from typing import List, Dict, Any, Optional

DEFAULT_TZ = "Asia/Kuwait"

DDL = r"""
PRAGMA foreign_keys=ON;

CREATE TABLE IF NOT EXISTS episodic_events(
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  user_id TEXT,
  ts_utc TEXT NOT NULL,
  ts_local TEXT NOT NULL,
  day_local TEXT NOT NULL,
  tz TEXT NOT NULL,
  kind TEXT NOT NULL,
  text TEXT NOT NULL,
  meta_json TEXT,
  importance REAL DEFAULT 0.5
);

CREATE INDEX IF NOT EXISTS idx_epi_day ON episodic_events(day_local);
CREATE INDEX IF NOT EXISTS idx_epi_kind ON episodic_events(kind);
CREATE INDEX IF NOT EXISTS idx_epi_user ON episodic_events(user_id);

CREATE VIRTUAL TABLE IF NOT EXISTS episodic_fts USING fts5(
  text, kind, meta_json, content='episodic_events', content_rowid='id',
  tokenize='unicode61'
);

CREATE TRIGGER IF NOT EXISTS epi_ai AFTER INSERT ON episodic_events BEGIN
  INSERT INTO episodic_fts(rowid,text,kind,meta_json)
  VALUES (new.id, new.text, new.kind, COALESCE(new.meta_json,''));
END;

CREATE TRIGGER IF NOT EXISTS epi_au AFTER UPDATE ON episodic_events BEGIN
  INSERT INTO episodic_fts(episodic_fts,rowid,text,kind,meta_json)
  VALUES('delete', old.id, old.text, old.kind, COALESCE(old.meta_json,''));
  INSERT INTO episodic_fts(rowid,text,kind,meta_json)
  VALUES (new.id, new.text, new.kind, COALESCE(new.meta_json,''));
END;

CREATE TRIGGER IF NOT EXISTS epi_ad AFTER DELETE ON episodic_events BEGIN
  INSERT INTO episodic_fts(episodic_fts,rowid,text,kind,meta_json)
  VALUES('delete', old.id, old.text, old.kind, COALESCE(old.meta_json,''));
END;

CREATE TABLE IF NOT EXISTS daily_rollups(
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  user_id TEXT,
  day_local TEXT NOT NULL,
  tz TEXT NOT NULL,
  rollup_text TEXT NOT NULL,
  metrics_json TEXT,
  created_at TEXT DEFAULT (datetime('now'))
);

CREATE UNIQUE INDEX IF NOT EXISTS idx_rollup_unique
ON daily_rollups(user_id, day_local);
"""

class PersistentMemory:
    def __init__(self, db_path: str, tz: str = DEFAULT_TZ):
        self.db_path = db_path
        self.tz = tz
        self._init_db()

    def _con(self):
        con = sqlite3.connect(self.db_path)
        con.row_factory = sqlite3.Row
        return con

    def _init_db(self):
        con = self._con()
        con.executescript(DDL)
        con.commit(); con.close()

    def _now_utc(self) -> str:
        return datetime.utcnow().strftime("%Y-%m-%d %H:%M:%S")

    def _now_local(self) -> str:
        local = datetime.utcnow() + timedelta(hours=3)  # Kuwait ~ UTC+3
        return local.strftime("%Y-%m-%d %H:%M:%S")

    def _day_local(self, ts_local: str) -> str:
        return ts_local.split(" ")[0]  # YYYY-MM-DD

    def remember_event(self, user_id: str, kind: str, text: str,
                       importance: float = 0.5, meta: Optional[Dict]=None):
        ts_utc = self._now_utc()
        ts_local = self._now_local()
        day = self._day_local(ts_local)
        meta_json = json.dumps(meta or {}, ensure_ascii=False)

        con = self._con()
        try:
            con.execute("""INSERT INTO episodic_events
              (user_id, ts_utc, ts_local, day_local, tz, kind, text, meta_json, importance)
              VALUES(?,?,?,?,?,?,?,?,?)""",
              (user_id, ts_utc, ts_local, day, self.tz, kind, text, meta_json, float(importance)))
            con.commit()
        finally:
            con.close()

    def recall_recent(self, user_id: str, limit: int = 20) -> List[Dict[str,Any]]:
        con = self._con()
        try:
            rows = con.execute("""SELECT * FROM episodic_events
                                  WHERE user_id=? ORDER BY id DESC LIMIT ?""",
                               (user_id, int(limit))).fetchall()
            return [dict(r) for r in rows]
        finally:
            con.close()

    def recall_day(self, user_id: str, day_local: str) -> List[Dict[str,Any]]:
        con = self._con()
        try:
            rows = con.execute("""SELECT * FROM episodic_events
                                  WHERE user_id=? AND day_local=?
                                  ORDER BY ts_local ASC""",
                               (user_id, day_local)).fetchall()
            return [dict(r) for r in rows]
        finally:
            con.close()

    def recall_range(self, user_id: str, start_day: str, end_day: str) -> List[Dict[str,Any]]:
        con = self._con()
        try:
            rows = con.execute("""SELECT * FROM episodic_events
                                  WHERE user_id=? AND day_local BETWEEN ? AND ?
                                  ORDER BY ts_local ASC""",
                               (user_id, start_day, end_day)).fetchall()
            return [dict(r) for r in rows]
        finally:
            con.close()

    def search_text(self, user_id: str, q: str, limit: int = 25) -> List[Dict[str,Any]]:
        con = self._con()
        try:
            rows = con.execute("""SELECT e.* FROM episodic_fts f
                                  JOIN episodic_events e ON e.id = f.rowid
                                  WHERE e.user_id=? AND episodic_fts MATCH ?
                                  ORDER BY rank LIMIT ?""",
                               (user_id, q, int(limit))).fetchall()
            return [dict(r) for r in rows]
        finally:
            con.close()

    def has_rollup(self, user_id: str, day_local: str) -> bool:
        con = self._con()
        try:
            r = con.execute("""SELECT 1 FROM daily_rollups
                               WHERE user_id=? AND day_local=?""",
                            (user_id, day_local)).fetchone()
            return bool(r)
        finally:
            con.close()

    def write_rollup(self, user_id: str, day_local: str,
                     rollup_text: str, metrics: Optional[Dict]=None):
        con = self._con()
        try:
            con.execute("""INSERT OR REPLACE INTO daily_rollups
                           (user_id, day_local, tz, rollup_text, metrics_json)
                           VALUES(?,?,?,?,?)""",
                        (user_id, day_local, self.tz, rollup_text,
                         json.dumps(metrics or {}, ensure_ascii=False)))
            con.commit()
        finally:
            con.close()
