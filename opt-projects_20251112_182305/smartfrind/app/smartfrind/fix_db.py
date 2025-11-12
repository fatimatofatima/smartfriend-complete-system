import sqlite3, os
DB = "/var/lib/smartfrind/smart_memory.db"

def fix_db():
    conn = sqlite3.connect(DB)
    cursor = conn.cursor()
    
    # نحذف الجداول القديمة إذا فيها مشاكل
    try:
        cursor.execute("DROP TABLE IF EXISTS ai_memory_fts")
        cursor.execute("DROP TABLE IF EXISTS ai_memory")
    except:
        pass
    
    # نعيد إنشاء الجداول
    cursor.execute("""
        CREATE TABLE ai_memory(
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            user_id TEXT DEFAULT 'default',
            user_input TEXT NOT NULL,
            ai_response TEXT,
            category TEXT,
            importance INTEGER DEFAULT 1,
            created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
        )
    """)
    
    cursor.execute("""
        CREATE VIRTUAL TABLE ai_memory_fts USING fts5(
            user_input, ai_response, category,
            content='ai_memory', content_rowid='id',
            tokenize='unicode61'
        )
    """)
    
    # نضيف بعض البيانات التجريبية
    cursor.execute("""
        INSERT INTO ai_memory (user_input, ai_response, category, importance)
        VALUES 
        ('مرحبا كيف حالك', 'أهلا بك أنا بخير', 'greeting', 1),
        ('ما هو الذكاء الاصطناعي', 'الذكاء الاصطناعي هو محاكاة الذكاء البشري', 'ai', 2),
        ('كيف يعمل البحث', 'البحث يستخدم خوارزميات لمطابقة الكلمات', 'search', 1)
    """)
    
    conn.commit()
    conn.close()
    print("✅ تم إصلاح قاعدة البيانات")

if __name__ == "__main__":
    fix_db()
