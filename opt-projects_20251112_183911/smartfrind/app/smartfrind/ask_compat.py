from fastapi import APIRouter, Query, HTTPException
from pydantic import BaseModel
import sqlite3
import re

router = APIRouter()

DB_PATH = "/var/lib/smartfrind/smart_memory.db"

class AskRequest(BaseModel):
    q: str = ""
    question: str = ""

def smart_search(query: str, limit: int = 3):
    """بحث ذكي في قاعدة البيانات"""
    try:
        conn = sqlite3.connect(DB_PATH, check_same_thread=False)
        cursor = conn.cursor()
        
        # تنظيف الاستعلام
        clean_query = re.sub(r'[^\w\s\u0600-\u06FF]', ' ', query).strip()
        if not clean_query:
            return []
        
        # البحث باستخدام LIKE (أكثر موثوقية)
        search_term = f'%{clean_query}%'
        
        cursor.execute("""
            SELECT user_input, ai_response, category
            FROM ai_memory 
            WHERE user_input LIKE ? OR ai_response LIKE ? OR category LIKE ?
            ORDER BY 
                CASE 
                    WHEN user_input LIKE ? THEN 1
                    WHEN ai_response LIKE ? THEN 2 
                    ELSE 3
                END,
                id DESC
            LIMIT ?
        """, (search_term, search_term, search_term, search_term, search_term, limit))
        
        results = []
        for row in cursor.fetchall():
            results.append({
                'user_input': row[0] or '',
                'ai_response': row[1] or '',
                'category': row[2] or 'general'
            })
        
        conn.close()
        return results
        
    except Exception as e:
        print(f"Search error: {e}")
        return []

@router.get("/ask")
def ask_get(q: str = Query(..., min_length=1)):
    """واجهة GET /ask"""
    try:
        if not q or len(q.strip()) < 1:
            return {"ok": False, "error": "لم يتم تقديم سؤال"}
        
        results = smart_search(q.strip(), 3)
        
        if results:
            # أفضل نتيجة
            best_match = results[0]
            answer = best_match.get('ai_response') or best_match.get('user_input', '')
            
            return {
                "ok": True,
                "answer": answer[:500],
                "source": "memory",
                "results_count": len(results),
                "category": best_match.get('category', 'general')
            }
        else:
            return {
                "ok": True,
                "answer": "لم أجد معلومات عن هذا السؤال في ذاكرتي. حاول صياغة السؤال بشكل مختلف أو استخدام كلمات مفتاحية أخرى.",
                "source": "fallback",
                "results_count": 0
            }
            
    except Exception as e:
        return {
            "ok": False,
            "error": f"خطأ في البحث: {str(e)}"
        }

@router.post("/ask")
def ask_post(request: AskRequest):
    """واجهة POST /ask"""
    try:
        # استخلاص السؤال
        question = request.q or request.question
        if not question or len(question.strip()) < 1:
            return {"ok": False, "error": "لم يتم تقديم سؤال"}
        
        results = smart_search(question.strip(), 3)
        
        if results:
            best_match = results[0]
            answer = best_match.get('ai_response') or best_match.get('user_input', '')
            
            return {
                "ok": True,
                "answer": answer[:500],
                "source": "memory",
                "results_count": len(results),
                "category": best_match.get('category', 'general')
            }
        else:
            return {
                "ok": True,
                "answer": "لم أجد معلومات عن هذا السؤال في ذاكرتي. حاول صياغة السؤال بشكل مختلف أو استخدام كلمات مفتاحية أخرى.",
                "source": "fallback", 
                "results_count": 0
            }
            
    except Exception as e:
        return {
            "ok": False,
            "error": f"خطأ في المعالجة: {str(e)}"
        }
