#!/usr/bin/env python3
# -*- coding: utf-8 -*-

import sqlite3
import requests
from bs4 import BeautifulSoup
import re
import time
from datetime import datetime
from typing import List, Dict, Any, Optional
import os
import random

DB_NAME = "smart_friend_memory.db"

CLASSIFICATION_CATEGORIES = [
    "المشكلات والأخطاء (Broken_Toys)",
    "القواعد والتعليمات (The_Rules)",
    "الأدوات والموارد الجديدة (New_Gadgets)",
    "الخبرات السابقة والدروس المستفادة (Past_Lessons)",
    "الأهداف والمهام (To_Do_List)",
]

# ========= 1) طبقة الذاكرة (مختصرة من سكربتك) =========
class SmartFriendMemory:
    def __init__(self, db_name: str = DB_NAME):
        self.db_name = db_name
        self._init_db()

    def _init_db(self):
        conn = sqlite3.connect(self.db_name)
        cur = conn.cursor()

        cur.execute("""
        CREATE TABLE IF NOT EXISTS knowledge_base (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            raw_data TEXT,
            category TEXT NOT NULL,
            analysis_summary TEXT,
            confidence_score REAL,
            source_link TEXT,
            date_learned TIMESTAMP DEFAULT CURRENT_TIMESTAMP
        );
        """)
        cur.execute("""
        CREATE TABLE IF NOT EXISTS long_term_memory (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            user_id TEXT NOT NULL,
            raw_text TEXT NOT NULL,
            summary TEXT,
            category TEXT NOT NULL,
            tags TEXT,
            importance INTEGER DEFAULT 1,
            personal_level INTEGER DEFAULT 1,
            created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
            last_accessed TIMESTAMP DEFAULT CURRENT_TIMESTAMP
        );
        """)
        cur.execute("""
        CREATE TABLE IF NOT EXISTS conversation_memory (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            user_id TEXT NOT NULL,
            message_text TEXT NOT NULL,
            role TEXT NOT NULL,
            timestamp TIMESTAMP DEFAULT CURRENT_TIMESTAMP
        );
        """)
        cur.execute("CREATE INDEX IF NOT EXISTS idx_kb_cat ON knowledge_base(category, confidence_score)")
        cur.execute("CREATE INDEX IF NOT EXISTS idx_ltm_user ON long_term_memory(user_id, importance)")
        cur.execute("CREATE INDEX IF NOT EXISTS idx_conv_user ON conversation_memory(user_id, timestamp)")
        conn.commit()
        conn.close()

    def _conn(self):
        return sqlite3.connect(self.db_name)

    def _extract_tags(self, text: str) -> str:
        stop = {"في", "على", "من", "إلى", "أن", "هذا", "هذه", "كان", "يكون"}
        words = [w for w in text.split() if len(w) > 2 and w not in stop]
        return ",".join(words[:5])

    def analyze_text(self, text: str) -> Dict[str, Any]:
        tl = text.lower()
        if any(k in tl for k in ["اسمي", "انا", "أعيش", "أعمل", "عمري", "وظيفتي"]):
            return {"category": "معلومات شخصية", "importance": 5, "personal_level": 3, "confidence": 0.9}
        if any(k in tl for k in ["أحب", "أفضل", "اكره", "لا أحب", "مفضل"]):
            return {"category": "التفضيلات الشخصية", "importance": 4, "personal_level": 2, "confidence": 0.85}
        if any(k in tl for k in ["خطأ", "error", "bug", "exception", "فشل", "مشكلة"]):
            return {"category": "المشكلات والأخطاء (Broken_Toys)", "importance": 3, "personal_level": 1, "confidence": 0.8}
        if any(k in tl for k in ["قاعدة", "تعليمات", "rule", "policy"]):
            return {"category": "القواعد والتعليمات (The_Rules)", "importance": 3, "personal_level": 1, "confidence": 0.8}
        if any(k in tl for k in ["إصدار", "مكتبة", "tool", "library", "جديد"]):
            return {"category": "الأدوات والموارد الجديدة (New_Gadgets)", "importance": 2, "personal_level": 1, "confidence": 0.75}
        if len(text.split()) > 25:
            return {"category": "الخبرات السابقة والدروس المستفادة (Past_Lessons)", "importance": 3, "personal_level": 1, "confidence": 0.8}
        return {
            "category": random.choice(CLASSIFICATION_CATEGORIES),
            "importance": 2,
            "personal_level": 1,
            "confidence": 0.7,
        }

    def store_knowledge(self, data: Dict[str, Any]):
        conn = self._conn()
        cur = conn.cursor()
        cur.execute("""
        INSERT INTO knowledge_base (raw_data, category, analysis_summary, confidence_score, source_link)
        VALUES (?, ?, ?, ?, ?);
        """, (
            data["raw_data"],
            data["category"],
            data["analysis_summary"],
            data["confidence_score"],
            data["source_link"],
        ))
        conn.commit()
        conn.close()

    def store_personal(self, user_id: str, text: str, category: str,
                       summary: str, importance: int, personal_level: int):
        conn = self._conn()
        cur = conn.cursor()
        tags = self._extract_tags(text)
        cur.execute("""
        INSERT INTO long_term_memory (user_id, raw_text, summary, category, tags, importance, personal_level)
        VALUES (?, ?, ?, ?, ?, ?, ?);
        """, (user_id, text, summary, category, tags, importance, personal_level))
        conn.commit()
        conn.close()

    def process_input(self, user_id: str, text: str, source: str = ""):
        analysis = self.analyze_text(text)
        summary = f"تحليل آلي: {analysis['category']}."
        if analysis["personal_level"] >= 2:
            self.store_personal(
                user_id=user_id,
                text=text,
                category=analysis["category"],
                summary=summary,
                importance=analysis["importance"],
                personal_level=analysis["personal_level"],
            )
        else:
            self.store_knowledge({
                "raw_data": text,
                "category": analysis["category"],
                "analysis_summary": summary,
                "confidence_score": analysis["confidence"],
                "source_link": source or "spider",
            })

    def build_prompt(self, user_id: str, current_message: str) -> str:
        conn = self._conn()
        cur = conn.cursor()
        cur.execute("""
        SELECT raw_text, summary, category, importance
        FROM long_term_memory
        WHERE user_id = ?
        ORDER BY importance DESC, created_at DESC
        LIMIT 5;
        """, (user_id,))
        personal = cur.fetchall()

        cur.execute("""
        SELECT raw_data, analysis_summary, category
        FROM knowledge_base
        ORDER BY date_learned DESC
        LIMIT 5;
        """)
        kb = cur.fetchall()
        conn.close()

        parts = []
        parts.append("SYSTEM: انت وكيل يساعد المستخدم.")
        if personal:
            parts.append("MEMORY (personal):")
            for r in personal:
                parts.append(f"- {r[1] or r[0]} [{r[2]}]")
        if kb:
            parts.append("MEMORY (knowledge):")
            for r in kb:
                parts.append(f"- {r[1]} [{r[2]}]")
        parts.append(f"USER: {current_message}")
        parts.append("ASSISTANT:")
        return "\n".join(parts)


# ========= 2) السبايدر الذكي =========
class SmartSpider:
    def __init__(self, memory: SmartFriendMemory, user_id: str = "crawler"):
        self.memory = memory
        self.user_id = user_id
        self.max_chars = 2500  # لا تخزن صفحات هادرة
        self.min_chars = 80    # لا تخزن ضوضاء
        self.allowed_content_types = ("text/html", "text/plain")

    def fetch(self, url: str) -> Optional[str]:
        try:
            r = requests.get(url, timeout=10, headers={"User-Agent": "SmartSpider/1.0"})
            ct = r.headers.get("Content-Type", "")
            if not any(t in ct for t in self.allowed_content_types):
                print(f"⚠️ تجاهل {url}: نوع المحتوى {ct}")
                return None
            if r.status_code != 200:
                print(f"⚠️ فشل {url}: {r.status_code}")
                return None
            return r.text
        except Exception as e:
            print(f"⚠️ خطأ جلب {url}: {e}")
            return None

    def clean_html(self, html: str) -> str:
        soup = BeautifulSoup(html, "html.parser")
        for tag in soup(["script", "style", "noscript"]):
            tag.decompose()
        text = soup.get_text(separator=" ")
        # ضغط
        text = re.sub(r"\s+", " ", text).strip()
        return text

    def should_store(self, text: str) -> bool:
        if not text:
            return False
        if len(text) < self.min_chars:
            return False
        if "copyright" in text.lower():
            return False
        return True

    def crawl_and_store(self, urls: List[str]):
        for url in urls:
            print(f"\n🌐 جمع: {url}")
            html = self.fetch(url)
            if not html:
                continue
            text = self.clean_html(html)
            if len(text) > self.max_chars:
                text = text[:self.max_chars]
            if not self.should_store(text):
                print("⚠️ محتوى غير مناسب للتخزين")
                continue
            # مرره للذاكرة
            self.memory.process_input(self.user_id, text, source=url)
            # راحة بسيطة
            time.sleep(1)


# ========= 3) تشغيل متكامل =========
def main():
    memory = SmartFriendMemory()

    # 1. بيانات يدويّة يتعلّمها فورًا
    memory.process_input("user_001", "اسمي سامي واحب البايثون واشتغل في تحليل البيانات.", source="manual")
    memory.process_input("user_001", "أريد تبسيط تخزين المعرفة عشان اوصل لها اثناء المحادثة.", source="manual")

    # 2. السبايدر يجمع ويغذي
    spider = SmartSpider(memory, user_id="web_collector")
    urls = [
        "https://www.python.org/",
        "https://pandas.pydata.org/",
    ]
    spider.crawl_and_store(urls)

    # 3. بناء prompt بعد التعلم
    prompt = memory.build_prompt("user_001", "عايز تلخصلي اللي اتعلمته عن البايثون")
    print("\n===== PROMPT جاهز =====")
    print(prompt)


if __name__ == "__main__":
    main()
