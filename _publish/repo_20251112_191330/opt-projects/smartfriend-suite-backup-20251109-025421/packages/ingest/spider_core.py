#!/usr/bin/env python3
"""
SpiderCore - نظام الزحف الذكي المتعدد الخيوط
"""
import asyncio
import aiohttp
import sqlite3
import hashlib
from urllib.parse import urljoin, urlparse
from typing import List, Set, Dict, Optional
from datetime import datetime
import html2text
import yaml
import os

class SpiderCore:
    def __init__(self, config_path: str, db_path: str):
        self.config_path = config_path
        self.db_path = db_path
        self.config = self._load_config()
        self.visited: Set[str] = set()
        self.session: Optional[aiohttp.ClientSession] = None
        
    def _load_config(self):
        """تحميل إعدادات الزحف"""
        with open(self.config_path, 'r', encoding='utf-8') as f:
            return yaml.safe_load(f) or {}
    
    def _init_db(self):
        """تهيئة قاعدة البيانات"""
        conn = sqlite3.connect(self.db_path)
        conn.executescript('''
            CREATE TABLE IF NOT EXISTS bronze_pages(
                url TEXT PRIMARY KEY,
                fetched_at TEXT NOT NULL,
                status_code INTEGER,
                content_hash TEXT,
                title TEXT,
                html TEXT,
                src_seed TEXT,
                depth INTEGER
            );
            CREATE TABLE IF NOT EXISTS ingest_runs(
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                started_at TEXT NOT NULL,
                finished_at TEXT,
                seeds_count INTEGER,
                pages_fetched INTEGER,
                status TEXT
            );
        ''')
        conn.commit()
        conn.close()
    
    async def fetch_url(self, session: aiohttp.ClientSession, url: str, depth: int = 0) -> Optional[Dict]:
        """جلب URL مع معالجة الأخطاء"""
        try:
            async with session.get(url, timeout=aiohttp.ClientTimeout(total=30)) as response:
                if response.status == 200:
                    html = await response.text()
                    title = self._extract_title(html)
                    content_hash = hashlib.sha256(html.encode('utf-8')).hexdigest()
                    
                    return {
                        'url': url,
                        'status_code': response.status,
                        'title': title,
                        'html': html,
                        'content_hash': content_hash,
                        'depth': depth
                    }
        except Exception as e:
            print(f"خطأ في جلب {url}: {e}")
        
        return None
    
    def _extract_title(self, html: str) -> str:
        """استخراج العنوان من HTML"""
        import re
        title_match = re.search(r'<title[^>]*>(.*?)</title>', html, re.IGNORECASE)
        return title_match.group(1).strip() if title_match else "بدون عنوان"
    
    def _extract_links(self, html: str, base_url: str) -> List[str]:
        """استخراج الروابط من HTML"""
        import re
        links = []
        pattern = r'href=["\'](.*?)["\']'
        
        for match in re.finditer(pattern, html):
            link = match.group(1)
            absolute_url = urljoin(base_url, link)
            
            # تصفية الروابط
            if self._is_valid_url(absolute_url):
                links.append(absolute_url)
        
        return list(set(links))
    
    def _is_valid_url(self, url: str) -> bool:
        """التحقق من صحة URL"""
        parsed = urlparse(url)
        allowed_domains = self.config.get('allowed_domains', [])
        
        if not parsed.netloc:
            return False
        
        if allowed_domains and parsed.netloc not in allowed_domains:
            return False
            
        # استبعاد أنواع الملفات
        excluded_ext = ['.pdf', '.jpg', '.png', '.zip', '.exe']
        if any(url.lower().endswith(ext) for ext in excluded_ext):
            return False
            
        return True
    
    async def run(self):
        """تشغيل عملية الزحف"""
        self._init_db()
        self.session = aiohttp.ClientSession()
        
        try:
            seeds = self.config.get('seeds', [])
            max_depth = self.config.get('max_depth', 2)
            max_pages = self.config.get('max_pages', 100)
            
            print(f"بدء الزحف من {len(seeds)} بذرة، عمق {max_depth}")
            
            # بدء جيل البذور
            queue = asyncio.Queue()
            for seed in seeds:
                await queue.put((seed, 0))
            
            fetched_count = 0
            tasks = []
            
            while not queue.empty() and fetched_count < max_pages:
                url, depth = await queue.get()
                
                if url in self.visited:
                    continue
                    
                self.visited.add(url)
                
                # جلب الصفحة
                task = asyncio.create_task(self.fetch_url(self.session, url, depth))
                tasks.append(task)
                
                fetched_count += 1
                
                # إذا لم نصل للعمق الأقصى، استخراج المزيد من الروابط
                if depth < max_depth:
                    page_data = await task
                    if page_data:
                        links = self._extract_links(page_data['html'], url)
                        for link in links:
                            if link not in self.visited:
                                await queue.put((link, depth + 1))
            
            # حفظ النتائج
            await self._save_results(tasks)
            
        finally:
            await self.session.close()
    
    async def _save_results(self, tasks):
        """حفظ نتائج الزحف"""
        conn = sqlite3.connect(self.db_path)
        
        for task in tasks:
            try:
                result = await task
                if result:
                    conn.execute('''
                        INSERT OR REPLACE INTO bronze_pages 
                        (url, fetched_at, status_code, content_hash, title, html, src_seed, depth)
                        VALUES (?, ?, ?, ?, ?, ?, ?, ?)
                    ''', (
                        result['url'],
                        datetime.now().isoformat(),
                        result['status_code'],
                        result['content_hash'],
                        result['title'],
                        result['html'],
                        'seed',
                        result['depth']
                    ))
            except Exception as e:
                print(f"خطأ في حفظ النتائج: {e}")
        
        conn.commit()
        conn.close()

if __name__ == "__main__":
    import sys
    if len(sys.argv) != 3:
        print("استخدام: spider_core.py <config_path> <db_path>")
        sys.exit(1)
    
    spider = SpiderCore(sys.argv[1], sys.argv[2])
    asyncio.run(spider.run())
