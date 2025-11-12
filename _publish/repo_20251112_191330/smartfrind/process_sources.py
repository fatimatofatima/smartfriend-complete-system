import sqlite3
import os
import re
from pathlib import Path

DB_PATH = "/var/lib/smartfrind/smart_memory.db"
SOURCES_DIR = "/opt/smartfrind/knowledge_sources"

def extract_knowledge_from_file(file_path, category):
    """استخراج المعرفة من الملفات النصية"""
    knowledge = []
    
    try:
        with open(file_path, 'r', encoding='utf-8') as f:
            content = f.read()
        
        # تقسيم المحتوى إلى أقسام
        sections = re.split(r'\n#+ |\n##+ ', content)
        
        for section in sections:
            section = section.strip()
            if not section or len(section) < 20:
                continue
            
            # استخراج العنوان والمحتوى
            lines = section.split('\n')
            if len(lines) < 2:
                continue
            
            title = lines[0].strip('# ').strip()
            content_text = '\n'.join(lines[1:]).strip()
            
            if title and content_text:
                # إنشاء سؤال وجواب
                question = f"ما هو {title}؟" if not title.startswith('ما هو') else title
                answer = f"{title}:\n{content_text}" if content_text else title
                
                knowledge.append({
                    "user_input": question,
                    "ai_response": answer[:800],  # تقليل الطول
                    "category": category
                })
                
                # إضافة ترجمات إنجليزية للبحث
                if 'عربي' in category or 'لغة' in category:
                    knowledge.append({
                        "user_input": f"What is {title}?",
                        "ai_response": f"{title}:\n{content_text}"[:800],
                        "category": category + "_en"
                    })
    
    except Exception as e:
        print(f"⚠️  خطأ في معالجة {file_path}: {e}")
    
    return knowledge

def process_all_sources():
    """معالجة جميع المصادر"""
    conn = sqlite3.connect(DB_PATH)
    cursor = conn.cursor()
    
    all_knowledge = []
    
    # معالجة الملفات النصية
    text_files = {
        "programming_basics.txt": "programming",
        "web_development.txt": "web_dev", 
        "artificial_intelligence.txt": "ai",
        "languages_learning.txt": "languages",
        "linux_commands.txt": "linux"
    }
    
    for filename, category in text_files.items():
        file_path = os.path.join(SOURCES_DIR, filename)
        if os.path.exists(file_path):
            print(f"📖 معالجة {filename}...")
            knowledge = extract_knowledge_from_file(file_path, category)
            all_knowledge.extend(knowledge)
            print(f"   تم استخراج {len(knowledge)} عنصر معرفي")
    
    # إضافة معرفة إضافية مكثفة
    additional_knowledge = [
        # برمجة متقدمة
        {
            "user_input": "ما هي خوارزميات الترتيب؟",
            "ai_response": "خوارزميات الترتيب تستخدم لترتيب البيانات:\n- Bubble Sort: مقارنة العناصر المجاورة\n- Quick Sort: تقسيم وقهر\n- Merge Sort: دمج المصفوفات المرتبة\n-复杂度 تختلف من O(n²) إلى O(n log n)",
            "category": "programming"
        },
        {
            "user_input": "sorting algorithms",
            "ai_response": "Sorting algorithms arrange data in order:\n- Bubble Sort: Compare adjacent elements\n- Quick Sort: Divide and conquer\n- Merge Sort: Merge sorted arrays\n- Complexity varies from O(n²) to O(n log n)",
            "category": "programming_en"
        },
        
        # قواعد البيانات
        {
            "user_input": "ما هو SQL Injection؟",
            "ai_response": "SQL Injection هو ثغرة أمنية تسمح للمهاجمين بتنفيذ أوامر SQL خبيثة. الوقاية: استخدام prepared statements، التحقق من المدخلات، تجنب concatenation.",
            "category": "security"
        },
        
        # الشبكات
        {
            "user_input": "ما هو HTTP؟",
            "ai_response": "HTTP (HyperText Transfer Protocol) هو بروتوكول تطبيقي لنقل البيانات على الويب. الإصدارات: HTTP/1.1, HTTP/2, HTTP/3. الحالات: GET, POST, PUT, DELETE.",
            "category": "web"
        },
        
        # الذكاء الاصطناعي المتقدم
        {
            "user_input": "ما هو Transformer في الذكاء الاصطناعي؟",
            "ai_response": "Transformer هو بنية شبكة عصبية تستخدم الاهتمام (attention) بدلاً من RNN. يستخدم في نماذج اللغة مثل GPT وBERT. الميزة: معالجة متوازية للبيانات.",
            "category": "ai"
        },
        
        # اللغات والثقافات
        {
            "user_input": "كيف أتعلم اللغة الصينية؟",
            "ai_response": "لتعلم الصينية:\n1. ابدأ بالبينيين (Pinyin) للنطق\n2. تعلم الأحباد الأساسية (2000 حرف)\n3. مارس النغمات الأربعة\n4. استخدم تطبيقات مثل Duolingo, HelloChinese\n5. شاهد أفلام صينية بترجمة",
            "category": "languages"
        },
        {
            "user_input": "learn chinese",
            "ai_response": "To learn Chinese:\n1. Start with Pinyin for pronunciation\n2. Learn basic characters (2000 most common)\n3. Practice the 4 tones\n4. Use apps like Duolingo, HelloChinese\n5. Watch Chinese movies with subtitles",
            "category": "languages_en"
        },
        
        # أدوات التطوير
        {
            "user_input": "ما هو Docker Compose؟",
            "ai_response": "Docker Compose أداة لتعريف وتشغيل تطبيقات multi-container. يستخدم ملف YAML لتكوين الخدمات. يسهل إدارة تطبيقات متعددة الحاويات.",
            "category": "devops"
        },
        
        # أنظمة التشغيل
        {
            "user_input": "ما هو Kernel في Linux؟",
            "ai_response": "Kernel هو قلب نظام Linux. المسؤوليات:\n- إدارة الذاكرة\n- إدارة العمليات\n- التحكم في الأجهزة\n- إدارة الملفات\nأنواع Kernels: monolithic, microkernel",
            "category": "linux"
        }
    ]
    
    all_knowledge.extend(additional_knowledge)
    
    # إدخال البيانات في قاعدة البيانات
    inserted_count = 0
    for knowledge in all_knowledge:
        try:
            cursor.execute("""
                INSERT INTO ai_memory (user_input, ai_response, category)
                VALUES (?, ?, ?)
            """, (knowledge["user_input"], knowledge["ai_response"], knowledge["category"]))
            inserted_count += 1
        except Exception as e:
            print(f"⚠️  خطأ في إدخال سجل: {e}")
    
    conn.commit()
    
    # إحصائيات نهائية
    cursor.execute("SELECT COUNT(*) FROM ai_memory")
    total_count = cursor.fetchone()[0]
    
    cursor.execute("SELECT category, COUNT(*) FROM ai_memory GROUP BY category")
    categories = cursor.fetchall()
    
    print(f"\n🎉 تمت المعالجة بنجاح!")
    print(f"📥 تم إضافة {inserted_count} عنصر معرفي جديد")
    print(f"📊 الإجمالي: {total_count} سجل")
    print("📁 التصنيفات:")
    for category, count in categories:
        print(f"   {category}: {count} سجل")
    
    conn.close()

if __name__ == "__main__":
    process_all_sources()
