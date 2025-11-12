# -*- coding: utf-8 -*-
import os, re, sqlite3, hashlib, time, json, math, logging
from datetime import datetime
from pathlib import Path

APP_ROOT = Path("/opt/smartfrind")
DB_PATH = Path(os.getenv("SF_DB", str(APP_ROOT / "data" / "smartfrind.db")))
LOG_DIR = Path("/var/log/smartfrind")
LOG_DIR.mkdir(parents=True, exist_ok=True)

logging.basicConfig(
    level=logging.INFO,
    format="%(asctime)s - %(levelname)s - %(message)s",
    handlers=[logging.FileHandler(LOG_DIR/"smartfrind.log"), logging.StreamHandler()]
)
log = logging.getLogger("SmartFrind")

def sha1(s:str)->str: return hashlib.sha1(s.encode("utf-8")).hexdigest()
def now_ts()->str: return datetime.now().strftime("%Y-%m-%d %H:%M:%S")

def connect():
    DB_PATH.parent.mkdir(parents=True, exist_ok=True)
    con = sqlite3.connect(str(DB_PATH))
    con.row_factory = sqlite3.Row
    con.executescript("""
    PRAGMA foreign_keys=ON;
    PRAGMA journal_mode=WAL;
    PRAGMA synchronous=NORMAL;
    PRAGMA cache_size=-64000;
    PRAGMA temp_store=MEMORY;
    """)
    return con

DDL = r"""
-- ====== V14: Conscious Memory ======
CREATE TABLE IF NOT EXISTS conscious_memory (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  user_id TEXT NOT NULL,
  session_id TEXT NOT NULL,
  memory_type TEXT NOT NULL,
  content TEXT NOT NULL,
  embedding BLOB,
  importance REAL DEFAULT 0.5,
  confidence REAL DEFAULT 0.5,
  sentiment REAL DEFAULT 0.0,
  urgency REAL DEFAULT 0.0,
  category TEXT,
  tags_json TEXT,
  entities_json TEXT,
  metadata_json TEXT,
  access_count INTEGER DEFAULT 0,
  created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
  last_accessed TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
  expires_at TIMESTAMP,
  is_active INTEGER DEFAULT 1
);
CREATE TABLE IF NOT EXISTS user_analytics (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  user_id TEXT NOT NULL,
  metric_name TEXT NOT NULL,
  metric_value REAL NOT NULL,
  period TEXT NOT NULL,
  recorded_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
  UNIQUE(user_id, metric_name, period)
);
CREATE TABLE IF NOT EXISTS conversation_contexts (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  user_id TEXT NOT NULL,
  session_id TEXT NOT NULL,
  context_json TEXT NOT NULL,
  turn_count INTEGER DEFAULT 0,
  created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
  last_updated TIMESTAMP DEFAULT CURRENT_TIMESTAMP
);
CREATE TABLE IF NOT EXISTS behavior_patterns (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  user_id TEXT NOT NULL,
  pattern_type TEXT NOT NULL,
  pattern_data TEXT NOT NULL,
  confidence REAL DEFAULT 0.5,
  first_observed TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
  last_observed TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
  observation_count INTEGER DEFAULT 1
);
CREATE VIRTUAL TABLE IF NOT EXISTS conscious_fts USING fts5(
  content, category, tags_json, content='conscious_memory', content_rowid='id', tokenize='unicode61'
);
CREATE TRIGGER IF NOT EXISTS conscious_ai AFTER INSERT ON conscious_memory BEGIN
  INSERT INTO conscious_fts(rowid, content, category, tags_json)
  VALUES (new.id, new.content, new.category, new.tags_json);
END;
CREATE TRIGGER IF NOT EXISTS conscious_ad AFTER DELETE ON conscious_memory BEGIN
  INSERT INTO conscious_fts(conscious_fts, rowid, content, category, tags_json)
  VALUES('delete', old.id, old.content, old.category, old.tags_json);
END;
CREATE TRIGGER IF NOT EXISTS conscious_au AFTER UPDATE ON conscious_memory BEGIN
  INSERT INTO conscious_fts(conscious_fts, rowid, content, category, tags_json)
  VALUES('delete', old.id, old.content, old.category, old.tags_json);
  INSERT INTO conscious_fts(rowid, content, category, tags_json)
  VALUES (new.id, new.content, new.category, new.tags_json);
END;

-- ====== V8: Knowledge/ETL/Vector ======
CREATE TABLE IF NOT EXISTS users (user_id TEXT PRIMARY KEY, handle TEXT, platform TEXT, created_at DATETIME DEFAULT CURRENT_TIMESTAMP);
CREATE TABLE IF NOT EXISTS interactions (id INTEGER PRIMARY KEY AUTOINCREMENT, session_id TEXT, user_id TEXT, user_input TEXT NOT NULL, ai_response TEXT, intent_type TEXT, latency_ms INTEGER, error_code TEXT, timestamp DATETIME DEFAULT CURRENT_TIMESTAMP);
CREATE TABLE IF NOT EXISTS knowledge_base (
  id INTEGER PRIMARY KEY AUTOINCREMENT, title TEXT, raw_data TEXT NOT NULL, category TEXT NOT NULL,
  analysis_summary TEXT, confidence_score REAL DEFAULT 0.5, importance_score REAL DEFAULT 0.5,
  source_link TEXT, tags TEXT, page_title TEXT, checksum TEXT UNIQUE, date_learned DATETIME DEFAULT CURRENT_TIMESTAMP, deleted_at DATETIME
);
CREATE VIRTUAL TABLE IF NOT EXISTS kb_fts USING fts5(
  title, text, category, tags, content='knowledge_base', content_rowid='id', tokenize='unicode61'
);
CREATE TRIGGER IF NOT EXISTS kb_ai AFTER INSERT ON knowledge_base BEGIN
  INSERT INTO kb_fts(rowid, title, text, category, tags)
  VALUES (new.id, COALESCE(new.title,''), COALESCE(new.raw_data,''), COALESCE(new.category,''), COALESCE(new.tags,''));
END;
CREATE TRIGGER IF NOT EXISTS kb_au AFTER UPDATE ON knowledge_base BEGIN
  INSERT INTO kb_fts(kb_fts, rowid, title, text, category, tags)
  VALUES('delete', old.id, old.raw_data, old.category, old.tags);
  INSERT INTO kb_fts(rowid, title, text, category, tags)
  VALUES (new.id, COALESCE(new.title,''), COALESCE(new.raw_data,''), COALESCE(new.category,''), COALESCE(new.tags,''));
END;

CREATE TABLE IF NOT EXISTS data_sources (source_id TEXT PRIMARY KEY, name TEXT NOT NULL, kind TEXT NOT NULL, dsn TEXT, auth_json TEXT, enabled INTEGER DEFAULT 1, created_at DATETIME DEFAULT CURRENT_TIMESTAMP);
CREATE TABLE IF NOT EXISTS staging_raw (batch_id TEXT, source_id TEXT, table_name TEXT, row_json TEXT NOT NULL, ingested_at DATETIME DEFAULT CURRENT_TIMESTAMP);
CREATE TABLE IF NOT EXISTS staging_clean (batch_id TEXT, source_id TEXT, table_name TEXT, row_json TEXT NOT NULL, cleaned_at DATETIME DEFAULT CURRENT_TIMESTAMP);
CREATE TABLE IF NOT EXISTS etl_runs (run_id TEXT PRIMARY KEY, source_id TEXT, table_name TEXT, batch_id TEXT, phase TEXT, rows_in INTEGER, rows_out INTEGER, errors INTEGER DEFAULT 0, metrics_json TEXT, started_at DATETIME DEFAULT CURRENT_TIMESTAMP, finished_at DATETIME);

CREATE TABLE IF NOT EXISTS vector_status (kb_id INTEGER PRIMARY KEY, provider TEXT NOT NULL, index_name TEXT NOT NULL, chunk_count INTEGER DEFAULT 0, indexed_at DATETIME DEFAULT CURRENT_TIMESTAMP);
CREATE TABLE IF NOT EXISTS faiss_map (id INTEGER PRIMARY KEY AUTOINCREMENT, index_name TEXT NOT NULL, kb_id INTEGER NOT NULL, chunk_no INTEGER NOT NULL, title TEXT, category TEXT, tags TEXT);

CREATE TABLE IF NOT EXISTS system_metrics(metric_name TEXT PRIMARY KEY, metric_value INTEGER DEFAULT 0, last_updated DATETIME DEFAULT CURRENT_TIMESTAMP);
CREATE TABLE IF NOT EXISTS executive_decisions(id INTEGER PRIMARY KEY AUTOINCREMENT, user_id TEXT, command TEXT NOT NULL, intent_classified TEXT, risk_assessment TEXT, decision_taken TEXT, reasoning TEXT, timestamp DATETIME DEFAULT CURRENT_TIMESTAMP);
CREATE TABLE IF NOT EXISTS authorization_log(id INTEGER PRIMARY KEY AUTOINCREMENT, user_id TEXT, action_type TEXT, authorized INTEGER, reason TEXT, timestamp DATETIME DEFAULT CURRENT_TIMESTAMP);
CREATE TABLE IF NOT EXISTS classification_cache(text_hash TEXT PRIMARY KEY, category TEXT NOT NULL, tags TEXT NOT NULL, created_at DATETIME DEFAULT CURRENT_TIMESTAMP);
CREATE TABLE IF NOT EXISTS query_cache(query_hash TEXT PRIMARY KEY, answer_json TEXT NOT NULL, context_count INTEGER DEFAULT 0, created_at DATETIME DEFAULT CURRENT_TIMESTAMP);
"""

def init_db():
    con = connect()
    con.executescript(DDL)
    con.commit()
    con.close()
    return True
