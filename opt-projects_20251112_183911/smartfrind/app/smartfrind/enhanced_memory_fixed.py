# -*- coding: utf-8 -*-
import sqlite3, os, re, hashlib, json
from datetime import datetime, timedelta
from typing import Dict, Any, List, Optional

class EnhancedMemorySystem:
    def __init__(self, db_path: str = "/var/lib/smartfrind/smart_memory.db"):
        self.db_path = db_path
        os.makedirs(os.path.dirname(self.db_path), exist_ok=True)
        self._init_enhanced_db()
    
    def _con(self):
        """اتصال محسّن بـ SQLite مع إعدادات WAL"""
        con = sqlite3.connect(self.db_path, timeout=10, isolation_level=None)  # autocommit
        con.execute("PRAGMA journal_mode=WAL;")
        con.execute("PRAGMA synchronous=NORMAL;")
        con.execute("PRAGMA busy_timeout=10000;")
        con.execute("PRAGMA foreign_keys=ON;")
        return con
    
    def _init_enhanced_db(self):
        """تهيئة قاعدة البيانات المتقدمة"""
        con = self._con()
        c = con.cursor()
        
        # الجداول الأساسية
        c.execute("""
            CREATE TABLE IF NOT EXISTS knowledge_base(
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                raw_data TEXT NOT NULL,
                category TEXT NOT NULL,
                analysis_summary TEXT,
                confidence_score REAL DEFAULT 0.5,
                source_link TEXT,
                importance_score REAL DEFAULT 0.5,
                tags TEXT,
                date_learned TIMESTAMP DEFAULT CURRENT_TIMESTAMP
            )
        """)
        
        c.execute("""
            CREATE TABLE IF NOT EXISTS user_memory(
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                user_id TEXT NOT NULL,
                raw_text TEXT NOT NULL,
                summary TEXT,
                category TEXT NOT NULL,
                tags TEXT,
                importance INTEGER DEFAULT 1,
                personal_level INTEGER DEFAULT 1,
                is_active INTEGER DEFAULT 1,
                created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
                last_accessed TIMESTAMP DEFAULT CURRENT_TIMESTAMP
            )
        """)
        
        c.execute("""
            CREATE TABLE IF NOT EXISTS interactions(
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                session_id TEXT NOT NULL,
                user_id TEXT NOT NULL,
                user_input TEXT NOT NULL,
                ai_response TEXT,
                intent_type TEXT,
                sentiment TEXT,
                timestamp TIMESTAMP DEFAULT CURRENT_TIMESTAMP
            )
        """)
        
        con.close()
    
    def _extract_smart_tags(self, text: str) -> str:
        """استخراج تاجات ذكية"""
        words = re.findall(r'\b\w{3,}\b', text.lower())
        common_words = {'this', 'that', 'the', 'and', 'for', 'with', 'from', 'have', 'has', 'had'}
        arabic_common = {'هذا', 'ذلك', 'كان', 'يكون', 'مع', 'من', 'في', 'على'}
        
        filtered_words = [word for word in words if word not in common_words and word not in arabic_common]
        unique_words = list(set(filtered_words))[:8]
        return ','.join(unique_words)
    
    def _smart_classify(self, text: str) -> Dict[str, Any]:
        """تصنيف ذكي للنص"""
        categories = {
            "Broken_Toys": ["مشكلة", "خطأ", "عطل", "لا يعمل", "broken", "error", "fix"],
            "The_Rules": ["قاعدة", "تعليمات", "طريقة", "كيف", "rule", "instruction", "how"],
            "New_Gadgets": ["جديد", "أداة", "ميزة", "تحديث", "new", "tool", "feature"],
            "Past_Lessons": ["درس", "خبرة", "تعلمت", "ماضي", "lesson", "experience", "learned"],
            "To_Do_List": ["هدف", "مهمة", "عمل", "خطة", "goal", "task", "plan"]
        }
        
        text_lower = text.lower()
        scores = {}
        
        for category, keywords in categories.items():
            score = 0
            for keyword in keywords:
                if keyword in text_lower:
                    score += 2
            scores[category] = score
        
        best_category = max(scores, key=scores.get)
        confidence = min(1.0, scores[best_category] / 10.0)
        
        return {
            "category": best_category,
            "confidence": confidence,
            "tags": self._extract_smart_tags(text),
            "score": scores[best_category]
        }
    
    def store_enhanced_memory(self, user_id: str, text: str, ai_response: str = "", 
                             category: str = "auto", importance: int = 3) -> Dict[str, Any]:
        """تخزين ذاكرة محسنة"""
        # التصنيف التلقائي إذا لم يتم تحديد فئة
        if category == "auto":
            classification = self._smart_classify(text)
            category = classification["category"]
            tags = classification["tags"]
        else:
            tags = self._extract_smart_tags(text)
        
        con = self._con()
        c = con.cursor()
        
        try:
            c.execute("""
                INSERT INTO user_memory 
                (user_id, raw_text, summary, category, tags, importance)
                VALUES (?, ?, ?, ?, ?, ?)
            """, (user_id, text, ai_response, category, tags, importance))
            
            con.commit()
            memory_id = c.lastrowid
            
            return {
                "status": "success",
                "id": memory_id,
                "category": category,
                "tags": tags,
                "importance": importance,
                "message": "تم تخزين الذاكرة بنجاح"
            }
            
        except Exception as e:
            return {"status": "error", "message": str(e)}
        finally:
            con.close()
    
    def smart_recall(self, query: str = "", category: str = "", limit: int = 10) -> List[Dict[str, Any]]:
        """استرجاع ذكي"""
        con = self._con()
        c = con.cursor()
        
        try:
            if query:
                like_query = f"%{query}%"
                if category:
                    c.execute("""
                        SELECT raw_text, summary, category, tags, importance, created_at
                        FROM user_memory 
                        WHERE is_active=1 AND (raw_text LIKE ? OR summary LIKE ? OR tags LIKE ?) AND category = ?
                        ORDER BY importance DESC, created_at DESC 
                        LIMIT ?
                    """, (like_query, like_query, like_query, category, limit))
                else:
                    c.execute("""
                        SELECT raw_text, summary, category, tags, importance, created_at
                        FROM user_memory 
                        WHERE is_active=1 AND (raw_text LIKE ? OR summary LIKE ? OR tags LIKE ?)
                        ORDER BY importance DESC, created_at DESC 
                        LIMIT ?
                    """, (like_query, like_query, like_query, limit))
            else:
                if category:
                    c.execute("""
                        SELECT raw_text, summary, category, tags, importance, created_at
                        FROM user_memory 
                        WHERE is_active=1 AND category = ?
                        ORDER BY importance DESC, created_at DESC 
                        LIMIT ?
                    """, (category, limit))
                else:
                    c.execute("""
                        SELECT raw_text, summary, category, tags, importance, created_at
                        FROM user_memory 
                        WHERE is_active=1
                        ORDER BY importance DESC, created_at DESC 
                        LIMIT ?
                    """, (limit,))
            
            rows = c.fetchall()
            results = []
            
            for row in rows:
                results.append({
                    "input": row[0],
                    "response": row[1],
                    "category": row[2],
                    "tags": row[3],
                    "importance": row[4],
                    "timestamp": row[5]
                })
            
            return results
            
        finally:
            con.close()
    
    def get_enhanced_stats(self) -> Dict[str, Any]:
        """إحصائيات محسنة"""
        con = self._con()
        c = con.cursor()
        
        try:
            c.execute("SELECT COUNT(*) FROM user_memory WHERE is_active=1")
            memory_count = c.fetchone()[0]
            
            c.execute("SELECT COUNT(*) FROM knowledge_base")
            knowledge_count = c.fetchone()[0]
            
            c.execute("SELECT COUNT(*) FROM interactions")
            interactions_count = c.fetchone()[0]
            
            c.execute("SELECT COUNT(DISTINCT category) FROM user_memory WHERE is_active=1")
            categories_count = c.fetchone()[0]
            
            return {
                "total_memories": memory_count,
                "knowledge_items": knowledge_count,
                "total_interactions": interactions_count,
                "categories_count": categories_count,
                "status": "active"
            }
            
        finally:
            con.close()

# النسخة الأحادية
enhanced_memory = EnhancedMemorySystem()
