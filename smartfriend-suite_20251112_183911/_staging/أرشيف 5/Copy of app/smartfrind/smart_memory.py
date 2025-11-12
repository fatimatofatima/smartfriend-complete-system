import sqlite3
import numpy as np
from datetime import datetime

class SmartMemory:
    def __init__(self, db_path="/var/lib/smartfrind/memory.db"):
        self.db_path = db_path
        self._init_memory()
    
    def _init_memory(self):
        conn = sqlite3.connect(self.db_path)
        c = conn.cursor()
        c.execute("""
            CREATE TABLE IF NOT EXISTS memory (
                id INTEGER PRIMARY KEY,
                content TEXT,
                embedding BLOB,
                category TEXT,
                created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
            )
        """)
        conn.commit()
        conn.close()
    
    def store_memory(self, content: str, category: str = "general"):
        """تخزين ذاكرة جديدة"""
        conn = sqlite3.connect(self.db_path)
        c = conn.cursor()
        c.execute("INSERT INTO memory (content, category) VALUES (?, ?)", 
                 (content, category))
        conn.commit()
        conn.close()
        return True

    def recall_memory(self, query: str, limit: int = 5):
        """استرجاع الذكريات المرتبطة"""
        conn = sqlite3.connect(self.db_path)
        c = conn.cursor()
        c.execute("""
            SELECT content, category FROM memory 
            WHERE content LIKE ? OR category LIKE ?
            ORDER BY created_at DESC LIMIT ?
        """, (f"%{query}%", f"%{query}%", limit))
        results = c.fetchall()
        conn.close()
        return results
