import sqlite3
import datetime

DB_PATH = "/var/lib/smartfrind/smart_memory.db"

def get_db_connection():
    return sqlite3.connect(DB_PATH, check_same_thread=False)

def create_interactive_learning_plan():
    """إنشاء خطة تعلم تفاعلية 8 أسابيع"""
    conn = get_db_connection()
    cursor = conn.cursor()
    
    # خطة التعلم التفاعلية
    interactive_plan = [
        # الأسبوع 1 - القاعدة العملية السريعة
        {
            'week': 1,
            'title': 'القاعدة العملية السريعة',
            'daily_tasks': [
                'اليوم 1: تثبيت fast.ai وتشغيل أول نموذج',
                'اليوم 2: فهم البيانات والمعالجة المسبقة', 
                'اليوم 3: تدريب نموذج تصنيف الصور',
                'اليوم 4: تقييم النموذج وتحليل الأخطاء',
                'اليوم 5: تحسين النموذج وتقديم تقرير',
                'اليوم 6: مراجعة fast.ai lessons 1-2',
                'اليوم 7: مشروع مصغر - نموذج تصنيف'
            ],
            'learning_outcomes': [
                'القدرة على تدريب نموذج تعلم عميق',
                'فهم خطوط أنابيب البيانات',
                'تحليل أداء النموذج',
                'إنشاء تقرير تقني'
            ]
        },
        
        # الأسبوع 2 - الأساس النظري الموجّه
        {
            'week': 2, 
            'title': 'الأساس النظري الموجّه',
            'daily_tasks': [
                'اليوم 1: قراءة الفصل 1 من Deep Learning Book',
                'اليوم 2: فهم الشبكات العصبية الأساسية',
                'اليوم 3: دراسة الـBackpropagation',
                'اليوم 4: تحسين المحسنات (Optimizers)',
                'اليوم 5: مشاهدة محاضرات CS231n عن Loss',
                'اليوم 6: تطبيق عملي للتحسينات',
                'اليوم 7: إنشاء ملخص مفاهيمي'
            ],
            'learning_outcomes': [
                'فهم الرياضيات behind التعلم العميق',
                'معرفة كيفية عمل التدريب',
                'القدرة على تحسين النماذج',
                'إنشاء وثائق مفاهيمية'
            ]
        },
        
        # الأسبوع 3 - أساسيات LLM
        {
            'week': 3,
            'title': 'أساسيات نماذج اللغة الكبيرة',
            'daily_tasks': [
                'اليوم 1: دراسة HF LLM Course الفصل 1',
                'اليوم 2: فهم Transformers وAttention',
                'اليوم 3: تشغيل أول نموذج LLM محلي',
                'اليوم 4: تجربة نماذج مختلفة (BERT, GPT)',
                'اليوم 5: بناء خدمة استدلال بسيطة',
                'اليوم 6: قياس الأداء والكفاءة',
                'اليوم 7: تقديم خدمة تجريبية'
            ],
            'learning_outcomes': [
                'فهم بنية Transformers',
                'القدرة على تشغيل LLMs',
                'بناء خدمات استدلال',
                'قياس أداء النماذج'
            ]
        },
        
        # الأسبوع 4 - الضبط الدقيق و RAG
        {
            'week': 4,
            'title': 'الضبط الدقيق ونظم RAG',
            'daily_tasks': [
                'اليوم 1: دراسة HF LLM Course الفصل 3',
                'اليوم 2: فهم تقنيات Fine-tuning',
                'اليوم 3: تطبيق Fine-tuning على بيانات خاصة',
                'اليوم 4: دراسة أنظمة RAG',
                'اليوم 5: بناء نظام RAG مبسط',
                'اليوم 6: قياس زمن الاستجابة والتكلفة',
                'اليوم 7: تحسين النظام وتقديم تقرير'
            ],
            'learning_outcomes': [
                'إتقان تقنيات Fine-tuning',
                'بناء أنظمة RAG عملية',
                'قياس أداء الأنظمة',
                'تحليل التكلفة والفعالية'
            ]
        },
        
        # الأسبوع 5 - جودة البيانات
        {
            'week': 5,
            'title': 'تحسين جودة البيانات',
            'daily_tasks': [
                'اليوم 1: دراسة cleanlab وأدواته',
                'اليوم 2: تطبيق CleanVision على الصور',
                'اليوم 3: اكتشاف التسميات الخاطئة',
                'اليوم 4: تنظيف مجموعة البيانات',
                'اليوم 5: إعادة التدريب بعد التنظيف',
                'اليوم 6: مقارنة الأداء قبل وبعد',
                'اليوم 7: تقديم تقرير جودة البيانات'
            ],
            'learning_outcomes': [
                'استخدام أدوات جودة البيانات',
                'تحسين جودة مجموعات البيانات',
                'قياس تأثير التنظيف على الأداء',
                'إنشاء سياسات جودة بيانات'
            ]
        },
        
        # الأسبوع 6 - التقييم الشامل
        {
            'week': 6,
            'title': 'التقييم الشامل للنماذج',
            'daily_tasks': [
                'اليوم 1: دراسة Stanford HELM',
                'اليوم 2: إعداد بيئة التقييم',
                'اليوم 3: تطبيق HELM على النماذج',
                'اليوم 4: تحليل النتائج متعددة الأبعاد',
                'اليوم 5: تعريف مقاييس الأعمال',
                'اليوم 6: بناء لوحة نتائج',
                'اليوم 7: تقديم توصيات قرار'
            ],
            'learning_outcomes': [
                'فهم التقييم متعدد الأبعاد',
                'تطبيق أطر التقييم الشامل',
                'ربط التقنية بالأعمال',
                'اتخاذ قرارات مستنيرة'
            ]
        },
        
        # الأسبوع 7 - خطوط أنابيب MLOps
        {
            'week': 7,
            'title': 'خطوط أنابيب MLOps',
            'daily_tasks': [
                'اليوم 1: دراسة Google MLOps أدلة',
                'اليوم 2: تطبيق ML Test Score',
                'اليوم 3: بناء خط أنابيب CI/CD',
                'اليوم 4: إعداد المراقبة والتنبيه',
                'اليوم 5: نشر على بيئة staging',
                'اليوم 6: اختبار النظام المتكامل',
                'اليوم 7: توثيق خط الأنابيب'
            ],
            'learning_outcomes': [
                'بناء خطوط أنابيب MLOps',
                'تطبيق أفضل ممارسات النشر',
                'إعداد أنظمة مراقبة',
                'توثيق العمليات'
            ]
        },
        
        # الأسبوع 8 - الصلابة الإنتاجية
        {
            'week': 8,
            'title': 'الصلابة الإنتاجية',
            'daily_tasks': [
                'اليوم 1: دراسة Vertex AI وأدوات النشر',
                'اليوم 2: تحليل المخاطر والأمان',
                'اليوم 3: إعداد أنظمة التنبيه',
                'اليوم 4: مراقبة الانزياح والانحراف',
                'اليوم 5: إطلاق تجريبي مضبوط',
                'اليوم 6: تعريف SLOs ومقاييس النجاح',
                'اليوم 7: تقديم خطة تحسين ربع سنوية'
            ],
            'learning_outcomes': [
                'نشر أنظمة إنتاجية قوية',
                'إدارة المخاطر والأمان',
                'مراقبة الأداء المستمر',
                'التخطيط للتحسين المستمر'
            ]
        }
    ]
    
    # إضافة خطة التعلم إلى قاعدة البيانات
    inserted_count = 0
    for week_plan in interactive_plan:
        # إضافة المهام اليومية
        for task in week_plan['daily_tasks']:
            question = f"ماذا أفعل في {task.split(':')[0]} من الأسبوع {week_plan['week']}؟"
            answer = f"الأسبوع {week_plan['week']}: {week_plan['title']}\n\n{task}"
            
            try:
                cursor.execute("""
                    INSERT INTO ai_memory (user_input, ai_response, category)
                    VALUES (?, ?, ?)
                """, (question, answer, 'interactive_learning'))
                inserted_count += 1
            except:
                continue
        
        # إضافة مخرجات التعلم
        for outcome in week_plan['learning_outcomes']:
            question = f"ما الذي سأتعلمه في الأسبوع {week_plan['week']}؟"
            answer = f"الأسبوع {week_plan['week']}: {week_plan['title']}\n\nمخرجات التعلم:\n- " + "\n- ".join(week_plan['learning_outcomes'])
            
            try:
                cursor.execute("""
                    INSERT INTO ai_memory (user_input, ai_response, category)
                    VALUES (?, ?, ?)
                """, (question, answer, 'learning_outcomes'))
                inserted_count += 1
            except:
                continue
    
    conn.commit()
    
    # إضافة أسئلة تفاعلية عامة
    general_questions = [
        ("ما هي خطة تعلم الذكاء الاصطناعي؟", "خطة 8 أسابيع مكثفة تغطي من الأساسيات إلى الإنتاج", "learning_plan"),
        ("كيف أبدأ تعلم الذكاء الاصطناعي؟", "ابدأ بالأسبوع 1: القاعدة العملية السريعة مع fast.ai", "getting_started"),
        ("ما هو أفضل منهج لتعلم الذكاء الاصطناعي؟", "هذا المنهج الشامل يغطي النظرية، التطبيق، MLOps، والتقييم", "curriculum_advice"),
        ("كم تستغرق خطة التعلم؟", "8 أسابيع مكثفة، يمكن تمديدها حسب سرعة التعلم", "timeline"),
        ("ما هي المتطلبات المسبقة؟", "برمجة أساسية (Python)، رياضيات أساسية، حماس للتعلم", "prerequisites")
    ]
    
    for question, answer, category in general_questions:
        try:
            cursor.execute("""
                INSERT INTO ai_memory (user_input, ai_response, category)
                VALUES (?, ?, ?)
            """, (question, answer, category))
            inserted_count += 1
        except:
            continue
    
    conn.commit()
    conn.close()
    
    print(f"✅ تم إنشاء خطة التعلم التفاعلية 8 أسابيع")
    print(f"📝 تم إضافة {inserted_count} عنصر تفاعلي")
    
    return inserted_count

if __name__ == "__main__":
    print("🎯 بدء إنشاء خطة التعلم التفاعلية...")
    create_interactive_learning_plan()
