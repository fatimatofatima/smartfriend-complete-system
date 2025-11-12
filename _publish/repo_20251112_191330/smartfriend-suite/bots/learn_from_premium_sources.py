import sqlite3
import requests
import os
import re
from urllib.parse import urljoin
import time

DB_PATH = "/var/lib/smartfrind/smart_memory.db"
KNOWLEDGE_DIR = "/opt/smartfrind/premium_knowledge"

# إنشاء المجلد إذا لم يكن موجوداً
os.makedirs(KNOWLEDGE_DIR, exist_ok=True)

def get_db_connection():
    return sqlite3.connect(DB_PATH, check_same_thread=False)

def download_content(url, filename):
    """تحميل محتوى من URL"""
    try:
        headers = {
            'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36'
        }
        response = requests.get(url, headers=headers, timeout=30)
        response.raise_for_status()
        
        with open(os.path.join(KNOWLEDGE_DIR, filename), 'w', encoding='utf-8') as f:
            f.write(response.text)
        
        return response.text
    except Exception as e:
        print(f"❌ فشل تحميل {url}: {e}")
        return None

def extract_knowledge_from_text(text, source_name, category):
    """استخراج المعرفة من النص"""
    knowledge_items = []
    
    # تنظيف النص
    text = re.sub(r'<[^>]+>', '', text)  # إزالة HTML tags
    text = re.sub(r'\s+', ' ', text)     # إزالة المسافات الزائدة
    
    # البحث عن أقسام مهمة
    sections = re.split(r'\n#+ |\n##+ |\n###+ ', text)
    
    for section in sections[:50]:  # الحد لعدم التحميل الزائد
        section = section.strip()
        if len(section) < 50:  # تجاهل الأقسام القصيرة
            continue
            
        lines = section.split('\n')
        title = lines[0].strip('# ').strip()
        content = ' '.join(lines[1:]).strip()[:1000]  # تقليل الطول
        
        if title and content and len(content) > 50:
            # إنشاء أسئلة وأجوبة متنوعة
            questions = [
                f"ما هو {title}؟",
                f"ما هي {title}؟", 
                f"شرح {title}",
                f"تعريف {title}",
                f"كيف يعمل {title}؟",
                f"ماذا يعني {title}؟"
            ]
            
            for question in questions:
                knowledge_items.append({
                    'user_input': question,
                    'ai_response': f"من {source_name}:\n\n{title}\n{content}",
                    'category': category
                })
            
            # إضافة نسخ إنجليزية
            knowledge_items.append({
                'user_input': f"What is {title}?",
                'ai_response': f"From {source_name}:\n\n{title}\n{content}",
                'category': f"{category}_en"
            })
    
    return knowledge_items

def create_premium_knowledge_base():
    """إنشاء قاعدة معرفية من المصادر الممتازة"""
    conn = get_db_connection()
    cursor = conn.cursor()
    
    # مصادر التعلم العميق والأساس النظري
    deep_learning_sources = [
        {
            'name': 'Deep Learning Book',
            'url': 'http://www.deeplearningbook.org',
            'filename': 'deep_learning_book.html',
            'category': 'deep_learning'
        },
        {
            'name': 'Stanford CS231n',
            'url': 'http://cs231n.stanford.edu',
            'filename': 'cs231n.html', 
            'category': 'computer_vision'
        },
        {
            'name': 'Stanford CS224N', 
            'url': 'http://web.stanford.edu/class/cs224n/',
            'filename': 'cs224n.html',
            'category': 'nlp'
        },
        {
            'name': 'fast.ai',
            'url': 'https://course.fast.ai',
            'filename': 'fastai.html',
            'category': 'practical_dl'
        }
    ]
    
    # مصادر LLM والتطبيقات الحديثة
    llm_sources = [
        {
            'name': 'Hugging Face Course',
            'url': 'https://huggingface.co/learn',
            'filename': 'hf_course.html',
            'category': 'llm'
        },
        {
            'name': 'Cohere LLM University',
            'url': 'https://docs.cohere.com/docs/llmu',
            'filename': 'cohere_llmu.html',
            'category': 'llm_applications'
        },
        {
            'name': 'Transformers Documentation',
            'url': 'https://huggingface.co/docs/transformers/index',
            'filename': 'transformers_docs.html',
            'category': 'transformers'
        }
    ]
    
    # مصادر التقييم والموثوقية
    evaluation_sources = [
        {
            'name': 'Stanford HELM',
            'url': 'https://crfm.stanford.edu/helm/',
            'filename': 'stanford_helm.html',
            'category': 'evaluation'
        }
    ]
    
    # مصادر MLOps والإنتاج
    mlops_sources = [
        {
            'name': 'Google MLOps',
            'url': 'https://cloud.google.com/architecture/mlops-continuous-delivery-and-automation-pipelines-in-machine-learning',
            'filename': 'google_mlops.html',
            'category': 'mlops'
        },
        {
            'name': 'ML Test Score',
            'url': 'https://ai.google/research/pubs/pub46555',
            'filename': 'ml_test_score.html',
            'category': 'testing'
        }
    ]
    
    # مصادر Data-Centric AI
    data_sources = [
        {
            'name': 'cleanlab',
            'url': 'https://docs.cleanlab.ai/',
            'filename': 'cleanlab.html',
            'category': 'data_quality'
        }
    ]
    
    # دمج جميع المصادر
    all_sources = (deep_learning_sources + llm_sources + evaluation_sources + 
                   mlops_sources + data_sources)
    
    total_knowledge = 0
    
    for source in all_sources:
        print(f"📥 جاري معالجة: {source['name']}")
        
        # تحميل المحتوى
        content = download_content(source['url'], source['filename'])
        if not content:
            # إذا فشل التحميل، نستخدم معرفة مسبقة عن المصدر
            content = create_static_knowledge(source)
        
        # استخراج المعرفة
        knowledge = extract_knowledge_from_text(
            content, source['name'], source['category']
        )
        
        # إضافة إلى قاعدة البيانات
        for item in knowledge:
            try:
                cursor.execute("""
                    INSERT INTO ai_memory (user_input, ai_response, category)
                    VALUES (?, ?, ?)
                """, (item['user_input'], item['ai_response'], item['category']))
                total_knowledge += 1
            except Exception as e:
                continue  # تجاهل الأخطاء في الإدخال
        
        print(f"   ✅ تم إضافة {len(knowledge)} عنصر معرفي")
        time.sleep(1)  # احترام الخوادم
    
    # إضافة معرفة ثابتة مكثفة عن كل مجال
    static_knowledge = create_comprehensive_static_knowledge()
    for item in static_knowledge:
        try:
            cursor.execute("""
                INSERT INTO ai_memory (user_input, ai_response, category)
                VALUES (?, ?, ?)
            """, (item['user_input'], item['ai_response'], item['category']))
            total_knowledge += 1
        except:
            continue
    
    conn.commit()
    
    # الإحصائيات النهائية
    cursor.execute("SELECT COUNT(*) FROM ai_memory")
    final_count = cursor.fetchone()[0]
    
    cursor.execute("SELECT category, COUNT(*) FROM ai_memory GROUP BY category ORDER BY COUNT(*) DESC")
    categories = cursor.fetchall()
    
    print(f"\n🎉 اكتمل بناء قاعدة المعرفة الممتازة!")
    print(f"📥 تم إضافة {total_knowledge} عنصر معرفي جديد")
    print(f"📊 الإجمالي النهائي: {final_count} سجل")
    print("\n📁 أهم التصنيفات:")
    for category, count in categories[:10]:
        print(f"   {category}: {count} سجل")
    
    conn.close()

def create_static_knowledge(source):
    """إنشاء معرفة ثابتة عندما يفشل التحميل"""
    knowledge_base = {
        'Deep Learning Book': """
        كتاب Deep Learning (أيان جودفيلو، يوشوا بينجيو، وآرون كورفيل) هو المرجع الأساسي في التعلم العميق.
        
        المحتويات الرئيسية:
        - الرياضيات الأساسية: الجبر الخطي، الاحتمالات، نظرية المعلومات
        - الشبكات العصبية العميقة: التصميم، التدريب، التحسين
        - التطبيقات: الرؤية الحاسوبية، معالجة اللغة، التعلم المعزز
        - التقنيات المتقدمة: التعلم التوليدي، الشبكات التلافيفية، RNNs
        
        يعتبر الكتاب حجر الأساس لفهم النظريات والخوارزميات في التعلم العميق.
        """,
        
        'Stanford CS231n': """
        CS231n: الشبكات العصبية التلافيفية للرؤية الحاسوبية - ستانفورد
        
        محتوى الدورة:
        - أساسيات الرؤية الحاسوبية
        - الشبكات العصبية التلافيفية (CNNs)
        - التدريب والتحسين
        - التعلم العميق للكشف والتعرف
        - الشبكات التوليدية (GANs، VAEs)
        - الرؤية ثلاثية الأبعاد
        
        تشمل الدورة محاضرات فيديو، واجبات عملية، ومشاريع تطبيقية.
        """,
        
        'Stanford CS224N': """
        CS224N: معالجة اللغة الطبيعية بالتعلم العميق - ستانفورد
        
        مواضيع الدورة:
        - تمثيل الكلمات والنماذج اللغوية
        - نماذج Transformer وBERT
        - نماذج اللغة الكبيرة (LLMs)
        - الترجمة الآلية
        - فهم النص والاستدلال
        - التوليد اللغوي
        
        تركز على التطبيقات العملية وأحدث الأبحاث في NLP.
        """,
        
        'fast.ai': """
        fast.ai: التعلم العميق التطبيقي
        
        منهجية fast.ai:
        - التعلم من الأعلى للأسفل (Top-down)
        - التركيز على التطبيق العملي
        - استخدام مكتبات عالية المستوى
        - تطبيقات في الرؤية، النص، التوصيات
        
        المبادئ:
        - البساطة والفعالية
        - التعلم بالمشاريع
        - المجتمع المفتوح المصدر
        
        مناسب للمبتدئين والمحترفين على حد سواء.
        """,
        
        'Hugging Face Course': """
        دورة Hugging Face لنماذج اللغة الكبيرة
        
        المحتويات:
        - أساسيات Transformers
        - استخدام نماذج ما قبل التدريب
        - الضبط الدقيق (Fine-tuning)
        - RAG (Retrieval-Augmented Generation)
        - تقنيات التقييم
        - النشر والإنتاج
        
        تشمل مكتبات: Transformers، Datasets، Accelerate
        """,
        
        'Stanford HELM': """
        HELM: التقييم الشامل لنماذج اللغة
        
        أهداف HELM:
        - تقييم متعدد الأبعاد
        - قياس الدقة، الانحياز، السميّة
        - تقييم الكفاءة والتكلفة
        - معايير قابلة للمقارنة
        
        مجالات التقييم:
        - الفهم اللغوي
        - الاستدلال
        - التوليد
        - الأمان والإنصاف
        
        يعتبر المعيار الذهبي لتقييم نماذج اللغة.
        """
    }
    
    return knowledge_base.get(source['name'], f"مصدر معرفي: {source['name']} في مجال {source['category']}")

def create_comprehensive_static_knowledge():
    """إنشاء معرفة شاملة وثابتة"""
    return [
        # التعلم العميق المتقدم
        {
            'user_input': 'ما هي أنواع الشبكات العصبية؟',
            'ai_response': """أنواع الشبكات العصبية الرئيسية:

1. الشبكات العصبية التلافيفية (CNNs):
   - للرؤية الحاسوبية
   - تستخدم المرشحات التلافيفية
   - أمثلة: ResNet, VGG, EfficientNet

2. الشبكات العصبية المتكررة (RNNs):
   - للبيانات المتسلسلة
   - LSTM, GRU للذاكرة طويلة المدى

3. نماذج Transformer:
   - للغة والبيانات المتسلسلة
   - تستخدم آلية الاهتمام (Attention)
   - أمثلة: BERT, GPT, T5

4. الشبكات التوليدية (GANs):
   - لتوليد بيانات جديدة
   - مولد مقابل مُميِّز

5. الشبكات التلافيفية العكسية (Autoencoders):
   - للضغط والتعلم غير المشرف""",
            'category': 'deep_learning'
        },
        
        # LLMs ونماذج اللغة
        {
            'user_input': 'ما هو RAG في نماذج اللغة؟',
            'ai_response': """RAG (Retrieval-Augmented Generation) هو إطار عمل يحسن نماذج اللغة بإضافة آلية استرجاع.

مكونات RAG:
1. مُسترجِع (Retriever):
   - يبحث في قاعدة المعرفة
   - يسترجع المعلومات ذات الصلة

2. مُولِّد (Generator):
   - نموذج لغة كبير
   - يولد إجابات بناءً على المعلومات المسترجعة

مزايا RAG:
- دقة أعلى في المعلومات الواقعية
- تقليل الهلوسة (Hallucination)
- إمكانية التحديث دون إعادة التدريب
- الشفافية في المصادر

التطبيقات:
- أنظمة الأسئلة والأجوبة
- المساعدات الذكية
- البحث المحسن""",
            'category': 'llm_applications'
        },
        
        # MLOps والإنتاج
        {
            'user_input': 'ما هي أفضل ممارسات MLOps؟',
            'ai_response': """أفضل ممارسات MLOps للإنتاج:

1. التكامل المستمر (CI):
   - اختبار تلقائي للشيفرة والبيانات
   - فحص الجودة

2. النشر المستمر (CD):
   - نشر نماذج تلقائي
   - A/B testing

3. المراقبة:
   - تتبع أداء النموذج
   - كشف الانزياح (Drift)
   - مراقبة البيانات الواردة

4. البنية كرمز (IaC):
   - تكرارية البنية
   - إصدارات متحكم بها

5. الأمان:
   - التحكم في الوصول
   - تشفير البيانات
   - تدقيق الأحداث

أدوات شائعة: Kubeflow, MLflow, Airflow, Docker, Kubernetes""",
            'category': 'mlops'
        },
        
        # تقييم النماذج
        {
            'user_input': 'كيف أقيم نموذج لغة كبير؟',
            'ai_response': """تقييم نماذج اللغة يتطلب مقاييس متعددة الأبعاد:

1. الدقة اللغوية:
   - Perplexity
   - BLEU score (للترجمة)
   - ROUGE (لتلخيص النص)

2. الفهم والاستدلال:
   - GLUE benchmark
   - SuperGLUE
   - مجموعة بيانات SQuAD

3. التوليد:
   - جودة النص المولد
   - التنوع والإبداع
   - الاتساق والتماسك

4. الأخلاق والإنصاف:
   - كشف الانحياز
   - تقييم السميّة
   - الشمولية

5. الكفاءة:
   - سرعة الاستدلال
   - استخدام الذاكرة
   - التكلفة الحسابية

استخدم أطر مثل HELM لتقييم شامل.""",
            'category': 'evaluation'
        },
        
        # جودة البيانات
        {
            'user_input': 'ما هي Data-Centric AI؟',
            'ai_response': """Data-Centric AI هي فلسفة تركز على تحسين جودة البيانات بدلاً من تحسين الخوارزميات فقط.

مبادئ Data-Centric AI:
1. جودة البيانات أولاً:
   - تنظيف البيانات
   - تصحيح التسميات
   - اكتشاف القيم الشاذة

2. التنوع والتمثيل:
   - ضمان تمثيل جميع الفئات
   - تقليل الانحياز

3. التوثيق:
   - بيانات البيانات (Datasheets)
   - توثيق عملية التجميع

4. المراقبة المستمرة:
   - كشف الانزياح
   - تحديث البيانات

أدوات: cleanlab, Snorkel, Label Studio

النتيجة: نماذج أكثر دقة وموثوقية بنفس الخوارزميات.""",
            'category': 'data_quality'
        },
        
        # Transformers
        {
            'user_input': 'كيف يعمل Transformer؟',
            'ai_response': """Transformer هو بنية شبكة عصبية تعتمد على آلية الاهتمام (Attention).

مكونات Transformer الرئيسية:

1. آلية الاهتمام الذاتي (Self-Attention):
   - تحسب الأهمية النسبية بين الكلمات
   - تسمح بالعلاقات طويلة المدى

2. الترميز الموضعي (Positional Encoding):
   - تضيف معلومات الترتيب
   - بديل للترتيب التسلسلي في RNNs

3. الترميز (Encoder):
   - معالجة المدخلات
   - يستخدم في BERT

4. فك الترميز (Decoder):
   - توليد المخرجات
   - يستخدم في GPT

5. التغذية الأمامية (Feed-Forward):
   - معالجة غير خطية

المزايا:
- معالجة متوازية
- تعلم علاقات طويلة المدى
- كفاءة في التدريب""",
            'category': 'transformers'
        }
    ]

if __name__ == "__main__":
    print("🚀 بدء بناء قاعدة المعرفة من المصادر الممتازة...")
    create_premium_knowledge_base()
