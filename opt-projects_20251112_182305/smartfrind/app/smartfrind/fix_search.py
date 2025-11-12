import sqlite3
import re

DB_PATH = "/var/lib/smartfrind/smart_memory.db"

def test_search():
    """اختبار آلية البحث الحالية"""
    conn = sqlite3.connect(DB_PATH)
    cursor = conn.cursor()
    
    # اختبار استعلامات مختلفة
    test_queries = [
        "python",
        "git", 
        "documentation",
        "numpy",
        "guide"
    ]
    
    for query in test_queries:
        print(f"\n=== اختبار البحث عن: '{query}' ===")
        
        # الطريقة الحالية (FTS)
        cursor.execute("""
            SELECT user_input, ai_response 
            FROM ai_memory_fts 
            WHERE ai_memory_fts MATCH ? 
            LIMIT 3
        """, (query,))
        
        fts_results = cursor.fetchall()
        print(f"نتائج FTS: {len(fts_results)}")
        
        # طريقة بديلة (LIKE)
        cursor.execute("""
            SELECT user_input, ai_response 
            FROM ai_memory 
            WHERE user_input LIKE ? OR ai_response LIKE ?
            LIMIT 3
        """, (f'%{query}%', f'%{query}%'))
        
        like_results = cursor.fetchall()
        print(f"نتائج LIKE: {len(like_results)}")
        
        for i, (user_input, ai_response) in enumerate(like_results[:1]):
            print(f"نتيجة {i+1}:")
            print(f"  السؤال: {user_input[:100]}...")
            print(f"  الجواب: {ai_response[:100] if ai_response else 'N/A'}...")
    
    conn.close()

def fix_search_mechanism():
    """إصلاح آلية البحث"""
    conn = sqlite3.connect(DB_PATH)
    cursor = conn.cursor()
    
    # تحديث ملف ask_compat.py باستخدام البحث المبسط
    ask_compat_content = '''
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
        conn = sqlite3.connect(DB_PATH)
        cursor = conn.cursor()
        
        # تنظيف الاستعلام
        clean_query = re.sub(r'[^\w\s]', '', query).strip()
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
                'user_input': row[0],
                'ai_response': row[1],
                'category': row[2]
            })
        
        conn.close()
        return results
        
    except Exception as e:
        print(f"Search error: {e}")
        # fallback إلى بحث أبسط
        try:
            conn = sqlite3.connect(DB_PATH)
            cursor = conn.cursor()
            cursor.execute("""
                SELECT user_input, ai_response FROM ai_memory 
                WHERE user_input LIKE ? OR ai_response LIKE ?
                LIMIT ?
            """, (f'%{query}%', f'%{query}%', limit))
            
            results = []
            for row in cursor.fetchall():
                results.append({
                    'user_input': row[0],
                    'ai_response': row[1]
                })
            conn.close()
            return results
        except:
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
                "answer": "لم أجد معلومات عن هذا السؤال في ذاكرتي. حاول صياغة السؤال بشكل مختلف.",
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
                "answer": "لم أجد معلومات عن هذا السؤال في ذاكرتي. حاول صياغة السؤال بشكل مختلف.",
                "source": "fallback", 
                "results_count": 0
            }
            
    except Exception as e:
        return {
            "ok": False,
            "error": f"خطأ في المعالجة: {str(e)}"
        }
'''

    # كتابة الملف المحسن
    with open('/opt/smartfrind/app/smartfrind/ask_compat.py', 'w', encoding='utf-8') as f:
        f.write(ask_compat_content)
    
    print("✅ تم تحديث آلية البحث بنجاح")
    conn.close()

if __name__ == "__main__":
    print("🔍 اختبار آلية البحث الحالية...")
    test_search()
    
    print("\n🔄 تحديث آلية البحث...")
    fix_search_mechanism()
    
    print("\n✅ الإصلاح اكتمل")
