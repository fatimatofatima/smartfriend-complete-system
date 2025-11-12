#!/usr/bin/env python3
# -*- coding: utf-8 -*-
import sqlite3
import json
import re
from datetime import datetime, timedelta
from typing import Dict, List, Optional, Tuple
import hashlib

class AdvancedMemorySystem:
    def __init__(self, db_path: str = "/var/lib/smartfrind/smart_memory.db"):
        self.db_path = db_path
        self.init_advanced_db()
    
    def init_advanced_db(self):
        """تهيئة قاعدة البيانات المتقدمة"""
        conn = sqlite3.connect(self.db_path)
        c = conn.cursor()
        
        # الجدول الرئيسي للذاكرة
        c.execute('''
            CREATE TABLE IF NOT EXISTS advanced_memory (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                user_id TEXT NOT NULL,
                session_id TEXT,
                user_input TEXT NOT NULL,
                ai_response TEXT,
                category TEXT NOT NULL,
                subcategory TEXT,
                tags TEXT,
                sentiment_score REAL DEFAULT 0.0,
                importance INTEGER DEFAULT 1,
                confidence REAL DEFAULT 1.0,
                context_hash TEXT,
                is_learned BOOLEAN DEFAULT 0,
                learning_score REAL DEFAULT 0.0,
                created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
                updated_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
                access_count INTEGER DEFAULT 0
            )
        ''')
        
        # جدول العلاقات بين الذكريات
        c.execute('''
            CREATE TABLE IF NOT EXISTS memory_relations (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                memory_id1 INTEGER,
                memory_id2 INTEGER,
                relation_type TEXT,
                strength REAL DEFAULT 1.0,
                created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
                FOREIGN KEY (memory_id1) REFERENCES advanced_memory (id),
                FOREIGN KEY (memory_id2) REFERENCES advanced_memory (id)
            )
        ''')
        
        # جدول أنماط التعلم
        c.execute('''
            CREATE TABLE IF NOT EXISTS learning_patterns (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                pattern_type TEXT,
                pattern_data TEXT,
                confidence REAL DEFAULT 0.0,
                last_observed TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
                observation_count INTEGER DEFAULT 1
            )
        ''')
        
        conn.commit()
        conn.close()
    
    def analyze_text(self, text: str) -> Dict:
        """تحليل النص لتحديد الفئة والمشاعر"""
        text_lower = text.lower()
        
        # قواعد التصنيف
        categories = {
            "technical": ["كيف", "طريقة", "شرح", "يعمل", "مشكلة", "خطأ", "برمجة", "سيرفر"],
            "learning": ["تعلم", "أتعلم", "دورة", "كورس", "مادة", "دراسة"],
            "creative": ["فكرة", "مشروع", "تطوير", "جديد", "إبداع", "ابتكار"],
            "support": ["مساعدة", "مساعده", "دعم", "محتاج", "عاوز", "أريد"],
            "general": ["مرحبا", "اهلا", "شكرا", "سلام", "تحية"]
        }
        
        # تحليل المشاعر البسيط
        positive_words = ["ممتاز", "رائع", "شكرا", "جميل", "احسن", "أحسنت"]
        negative_words = ["مشكلة", "خطأ", "عطل", "سيء", "بطيء", "لا يعمل"]
        
        sentiment = 0.5  # محايد
        for word in positive_words:
            if word in text_lower:
                sentiment = min(1.0, sentiment + 0.2)
        
        for word in negative_words:
            if word in text_lower:
                sentiment = max(0.0, sentiment - 0.2)
        
        # تحديد الفئة
        category_scores = {}
        for category, keywords in categories.items():
            score = 0
            for keyword in keywords:
                if keyword in text_lower:
                    score += 1
            category_scores[category] = score
        
        best_category = max(category_scores, key=category_scores.get)
        
        # استخراج الكلمات المفتاحية
        words = re.findall(r'\b\w{3,}\b', text_lower)
        stop_words = {'this', 'that', 'the', 'and', 'for', 'with', 'في', 'على', 'من', 'هذا', 'ذلك'}
        keywords = [word for word in words if word not in stop_words][:5]
        
        return {
            "category": best_category,
            "sentiment": round(sentiment, 2),
            "keywords": keywords,
            "confidence": min(1.0, sum(category_scores.values()) / 10.0)
        }
    
    def store_advanced_memory(self, user_id: str, user_input: str, ai_response: str = "", context: Dict = None) -> Dict:
        """تخزين ذاكرة متقدمة مع تحليل تلقائي"""
        analysis = self.analyze_text(user_input)
        context_hash = hashlib.md5(f"{user_input}{ai_response}".encode()).hexdigest()
        
        conn = sqlite3.connect(self.db_path)
        c = conn.cursor()
        
        c.execute('''
            INSERT INTO advanced_memory 
            (user_id, user_input, ai_response, category, tags, sentiment_score, context_hash)
            VALUES (?, ?, ?, ?, ?, ?, ?)
        ''', (
            user_id,
            user_input,
            ai_response,
            analysis["category"],
            json.dumps(analysis["keywords"], ensure_ascii=False),
            analysis["sentiment"],
            context_hash
        ))
        
        memory_id = c.lastrowid
        conn.commit()
        conn.close()
        
        return {
            "id": memory_id,
            "analysis": analysis,
            "status": "stored_advanced"
        }
    
    def smart_recall(self, query: str = "", user_id: str = None, limit: int = 10) -> Dict:
        """استرجاع ذكي مع مراعاة السياق والعلاقات"""
        conn = sqlite3.connect(self.db_path)
        c = conn.cursor()
        
        # البحث الذكي
        if query:
            # بحث في النص والكلمات المفتاحية
            c.execute('''
                SELECT * FROM advanced_memory 
                WHERE user_input LIKE ? OR ai_response LIKE ? OR tags LIKE ?
                ORDER BY importance DESC, access_count DESC, created_at DESC
                LIMIT ?
            ''', (f'%{query}%', f'%{query}%', f'%{query}%', limit))
        else:
            # أحدث الذكريات
            c.execute('''
                SELECT * FROM advanced_memory 
                ORDER BY created_at DESC 
                LIMIT ?
            ''', (limit,))
        
        memories = []
        for row in c.fetchall():
            memories.append({
                "id": row[0],
                "user_id": row[1],
                "input": row[3],
                "response": row[4],
                "category": row[5],
                "tags": json.loads(row[7]) if row[7] else [],
                "sentiment": row[8],
                "importance": row[9],
                "created_at": row[15],
                "access_count": row[17]
            })
            
            # تحديث عداد الوصول
            c.execute('UPDATE advanced_memory SET access_count = access_count + 1 WHERE id = ?', (row[0],))
        
        conn.commit()
        conn.close()
        
        return {
            "query": query,
            "results": memories,
            "smart_analysis": {
                "total_found": len(memories),
                "categories": list(set(m['category'] for m in memories)),
                "average_sentiment": round(sum(m['sentiment'] for m in memories) / len(memories), 2) if memories else 0
            }
        }
    
    def get_insights(self) -> Dict:
        """الحصول على رؤى وتحليلات من الذاكرة"""
        conn = sqlite3.connect(self.db_path)
        c = conn.cursor()
        
        # إحصائيات عامة
        c.execute("SELECT COUNT(*) FROM advanced_memory")
        total_memories = c.fetchone()[0]
        
        c.execute("SELECT COUNT(DISTINCT category) FROM advanced_memory")
        category_count = c.fetchone()[0]
        
        c.execute("SELECT COUNT(DISTINCT user_id) FROM advanced_memory")
        user_count = c.fetchone()[0]
        
        # الفئات الأكثر شيوعاً
        c.execute('''
            SELECT category, COUNT(*) as count 
            FROM advanced_memory 
            GROUP BY category 
            ORDER BY count DESC 
            LIMIT 5
        ''')
        top_categories = [{"category": row[0], "count": row[1]} for row in c.fetchall()]
        
        # المشاعر العامة
        c.execute("SELECT AVG(sentiment_score) FROM advanced_memory")
        avg_sentiment = c.fetchone()[0] or 0.5
        
        conn.close()
        
        return {
            "total_memories": total_memories,
            "unique_users": user_count,
            "categories_count": category_count,
            "top_categories": top_categories,
            "average_sentiment": round(avg_sentiment, 2),
            "system_health": "excellent" if total_memories > 10 else "learning"
        }

# إنشاء نسخة عالمية
advanced_memory = AdvancedMemorySystem()
