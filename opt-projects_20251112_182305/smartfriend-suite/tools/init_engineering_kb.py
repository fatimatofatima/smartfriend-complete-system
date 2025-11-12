#!/usr/bin/env python3
import sqlite3, time

DB = "/opt/smartfriend-suite/cognitive_system/memory/smartfriend_memory.db"

def init_knowledge_base():
    con = sqlite3.connect(DB)
    cur = con.cursor()
    
    # إنشاء جدول المعرفة الهندسية
    cur.execute("""
    CREATE TABLE IF NOT EXISTS engineering_knowledge(
      id TEXT PRIMARY KEY, 
      topic TEXT, 
      body TEXT, 
      added_ts REAL
    )
    """)
    
    # إدخالات المعرفة الأساسية
    knowledge_entries = [
        ("logging_policy", "logging_policy",
         "استخدم logging.info للمسار السعيد، warning للأحداث القابلة للتعافي، error للأخطاء التي تُعاد للمستدعي. لا تطبع أسرار."),
        
        ("error_taxonomy", "error_taxonomy", 
         "TypeError/ValueError لمدخلات سيئة. RuntimeError لفشل داخلي. لا تُسقِط الاستثناءات بصمت."),
        
        ("skill_structure", "skill_structure",
         "كل مهارة: ملف واحد + tests/. استخدم Input/Output dataclasses. اكتب docstring. لا وصول مباشر لـDB."),
        
        ("testing_policy", "testing_policy",
         "اكتب اختبارات لكل مهارة. استخدم pytest. اختبارات الوحدة فقط - لا شبكات في الاختبارات."),
        
        ("type_safety", "type_safety",
         "استخدم Type hints إلزاميًا. MyPy يجب أن يمر. لا any أو untyped functions."),
        
        ("performance", "performance",
         "تجنب العمليات الثقيلة في المسار الرئيسي. استخدم generators للبيانات الكبيرة."),
        
        ("security", "security",
         "تحقق من المدخلات. هرب البيانات غير الموثوقة. لا تنفذ كوداً ديناميكياً من المستخدم.")
    ]
    
    for entry_id, topic, body in knowledge_entries:
        cur.execute(
            "INSERT OR REPLACE INTO engineering_knowledge(id, topic, body, added_ts) VALUES(?,?,?,?)",
            (entry_id, topic, body, time.time())
        )
    
    con.commit()
    con.close()
    print("تم تهيئة قاعدة المعرفة الهندسية")

if __name__ == "__main__":
    init_knowledge_base()
