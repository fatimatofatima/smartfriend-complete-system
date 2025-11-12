#!/usr/bin/env python3
# -*- coding: utf-8 -*-

"""
Smart Friend v2.1
- ذاكرة ثلاثية الطبقات
- مراقبة حجم القاعدة + تنظيف ذكي
- استرجاع هجين (نصي + دلالي)
- سبايدر بسيط يغذي القاعدة
"""

import sqlite3
import os
import json
import random
import hashlib
import re
import time
from datetime import datetime
from typing import Dict, Any, List, Optional

# مكتبات جمع الويب
try:
    import requests
    from bs4 import BeautifulSoup
    WEB_OK = True
except Exception:
    WEB_OK = False

# نحاول نجيب numpy، لو مش موجود هنمشي بخطة B
try:
    import numpy as np
    NUMPY_OK = True
except Exception:
    NUMPY_OK = False

# =========================
# إعدادات
# =========================
DB_NAME = "smart_friend_v2.db"
MAX_DB_SIZE_GB = 25
CLEANUP_THRESHOLD_GB = 20  # يبدأ ينضف عند 20GB

CLASSIFICATION_CATEGORIES = [
    "المشكلات والأخطاء (Broken_Toys)",
    "القواعد والتعليمات (The_Rules)",
    "الأدوات والموارد الجديدة (New_Gadgets)",
    "الخبرات السابقة والدروس المستفادة (Past_Lessons)",
    "الأهداف والمهام (To_Do_List)",
]

EMBED_DIM = 128  # لو numpy موجود هنستخدمه، لو مش موجود هنخزن هاش بس


# =========================================================
# 1) نظام الذاكرة
# =========================================================
class AdvancedMemorySystem:
    def __init__(self, db_name: str = DB_NAME):
        self.db_name = db_name
        self.init_complete_database()
        self.setup_initial_data()

    def get_db_connection(self):
        return sqlite3.connect(self.db_name)

    def init_complete_database(self):
        """إنشاء كل الجداول"""
        conn = self.get_db_connection()
        c = conn.cursor()

        # 1) قاعدة المعرفة العامة
        c.execute("""
            CREATE TABLE IF NOT EXISTS knowledge_base (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                raw_data TEXT NOT NULL,
                category TEXT NOT NULL,
                analysis_summary TEXT,
                confidence_score REAL DEFAULT 0.5,
                source_link TEXT,
                importance_score REAL DEFAULT 0.5,
                tags TEXT,
                embedding_hash TEXT,
                access_count INTEGER DEFAULT 0,
                date_learned TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
                last_accessed TIMESTAMP DEFAULT CURRENT_TIMESTAMP
            );
        """)

        # 2) الذاكرة الطويلة للمستخدم
        c.execute("""
            CREATE TABLE IF NOT EXISTS user_long_term_memory (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                user_id TEXT NOT NULL,
                raw_text TEXT NOT NULL,
                summary TEXT,
                category TEXT NOT NULL,
                tags TEXT,
                importance INTEGER DEFAULT 1,
                personal_level INTEGER DEFAULT 1,
                is_active BOOLEAN DEFAULT 1,
                created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
                last_accessed TIMESTAMP DEFAULT CURRENT_TIMESTAMP
            );
        """)

        # 3) التفاعلات الحديثة
        c.execute("""
            CREATE TABLE IF NOT EXISTS recent_interactions (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                session_id TEXT NOT NULL,
                user_id TEXT NOT NULL,
                user_input TEXT NOT NULL,
                ai_response TEXT,
                intent_type TEXT,
                sentiment TEXT,
                timestamp TIMESTAMP DEFAULT CURRENT_TIMESTAMP
            );
        """)

        # 4) إحصائيات
        c.execute("""
            CREATE TABLE IF NOT EXISTS usage_stats (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                user_id TEXT NOT NULL,
                interaction_count INTEGER DEFAULT 0,
                knowledge_items INTEGER DEFAULT 0,
                memory_items INTEGER DEFAULT 0,
                last_active TIMESTAMP DEFAULT CURRENT_TIMESTAMP
            );
        """)

        # 5) جدول التضمينات الدلالية
        c.execute("""
            CREATE TABLE IF NOT EXISTS semantic_embeddings (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                source_table TEXT NOT NULL,   -- 'kb' أو 'ltm'
                source_id INTEGER NOT NULL,
                user_id TEXT,
                embedding BLOB NOT NULL,
                created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
            );
        """)

        # فهارس
        c.execute("CREATE INDEX IF NOT EXISTS idx_kb_category ON knowledge_base(category, importance_score)")
        c.execute("CREATE INDEX IF NOT EXISTS idx_ltm_user ON user_long_term_memory(user_id, importance DESC)")
        c.execute("CREATE INDEX IF NOT EXISTS idx_recent_user ON recent_interactions(user_id, timestamp DESC)")
        c.execute("CREATE INDEX IF NOT EXISTS idx_semantic ON semantic_embeddings(source_table, source_id)")

        conn.commit()
        conn.close()
        print("🧠 تم تهيئة قاعدة البيانات.")

    def setup_initial_data(self):
        """إدخال شوية معلومات أولية"""
        seed_data = [
            ("استخدم try/except لمنع توقف برنامج البايثون", "القواعد والتعليمات (The_Rules)", "استخدم معالجة استثناءات", 0.95),
            ("الذاكرة ثلاثية الطبقات تساعد على استرجاع أفضل", "الخبرات السابقة والدروس المستفادة (Past_Lessons)", "التقسيم يحسّن الاسترجاع", 0.9),
        ]
        for raw, cat, summ, conf in seed_data:
            self.store_knowledge_item(raw, cat, summ, conf, "system_init")

    # ======================
    # حجم القاعدة + تنظيف
    # ======================
    def check_and_cleanup_database(self) -> bool:
        if not os.path.exists(self.db_name):
            return False
        size_gb = os.path.getsize(self.db_name) / (1024 ** 3)
        print(f"📦 حجم القاعدة: {size_gb:.2f}GB")
        if size_gb >= CLEANUP_THRESHOLD_GB:
            self.auto_cleanup()
            return True
        if size_gb >= MAX_DB_SIZE_GB:
            print("🛑 القاعدة وصلت الحد الأقصى.")
            return True
        return False

    def auto_cleanup(self):
        """ينضف الذكريات الضعيفة والقديمة"""
        conn = self.get_db_connection()
        c = conn.cursor()
        # عطّل الذكريات القديمة الضعيفة
        c.execute("""
            UPDATE user_long_term_memory
            SET is_active = 0
            WHERE last_accessed < datetime('now', '-30 days')
              AND importance < 3
        """)
        # امسح التفاعلات القديمة
        c.execute("""
            DELETE FROM recent_interactions
            WHERE timestamp < datetime('now', '-7 days')
        """)
        c.execute("VACUUM")
        conn.commit()
        conn.close()
        print("🧹 تم التنظيف الذكي.")

    # ======================
    # التضمين (Embedding)
    # ======================
    def _get_embedding(self, text: str) -> bytes:
        """
        لو numpy موجود → نولّد متجه عشوائي ثابت.
        لو مش موجود → هنرجّع md5 كنص بايتس (أضعف بس يكفي للتوحيد).
        """
        h = int(hashlib.md5(text.encode("utf-8")).hexdigest()[:8], 16)
        if NUMPY_OK:
            rng = np.random.default_rng(h)
            vec = rng.normal(size=EMBED_DIM).astype("float32")
            norm = np.linalg.norm(vec)
            if norm > 0:
                vec = vec / norm
            return vec.tobytes()
        else:
            # fallback
            return hashlib.sha256(text.encode("utf-8")).digest()

    def _cosine(self, a: bytes, b: bytes) -> float:
        """cosine للـ numpy فقط، ولو مش موجود هنعمل تطابق بسيط"""
        if not NUMPY_OK:
            # fallback: تطابق الهاش = 1 غير كده 0.2
            return 1.0 if a == b else 0.2
        va = np.frombuffer(a, dtype=np.float32)
        vb = np.frombuffer(b, dtype=np.float32)
        na = np.linalg.norm(va)
        nb = np.linalg.norm(vb)
        if na == 0 or nb == 0:
            return 0.0
        return float(np.dot(va, vb) / (na * nb))

    def _store_embedding(self, source_table: str, source_id: int, emb: bytes, user_id: Optional[str] = None):
        conn = self.get_db_connection()
        c = conn.cursor()
        c.execute("""
            INSERT INTO semantic_embeddings (source_table, source_id, user_id, embedding)
            VALUES (?, ?, ?, ?)
        """, (source_table, source_id, user_id, emb))
        conn.commit()
        conn.close()

    # ======================
    # حساب الأهمية + الوسوم
    # ======================
    def calculate_advanced_importance(self, text: str, category: str, confidence: float) -> float:
        base = confidence
        weights = {
            "المشكلات والأخطاء (Broken_Toys)": 0.85,
            "القواعد والتعليمات (The_Rules)": 0.92,
            "الخبرات السابقة والدروس المستفادة (Past_Lessons)": 0.8,
            "الأهداف والمهام (To_Do_List)": 0.75,
            "الأدوات والموارد الجديدة (New_Gadgets)": 0.65,
        }
        wc = len(text.split())
        length_factor = 1.0
        if wc > 100:
            length_factor = 1.3
        elif wc > 50:
            length_factor = 1.2
        elif wc > 20:
            length_factor = 1.1
        key_bonus = 1.0
        if any(k in text for k in ["مهم", "ضروري", "حاسم", "يجب"]):
            key_bonus = 1.1
        score = base * weights.get(category, 0.5) * length_factor * key_bonus
        return min(1.0, round(score, 3))

    def extract_smart_tags(self, text: str) -> str:
        stop = {"في", "على", "من", "إلى", "أن", "هذا", "هذه", "كان", "يكون", "عن", "مع", "ما", "قد"}
        words = [w for w in text.split() if len(w) > 2 and w not in stop]
        # خُد أول 6 كلمات مميّزة
        return ",".join(words[:6])

    # ======================
    # تخزين معرفة عامة
    # ======================
    def store_knowledge_item(self, raw_data: str, category: str, analysis_summary: str,
                             confidence_score: float, source_link: str):
        if self.check_and_cleanup_database():
            print("⏸️ التخزين موقوف مؤقتًا علشان الحجم.")
            return

        importance = self.calculate_advanced_importance(raw_data, category, confidence_score)
        tags = self.extract_smart_tags(raw_data)
        emb_hash = hashlib.md5(raw_data.encode()).hexdigest()

        conn = self.get_db_connection()
        c = conn.cursor()
        c.execute("""
            INSERT INTO knowledge_base
            (raw_data, category, analysis_summary, confidence_score, source_link,
             importance_score, tags, embedding_hash)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?)
        """, (raw_data, category, analysis_summary, confidence_score, source_link,
              importance, tags, emb_hash))
        kb_id = c.lastrowid
        conn.commit()
        conn.close()

        # خزن embedding
        emb = self._get_embedding(raw_data)
        self._store_embedding("kb", kb_id, emb)

        print(f"📚 تم تخزين معرفة: {category} (أهمية: {importance})")

    # ======================
    # تخزين ذاكرة مستخدم
    # ======================
    def store_user_memory(self, user_id: str, text: str, category: str,
                          importance: int = 3, summary: str = None, personal_level: int = 1):
        conn = self.get_db_connection()
        c = conn.cursor()
        tags = self.extract_smart_tags(text)
        c.execute("""
            INSERT INTO user_long_term_memory
            (user_id, raw_text, summary, category, tags, importance, personal_level)
            VALUES (?, ?, ?, ?, ?, ?, ?)
        """, (user_id, text, summary, category, tags, importance, personal_level))
        mem_id = c.lastrowid

        # تحديث الإحصائيات
        c.execute("""
            INSERT OR REPLACE INTO usage_stats
            (user_id, memory_items, last_active)
            VALUES (?, COALESCE((SELECT memory_items FROM usage_stats WHERE user_id=?),0)+1, CURRENT_TIMESTAMP)
        """, (user_id, user_id))

        conn.commit()
        conn.close()

        # خزن embedding
        emb = self._get_embedding(text)
        self._store_embedding("ltm", mem_id, emb, user_id=user_id)

        print(f"💾 ذاكرة شخصية محفوظة للمستخدم {user_id} (فئة: {category})")

    # ======================
    # تسجيل التفاعل
    # ======================
    def log_interaction(self, session_id: str, user_id: str, user_input: str,
                        ai_response: str = "", intent_type: str = "", sentiment: str = ""):
        conn = self.get_db_connection()
        c = conn.cursor()
        c.execute("""
            INSERT INTO recent_interactions
            (session_id, user_id, user_input, ai_response, intent_type, sentiment)
            VALUES (?, ?, ?, ?, ?, ?)
        """, (session_id, user_id, user_input, ai_response, intent_type, sentiment))

        # تحديث الإحصائيات
        c.execute("""
            INSERT OR REPLACE INTO usage_stats
            (user_id, interaction_count, last_active)
            VALUES (?, COALESCE((SELECT interaction_count FROM usage_stats WHERE user_id=?),0)+1, CURRENT_TIMESTAMP)
        """, (user_id, user_id))

        # احتفظ بآخر 100 تفاعل
        c.execute("""
            DELETE FROM recent_interactions
            WHERE id NOT IN (
                SELECT id FROM recent_interactions
                WHERE user_id = ?
                ORDER BY timestamp DESC
                LIMIT 100
            )
        """, (user_id,))

        conn.commit()
        conn.close()

    # ======================
    # بحث دلالي
    # ======================
    def semantic_search(self, user_id: str, query: str, top_k: int = 5) -> List[Dict[str, Any]]:
        q_emb = self._get_embedding(query)

        conn = self.get_db_connection()
        c = conn.cursor()
        # خد كل التضمينات بتاعة المستخدم + العامة
        c.execute("""
            SELECT id, source_table, source_id, user_id, embedding
            FROM semantic_embeddings
            WHERE user_id IS NULL OR user_id = ?
        """, (user_id,))
        rows = c.fetchall()
        conn.close()

        scored = []
        for _id, src_tbl, src_id, emb_user, emb_blob in rows:
            sim = self._cosine(q_emb, emb_blob)
            if sim < 0.35:
                continue
            scored.append((sim, src_tbl, src_id))

        scored.sort(reverse=True, key=lambda x: x[0])
        scored = scored[:top_k]

        # رجّع الداتا الفعلية
        results = []
        conn = self.get_db_connection()
        c = conn.cursor()
        for sim, src_tbl, src_id in scored:
            if src_tbl == "kb":
                c.execute("SELECT raw_data, analysis_summary, category FROM knowledge_base WHERE id = ?", (src_id,))
                row = c.fetchone()
                if row:
                    results.append({
                        "text": row[0],
                        "summary": row[1],
                        "category": row[2],
                        "similarity": sim,
                        "source": "kb"
                    })
            else:
                c.execute("SELECT raw_text, summary, category FROM user_long_term_memory WHERE id = ?", (src_id,))
                row = c.fetchone()
                if row:
                    results.append({
                        "text": row[0],
                        "summary": row[1],
                        "category": row[2],
                        "similarity": sim,
                        "source": "ltm"
                    })
        conn.close()
        return results

    # ======================
    # استرجاع سياق هجين
    # ======================
    def get_smart_context(self, user_id: str, current_query: str, session_id: str, limit: int = 5) -> Dict[str, Any]:
        conn = self.get_db_connection()
        c = conn.cursor()

        # 1) ذاكرة شخصية مهمة
        c.execute("""
            SELECT raw_text, summary, category, importance, personal_level
            FROM user_long_term_memory
            WHERE user_id = ? AND is_active = 1
            ORDER BY importance DESC, personal_level DESC, last_accessed DESC
            LIMIT ?
        """, (user_id, limit))
        personal_memories = [{
            "text": r[0],
            "summary": r[1],
            "category": r[2],
            "importance": r[3],
            "personal_level": r[4]
        } for r in c.fetchall()]

        # 2) بحث نصي
        st = f"%{current_query}%" if current_query else "%"
        c.execute("""
            SELECT raw_data, analysis_summary, category, importance_score, confidence_score
            FROM knowledge_base
            WHERE raw_data LIKE ? OR analysis_summary LIKE ? OR tags LIKE ?
            ORDER BY importance_score DESC, confidence_score DESC
            LIMIT ?
        """, (st, st, st, limit))
        text_hits = [{
            "data": r[0],
            "summary": r[1],
            "category": r[2],
            "importance": r[3],
            "confidence": r[4],
            "source": "text"
        } for r in c.fetchall()]

        conn.close()

        # 3) بحث دلالي
        semantic_hits = self.semantic_search(user_id, current_query or "", top_k=limit)

        # دمج نتائج
        merged = []
        seen = set()
        for item in text_hits + semantic_hits:
            key = (item.get("summary") or item.get("data") or item.get("text") or "")[:80]
            if key not in seen:
                seen.add(key)
                merged.append(item)

        # 4) التفاعلات الحديثة
        conn = self.get_db_connection()
        c = conn.cursor()
        c.execute("""
            SELECT user_input, ai_response, timestamp
            FROM recent_interactions
            WHERE user_id = ?
            ORDER BY timestamp DESC
            LIMIT ?
        """, (user_id, limit))
        recent = [{
            "input": r[0],
            "response": r[1],
            "time": r[2]
        } for r in c.fetchall()]
        conn.close()

        return {
            "personal_memories": personal_memories,
            "relevant_knowledge": merged,
            "recent_interactions": recent
        }

    # ======================
    # إحصائيات
    # ======================
    def get_system_stats(self, user_id: str = None) -> Dict[str, Any]:
        conn = self.get_db_connection()
        c = conn.cursor()
        stats = {}
        c.execute("SELECT COUNT(*) FROM knowledge_base")
        stats["total_knowledge"] = c.fetchone()[0]
        c.execute("SELECT COUNT(*) FROM user_long_term_memory WHERE is_active=1")
        stats["active_memories"] = c.fetchone()[0]
        c.execute("SELECT COUNT(*) FROM recent_interactions")
        stats["recent_interactions"] = c.fetchone()[0]
        size = os.path.getsize(self.db_name) if os.path.exists(self.db_name) else 0
        stats["db_size_gb"] = round(size / (1024 ** 3), 3)
        if user_id:
            c.execute("SELECT interaction_count, memory_items FROM usage_stats WHERE user_id = ?", (user_id,))
            row = c.fetchone()
            if row:
                stats["user_interactions"] = row[0]
                stats["user_memories"] = row[1]
        conn.close()
        return stats


# =========================================================
# 2) نظام الصديق الذكي
# =========================================================
class SmartFriendSystem:
    def __init__(self):
        self.memory = AdvancedMemorySystem()
        self.session_id = f"session_{datetime.now().strftime('%Y%m%d_%H%M%S')}"
        print(f"🚀 SmartFriend v2.1 جاهز. الجلسة: {self.session_id}")

    def advanced_text_analysis(self, text: str) -> Dict[str, Any]:
        tl = text.lower()
        personal_kw = ["اسمي", "أنا", "عمري", "أعيش", "أعمل", "وظيفتي", "رقمي"]
        problem_kw = ["خطأ", "مشكلة", "عطل", "bug", "error", "لا يعمل"]
        goal_kw = ["أريد", "عايز", "ابني", "نفسي", "هدفي", "task", "todo", "عايز كود"]
        learning_kw = ["تعلمت", "اكتشفت", "وجدت", "خبرة", "درس", "استفدت"]

        if any(k in tl for k in personal_kw):
            return {
                "category": "معلومات شخصية",
                "importance": 5,
                "personal_level": 3,
                "summary": "بيانات تعريفية للمستخدم",
                "confidence": 0.9,
                "is_task": False
            }
        if any(k in tl for k in problem_kw):
            return {
                "category": "المشكلات والأخطاء (Broken_Toys)",
                "importance": 4,
                "personal_level": 1,
                "summary": "تحليل مشكلة تقنية",
                "confidence": 0.85,
                "is_task": False
            }
        if any(k in tl for k in goal_kw):
            return {
                "category": "الأهداف والمهام (To_Do_List)",
                "importance": 4,
                "personal_level": 2,
                "summary": "طلب تنفيذ أو خطة عمل",
                "confidence": 0.85,
                "is_task": True
            }
        if any(k in tl for k in learning_kw):
            return {
                "category": "الخبرات السابقة والدروس المستفادة (Past_Lessons)",
                "importance": 3,
                "personal_level": 1,
                "summary": "درس/خبرة",
                "confidence": 0.8,
                "is_task": False
            }
        return {
            "category": random.choice(CLASSIFICATION_CATEGORIES),
            "importance": 2,
            "personal_level": 1,
            "summary": "معلومة عامة",
            "confidence": 0.75,
            "is_task": False
        }

    def analyze_and_store(self, user_id: str, text: str, source: str = "user_input"):
        print(f"\n🔍 تحليل: {text[:80]}...")
        analysis = self.advanced_text_analysis(text)

        # تخزين التفاعل
        self.memory.log_interaction(
            session_id=self.session_id,
            user_id=user_id,
            user_input=text,
            intent_type=analysis["category"]
        )

        # اختار فين نخزن
        if analysis["personal_level"] >= 2:
            self.memory.store_user_memory(
                user_id=user_id,
                text=text,
                category=analysis["category"],
                importance=analysis["importance"],
                summary=analysis["summary"],
                personal_level=analysis["personal_level"]
            )
        else:
            self.memory.store_knowledge_item(
                raw_data=text,
                category=analysis["category"],
                analysis_summary=analysis["summary"],
                confidence_score=analysis["confidence"],
                source_link=source
            )

        print(f"✅ تم التخزين في: {analysis['category']}")

    def build_intelligent_prompt(self, user_id: str, current_message: str) -> str:
        ctx = self.memory.get_smart_context(user_id, current_message, self.session_id)
        current_analysis = self.advanced_text_analysis(current_message)
        is_task = current_analysis.get("is_task", False)

        parts = []
        parts.append("أنت 'الصديق الذكي' بذاكرة مستمرة. استخدم ما يلي:")

        if ctx["personal_memories"]:
            parts.append("\n## الذاكرة الشخصية:")
            for m in ctx["personal_memories"]:
                parts.append(f"- {m['summary'] or m['text']} (أهمية: {m['importance']}/5)")

        if ctx["relevant_knowledge"]:
            parts.append("\n## المعرفة المرتبطة (نص + دلالي):")
            for k in ctx["relevant_knowledge"]:
                base = k.get("summary") or k.get("data") or k.get("text")
                extra = ""
                if "similarity" in k:
                    extra = f" (تشابه: {k['similarity']:.2f})"
                parts.append(f"- [{k['category']}] {base}{extra}")

        if ctx["recent_interactions"]:
            parts.append("\n## المحادثة الأخيرة:")
            for r in reversed(ctx["recent_interactions"][-3:]):
                parts.append(f"المستخدم: {r['input']}")
                if r["response"]:
                    parts.append(f"أنت: {r['response']}")

        parts.append("\n## الرسالة الحالية:")
        parts.append(f"المستخدم: {current_message}")

        if is_task:
            parts.append("\n## تعليمات خاصة:")
            parts.append("- اكتب خطة خطوات مرقمة.")
            parts.append("- لو مناسب، اكتب مثال كود Python.")
            parts.append("- استشهد بالمعلومات المخزنة أعلاه.")

        parts.append("\n## ردك:")
        return "\n".join(parts)


# =========================================================
# 3) سبايدر بسيط
# =========================================================
class SmartSpider:
    def __init__(self, system: SmartFriendSystem, user_id: str = "web_spider"):
        self.system = system
        self.user_id = user_id
        self.max_chars = 2500
        self.min_chars = 80

    def fetch(self, url: str) -> Optional[str]:
        if not WEB_OK:
            print("⚠️ requests/bs4 مش متوفرين. تخطّي.")
            return None
        try:
            r = requests.get(url, timeout=10, headers={"User-Agent": "SmartSpider/1.0"})
            if r.status_code != 200:
                print(f"⚠️ فشل الجلب: {url} ({r.status_code})")
                return None
            return r.text
        except Exception as e:
            print(f"⚠️ خطأ في الجلب {url}: {e}")
            return None

    def clean_html(self, html: str) -> str:
        soup = BeautifulSoup(html, "html.parser")
        for tag in soup(["script", "style", "noscript", "nav", "footer", "header"]):
            tag.decompose()
        text = soup.get_text(separator=" ")
        text = re.sub(r"\s+", " ", text).strip()
        return text

    def should_store(self, text: str) -> bool:
        if not text:
            return False
        if len(text) < self.min_chars:
            return False
        if "cookie" in text.lower():
            return False
        return True

    def crawl_and_feed(self, urls: List[str]):
        for url in urls:
            print(f"\n🌐 جمع: {url}")
            html = self.fetch(url)
            if not html:
                continue
            text = self.clean_html(html)
            if len(text) > self.max_chars:
                text = text[:self.max_chars]
            if not self.should_store(text):
                print("⚠️ محتوى غير مناسب للتخزين.")
                continue
            self.system.analyze_and_store(self.user_id, text, source=url)
            time.sleep(1)


# =========================================================
# 4) التشغيل
# =========================================================
def main():
    system = SmartFriendSystem()

    # تغذية تجريبية
    system.analyze_and_store("user_001", "اسمي يوسف وعايش في جدة وبشتغل داتا أنالست.", source="manual")
    system.analyze_and_store("user_001", "أريد تبني نظام ذكاء اصطناعي بذاكرة مستمرة ثلاثية الطبقات.", source="manual")
    system.analyze_and_store("user_001", "واجهت مشكلة error 500 عند استدعاء REST API.", source="manual")

    # سبايدر اختياري
    spider = SmartSpider(system)
    if WEB_OK:
        spider.crawl_and_feed([
            "https://www.python.org/",
            "https://pandas.pydata.org/"
        ])

    # جرّب نولد prompt
    prompt = system.build_intelligent_prompt("user_001", "عايز كود يربط السبايدر بالذاكرة ويمنع التكرار")
    print("\n===== PROMPT جاهز =====")
    print(prompt)

    # إحصائيات
    stats = system.memory.get_system_stats("user_001")
    print("\n===== إحصائيات النظام =====")
    print(json.dumps(stats, ensure_ascii=False, indent=2))


if __name__ == "__main__":
    main()
