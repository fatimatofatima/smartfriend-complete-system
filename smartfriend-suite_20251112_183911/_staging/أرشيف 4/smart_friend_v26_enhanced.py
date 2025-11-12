#!/usr/bin/env python3
# -*- coding: utf-8 -*-

"""
Smart Friend v2.6 Enhanced
- ذاكرة + سبايدر + تنفيذ آمن
- مراقبة حية
- محاكاة LLM
- Controller يعيد التشغيل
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

# محاولة استيراد requests/bs4
try:
    import requests
    from bs4 import BeautifulSoup
    SPIDER_OK = True
except Exception:
    SPIDER_OK = False

DB_NAME = "smart_friend_v2.db"
MAX_DB_SIZE_GB = 25
CLEANUP_THRESHOLD_GB = 20
LLM_API_KEY = "REPLACE_ME"  # لو فضلت كده يشتغل بوضع الذاكرة

CLASSIFICATION_CATEGORIES = [
    "المشكلات والأخطاء (Broken_Toys)",
    "القواعد والتعليمات (The_Rules)",
    "الأدوات والموارد الجديدة (New_Gadgets)",
    "الخبرات السابقة والدروس المستفادة (Past_Lessons)",
    "الأهداف والمهام (To_Do_List)",
]

# =========================
# 1) الذاكرة
# =========================
class AdvancedMemorySystem:
    def __init__(self, db_name: str = DB_NAME):
        self.db_name = db_name
        self._init_db_and_migrate()

    def get_db_connection(self):
        return sqlite3.connect(self.db_name)

    def _init_db_and_migrate(self):
        conn = self.get_db_connection()
        c = conn.cursor()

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
            embedding TEXT,
            date_learned TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
            last_accessed TIMESTAMP DEFAULT CURRENT_TIMESTAMP
        );
        """)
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
            embedding TEXT,
            created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
            last_accessed TIMESTAMP DEFAULT CURRENT_TIMESTAMP
        );
        """)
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

        c.execute("CREATE INDEX IF NOT EXISTS idx_kb_cat ON knowledge_base(category);")
        c.execute("CREATE INDEX IF NOT EXISTS idx_user_mem ON user_long_term_memory(user_id, is_active);")

        conn.commit()
        conn.close()
        print("🧠 DB ready / migrated")

    def _smart_tags(self, text: str) -> str:
        words = re.findall(r"\b\w{3,}\b", text.lower())
        stop = {"هذا","هذه","ذلك","على","إلى","من","في","كان","أو","مع","عن"}
        words = [w for w in words if w not in stop]
        return ",".join(list(dict.fromkeys(words))[:5])

    def _importance(self, text: str, category: str, confidence: float) -> float:
        base = confidence
        if "مهم" in text or "ضروري" in text:
            base += 0.2
        if category == "الأهداف والمهام (To_Do_List)":
            base += 0.2
        return round(min(1.0, base), 3)

    def store_knowledge_item(self, raw_data: str, category: str, analysis_summary: str,
                             confidence_score: float, source_link: str):
        tags = self._smart_tags(raw_data)
        importance = self._importance(raw_data, category, confidence_score)
        emb = "SIM_" + hashlib.md5(raw_data.encode()).hexdigest()[:16]

        conn = self.get_db_connection()
        c = conn.cursor()
        c.execute("""
            INSERT INTO knowledge_base
            (raw_data, category, analysis_summary, confidence_score, source_link,
             importance_score, tags, embedding)
            VALUES (?,?,?,?,?,?,?,?)
        """, (raw_data, category, analysis_summary, confidence_score, source_link,
              importance, tags, emb))
        conn.commit()
        conn.close()
        print(f"📚 KB +1: {category} ({importance})")

    def store_user_memory(self, user_id: str, text: str, category: str,
                          importance: int, summary: str, personal_level: int):
        tags = self._smart_tags(text)
        emb = "SIM_" + hashlib.md5(text.encode()).hexdigest()[:16]
        conn = self.get_db_connection()
        c = conn.cursor()
        c.execute("""
            INSERT INTO user_long_term_memory
            (user_id, raw_text, summary, category, tags, importance, personal_level, is_active, embedding)
            VALUES (?,?,?,?,?,?,?,?,?)
        """, (user_id, text, summary, category, tags, importance, personal_level, 1, emb))

        c.execute("""
            INSERT OR REPLACE INTO usage_stats (user_id, interaction_count, knowledge_items, memory_items, last_active)
            VALUES (
                ?,
                COALESCE((SELECT interaction_count FROM usage_stats WHERE user_id=?),0),
                COALESCE((SELECT knowledge_items FROM usage_stats WHERE user_id=?),0),
                COALESCE((SELECT memory_items FROM usage_stats WHERE user_id=?),0) + 1,
                CURRENT_TIMESTAMP
            )
        """, (user_id, user_id, user_id, user_id))

        conn.commit()
        conn.close()
        print(f"💾 LTM +1 for {user_id}: {category}")

    def log_interaction(self, session_id: str, user_id: str, text: str, intent: str = None, ai_response: str = ""):
        conn = self.get_db_connection()
        c = conn.cursor()
        c.execute("""
            INSERT INTO recent_interactions (session_id, user_id, user_input, ai_response, intent_type)
            VALUES (?,?,?,?,?)
        """, (session_id, user_id, text, ai_response, intent))
        conn.commit()
        conn.close()

    def _infer_category(self, text: str) -> str:
        tl = text.lower()
        if any(k in tl for k in ["خطأ","error","bug","مشكلة"]):
            return "المشكلات والأخطاء (Broken_Toys)"
        if any(k in tl for k in ["عايز","أريد","ابني","هدف","مشروع"]):
            return "الأهداف والمهام (To_Do_List)"
        return "القواعد والتعليمات (The_Rules)"

    def logical_retrieve(self, user_id: str, query: str, limit: int = 5) -> Dict[str, Any]:
        conn = self.get_db_connection()
        c = conn.cursor()
        like = f"%{query}%"
        cat = self._infer_category(query)

        c.execute("""
        SELECT raw_text, summary, category, importance
        FROM user_long_term_memory
        WHERE user_id=? AND is_active=1
          AND (raw_text LIKE ? OR tags LIKE ? OR category=?)
        ORDER BY importance DESC, last_accessed DESC
        LIMIT ?
        """, (user_id, like, like, cat, limit))
        personal = c.fetchall()

        c.execute("""
        SELECT raw_data, analysis_summary, category, confidence_score, importance_score
        FROM knowledge_base
        WHERE raw_data LIKE ? OR tags LIKE ?
        ORDER BY importance_score DESC, confidence_score DESC
        LIMIT ?
        """, (like, like, limit))
        knowledge = c.fetchall()

        c.execute("""
        SELECT user_input, ai_response
        FROM recent_interactions
        WHERE user_id=?
        ORDER BY timestamp DESC
        LIMIT 5
        """, (user_id,))
        recent = c.fetchall()

        conn.close()
        return {
            "personal": [{"text": r[0], "summary": r[1], "category": r[2], "importance": r[3]} for r in personal],
            "knowledge": [{"text": r[0], "summary": r[1], "category": r[2], "conf": r[3], "imp": r[4]} for r in knowledge],
            "recent": [{"input": r[0], "response": r[1]} for r in recent]
        }

    def get_stats(self) -> Dict[str, Any]:
        conn = self.get_db_connection()
        c = conn.cursor()
        c.execute("SELECT COUNT(*) FROM knowledge_base"); kb = c.fetchone()[0]
        c.execute("SELECT COUNT(*) FROM user_long_term_memory WHERE is_active=1"); um = c.fetchone()[0]
        c.execute("SELECT COUNT(*) FROM recent_interactions"); ri = c.fetchone()[0]
        conn.close()
        size_gb = os.path.getsize(self.db_name)/(1024**3) if os.path.exists(self.db_name) else 0
        return {
            "kb": kb,
            "um": um,
            "recent": ri,
            "size_gb": round(size_gb,3)
        }


# =========================
# 2) السبايدر
# =========================
class SmartSpider:
    def __init__(self, system: "SmartFriendSystem", user_id: str = "web_collector"):
        self.system = system
        self.user_id = user_id
        self.min_len = 80
        self.max_len = 2500

    def fetch(self, url: str) -> Optional[str]:
        if not SPIDER_OK:
            return None
        try:
            r = requests.get(url, timeout=10, headers={"User-Agent": "SmartFriendSpider/1.0"})
            if r.status_code != 200:
                return None
            return r.text
        except Exception:
            return None

    def clean_html(self, html: str) -> str:
        soup = BeautifulSoup(html, "html.parser")
        for bad in soup(["script","style","nav","header","footer","aside"]):
            bad.decompose()
        text = soup.get_text(" ", strip=True)
        text = re.sub(r"\s+"," ", text).strip()
        return text

    def crawl_and_feed(self, urls: List[str]):
        urls = list(dict.fromkeys(urls))
        for url in urls:
            # منع التكرار
            conn = self.system.memory.get_db_connection()
            c = conn.cursor()
            c.execute("SELECT 1 FROM knowledge_base WHERE source_link=? LIMIT 1", (url,))
            exists = c.fetchone()
            conn.close()
            if exists:
                print(f"⚠️ skip (exists): {url}")
                continue

            html = self.fetch(url)
            if not html:
                continue
            text = self.clean_html(html)
            if len(text) < self.min_len:
                print(f"⚠️ content short for {url}")
                continue
            if len(text) > self.max_len:
                text = text[:self.max_len] + "..."

            self.system.analyze_and_store(self.user_id, text, source=url)
            time.sleep(1)


# =========================
# 3) مكوّنات الأمان والمراقبة وLLM
# =========================
class EnhancedExecutionController:
    def __init__(self):
        self.sandbox_timeout = 30
        self.allowed_modules = ['math', 'datetime', 'json', 're']
        self.execution_history = []

    def ultra_safe_execute(self, code_text: str) -> Dict[str, Any]:
        dangerous_patterns = [
            r'import\s+os', r'import\s+subprocess', r'__import__',
            r'eval\s*\(', r'exec\s*\(', r'open\s*\('
        ]
        for pattern in dangerous_patterns:
            if re.search(pattern, code_text):
                return {
                    "success": False,
                    "output": f"❌ عملية ممنوعة: {pattern}",
                    "error_type": "SECURITY_VIOLATION"
                }

        try:
            safe_globals = {
                'math': __import__('math'),
                'datetime': __import__('datetime'),
                'json': __import__('json'),
                're': __import__('re'),
                '__builtins__': {}
            }
            output_buffer = []
            safe_globals['print'] = lambda *args: output_buffer.append(' '.join(map(str, args)))
            exec(code_text, safe_globals)
            res = "\n".join(output_buffer)
            exec_id = f"exec_{int(time.time())}"
            self.execution_history.append(exec_id)
            return {
                "success": True,
                "output": res,
                "execution_id": exec_id
            }
        except Exception as e:
            return {
                "success": False,
                "output": f"❌ خطأ تنفيذ: {str(e)}",
                "error_type": type(e).__name__
            }


class SystemMonitor:
    def __init__(self):
        self.metrics = {
            'start_time': datetime.now(),
            'total_executions': 0,
            'successful_executions': 0,
            'failed_executions': 0,
            'last_health_check': None
        }

    def record_exec(self, success: bool):
        self.metrics['total_executions'] += 1
        if success:
            self.metrics['successful_executions'] += 1
        else:
            self.metrics['failed_executions'] += 1

    def real_time_metrics(self) -> str:
        uptime = datetime.now() - self.metrics['start_time']
        success_rate = (self.metrics['successful_executions'] /
                        max(1, self.metrics['total_executions'])) * 100
        return (
            "📊 لوحة المراقبة الحية:\n"
            f"⏰ وقت التشغيل: {uptime}\n"
            f"🔄 إجمالي التنفيذات: {self.metrics['total_executions']}\n"
            f"✅ نجاح: {self.metrics['successful_executions']} ({success_rate:.1f}%)\n"
            f"❌ فشل: {self.metrics['failed_executions']}\n"
            f"🔍 آخر فحص صحة: {self.metrics['last_health_check'] or 'N/A'}\n"
        )


class LLMConnector:
    def __init__(self, api_key: str):
        self.api_key = api_key
        self.fallback_responses = [
            "بناءً على ذاكرتي، أقترح التحقق من توافق الإصدارات.",
            "من تجربتي السابقة، هذا يتطلب تحديث المكتبات.",
            "لاحظت في السجل أن المشكلة تشبه حالة سابقة."
        ]

    def smart_generate(self, prompt: str, context: Dict[str, Any]) -> str:
        if "REPLACE_ME" in self.api_key:
            return "🧠 [وضع الذاكرة] " + self._generate_from_memory(context)
        # هنا مكان الاتصال الحقيقي لو عندك API
        return "🤖 [محاكاة اتصال LLM] تم معالجة البرومبت."

    def _generate_from_memory(self, context: Dict[str, Any]) -> str:
        rel = context.get("personal") or context.get("related_memories")
        if rel:
            first = rel[0]
            return f"تذكرت: {first.get('summary') or first.get('text')}"
        return random.choice(self.fallback_responses)


# =========================
# 4) النظام الرئيسي
# =========================
class SmartFriendSystem:
    def __init__(self):
        self.memory = AdvancedMemorySystem()
        self.spider = SmartSpider(self)
        self.session_id = f"session_{datetime.now().strftime('%Y%m%d_%H%M%S')}"
        print(f"🚀 SmartFriend v2.6 Enhanced ready. session={self.session_id}")

    def text_analysis(self, text: str) -> Dict[str, Any]:
        tl = text.lower()
        if any(k in tl for k in ["اسمي","عايش","بشتغل","وظيفتي","ساكن"]):
            return {"category":"معلومات شخصية","summary":"بيانات تعريفية","confidence":0.9,"importance":5,"personal_level":3}
        if any(k in tl for k in ["أريد","عايز","نفسي","ابني","مشروع","هدف"]):
            return {"category":"الأهداف والمهام (To_Do_List)","summary":"طلب هدف/تنفيذ","confidence":0.85,"importance":4,"personal_level":2}
        if any(k in tl for k in ["error","خطأ","bug","مشكلة","لا يعمل"]):
            return {"category":"المشكلات والأخطاء (Broken_Toys)","summary":"مشكلة تقنية","confidence":0.8,"importance":4,"personal_level":1}
        return {"category":random.choice(CLASSIFICATION_CATEGORIES),"summary":"معلومة عامة","confidence":0.75,"importance":2,"personal_level":1}

    def analyze_and_store(self, user_id: str, text: str, source: str = "user_input"):
        analysis = self.text_analysis(text)
        print(f"🔍 تحليل: {text[:60]}...")
        self.memory.log_interaction(self.session_id, user_id, text, analysis["category"])
        if analysis["personal_level"] >= 2:
            self.memory.store_user_memory(user_id, text, analysis["category"],
                                          analysis["importance"], analysis["summary"],
                                          analysis["personal_level"])
        else:
            self.memory.store_knowledge_item(text, analysis["category"],
                                             analysis["summary"], analysis["confidence"],
                                             source)

    def build_intelligent_prompt(self, user_id: str, message: str) -> str:
        ctx = self.memory.logical_retrieve(user_id, message, limit=5)
        parts = []
        parts.append("SYSTEM: أنت SmartFriend v2.6. استخدم الذاكرة والسياق.")
        parts.append("\n## الذاكرة المستدلّة:")
        for p in ctx["personal"]:
            parts.append(f"- [شخصي] {p['summary'] or p['text']}")
        for k in ctx["knowledge"]:
            parts.append(f"- [معرفة] {k['summary'] or k['text']}")
        parts.append("\n## المحادثة الأخيرة:")
        for r in ctx["recent"]:
            parts.append(f"المستخدم: {r['input']}")
        parts.append("\n## الرسالة الحالية:")
        parts.append(f"المستخدم: {message}")
        parts.append("\n## ردك:")
        return "\n".join(parts)

    def check_system_integrity(self) -> bool:
        try:
            if not os.path.exists(DB_NAME):
                raise FileNotFoundError("DB not found")
            conn = self.memory.get_db_connection()
            conn.cursor().execute("SELECT 1 FROM knowledge_base LIMIT 1")
            conn.close()
            return True
        except Exception as e:
            print(f"❌ INTEGRITY FAIL: {e}")
            return False


# =========================
# 5) الـ Controller المتقدم
# =========================
def process_tasks(system: SmartFriendSystem,
                  monitor: SystemMonitor,
                  llm: LLMConnector,
                  exec_ctrl: EnhancedExecutionController):
    tasks = [
        {"type": "execute", "code": "print(2 + 2)"},
        {"type": "analyze", "text": "مشكلة في الاتصال بقاعدة البيانات"},
        {"type": "generate", "prompt": "عايز خطة لتسريع REST API"}
    ]
    for task in tasks:
        if task["type"] == "execute":
            res = exec_ctrl.ultra_safe_execute(task["code"])
            monitor.record_exec(res["success"])
            print(f"⚡ نتيجة التنفيذ: {res['output']}")
        elif task["type"] == "analyze":
            system.analyze_and_store("controller_user", task["text"], source="controller")
        elif task["type"] == "generate":
            ctx = system.memory.logical_retrieve("controller_user", task["prompt"], 3)
            txt = llm.smart_generate(task["prompt"], ctx)
            print(f"🤖 LLM: {txt}")


def advanced_system_controller():
    max_retries = 3
    retry = 0
    while retry < max_retries:
        try:
            system = SmartFriendSystem()
            monitor = SystemMonitor()
            llm = LLMConnector(LLM_API_KEY)
            exec_ctrl = EnhancedExecutionController()

            # تهيئة ببياناتك اللي شغال عليها
            system.analyze_and_store("user_001", "اسمي يوسف وعايش في جدة وبشتغل داتا أنالست.")
            system.analyze_and_store("user_001", "أريد تبني نظام ذكاء اصطناعي بذاكرة مستمرة ثلاثية الطبقات.")
            system.analyze_and_store("user_001", "واجهت مشكلة error 500 عند استدعاء REST API.")

            if SPIDER_OK:
                system.spider.crawl_and_feed([
                    "https://www.python.org/",
                    "https://docs.python.org/3/"
                ])
            else:
                print("⚠️ spider disabled (no requests/bs4)")

            print("🛡️ نظام التحكم المتقدم يعمل (إصدار 2.6+)")
            while True:
                if not system.check_system_integrity():
                    raise SystemError("integrity check failed")

                monitor.metrics['last_health_check'] = datetime.now()

                process_tasks(system, monitor, llm, exec_ctrl)

                print(monitor.real_time_metrics())

                time.sleep(10)

        except KeyboardInterrupt:
            print("👋 تم الإيقاف يدويًا.")
            break
        except Exception as e:
            retry += 1
            print(f"🔄 إعادة المحاولة {retry}/{max_retries}: {e}")
            time.sleep(5)

    if retry >= max_retries:
        print("🛑 توقف النظام بعد استنفاد المحاولات.")


if __name__ == "__main__":
    advanced_system_controller()
