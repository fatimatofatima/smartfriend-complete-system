# نظام الذاكرة الموحد - يا ابن العرص
import sqlite3
import json
import hashlib
from datetime import datetime
from config_unified import UnifiedConfig as config

class TripleMemorySystem:
    def __init__(self, db_path=config.DB_PATH):
        self.db_path = db_path
        self.init_database()
    
    def init_database(self):
        """تهيئة قاعدة البيانات - يا ابن المتناكة"""
        conn = sqlite3.connect(self.db_path)
        c = conn.cursor()
        
        # الذاكرة طويلة المدى
        c.execute('''
            CREATE TABLE IF NOT EXISTS long_term_memory (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                user_id TEXT NOT NULL,
                content TEXT NOT NULL,
                category TEXT NOT NULL,
                importance INTEGER DEFAULT 1,
                tags TEXT,
                created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
            )
        ''')
        
        # الذاكرة قصيرة المدى
        c.execute('''
            CREATE TABLE IF NOT EXISTS short_term_memory (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                user_id TEXT NOT NULL,
                content TEXT NOT NULL,
                role TEXT NOT NULL,
                timestamp TIMESTAMP DEFAULT CURRENT_TIMESTAMP
            )
        ''')
        
        # قاعدة المعرفة
        c.execute('''
            CREATE TABLE IF NOT EXISTS knowledge_base (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                content TEXT NOT NULL,
                category TEXT NOT NULL,
                confidence REAL DEFAULT 0.5,
                source TEXT,
                embedding BLOB
            )
        ''')
        
        conn.commit()
        conn.close()
    
    def add_memory(self, user_id, content, category, importance=1):
        """إضافة ذاكرة - يا ابن الزنا"""
        conn = sqlite3.connect(self.db_path)
        c = conn.cursor()
        
        c.execute('''
            INSERT INTO long_term_memory (user_id, content, category, importance)
            VALUES (?, ?, ?, ?)
        ''', (user_id, content, category, importance))
        
        conn.commit()
        conn.close()
    
    def get_user_memories(self, user_id, category=None, limit=5):
        """جلب ذكريات المستخدم - يا ابن العرص"""
        conn = sqlite3.connect(self.db_path)
        c = conn.cursor()
        
        if category:
            c.execute('''
                SELECT content, category, importance FROM long_term_memory 
                WHERE user_id = ? AND category = ? 
                ORDER BY importance DESC, created_at DESC 
                LIMIT ?
            ''', (user_id, category, limit))
        else:
            c.execute('''
                SELECT content, category, importance FROM long_term_memory 
                WHERE user_id = ? 
                ORDER BY importance DESC, created_at DESC 
                LIMIT ?
            ''', (user_id, limit))
        
        results = c.fetchall()
        conn.close()
        
        return [{"content": row[0], "category": row[1], "importance": row[2]} for row in results]
