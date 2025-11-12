#!/usr/bin/env python3
# -*- coding: utf-8 -*-

"""
Smart Friend v2.6 - النظام المنيع والقادر على التنفيذ
- طبقة تحكم مركزية للصلابة (Robustness)
- محاكاة الاتصال بـ LLM API (للتنفيذ الفعلي)
- وظيفة فحص سلامة النظام (Integrity Check)
- نظام مراقبة حية متقدم
"""

import sqlite3
import os
import json
import random
import hashlib
import re
import time
from datetime import datetime, timedelta
from typing import Dict, Any, List, Optional

# محاولة استيراد requests / bs4 للسبايدر
try:
    import requests
    from bs4 import BeautifulSoup
    SPIDER_OK = True
except Exception:
    SPIDER_OK = False

# =========================
# إعدادات النظام
# =========================
DB_NAME = "smart_friend_v2.db"
MAX_DB_SIZE_GB = 25
CLEANUP_THRESHOLD_GB = 20
LLM_API_KEY = "DUMMY_SECRET_KEY_REPLACE_ME"

CLASSIFICATION_CATEGORIES = [
    "المشكلات والأخطاء (Broken_Toys)",
    "القواعد والتعليمات (The_Rules)",
    "الأدوات والموارد الجديدة (New_Gadgets)",
    "الخبرات السابقة والدروس المستفادة (Past_Lessons)",
    "الأهداف والمهام (To_Do_List)",
]

# =========================================================
# 1) نظام الذاكرة المتقدم
# =========================================================
class AdvancedMemorySystem:
    def __init__(self, db_name: str = DB_NAME):
        self.db_name = db_name
        self._init_db_and_migrate()
        self.setup_initial_data()

    def get_db_connection(self):
        return sqlite3.connect(self.db_name)

    def _init_db_and_migrate(self):
        conn = self.get_db_connection()
        c = conn.cursor()
        
        # إنشاء الجداول
        c.execute("""
            CREATE TABLE IF NOT EXISTS knowledge_base (
                id INTEGER PRIMARY KEY AUTOINCREMENT, raw_data TEXT NOT NULL, category TEXT NOT NULL,
                analysis_summary TEXT, confidence_score REAL DEFAULT 0.5, source_link TEXT,
                importance_score REAL DEFAULT 0.5, tags TEXT, embedding_hash TEXT, access_count INTEGER DEFAULT 0,
                date_learned TIMESTAMP DEFAULT CURRENT_TIMESTAMP, last_accessed TIMESTAMP DEFAULT CURRENT_TIMESTAMP
            );
        """)
        c.execute("""
            CREATE TABLE IF NOT EXISTS user_long_term_memory (
                id INTEGER PRIMARY KEY AUTOINCREMENT, user_id TEXT NOT NULL, raw_text TEXT NOT NULL, summary TEXT,
                category TEXT NOT NULL, tags TEXT, importance INTEGER DEFAULT 1, personal_level INTEGER DEFAULT 1,
                is_active BOOLEAN DEFAULT 1, created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP, last_accessed TIMESTAMP DEFAULT CURRENT_TIMESTAMP
            );
        """)
        c.execute("""
            CREATE TABLE IF NOT EXISTS recent_interactions (
                id INTEGER PRIMARY KEY AUTOINCREMENT, session_id TEXT NOT NULL, user_id TEXT NOT NULL,
                user_input TEXT NOT NULL, ai_response TEXT, intent_type TEXT, sentiment TEXT,
                timestamp TIMESTAMP DEFAULT CURRENT_TIMESTAMP
            );
        """)
        c.execute("""
            CREATE TABLE IF NOT EXISTS usage_stats (
                id INTEGER PRIMARY KEY AUTOINCREMENT, user_id TEXT NOT NULL, interaction_count INTEGER DEFAULT 0,
                knowledge_items INTEGER DEFAULT 0, memory_items INTEGER DEFAULT 0, last_active TIMESTAMP DEFAULT CURRENT_TIMESTAMP
            );
        """)

        # الهجرة التلقائية
        def add_column_if_not_exists(table, column, definition):
            try:
                c.execute(f"ALTER TABLE {table} ADD COLUMN {column} {definition}")
                print(f"🛠️ تمت إضافة العمود {column} لــ {table}")
            except sqlite3.OperationalError:
                pass

        add_column_if_not_exists('user_long_term_memory', 'embedding', 'TEXT')
        add_column_if_not_exists('knowledge_base', 'embedding', 'TEXT')
        add_column_if_not_exists('user_long_term_memory', 'is_active', 'BOOLEAN DEFAULT 1')
        add_column_if_not_exists('user_long_term_memory', 'personal_level', 'INTEGER DEFAULT 1')
        
        print("✅ تم ترقية القاعدة.")
        conn.commit()
        conn.close()
        print("🧠 نظام الذاكرة المتقدم جاهز.")
        
    def setup_initial_data(self):
        pass

    def calculate_advanced_importance(self, text: str, category: str, confidence: float) -> float:
        base = confidence
        if "مهم" in text or "ضروري" in text:
            base += 0.3
        if category == "الأهداف والمهام (To_Do_List)":
            base += 0.2
        return min(1.0, base)

    def extract_smart_tags(self, text: str) -> str:
        words = re.findall(r'\b\w{4,}\b', text.lower())
        common = set(words[:5])
        return ",".join(list(common)[:3])

    def store_knowledge_item(self, raw_data: str, category: str, analysis_summary: str,
                             confidence_score: float, source_link: str):
        importance = self.calculate_advanced_importance(raw_data, category, confidence_score)
        tags = self.extract_smart_tags(raw_data)
        emb_hash = hashlib.md5(raw_data.encode()).hexdigest()
        embedding_data = f"SIM_{emb_hash[:16]}" 
        
        conn = self.get_db_connection()
        c = conn.cursor()

        c.execute("""
            INSERT INTO knowledge_base
            (raw_data, category, analysis_summary, confidence_score, source_link,
             importance_score, tags, embedding_hash, embedding)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
        """, (raw_data, category, analysis_summary, confidence_score, source_link,
              importance, tags, emb_hash, embedding_data))
        
        conn.commit()
        conn.close()
        print(f"📚 معرفة جديدة: {category} ({importance:.2f})")

    def store_user_memory(self, user_id: str, text: str, category: str,
                          importance: int = 3, summary: str = None, personal_level: int = 1):
        tags = self.extract_smart_tags(text)
        emb_hash = hashlib.md5(text.encode()).hexdigest()
        embedding_data = f"SIM_{emb_hash[:16]}"
        
        conn = self.get_db_connection()
        c = conn.cursor()
        c.execute("""
            INSERT INTO user_long_term_memory
            (user_id, raw_text, summary, category, tags, importance, personal_level, embedding)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?)
        """, (user_id, text, summary, category, tags, importance, personal_level, embedding_data))
        
        conn.commit()
        conn.close()
        print(f"💾 ذاكرة شخصية محفوظة للمستخدم {user_id} (فئة: {category})")
        
    def log_interaction(self, session_id: str, user_id: str, user_input: str, intent_type: str = None):
        conn = self.get_db_connection()
        c = conn.cursor()
        c.execute("""
            INSERT INTO recent_interactions 
            (session_id, user_id, user_input, intent_type)
            VALUES (?, ?, ?, ?)
        """, (session_id, user_id, user_input, intent_type))
        conn.commit()
        conn.close()

    def get_related_knowledge_logical(self, user_id: str, current_query: str, limit: int = 3) -> List[Dict[str, Any]]:
        conn = self.get_db_connection()
        c = conn.cursor()
        
        query_words = current_query.lower().split()
        search_terms = [f"%{word}%" for word in query_words if len(word) > 3]
        
        if not search_terms:
            search_clause = "1"
            search_params = []
        else:
            search_clause = " OR ".join(["raw_text LIKE ? OR tags LIKE ?" for _ in search_terms])
            search_params = [term for term in search_terms for _ in range(2)]

        # البحث في ذاكرة المستخدم
        c.execute(f"""
            SELECT raw_text, summary, category, importance, personal_level,
                   CASE 
                       WHEN raw_text LIKE ? THEN 3.0 
                       WHEN category = ? THEN 2.0 
                       ELSE 1.0 
                   END AS weight 
            FROM user_long_term_memory
            WHERE user_id = ? AND is_active = 1 AND ({search_clause}) 
            ORDER BY weight DESC, importance DESC, last_accessed DESC
            LIMIT ?;
        """, (f"%{current_query}%", self.infer_category_from_text(current_query), user_id, *search_params, limit * 2))

        user_related = c.fetchall()
        
        # البحث في المعرفة العامة
        if search_terms:
            kb_search_clause = " OR ".join(["raw_data LIKE ? OR tags LIKE ?" for _ in search_terms])
            kb_params = [term for term in search_terms for _ in range(2)]
        else:
            kb_search_clause = "1"
            kb_params = []
            
        c.execute(f"""
            SELECT raw_data, analysis_summary, category, confidence_score, importance_score
            FROM knowledge_base
            WHERE {kb_search_clause}
            ORDER BY importance_score DESC, confidence_score DESC
            LIMIT ?;
        """, (*kb_params, limit * 2))
        
        knowledge_related = c.fetchall()
        conn.close()

        # دمج النتائج
        combined = []
        for r in user_related:
            combined.append({
                "source": "USER_MEMORY", "text": r[0], "summary": r[1], 
                "category": r[2], "score": r[3] * r[5]
            })
        for r in knowledge_related:
             combined.append({
                "source": "GENERAL_KNOWLEDGE", "text": r[0], "summary": r[1], 
                "category": r[2], "score": r[4] * r[3]
            })
            
        combined.sort(key=lambda x: x['score'], reverse=True)
        return combined[:limit]

    def infer_category_from_text(self, text: str) -> str:
        tl = text.lower()
        if "مشكلة" in tl or "خطأ" in tl or "حل" in tl:
            return "المشكلات والأخطاء (Broken_Toys)"
        if "اريد" in tl or "هدف" in tl or "بناء" in tl:
            return "الأهداف والمهام (To_Do_List)"
        return "conversation"

    def get_smart_context(self, user_id: str, current_query: str, session_id: str, limit: int = 5) -> Dict[str, Any]:
        related_memories = self.get_related_knowledge_logical(user_id, current_query, limit)
        
        conn = self.get_db_connection()
        c = conn.cursor()
        c.execute("""
            SELECT user_input, ai_response
            FROM recent_interactions
            WHERE user_id = ?
            ORDER BY timestamp DESC
            LIMIT ?
        """, (user_id, limit))
        recent = [{"input": r[0], "response": r[1]} for r in c.fetchall()]
        conn.close()

        return {
            "related_memories": related_memories,
            "recent_interactions": recent
        }

# =========================================================
# 2) السبايدر الذكي
# =========================================================
class SmartSpider:
    def __init__(self, system: 'SmartFriendSystem', user_id: str = "web_collector"):
        self.system = system
        self.user_id = user_id
        self.max_chars = 2500
        self.min_chars = 80

    def fetch(self, url: str) -> Optional[str]:
        try:
            r = requests.get(url, timeout=10, headers={"User-Agent": "SmartSpider/1.0"})
            if r.status_code != 200:
                return None
            return r.text
        except Exception:
            return None

    def clean_html(self, html: str) -> str:
        soup = BeautifulSoup(html, "html.parser")
        for tag in soup(["script", "style", "nav", "header", "footer"]):
            tag.decompose()
        text = soup.get_text(separator=" ")
        text = re.sub(r'\s+', ' ', text).strip()
        return text

    def should_store(self, text: str) -> bool:
        return text and len(text) >= self.min_chars

    def crawl_and_feed(self, urls: List[str]):
        urls = list(set(urls))
        for url in urls:
            # التحقق من التكرار
            conn = self.system.memory.get_db_connection()
            c = conn.cursor()
            c.execute("SELECT 1 FROM knowledge_base WHERE source_link = ? LIMIT 1", (url,))
            if c.fetchone():
                print(f"⚠️ تم تجاهل الرابط (موجود بالفعل).")
                conn.close()
                continue
            conn.close()
            
            print(f"\n🌐 جمع: {url}")
            html = self.fetch(url)
            if not html:
                continue
            text = self.clean_html(html)
            
            if not self.should_store(text):
                print("⚠️ محتوى غير مناسب للتخزين.")
                continue

            self.system.analyze_and_store(self.user_id, text, source=url)
            time.sleep(1)

# =========================================================
# 3) نظام المراقبة المتقدم
# =========================================================
class SystemMonitor:
    def __init__(self):
        self.metrics = {
            'start_time': datetime.now(),
            'total_executions': 0,
            'successful_executions': 0,
            'failed_executions': 0,
            'last_health_check': None,
            'total_interactions': 0
        }
    
    def update_metric(self, key: str, value: Any = None):
        if value is not None:
            self.metrics[key] = value
        else:
            self.metrics[key] = self.metrics.get(key, 0) + 1
    
    def real_time_metrics(self) -> str:
        uptime = datetime.now() - self.metrics['start_time']
        total_exec = self.metrics['total_executions']
        success_rate = (self.metrics['successful_executions'] / max(1, total_exec)) * 100
        
        return f"""
📊 لوحة المراقبة الحية (v2.6+):
⏰ وقت التشغيل: {str(uptime).split('.')[0]}
🔄 إجمالي التنفيذات: {total_exec}
✅ نجاح: {self.metrics['successful_executions']} ({success_rate:.1f}%)
❌ فشل: {self.metrics['failed_executions']}
💬 التفاعلات: {self.metrics['total_interactions']}
🔍 آخر فحص صحة: {self.metrics['last_health_check'] or 'N/A'}
        """

# =========================================================
# 4) موصل LLM المتقدم
# =========================================================
class LLMConnector:
    def __init__(self, api_key: str):
        self.api_key = api_key
        self.fallback_responses = [
            "بناءً على ذاكرتي، أقترح التحقق من توافق الإصدارات.",
            "من تجربتي السابقة، هذا يتطلب تحديث المكتبات.",
            "لاحظت في السجل أن المشكلة تشبه حالة سابقة.",
            "البيانات التاريخية تشير إلى أن الحل قد يكون في التوثيق.",
            "هذا النمط من المشاكل واجهته مع مستخدمين آخرين."
        ]
    
    def smart_generate(self, prompt: str, context: Dict) -> str:
        """
        توليد ذكي مع استرجاع السياق
        """
        if "REPLACE_ME" in self.api_key:
            # الوضع الافتراضي - استخدام الذاكرة والمنطق
            memory_based = self._generate_from_memory(context)
            return f"🧠 [وضع الذاكرة] {memory_based}"
        
        # في البيئة الحقيقية: requests.post(...)
        return "🤖 [محاكاة اتصال LLM] تم معالجة طلبك باستخدام الذكاء الاصطناعي."
    
    def _generate_from_memory(self, context: Dict) -> str:
        """استخدام الذاكرة المحلية عندما لا يتوفر اتصال"""
        if context.get('related_memories'):
            latest_memory = context['related_memories'][0]
            return f"تذكرت: {latest_memory.get('summary', 'خبرة سابقة ذات صلة')}"
        
        return random.choice(self.fallback_responses)

# =========================================================
# 5) النظام الرئيسي مع التحكم المنيع
# =========================================================
class SmartFriendSystem:
    def __init__(self):
        self.memory = AdvancedMemorySystem()
        self.spider = SmartSpider(self)
        self.monitor = SystemMonitor()
        self.llm_connector = LLMConnector(LLM_API_KEY)
        self.session_id = f"session_{datetime.now().strftime('%Y%m%d_%H%M%S')}"
        print(f"🚀 SmartFriend v2.6 جاهز. الجلسة: {self.session_id}")

    def check_system_integrity(self) -> bool:
        """
        فحص الصلابة 2.6 - يتحقق من سلامة المكونات الحرجة.
        """
        try:
            # 1. التحقق من وجود قاعدة البيانات
            if not os.path.exists(DB_NAME):
                raise FileNotFoundError(f"ملف الذاكرة {DB_NAME} مفقود.")
            
            # 2. التحقق من اتصال SQLite
            conn = self.memory.get_db_connection()
            conn.cursor().execute("SELECT COUNT(*) FROM knowledge_base")
            conn.close()
            
            # 3. تحديث المقاييس
            self.monitor.update_metric('last_health_check', datetime.now().strftime("%Y-%m-%d %H:%M:%S"))
            
            # 4. التحقق من مفتاح الـ API
            if "REPLACE_ME" in LLM_API_KEY:
                print("⚠️ مفتاح LLM API غير مُعدّ. التنفيذ الذكي محدود.")
                
            return True
        except Exception as e:
            print(f"❌ فشل سلامة النظام (INTEGRITY FAILURE): {type(e).__name__} - {e}")
            return False

    def execute_code_snippet(self, code_text: str) -> str:
        """
        وظيفة التنفيذ الآمن
        """
        if not self.check_system_integrity():
            return "❌ فشل التنفيذ: سلامة النظام مُخترقة."
        
        self.monitor.update_metric('total_executions')
        print("\n⚙️ بدء تنفيذ مقطع الكود (محاكاة بيئة معزولة)...")
        
        try:
            # محاكاة التنفيذ الآمن
            exec_globals = {'print_output': '', 'result': None}
            def safe_print(*args):
                exec_globals['print_output'] += ' '.join(map(str, args)) + '\n'
            
            # استبدال دالة print العادية بالآمنة
            exec_code = code_text.replace("print(", "safe_print(")
            
            # محاكاة التنفيذ
            exec(exec_code, {'__builtins__': {'print': safe_print}}, exec_globals)
            
            output = exec_globals['print_output'].strip()
            self.monitor.update_metric('successful_executions')
            
            if output:
                return f"✅ تم التنفيذ بنجاح. المخرجات:\n{output}"
            else:
                return "✅ تم التنفيذ بنجاح. لا توجد مخرجات."
                
        except Exception as e:
            self.monitor.update_metric('failed_executions')
            error_msg = f"خطأ في التنفيذ: {type(e).__name__} - {e}"
            
            # تسجيل الخطأ في الذاكرة
            self.memory.store_knowledge_item(
                raw_data=f"فشل الكود: {code_text[:50]}... الخطأ: {error_msg}",
                category="المشكلات والأخطاء (Broken_Toys)",
                analysis_summary="فشل كود مُولَّد في التنفيذ الآمن.",
                confidence_score=0.99,
                source_link="Execution_Log"
            )
            return f"❌ فشل التنفيذ: {error_msg}"

    def advanced_text_analysis(self, text: str) -> Dict[str, Any]:
        """تحليل نصي متقدم"""
        tl = text.lower()
        
        if any(word in tl for word in ["اسمي", "عايش", "بحب", "اشتغل"]):
            category = "معلومات شخصية"
            personal_level = 3
            importance = 4
        elif any(word in tl for word in ["أريد", "هدف", "بناء", "مشروع"]):
            category = "الأهداف والمهام (To_Do_List)"
            personal_level = 2
            importance = 5
        elif any(word in tl for word in ["مشكلة", "error", "خطأ", "حل"]):
            category = "المشكلات والأخطاء (Broken_Toys)" 
            personal_level = 1
            importance = 4
        else:
            category = random.choice(CLASSIFICATION_CATEGORIES)
            personal_level = 1
            importance = 3

        return {
            "category": category,
            "summary": f"تحليل: {text[:100]}...",
            "confidence": 0.8,
            "importance": importance,
            "personal_level": personal_level
        }

    def analyze_and_store(self, user_id: str, text: str, source: str = "user_input"):
        """تحليل وتخزين النص"""
        analysis = self.advanced_text_analysis(text)
        print(f"🔍 تحليل: {text[:50]}...")
        
        self.monitor.update_metric('total_interactions')

        self.memory.log_interaction(
            session_id=self.session_id,
            user_id=user_id,
            user_input=text,
            intent_type=analysis["category"]
        )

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
        print(f"🧩 تم تحديث وعيه بنفسه.")

    def classify_intent(self, text: str) -> Dict[str, Any]:
        """مصنف نوايا بسيط"""
        tl = text.lower()
        if any(w in tl for w in ["نظف", "تنظيف", "clean up", "مسح الذاكرة"]):
            return {"intent": "SELF_CONFIG", "action": "CLEANUP", "confidence": 0.9}
        if any(w in tl for w in ["إحصائيات", "تقرير", "stats", "report"]):
            return {"intent": "SELF_CONFIG", "action": "REPORT_STATS", "confidence": 0.9}
        if any(w in tl for w in ["نفذ الكود", "run code", "execute", "نفّذ هذا"]):
            return {"intent": "CODE_EXECUTION", "action": "EXECUTE", "confidence": 0.85}
        if any(w in tl for w in ["جمع بيانات", "crawl", "scrape", "اجمع من"]):
            return {"intent": "WEB_GATHERING", "action": "CRAWL", "confidence": 0.8}
        return {"intent": "CONVERSATION", "action": "RESPOND", "confidence": 0.6}

    def execute_intent(self, user_id: str, user_input: str, intent_result: Dict[str, Any]) -> str:
        intent = intent_result["intent"]
        action = intent_result["action"]
        print(f"🎯 تنفيذ الإجراء: {intent} -> {action}")

        if intent == "SELF_CONFIG" and action == "REPORT_STATS":
            # تقرير سريع من db
            conn = self.memory.get_db_connection()
            c = conn.cursor()
            c.execute("SELECT COUNT(*) FROM knowledge_base")
            kb = c.fetchone()[0]
            c.execute("SELECT COUNT(*) FROM user_long_term_memory WHERE user_id = ?", (user_id,))
            um = c.fetchone()[0]
            conn.close()
            return f"📊 تقرير سريع:\n- معرفة عامة: {kb}\n- ذكريات شخصية: {um}\n- تفاعلات: {self.monitor.metrics['total_interactions']}"
        elif intent == "WEB_GATHERING":
            url_match = re.search(r'https?://[^\s]+', user_input)
            if url_match:
                self.spider.crawl_and_feed([url_match.group(0)])
                return f"🕷️ تم جمع البيانات من {url_match.group(0)}"
            return "❌ لم أجد رابطًا أجمع منه."
        elif intent == "CODE_EXECUTION":
            # حاول تلاقي كود بين ```python ... ```
            code_match = re.search(r"```python(.*?)```", user_input, re.DOTALL)
            if code_match:
                code_text = code_match.group(1).strip()
                return self.execute_code_snippet(code_text)
            return "⚠️ ضع الكود بين ```python ... ``` علشان أنفذه."
        else:
            # محادثة
            prompt = self.build_intelligent_prompt(user_id, user_input)
            return prompt

    def build_intelligent_prompt(self, user_id: str, current_message: str) -> str:
        """بناء برومبت ذكي مع السياق"""
        ctx = self.memory.get_smart_context(user_id, current_message, self.session_id)
        
        # استخدام LLM الذكي للتوليد
        llm_response = self.llm_connector.smart_generate(current_message, ctx)
        
        prompt_parts = []
        prompt_parts.append("SYSTEM: أنت 'SmartFriend' (الإصدار: 2.6) - نظام ذكي منيع وقادر على التنفيذ.")
        prompt_parts.append(f"SYSTEM: {llm_response}")

        if ctx["related_memories"]:
            prompt_parts.append("\n## الذاكرة المُستدلّة (Logical Retrieval):")
            for m in ctx["related_memories"]:
                source_type = "شخصي" if m["source"] == "USER_MEMORY" else "عام"
                prompt_parts.append(f"- [{source_type} {m['category']}] {m['summary'] or m['text']}")

        prompt_parts.append(f"\n## الرسالة الحالية من المستخدم:")
        prompt_parts.append(f"المستخدم: {current_message}")
        prompt_parts.append("\n## ردك المتكامل (باستخدام الذاكرة والمنطق):")
        return "\n".join(prompt_parts)

# =========================================================
# التشغيل اليدوي (لو اتشغل لوحده)
# =========================================================
if __name__ == "__main__":
    system = SmartFriendSystem()
    print(system.monitor.real_time_metrics())
