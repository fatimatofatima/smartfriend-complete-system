#!/usr/bin/env python3
# -*- coding: utf-8 -*-
import sqlite3
from typing import List, Dict, Any

DB_PATH = "/opt/smartfriend-suite/data/smartfriend_unified.db"

def search_simple(query: str, limit: int = 10) -> List[Dict[str, Any]]:
    """بحث بسيط في قاعدة المعرفة"""
    if not query or not query.strip():
        return []
    
    conn = sqlite3.connect(DB_PATH)
    conn.row_factory = sqlite3.Row
    results = []
    
    try:
        # البحث في FTS أولاً
        if table_exists(conn, "kb_fts"):
            cursor = conn.execute('''
                SELECT url, title, substr(content, 1, 200) as snippet, 
                       bm25(kb_fts) as score
                FROM kb_fts 
                WHERE kb_fts MATCH ?
                ORDER BY bm25(kb_fts)
                LIMIT ?
            ''', (query, limit))
            results = [dict(row) for row in cursor.fetchall()]
        
        # إذا لم توجد نتائج، البحث في silver_docs
        if not results and table_exists(conn, "silver_docs"):
            cursor = conn.execute('''
                SELECT url, title, substr(text, 1, 200) as snippet,
                       1.0 as score
                FROM silver_docs
                WHERE text LIKE ? OR title LIKE ?
                ORDER BY promoted_at DESC
                LIMIT ?
            ''', (f'%{query}%', f'%{query}%', limit))
            results = [dict(row) for row in cursor.fetchall()]
            
    except Exception as e:
        print(f"Search error: {e}")
    finally:
        conn.close()
    
    return results

def table_exists(conn, table_name: str) -> bool:
    """التحقق من وجود جدول"""
    try:
        conn.execute(f"SELECT 1 FROM {table_name} LIMIT 1")
        return True
    except:
        return False

def get_search_stats() -> Dict[str, Any]:
    """إحصائيات محرك البحث"""
    conn = sqlite3.connect(DB_PATH)
    stats = {}
    
    try:
        if table_exists(conn, "kb_fts"):
            stats["indexed_documents"] = conn.execute("SELECT COUNT(*) FROM kb_fts").fetchone()[0]
            stats["search_type"] = "FTS5"
        elif table_exists(conn, "silver_docs"):
            stats["indexed_documents"] = conn.execute("SELECT COUNT(*) FROM silver_docs").fetchone()[0]
            stats["search_type"] = "silver_docs"
        else:
            stats["indexed_documents"] = 0
            stats["search_type"] = "none"
    except Exception as e:
        stats["error"] = str(e)
    finally:
        conn.close()
    
    return stats
