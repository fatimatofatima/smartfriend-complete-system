import re, math, sqlite3
from typing import List, Dict, Any

def arabic_aware_search(query: str, top_k: int = 5) -> List[Dict[str, Any]]:
    """بحث محسّن يدعم اللغة العربية"""
    conn = sqlite3.connect("/opt/smartfrind/data/memory.sqlite")
    conn.row_factory = sqlite3.Row
    
    try:
        # تنظيف الاستعلام للبحث الآمن
        clean_query = re.sub(r'[^\w\u0600-\u06FF\s]', ' ', query).strip()
        
        # البحث باستخدام FTS
        rows = conn.execute("""
            SELECT kb.id, kb.title, kb.source_link AS src, kb.raw_data,
                   kb.importance_score, bm25(kb_fts) AS rank
            FROM kb_fts 
            JOIN knowledge_base kb ON kb_fts.rowid = kb.id
            WHERE kb_fts MATCH ? AND kb.deleted_at IS NULL
            ORDER BY rank, kb.importance_score DESC
            LIMIT ?
        """, (clean_query, top_k * 3)).fetchall()
        
        if not rows:
            # محاولة بديلة: البحث بالكلمات الرئيسية
            words = [w for w in re.findall(r'[\w\u0600-\u06FF]{3,}', query.lower())]
            if words:
                like_conditions = " OR ".join([f"raw_data LIKE '%{w}%'" for w in words[:3]])
                rows = conn.execute(f"""
                    SELECT id, title, source_link AS src, raw_data, importance_score, 5.0 as rank
                    FROM knowledge_base 
                    WHERE ({like_conditions}) AND deleted_at IS NULL
                    ORDER BY importance_score DESC
                    LIMIT ?
                """, (top_k,)).fetchall()
        
        # تحضير النتائج
        results = []
        for r in rows:
            results.append({
                "id": r["id"],
                "title": r["title"],
                "src": r["src"] or "",
                "text": (r["raw_data"] or "")[:1500],
                "score": float(r["importance_score"] or 0.5),
                "rank": -float(r["rank"] or 0)
            })
        
        return results[:top_k]
        
    except Exception as e:
        print(f"بحث error: {e}")
        return []
    finally:
        conn.close()

def enhanced_retrieve(query: str, top_k: int = 5) -> List[Dict[str, Any]]:
    """استرجاع محسّن مع دعم عربي كامل"""
    # البحث الأساسي
    results = arabic_aware_search(query, top_k * 2)
    
    if not results:
        return []
    
    # تحسين الترتيب بناء على التشابه الدلالي البسيط
    query_terms = set(re.findall(r'[\w\u0600-\u06FF]{3,}', query.lower()))
    
    for result in results:
        text_terms = set(re.findall(r'[\w\u0600-\u06FF]{3,}', (result.get("text", "") + " " + result.get("title", "")).lower()))
        overlap = len(query_terms & text_terms)
        total = len(query_terms | text_terms) or 1
        semantic_score = overlap / total
        
        # دمج النقاط: الجودة + التشابه الدلالي + الترتيب
        result["final_score"] = (
            0.4 * result["score"] + 
            0.4 * semantic_score + 
            0.2 * (1.0 - (result["rank"] / 100.0))
        )
    
    # الترتيب النهائي
    results.sort(key=lambda x: x["final_score"], reverse=True)
    return results[:top_k]
