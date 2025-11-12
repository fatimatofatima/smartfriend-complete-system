#!/usr/bin/env python3
import sqlite3
import requests
from datetime import datetime

DB_PATH = "/var/lib/smartfrind/smart_memory.db"

def add_sample_knowledge():
    """إضافة معرفة عينة سريعة"""
    conn = sqlite3.connect(DB_PATH)
    cursor = conn.cursor()
    
    sample_data = [
        # ذكاء اصطناعي
        ("ما هو التعلم العميق؟", "التعلم العميق هو فرع من التعلم الآلي يستخدم الشبكات العصبية العميقة.", "ai"),
        ("ما هي الشبكات العصبية؟", "الشبكات العصبية هي أنظمة تحاكي عمل الدماغ البشري في معالجة المعلومات.", "ai"),
        
        # برمجة
        ("كيف أبدأ تعلم Python؟", "ابدأ بالتركيز على الأساسيات ثم انتقل إلى المشاريع العملية.", "programming"),
        ("ما هي مزايا لغة Python؟", "Python سهلة التعلم، متعددة الاستخدامات، ولها مجتمع كبير.", "programming"),
        
        # ويب
        ("ما هو HTML؟", "HTML هي لغة ترميز لإنشاء صفحات الويب.", "web"),
        ("ما الفرق بين Frontend و Backend؟", "Frontend للواجهة، Backend للخوادم وقواعد البيانات.", "web"),
        
        # أدوات
        ("ما هو Git؟", "Git هو نظام تحكم في النسخ لتتبع التغييرات في الملفات.", "tools"),
        ("كيف أستخدم Docker؟", "Docker يستخدم الحاويات لتغليف وتشغيل التطبيقات.", "devops"),
        
        # منهجية
        ("ما هي خطة تعلم البرمجة؟", "ابدأ بلغة واحدة، تعلم الأساسيات، ثم تخصص.", "learning"),
        ("كيف أصبح مبرمجاً محترفاً؟", "الممارسة المستمرة وبناء المشاريع العملية.", "career")
    ]
    
    for question, answer, category in sample_data:
        cursor.execute("INSERT INTO ai_memory (user_input, ai_response, category) VALUES (?, ?, ?)", 
                      (question, answer, category))
    
    conn.commit()
    conn.close()
    print(f"✅ تم إضافة {len(sample_data)} عنصر معرفي")

if __name__ == "__main__":
    add_sample_knowledge()
