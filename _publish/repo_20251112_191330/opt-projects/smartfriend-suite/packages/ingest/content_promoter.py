#!/usr/bin/env python3
"""
ContentPromoter - ترقية المحتوى من Bronze إلى Silver إلى Gold
"""
import sqlite3
import hashlib
from datetime import datetime
from typing import List, Dict
import html2text

class ContentPromoter:
    def __init__(self, db_path: str):
        self.db_path = db_path
    
    def bronze_to_silver(self):
        """ترقية من Bronze إلى Silver"""
        conn = sqlite3.connect(self.db_path)
        
        # إنشاء جدول Silver إذا لم يكن موجوداً
        conn.execute('''
            CREATE TABLE IF NOT EXISTS silver_docs(
                url TEXT PRIMARY KEY,
                promoted_at TEXT NOT NULL,
                title TEXT,
                content_hash TEXT,
                text TEXT
            )
        ''')
        
        # معالجة الصفحات الجديدة
        new_pages = conn.execute('''
            SELECT bp.url, bp.title, bp.html, bp.content_hash
            FROM bronze_pages bp
            LEFT JOIN silver_docs sd ON bp.url = sd.url
            WHERE sd.url IS NULL
        ''').fetchall()
        
        h = html2text.HTML2Text()
        h.ignore_links = False
        h.ignore_images = True
        
        promoted_count = 0
        for url, title, html, content_hash in new_pages:
            try:
                # تحويل HTML إلى نص
                text_content = h.handle(html)
                
                # حفظ في Silver
                conn.execute('''
                    INSERT INTO silver_docs 
                    (url, promoted_at, title, content_hash, text)
                    VALUES (?, ?, ?, ?, ?)
                ''', (url, datetime.now().isoformat(), title, content_hash, text_content))
                
                promoted_count += 1
            except Exception as e:
                print(f"خطأ في ترقية {url}: {e}")
        
        conn.commit()
        conn.close()
        return promoted_count
    
    def silver_to_gold(self):
        """ترقية من Silver إلى Gold (Knowledge Base)"""
        conn = sqlite3.connect(self.db_path)
        
        # إنشاء جدول المعرفة إذا لم يكن موجوداً
        conn.execute('''
            CREATE TABLE IF NOT EXISTS knowledge_base(
                url TEXT PRIMARY KEY,
                title TEXT,
                content TEXT,
                promoted_at TEXT NOT NULL,
                content_hash TEXT,
                quality_score REAL DEFAULT 1.0
            )
        ''')
        
        # إنشاء فهرس FTS
        conn.execute('''
            CREATE VIRTUAL TABLE IF NOT EXISTS kb_fts USING fts5(
                url, title, content,
                tokenize='porter unicode61'
            )
        ''')
        
        # معالجة المستندات الجديدة
        new_docs = conn.execute('''
            SELECT sd.url, sd.title, sd.text, sd.content_hash
            FROM silver_docs sd
            LEFT JOIN knowledge_base kb ON sd.url = kb.url
            WHERE kb.url IS NULL
        ''').fetchall()
        
        promoted_count = 0
        for url, title, text, content_hash in new_docs:
            try:
                # تطبيق معايير الجودة
                quality_score = self._calculate_quality(text)
                
                if quality_score >= 0.3:  # حد أدنى للجودة
                    # حفظ في Knowledge Base
                    conn.execute('''
                        INSERT INTO knowledge_base 
                        (url, title, content, promoted_at, content_hash, quality_score)
                        VALUES (?, ?, ?, ?, ?, ?)
                    ''', (url, title, text, datetime.now().isoformat(), content_hash, quality_score))
                    
                    # إضافة إلى فهرس البحث
                    conn.execute('''
                        INSERT INTO kb_fts (url, title, content)
                        VALUES (?, ?, ?)
                    ''', (url, title, text))
                    
                    promoted_count += 1
            except Exception as e:
                print(f"خطأ في ترقية {url} إلى الذهبي: {e}")
        
        conn.commit()
        conn.close()
        return promoted_count
    
    def _calculate_quality(self, text: str) -> float:
        """حساب جودة النص"""
        if not text or len(text.strip()) < 100:
            return 0.0
        
        # حساب درجات الجودة
        score = 0.0
        
        # طول النص
        text_length = len(text)
        if text_length > 1000:
            score += 0.3
        elif text_length > 500:
            score += 0.2
        elif text_length > 200:
            score += 0.1
        
        # تنوع المحتوى (عدد الكلمات الفريدة)
        words = text.split()
        unique_words = set(words)
        diversity = len(unique_words) / len(words) if words else 0
        score += diversity * 0.3
        
        # هيكلة النص (وجود فقرات)
        paragraphs = text.split('\n\n')
        if len(paragraphs) > 3:
            score += 0.2
        
        # علامات الجودة
        quality_indicators = ['#', '##', '###', '```', 'import', 'def ', 'class ']
        for indicator in quality_indicators:
            if indicator in text:
                score += 0.1
                break
        
        return min(score, 1.0)

if __name__ == "__main__":
    import sys
    if len(sys.argv) != 2:
        print("استخدام: content_promoter.py <db_path>")
        sys.exit(1)
    
    promoter = ContentPromoter(sys.argv[1])
    
    silver_count = promoter.bronze_to_silver()
    gold_count = promoter.silver_to_gold()
    
    print(f"تم ترقية {silver_count} مستند إلى Silver")
    print(f"تم ترقية {gold_count} مستند إلى Gold")
