#!/usr/bin/env python3
"""
MemoryManager - نظام إدارة الذاكرة الذكي
"""
import sqlite3
import json
from datetime import datetime
from typing import List, Dict, Optional
import hashlib

class MemoryManager:
    def __init__(self, db_path: str):
        self.db_path = db_path
        self._init_db()
    
    def _init_db(self):
        """تهيئة قاعدة بيانات الذاكرة"""
        conn = sqlite3.connect(self.db_path)
        conn.executescript('''
            CREATE TABLE IF NOT EXISTS memories(
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                content TEXT NOT NULL,
                content_hash TEXT UNIQUE,
                category TEXT,
                importance REAL DEFAULT 1.0,
                accessed_count INTEGER DEFAULT 0,
                last_accessed TEXT,
                created_at TEXT NOT NULL,
                metadata TEXT
            );
            
            CREATE TABLE IF NOT EXISTS memory_vectors(
                memory_id INTEGER,
                vector_hash TEXT,
                vector_data TEXT,
                FOREIGN KEY(memory_id) REFERENCES memories(id)
            );
            
            CREATE TABLE IF NOT EXISTS conversations(
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                session_id TEXT,
                user_input TEXT,
                assistant_response TEXT,
                context TEXT,
                created_at TEXT NOT NULL
            );
        ''')
        conn.commit()
        conn.close()
    
    def add_memory(self, content: str, category: str = "general", 
                   importance: float = 1.0, metadata: Dict = None) -> bool:
        """إضافة ذاكرة جديدة"""
        content_hash = hashlib.sha256(content.encode()).hexdigest()
        
        conn = sqlite3.connect(self.db_path)
        try:
            conn.execute('''
                INSERT OR IGNORE INTO memories 
                (content, content_hash, category, importance, created_at, metadata)
                VALUES (?, ?, ?, ?, ?, ?)
            ''', (
                content,
                content_hash,
                category,
                importance,
                datetime.now().isoformat(),
                json.dumps(metadata or {})
            ))
            conn.commit()
            return True
        except sqlite3.IntegrityError:
            return False  # الذاكرة موجودة مسبقاً
        finally:
            conn.close()
    
    def get_memories(self, category: str = None, limit: int = 20) -> List[Dict]:
        """استرجاع الذكريات"""
        conn = sqlite3.connect(self.db_path)
        conn.row_factory = sqlite3.Row
        
        try:
            sql = "SELECT * FROM memories"
            params = []
            
            if category:
                sql += " WHERE category = ?"
                params.append(category)
            
            sql += " ORDER BY importance DESC, last_accessed DESC LIMIT ?"
            params.append(limit)
            
            results = conn.execute(sql, params).fetchall()
            return [dict(row) for row in results]
        finally:
            conn.close()
    
    def search_memories(self, query: str, limit: int = 10) -> List[Dict]:
        """بحث في الذكريات"""
        conn = sqlite3.connect(self.db_path)
        conn.row_factory = sqlite3.Row
        
        try:
            results = conn.execute('''
                SELECT * FROM memories 
                WHERE content LIKE ? 
                ORDER BY importance DESC, accessed_count DESC
                LIMIT ?
            ''', (f'%{query}%', limit)).fetchall()
            
            # تحديث عداد الوصول
            for row in results:
                conn.execute('''
                    UPDATE memories 
                    SET accessed_count = accessed_count + 1, last_accessed = ?
                    WHERE id = ?
                ''', (datetime.now().isoformat(), row['id']))
            
            conn.commit()
            return [dict(row) for row in results]
        finally:
            conn.close()
    
    def log_conversation(self, session_id: str, user_input: str, 
                        assistant_response: str, context: Dict = None):
        """تسجيل محادثة"""
        conn = sqlite3.connect(self.db_path)
        try:
            conn.execute('''
                INSERT INTO conversations 
                (session_id, user_input, assistant_response, context, created_at)
                VALUES (?, ?, ?, ?, ?)
            ''', (
                session_id,
                user_input,
                assistant_response,
                json.dumps(context or {}),
                datetime.now().isoformat()
            ))
            conn.commit()
        finally:
            conn.close()
    
    def get_conversation_history(self, session_id: str, limit: int = 10) -> List[Dict]:
        """استرجاع تاريخ المحادثات"""
        conn = sqlite3.connect(self.db_path)
        conn.row_factory = sqlite3.Row
        
        try:
            results = conn.execute('''
                SELECT * FROM conversations 
                WHERE session_id = ? 
                ORDER BY created_at DESC 
                LIMIT ?
            ''', (session_id, limit)).fetchall()
            return [dict(row) for row in results]
        finally:
            conn.close()
    
    def cleanup_old_memories(self, days_old: int = 30):
        """تنظيف الذكريات القديمة غير المهمة"""
        conn = sqlite3.connect(self.db_path)
        try:
            cutoff_date = (datetime.now() - timedelta(days=days_old)).isoformat()
            
            conn.execute('''
                DELETE FROM memories 
                WHERE importance < 0.3 
                AND last_accessed < ?
                AND created_at < ?
            ''', (cutoff_date, cutoff_date))
            
            conn.commit()
        finally:
            conn.close()

if __name__ == "__main__":
    mm = MemoryManager("/opt/smartfriend-suite/data/smartfriend_unified.db")
    
    # إضافة ذاكرة تجريبية
    mm.add_memory("المستخدم يفضل لغة Python للبرمجة", "preference", 0.8)
    mm.add_memory("الموضوعات التقنية تحظى باهتمام أكبر", "observation", 0.6)
    
    # استعراض الذكريات
    memories = mm.get_memories()
    print("🧠 الذكريات المخزنة:")
    for memory in memories:
        print(f"- {memory['content']} (أهمية: {memory['importance']})")
