import sqlite3
import os

DB_PATH = "/var/lib/smartfrind/smart_memory.db"

def recreate_database():
    """إعادة إنشاء قاعدة البيانات بشكل صحيح"""
    
    # تأكد من وجود المجلد
    os.makedirs(os.path.dirname(DB_PATH), exist_ok=True)
    
    # حذف الملف القديم إذا كان تالفاً
    if os.path.exists(DB_PATH):
        os.remove(DB_PATH)
    
    conn = sqlite3.connect(DB_PATH)
    cursor = conn.cursor()
    
    # إنشاء الجدول الرئيسي
    cursor.execute("""
        CREATE TABLE ai_memory (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            user_id TEXT DEFAULT 'default',
            user_input TEXT NOT NULL,
            ai_response TEXT,
            category TEXT DEFAULT 'general',
            importance INTEGER DEFAULT 1,
            created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
        )
    """)
    
    # إنشاء جدول FTS للبحث
    cursor.execute("""
        CREATE VIRTUAL TABLE ai_memory_fts USING fts5(
            user_input,
            ai_response,
            content='ai_memory',
            content_rowid='id'
        )
    """)
    
    # محفزات للتزامن
    cursor.execute("""
        CREATE TRIGGER ai_memory_ai AFTER INSERT ON ai_memory BEGIN
            INSERT INTO ai_memory_fts(rowid, user_input, ai_response)
            VALUES (new.id, new.user_input, new.ai_response);
        END
    """)
    
    cursor.execute("""
        CREATE TRIGGER ai_memory_ad AFTER DELETE ON ai_memory BEGIN
            INSERT INTO ai_memory_fts(ai_memory_fts, rowid, user_input, ai_response)
            VALUES('delete', old.id, old.user_input, old.ai_response);
        END
    """)
    
    # إضافة بيانات تجريبية
    cursor.execute("""
        INSERT INTO ai_memory (user_input, ai_response, category) 
        VALUES ('مرحبا', 'مرحبا بك! كيف يمكنني مساعدتك؟', 'greeting')
    """)
    
    cursor.execute("""
        INSERT INTO ai_memory (user_input, ai_response, category) 
        VALUES ('الذكاء الاصطناعي', 'الذكاء الاصطناعي هو مجال من مجالات علوم الكمبيوتر يركز على إنشاء أنظمة ذكية.', 'technology')
    """)
    
    conn.commit()
    conn.close()
    print("✅ تم إنشاء قاعدة البيانات بنجاح مع بيانات تجريبية")

if __name__ == "__main__":
    recreate_database()
