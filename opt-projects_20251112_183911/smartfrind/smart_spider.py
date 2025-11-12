#!/usr/bin/env python3
# -*- coding: utf-8 -*-
import re
import time
import hashlib
import requests
import sqlite3
import json
from datetime import datetime
from urllib.parse import urljoin, urlparse
from bs4 import BeautifulSoup

# تكوين النظام
DB_PATH = "/var/lib/smartfrind/smart_memory.db"
API_BASE = "http://127.0.0.1:8210"

# مصادر الزحف المعتمدة
SOURCES_CANON = [
    "https://realpython.com",
    "https://docs.python.org/3/tutorial/",
    "https://scikit-learn.org/stable/user_guide.html",
    "https://kubernetes.io/docs",
    "https://fastapi.tiangolo.com"
]

def connect_db():
    """الاتصال بقاعدة البيانات"""
    return sqlite3.connect(DB_PATH, check_same_thread=False)

def get_current_count():
    """الحصول على عدد السجلات الحالي"""
    conn = connect_db()
    cursor = conn.cursor()
    cursor.execute("SELECT COUNT(*) FROM ai_memory")
    count = cursor.fetchone()[0]
    conn.close()
    return count

def insert_knowledge_direct(title, text, category="web_content", source_link=""):
    """إدخال مباشر في قاعدة البيانات"""
    try:
        conn = connect_db()
        cursor = conn.cursor()
        
        # إنشاء بصمة للمحتوى لمنع التكرار
        content_hash = hashlib.sha1((title + text[:500]).encode('utf-8')).hexdigest()
        
        # التحقق من عدم وجود محتوى مكرر
        cursor.execute("SELECT id FROM ai_memory WHERE content_hash = ?", (content_hash,))
        if cursor.fetchone():
            return False
        
        # إدخال البيانات
        cursor.execute('''
            INSERT INTO ai_memory (question, answer, category, source, content_hash, created_at)
            VALUES (?, ?, ?, ?, ?, ?)
        ''', (title, text, category, source_link, content_hash, datetime.now().isoformat()))
        
        conn.commit()
        conn.close()
        return True
    except Exception as e:
        print(f"❌ خطأ في الإدخال: {e}")
        return False

def fetch_url(url):
    """جلب محتوى URL"""
    try:
        headers = {
            'User-Agent': 'Mozilla/5.0 (compatible; SmartSpider/1.0)'
        }
        response = requests.get(url, headers=headers, timeout=10)
        response.raise_for_status()
        return response.text
    except Exception as e:
        print(f"❌ فشل جلب {url}: {e}")
        return None

def extract_content(html, url):
    """استخراج المحتوى من HTML"""
    try:
        soup = BeautifulSoup(html, 'html.parser')
        
        # إزالة العناصر غير المرغوبة
        for element in soup(["script", "style", "nav", "footer"]):
            element.decompose()
        
        title = soup.find('title')
        title_text = title.get_text().strip() if title else "No Title"
        
        # استخراج النص الرئيسي
        text_elements = soup.find_all(['p', 'h1', 'h2', 'h3', 'li'])
        content_text = ' '.join([elem.get_text().strip() for elem in text_elements])
        
        return title_text, content_text[:2000]  # تقليل الطول للأداء
    except Exception as e:
        print(f"❌ خطأ في استخراج المحتوى: {e}")
        return "No Title", ""

def crawl(sources, max_pages=20, delay=1.0):
    """الزحف من مصادر متعددة"""
    print("🚀 بدء السبايدر الذكي...")
    initial_count = get_current_count()
    print(f"📊 عدد السجلات قبل الزحف: {initial_count}")
    
    imported_count = 0
    
    for source in sources:
        if imported_count >= max_pages:
            break
            
        print(f"🔍 معالجة: {source}")
        html = fetch_url(source)
        if not html:
            continue
            
        title, content = extract_content(html, source)
        if content and len(content) > 100:  # تصفية المحتوى القصير
            if insert_knowledge_direct(title, content, "programming", source):
                imported_count += 1
                print(f"✅ [{imported_count}] تم استيراد: {title}")
        
        time.sleep(delay)  # احترام الخوادم
    
    final_count = get_current_count()
    print(f"🎉 اكتمل الزحف بنجاح!")
    print(f"📥 تم استيراد: {imported_count} صفحة جديدة")
    print(f"📊 الإجمالي النهائي: {final_count} سجل")
    print(f"📈 الزيادة: {imported_count} سجل")
    
    return imported_count

def focused_crawl(topic, max_pages=15):
    """زحف مركز على موضوع معين"""
    print(f"🎯 بدء الزحف المركز على: {topic}")
    
    # بحث مبدئي في مصادر معروفة
    search_sources = [
        f"https://realpython.com/search?q={topic}",
        f"https://docs.python.org/3/search.html?q={topic}",
    ]
    
    return crawl(search_sources, max_pages=max_pages)

if __name__ == "__main__":
    # الزحف التلقائي
    crawl(SOURCES_CANON, max_pages=15, delay=1.5)
