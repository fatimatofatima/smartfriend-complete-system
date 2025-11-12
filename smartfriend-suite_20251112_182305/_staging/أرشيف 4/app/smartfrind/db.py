import os
from sqlalchemy import create_engine, text
from sqlalchemy.orm import sessionmaker, declarative_base
DB_URL = os.getenv("DB_URL", "sqlite:////opt/smartfrind/data/app.db")
connect_args = {"check_same_thread": False} if DB_URL.startswith("sqlite") else {}
engine = create_engine(DB_URL, future=True, pool_pre_ping=True, connect_args=connect_args)
SessionLocal = sessionmaker(bind=engine, autoflush=False, autocommit=False, future=True)
Base = declarative_base()
def get_session(): return SessionLocal()
def ensure_fts5():
    if DB_URL.startswith("sqlite"):
        with engine.connect() as conn:
            conn.execute(text("CREATE VIRTUAL TABLE IF NOT EXISTS kb_fts USING fts5(title, text, category, tags, content='knowledge_base', content_rowid='id', tokenize='unicode61');"))
