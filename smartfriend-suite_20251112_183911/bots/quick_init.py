#!/usr/bin/env python3
# تهيئة سريعة للمحتوى

import sqlite3
import datetime

DB_PATH = "/var/lib/smartfrind/smart_memory.db"

def init_sample_data():
    """إضافة بيانات عينة للبداية"""
    conn = sqlite3.connect(DB_PATH)
    cursor = conn.cursor()
    
    sample_knowledge = [
        # أساسيات البرمجة
        ("ما هي لغة Python؟", 
         "Python لغة برمجة عالية المستوى سهلة التعلم، تستخدم في تطوير الويب والذكاء الاصطناعي.", 
         "programming"),
        
        ("ما هو الذكاء الاصطناعي؟",
         "الذكاء الاصطناعي هو محاكاة الذكاء البشري في الآلات لجعلها تفكر وتتعلم مثل البشر.",
         "ai"),
         
        ("كيف أبدأ في التعلم الآلي؟",
         "ابدأ بأساسيات الرياضيات ثم تعلم Python، ثم ادرس مكتبات مثل scikit-learn وTensorFlow.",
         "machine_learning"),
         
        ("ما هو Docker؟",
         "Docker منصة مفتوحة المصدر لتطوير وتشغيل التطبيقات في حاويات معزولة.",
         "devops"),
         
        ("ما الفرق بين AI و Machine Learning؟",
         "الذكاء الاصطناعي مفهوم أوسع، بينما التعلم الآلي هو فرع منه يركز على تعلم الآلات من البيانات.",
         "ai"),
         
        ("كيف أعمل مشروع برمجي ناجح؟",
         "ابدأ بفكرة صغيرة، خطط جيداً، استخدم التحكم بالإصدار، واختبر بشكل مستمر.",
         "programming"),
         
        ("ما هي أفضل ممارسات البرمجة؟",
         "استخدم أسماء متغيرات واضحة، اكتب تعليقات، وحافظ على هيكل نظيف للكود.",
         "best_practices"),
         
        ("كيف أطور مهاراتي البرمجية؟",
         "الممارسة المستمرة، العمل على مشاريع حقيقية، المشاركة في مجتمعات المطورين.",
         "career"),
         
        ("ما هو Kubernetes؟",
         "Kubernetes نظام مفتوح المصدر لأتمتة نشر وإدارة التطبيقات في حاويات.",
         "devops"),
         
        ("كيف أتعلم الذكاء الاصطناعي؟",
         "ابدأ بالرياضيات والإحصاء، ثم تعلم Python، ثم ادرس الخوارزميات الأساسية.",
         "ai_learning")
    ]
    
    inserted = 0
    for question, answer, category in sample_knowledge:
        try:
            cursor.execute('''
                INSERT INTO ai_memory (question, answer, category, source, created_at)
                VALUES (?, ?, ?, ?, ?)
            ''', (question, answer, category, "sample_data", datetime.datetime.now().isoformat()))
            inserted += 1
        except sqlite3.IntegrityError:
            continue
    
    conn.commit()
    conn.close()
    return inserted

if __name__ == "__main__":
    count = init_sample_data()
    print(f"✅ تم إضافة {count} عنصر معرفي للبداية")
