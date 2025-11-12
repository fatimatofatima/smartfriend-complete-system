import os, sqlite3, logging
from typing import Any, Dict
from datetime import datetime
from .logging_conf import setup_logging

setup_logging()
log = logging.getLogger("smartfrind.core")

class SmartConfig:
    def __init__(self):
        self.db_url = os.getenv("DB_URL", "sqlite:////opt/smartfrind/data/app.db")
        # تحويل DB_URL = sqlite:////… لمسار فعلي
        if self.db_url.startswith("sqlite:///"):
            self.db_path = self.db_url.replace("sqlite:///", "")
        elif self.db_url.startswith("sqlite://"):
            self.db_path = self.db_url.replace("sqlite://", "")
        else:
            # fallback SQLite file
            self.db_path = "/opt/smartfrind/data/app.db"
        self.host = os.getenv("APP_HOST", "0.0.0.0")
        self.port = int(os.getenv("APP_PORT", "8000"))
        self.token = os.getenv("TELEGRAM_BOT_TOKEN", "")

config = SmartConfig()

def db_connect():
    os.makedirs(os.path.dirname(config.db_path), exist_ok=True)
    con = sqlite3.connect(config.db_path)
    con.row_factory = sqlite3.Row
    return con

def setup_database():
    con = db_connect()
    con.executescript("""
    PRAGMA journal_mode=WAL;
    CREATE TABLE IF NOT EXISTS users(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      telegram_id TEXT UNIQUE,
      username TEXT,
      first_name TEXT,
      created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
    );
    CREATE TABLE IF NOT EXISTS conversations(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      user_id INTEGER,
      message TEXT,
      response TEXT,
      intent TEXT,
      confidence REAL,
      created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
    );
    CREATE TABLE IF NOT EXISTS knowledge(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      topic TEXT, content TEXT, tags TEXT,
      importance INTEGER DEFAULT 1,
      created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
    );
    """)
    con.commit(); con.close()
    log.info("DB ready at %s", config.db_path)

def get_or_create_user(telegram_id: str, username: str, first_name: str) -> int:
    con = db_connect()
    cur = con.execute("SELECT id FROM users WHERE telegram_id=?", (str(telegram_id),))
    row = cur.fetchone()
    if row: uid = row["id"]
    else:
        con.execute("INSERT INTO users(telegram_id,username,first_name) VALUES(?,?,?)",
                    (str(telegram_id), username, first_name))
        con.commit()
        uid = con.execute("SELECT id FROM users WHERE telegram_id=?", (str(telegram_id),)).fetchone()["id"]
    con.close()
    return uid
