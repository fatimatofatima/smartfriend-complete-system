#!/usr/bin/env python3
# -*- coding: utf-8 -*-
import sqlite3, json, hashlib
from datetime import datetime
from typing import Dict, List, Any

class SmartFriendNeuralEngine:
    def __init__(self):
        self.existing_data_path = "/opt/smartfriend-suite/data/smartfriend_unified.db"
        self.neural_memory_path = "/opt/smartfriend-suite/data/neural_memory.db"
        self.setup_neural_memory()

    def setup_neural_memory(self):
        """إعداد الذاكرة العصبية"""
        conn = sqlite3.connect(self.neural_memory_path)
        conn.executescript('''
            CREATE TABLE IF NOT EXISTS neural_memory (
                id INTEGER PRIMARY KEY,
                memory_type TEXT,
                content TEXT,
                importance REAL,
                created_at TEXT,
                accessed_count INTEGER DEFAULT 0
            );
            CREATE TABLE IF NOT EXISTS skills_registry (
                id INTEGER PRIMARY KEY,
                skill_name TEXT UNIQUE,
                skill_code TEXT,
                is_active BOOLEAN,
                proficiency REAL,
                last_used TEXT
            );
            CREATE INDEX IF NOT EXISTS idx_neural_type ON neural_memory(memory_type);
        ''')
        
        # إضافة المهارات الأساسية
        skills = [
            ("natural_language", "nlp_v2", 1, 0.8),
            ("pattern_recognition", "pattern_v1", 1, 0.9),
            ("adaptive_learning", "learn_v3", 1, 0.7),
            ("context_awareness", "context_v2", 1, 0.85)
        ]
        
        for skill in skills:
            conn.execute('''
                INSERT OR REPLACE INTO skills_registry 
                (skill_name, skill_code, is_active, proficiency, last_used)
                VALUES (?, ?, ?, ?, ?)
            ''', (skill[0], skill[1], skill[2], skill[3], datetime.now().isoformat()))
        
        conn.commit()
        conn.close()

    def think(self, text: str, context: Dict = None) -> Dict[str, Any]:
        """معالجة النص باستخدام الذكاء الاصطناعي"""
        # تحليل النص الأساسي
        analysis = self.analyze_text(text)
        
        # توليد استجابة
        response = self.generate_response(analysis, context)
        
        # تسجيل في الذاكرة
        self.log_interaction(text, response, analysis)
        
        return {
            "analysis": analysis,
            "response": response,
            "confidence": analysis.get("confidence", 0.7)
        }

    def analyze_text(self, text: str) -> Dict[str, Any]:
        """تحليل النص"""
        words = text.split()
        unique_words = set(words)
        text_lower = text.lower()
        
        # اكتشاف المفاهيم
        concepts = []
        tech_keywords = ["python", "api", "fastapi", "sqlite", "database", "programming"]
        for keyword in tech_keywords:
            if keyword in text_lower:
                concepts.append(keyword)
        
        # حساب التعقيد
        complexity = min(10.0, len(words) * 0.3 + len(unique_words) * 0.4)
        
        return {
            "word_count": len(words),
            "unique_words": len(unique_words),
            "lexical_diversity": len(unique_words) / max(1, len(words)),
            "complexity_level": "simple" if complexity < 4 else "medium" if complexity < 7 else "complex",
            "key_concepts": concepts,
            "confidence": min(0.9, complexity * 0.1 + len(concepts) * 0.1)
        }

    def generate_response(self, analysis: Dict, context: Dict) -> Dict[str, Any]:
        """توليد استجابة ذكية"""
        concepts = analysis.get("key_concepts", [])
        
        if "api" in concepts or "fastapi" in concepts:
            response_text = "أفهم أنك تسأل عن APIs. هل تريد أمثلة عملية على FastAPI؟"
            actions = ["provide_code_examples", "explain_concepts", "search_documentation"]
        elif "python" in concepts:
            response_text = "بايثون لغة رائعة! كيف يمكنني مساعدتك مع Python؟"
            actions = ["explain_syntax", "provide_examples", "debug_code"]
        else:
            response_text = "شكراً على سؤالك. دعني أساعدك في العثور على المعلومات المناسبة."
            actions = ["search_knowledge", "clarify_question", "provide_resources"]
        
        return {
            "text": response_text,
            "suggested_actions": actions,
            "emotional_tone": "helpful"
        }

    def log_interaction(self, input_text: str, response: Dict, analysis: Dict):
        """تسجيل التفاعل في الذاكرة"""
        conn = sqlite3.connect(self.neural_memory_path)
        conn.execute('''
            INSERT INTO neural_memory 
            (memory_type, content, importance, created_at)
            VALUES (?, ?, ?, ?)
        ''', (
            "interaction",
            json.dumps({
                "input": input_text,
                "response": response,
                "analysis": analysis,
                "timestamp": datetime.now().isoformat()
            }, ensure_ascii=False),
            0.7,
            datetime.now().isoformat()
        ))
        conn.commit()
        conn.close()

    def list_memories(self, limit: int = 10) -> List[Dict]:
        """قائمة الذكريات الأخيرة"""
        conn = sqlite3.connect(self.neural_memory_path)
        cursor = conn.execute('''
            SELECT id, memory_type, content, created_at 
            FROM neural_memory 
            ORDER BY id DESC 
            LIMIT ?
        ''', (limit,))
        
        memories = []
        for row in cursor.fetchall():
            memories.append({
                "id": row[0],
                "type": row[1],
                "content": json.loads(row[2]),
                "created_at": row[3]
            })
        
        conn.close()
        return memories

    def stats(self) -> Dict[str, Any]:
        """إحصائيات النظام"""
        neural_stats = {}
        existing_stats = {}
        
        # إحصائيات الذاكرة العصبية
        conn = sqlite3.connect(self.neural_memory_path)
        neural_stats["memories"] = conn.execute("SELECT COUNT(*) FROM neural_memory").fetchone()[0]
        neural_stats["skills"] = conn.execute("SELECT COUNT(*) FROM skills_registry").fetchone()[0]
        conn.close()
        
        # إحصائيات النظام الحالي
        try:
            conn = sqlite3.connect(self.existing_data_path)
            existing_stats["bronze_pages"] = conn.execute("SELECT COUNT(*) FROM bronze_pages").fetchone()[0]
            existing_stats["silver_docs"] = conn.execute("SELECT COUNT(*) FROM silver_docs").fetchone()[0]
            existing_stats["kb_fts"] = conn.execute("SELECT COUNT(*) FROM kb_fts").fetchone()[0] if self.table_exists(conn, "kb_fts") else 0
            conn.close()
        except:
            existing_stats = {"bronze_pages": 0, "silver_docs": 0, "kb_fts": 0}
        
        return {
            "neural": neural_stats,
            "existing": existing_stats
        }

    def table_exists(self, conn, table_name: str) -> bool:
        """التحقق من وجود جدول"""
        try:
            conn.execute(f"SELECT 1 FROM {table_name} LIMIT 1")
            return True
        except:
            return False
