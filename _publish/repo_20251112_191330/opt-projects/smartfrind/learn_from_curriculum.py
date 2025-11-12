import sqlite3
import requests
import os
import re
import time
import csv
from pathlib import Path

DB_PATH = "/var/lib/smartfrind/smart_memory.db"
CURRICULUM_DIR = "/opt/smartfrind/curriculum"

# إنشاء مجلد المنهج
os.makedirs(CURRICULUM_DIR, exist_ok=True)

def get_db_connection():
    return sqlite3.connect(DB_PATH, check_same_thread=False)

def create_curriculum_files():
    """إنشاء ملفات المنهج الشامل"""
    
    # ملف المنهج الرئيسي
    curriculum_content = """
# منهج تعلّم مُكثّف لبناء معرفة صحيحة وقوية لنماذج الذكاء الاصطناعي

## الأساس النظري والعملي
- Deep Learning Book (Goodfellow, Bengio, Courville)
- CS231n Vision (ملاحظات ومحاضرات)
- CS224N NLP (شتاء 2025)
- fast.ai Practical Deep Learning

## LLMs والتطبيق العملي
- Hugging Face LLM Course
- Transformers Documentation
- Cohere LLM University

## التقييم والموثوقية
- Stanford HELM (التقييم الشامل)
- تقييم نماذج اللغة الحديثة

## الإنتاج وMLOps
- Google Cloud MLOps (CI/CD/CT)
- ML Test Score من Google
- Machine Learning in Production من DeepLearning.AI
- Vertex AI MLOps

## البيانات أولًا (Data-Centric AI)
- cleanlab لاكتشاف أخطاء البيانات
- Data-Centric AI Hub
- CleanVision لفحص جودة الصور

## خطة 8 أسابيع تنفيذية

### الأسبوع 1 - القاعدة العملية السريعة
- fast.ai درسان + تمارين Production-ready
- تدريب نموذج تصنيف بسيط
- نموذج أولي + تقرير أخطاء بيانات

### الأسبوع 2 - أساس نظري مُوجّه
- فصول مختارة من Deep Learning Book
- CS231n: Loss, Backprop, Optimization
- ملخّص مفاهيمي + تحسينات تدريب

### الأسبوع 3 - LLM Basics
- HF LLM Course Chapters 1–2
- تشغيل inference عبر Transformers
- خدمة تجريبية للاستدلال المحلي

### الأسبوع 4 - Fine-Tuning + RAG
- HF LLM Course Chapter 3 (Fine-tuning)
- بناء RAG مبسط على مستنداتك
- خدمة RAG أولية + قياسات زمن/كلفة

### الأسبوع 5 - Data-Centric Sprint
- cleanlab + CleanVision على بياناتك
- سياسة وسم/تنظيف منهجية
- تقرير جودة بيانات، انخفاض واضح في خطأ التحقق

### الأسبوع 6 - التقييم الشامل
- إعداد HELM/بدائله لمهامك الأساسية
- تعريف سيناريوهات ومقاييس أعمال
- لوحة نتائج معيارية لاتخاذ القرار

### الأسبوع 7 - MLOps Pipeline
- CI/CD/CT حسب أدلة Google + ML Test Score
- نشر نسخة أولى على بيئة staging مع مراقبة
- خط أنابيب مؤتمت + اختبارات موثقة

### الأسبوع 8 - صلابة إنتاجية
- Vertex AI أو بديل مكافئ لنشر مضبوط
- مراجعة مخاطر، تنبيهات، تتبّع انحراف البيانات
- إطلاق تجريبي، SLOs، وخطة تحسين ربع سنوية
"""
    
    with open(os.path.join(CURRICULUM_DIR, "AI_Master_Curriculum.md"), 'w', encoding='utf-8') as f:
        f.write(curriculum_content)
    
    # ملف CSV بالروابط
    csv_content = """Category,Name,URL
Theory,Deep Learning Book,https://www.deeplearningbook.org/
Vision,CS231n Notes,https://cs231n.github.io/
Vision,CS231n Course Page,https://cs231n.stanford.edu/
NLP,CS224N 2025,https://web.stanford.edu/class/cs224n/
Practical,fast.ai Course,https://course.fast.ai/
LLM,Hugging Face LLM Course,https://huggingface.co/learn/llm-course/en/chapter1/1
LLM,HF Learn Hub,https://huggingface.co/learn
LLM,Transformers Docs,https://huggingface.co/docs/transformers/en/index
LLM,Transformers Quickstart,https://huggingface.co/docs/transformers/en/quicktour
LLM,Cohere LLM University,https://cohere.com/llmu
LLM,Cohere LLMU Docs,https://docs.cohere.com/docs/llmu-2
Eval,HELM Portal,https://crfm.stanford.edu/helm/
Eval,HELM GitHub,https://github.com/stanford-crfm/helm
Eval,HELM Paper,https://arxiv.org/abs/2211.09110
MLOps,GCP MLOps CI/CD/CT,https://docs.cloud.google.com/architecture/mlops-continuous-delivery-and-automation-pipelines-in-machine-learning
MLOps,ML Test Score (site),https://research.google/pubs/the-ml-test-score-a-rubric-for-ml-production-readiness-and-technical-debt-reduction/
MLOps,ML Test Score (PDF),https://research.google.com/pubs/archive/45742.pdf
MLOps,Vertex AI MLOps,https://cloud.google.com/vertex-ai/docs/start/introduction-mlops
MLOps,DL.ai ML in Production,https://www.deeplearning.ai/courses/machine-learning-in-production/
MLOps,DL.ai Coursera MLiP,https://www.coursera.org/learn/introduction-to-machine-learning-in-production
Data,cleanlab Docs,https://docs.cleanlab.ai/
Data,cleanlab GitHub,https://github.com/cleanlab/cleanlab
Data,Landing Data-Centric AI,https://landing.ai/data-centric-ai
Data,DataCentricAI Hub,https://datacentricai.org/
Data,CleanVision Docs,https://cleanvision.readthedocs.io/
Research,HF Trending Papers,https://huggingface.co/papers/trending
Research,HF Daily Papers,https://huggingface.co/papers
"""
    
    with open(os.path.join(CURRICULUM_DIR, "AI_Links.csv"), 'w', encoding='utf-8') as f:
        f.write(csv_content)
    
    print("✅ تم إنشاء ملفات المنهج الشامل")

def extract_knowledge_from_curriculum():
    """استخراج المعرفة من المنهج"""
    conn = get_db_connection()
    cursor = conn.cursor()
    
    # قراءة ملف المنهج
    with open(os.path.join(CURRICULUM_DIR, "AI_Master_Curriculum.md"), 'r', encoding='utf-8') as f:
        curriculum = f.read()
    
    # قراءة CSV الروابط
    links_by_category = {}
    with open(os.path.join(CURRICULUM_DIR, "AI_Links.csv"), 'r', encoding='utf-8') as f:
        reader = csv.DictReader(f)
        for row in reader:
            category = row['Category']
            if category not in links_by_category:
                links_by_category[category] = []
            links_by_category[category].append(row)
    
    knowledge_items = []
    
    # استخراج الأقسام الرئيسية من المنهج
    sections = re.split(r'\n##+ ', curriculum)
    
    for section in sections:
        if not section.strip():
            continue
            
        lines = section.split('\n')
        title = lines[0].strip('# ').strip()
        content = '\n'.join(lines[1:]).strip()
        
        if title and content:
            # إنشاء معرفة من العنوان والمحتوى
            knowledge_items.extend(create_knowledge_from_section(title, content))
    
    # إضافة معرفة من خطة 8 أسابيع
    week_plan_section = re.search(r'## خطة 8 أسابيع تنفيذية(.*?)(?=##|$)', curriculum, re.DOTALL)
    if week_plan_section:
        week_plan = week_plan_section.group(1)
        knowledge_items.extend(extract_weekly_plan_knowledge(week_plan))
    
    # إضافة معرفة من الروابط
    knowledge_items.extend(create_knowledge_from_links(links_by_category))
    
    # إدخال المعرفة في قاعدة البيانات
    inserted_count = 0
    for item in knowledge_items:
        try:
            cursor.execute("""
                INSERT INTO ai_memory (user_input, ai_response, category)
                VALUES (?, ?, ?)
            """, (item['user_input'], item['ai_response'], item['category']))
            inserted_count += 1
        except Exception as e:
            continue
    
    conn.commit()
    
    # الإحصائيات
    cursor.execute("SELECT COUNT(*) FROM ai_memory")
    total_count = cursor.fetchone()[0]
    
    print(f"\n🎉 تم استخراج المعرفة من المنهج الشامل!")
    print(f"📥 تم إضافة {inserted_count} عنصر معرفي جديد")
    print(f"📊 الإجمالي النهائي: {total_count} سجل")
    
    conn.close()
    
    return inserted_count

def create_knowledge_from_section(title, content):
    """إنشاء معرفة من قسم المنهج"""
    items = []
    
    # أسئلة متنوعة عن القسم
    questions = [
        f"ما هو {title}؟",
        f"ما هي {title}؟",
        f"شرح {title}",
        f"تعريف {title}",
        f"معلومات عن {title}",
        f"ما أهمية {title} في الذكاء الاصطناعي؟"
    ]
    
    for question in questions:
        items.append({
            'user_input': question,
            'ai_response': f"{title}\n\n{content}",
            'category': 'curriculum'
        })
    
    # إضافة نسخ إنجليزية
    items.append({
        'user_input': f"What is {title}?",
        'ai_response': f"{title}\n\n{content}",
        'category': 'curriculum_en'
    })
    
    return items

def extract_weekly_plan_knowledge(week_plan):
    """استخراج المعرفة من خطة 8 أسابيع"""
    items = []
    
    # البحث عن أسابيع
    weeks = re.findall(r'### الأسبوع (\d+) - (.*?)\n(.*?)(?=###|$)', week_plan, re.DOTALL)
    
    for week_num, week_title, week_content in weeks:
        # معرفة عن كل أسبوع
        items.append({
            'user_input': f"ماذا أتعلم في الأسبوع {week_num} من منهج الذكاء الاصطناعي؟",
            'ai_response': f"الأسبوع {week_num}: {week_title}\n\n{week_content.strip()}",
            'category': 'weekly_plan'
        })
        
        items.append({
            'user_input': f"خطة الأسبوع {week_num} في تعلم الذكاء الاصطناعي",
            'ai_response': f"الأسبوع {week_num}: {week_title}\n\n{week_content.strip()}",
            'category': 'weekly_plan'
        })
    
    return items

def create_knowledge_from_links(links_by_category):
    """إنشاء معرفة من الروابط"""
    items = []
    
    for category, links in links_by_category.items():
        for link in links:
            # معرفة عن كل رابط
            items.append({
                'user_input': f"ما هو {link['Name']}؟",
                'ai_response': f"{link['Name']} هو مصدر في مجال {category}\n\nالرابط: {link['URL']}",
                'category': f"resources_{category.lower()}"
            })
            
            items.append({
                'user_input': f"رابط {link['Name']}",
                'ai_response': f"رابط {link['Name']}: {link['URL']}",
                'category': f"links_{category.lower()}"
            })
    
    return items

def create_comprehensive_ai_knowledge():
    """إنشاء معرفة شاملة عن الذكاء الاصطناعي"""
    conn = get_db_connection()
    cursor = conn.cursor()
    
    comprehensive_knowledge = [
        # مفاهيم أساسية في الذكاء الاصطناعي
        {
            'user_input': 'ما هو الذكاء الاصطناعي الشامل (AGI)؟',
            'ai_response': """الذكاء الاصطناعي الشامل (Artificial General Intelligence - AGI) هو ذكاء الآلات الذي يمكنه فهم، تعلم، وتطبيق المعرفة عبر مجموعة واسعة من المهام، مشابهًا للقدرات المعرفية البشرية.

الفرق بين AI و AGI:
- الذكاء الاصطناعي الضيق (Narrow AI): متخصص في مهام محددة
- الذكاء الاصطناعي الشامل (AGI): قدرات عامة تشبه البشر

التحديات:
- الفهم السياقي العام
- التعلم بنقل المعرفة
- الإبداع والتفكير المجرد
- الوعي الذاتي

الأبحاث الحالية:
- نماذج اللغة الكبيرة (LLMs)
- التعلم المعزز المتقدم
- الشبكات العصبية المركبة""",
            'category': 'ai_fundamentals'
        },
        
        # التعلم العميق المتقدم
        {
            'user_input': 'ما هي أحدث تقنيات التعلم العميق؟',
            'ai_response': """أحدث تقنيات التعلم العميق 2024-2025:

1. نماذج المحولات المتقدمة (Advanced Transformers):
   - Mixture of Experts (MoE)
   - Multi-modal Transformers
   - Efficient Attention Mechanisms

2. التعلم المعزز (Reinforcement Learning):
   - RLHF (Reinforcement Learning from Human Feedback)
   - PPO (Proximal Policy Optimization)
   - التعلم المعزز متعدد العوامل

3. النماذج التوليدية (Generative Models):
   - Diffusion Models
   - GANs المتقدمة
   - النماذج التوليدية الكبيرة

4. التقنيات الفعالة (Efficient Techniques):
   - Quantization
   - Pruning
   - Knowledge Distillation

5. التعلم متعدد الوسائط (Multimodal Learning):
   - النماذج التي تفهم النص، الصور، الصوت معًا
   - التقارب بين الرؤية واللغة""",
            'category': 'deep_learning_advanced'
        },
        
        # هندسة النماذج الكبيرة
        {
            'user_input': 'كيف أصمم نموذج لغة كبير؟',
            'ai_response': """تصميم نموذج لغة كبير (LLM) يتطلب:

1. البنية المعمارية:
   - عدد الطبقات: 12-96 طبقة
   - حجم التضمين: 1024-8192 بعدًا
   - عدد رؤوس الاهتمام: 16-128 رأس
   - سياق: 2048-128000 رمز

2. البيانات:
   - حجم مجموعة التدريب: 100GB-10TB نص
   - تنوع المصادر: ويب، كتب، مقالات، كود
   - التنظيف والمعالجة المسبقة

3. التدريب:
   - المرحلة 1: التدريب المسبق (Pre-training)
   - المرحلة 2: الضبط الدقيق (Fine-tuning)
   - المرحلة 3: المحاذاة (Alignment)

4. التحسين:
   - تدريب موازٍ على عدة GPUs/TPUs
   - استخدام تقنيات مثل ZeRO، Pipeline Parallelism
   - إدارة الذاكرة بفعالية

5. التقييم:
   - مقاييس اللغة: Perplexity
   - المهام القياسية: GLUE، SuperGLUE
   - التقييم البشري""",
            'category': 'llm_design'
        },
        
        # MLOps المتقدم
        {
            'user_input': 'ما هو MLOps المتقدم؟',
            'ai_response': """MLOps المتقدم يشمل:

1. خطوط الأنابيب الآلية:
   - CI/CD للتجارب والنماذج
   - التدريب وإعادة التدريب التلقائي
   - النشر الآلي مع A/B Testing

2. المراقبة المتقدمة:
   - كشف الانزياح (Data Drift)
   - مراقبة جودة النموذج
   - تتبع الأداء في الوقت الحقيقي

3. إصدارات وإدارة:
   - إصدارات النماذج والبيانات
   - إعادة إنتاج التجارب
   - إدارة التبعيات

4. الأمان والامتثال:
   - تفسير النماذج (Explainability)
   - الخصوصية (Federated Learning)
   - الامتثال للوائح

5. التحسين المستمر:
   - التعلم النشط (Active Learning)
   - التغذية الراجعة التلقائية
   - التحسين المستند إلى الأعمال

أدوات: Kubeflow Pipelines, MLflow, TFX, SageMaker Pipelines""",
            'category': 'advanced_mlops'
        },
        
        # أخلاقيات الذكاء الاصطناعي
        {
            'user_input': 'ما هي أخلاقيات الذكاء الاصطناعي؟',
            'ai_response': """أخلاقيات الذكاء الاصطناعي تشمل:

1. الإنصاف (Fairness):
   - منع الانحياز في النماذج
   - تكافؤ الفرص للجميع
   - الشمولية والتنوع

2. الشفافية (Transparency):
   - تفسير القرارات
   - إمكانية التدقيق
   - الوضوح في كيفية العمل

3. المسؤولية (Accountability):
   - تحديد المسؤول عن الأخطاء
   - آليات المساءلة
   - إجراءات التصحيح

4. الخصوصية (Privacy):
   - حماية البيانات الشخصية
   - التقنيات الحافظة للخصوصية
   - الموافقة المستنيرة

5. السلامة (Safety):
   - منع الاستخدام الضار
   - اختبارات القوة
   - آليات الطوارئ

6. التأثير المجتمعي:
   - التأثير على الوظائف
   - المساواة الاجتماعية
   - التنمية المستدامة""",
            'category': 'ai_ethics'
        }
    ]
    
    # إضافة المعرفة الشاملة
    inserted_count = 0
    for knowledge in comprehensive_knowledge:
        try:
            cursor.execute("""
                INSERT INTO ai_memory (user_input, ai_response, category)
                VALUES (?, ?, ?)
            """, (knowledge['user_input'], knowledge['ai_response'], knowledge['category']))
            inserted_count += 1
            
            # إضافة نسخة إنجليزية
            cursor.execute("""
                INSERT INTO ai_memory (user_input, ai_response, category)
                VALUES (?, ?, ?)
            """, (knowledge['user_input'].replace('ما هو', 'What is').replace('ما هي', 'What are'), 
                  knowledge['ai_response'], knowledge['category'] + '_en'))
            inserted_count += 1
        except:
            continue
    
    conn.commit()
    conn.close()
    
    return inserted_count

if __name__ == "__main__":
    print("🚀 بدء التعلم من المنهج الشامل للذكاء الاصطناعي...")
    
    # إنشاء ملفات المنهج
    create_curriculum_files()
    
    # استخراج المعرفة من المنهج
    curriculum_count = extract_knowledge_from_curriculum()
    
    # إضافة المعرفة الشاملة
    comprehensive_count = create_comprehensive_ai_knowledge()
    
    print(f"\n🎊 اكتمل بناء قاعدة المعرفة الشاملة!")
    print(f"📚 المعرفة من المنهج: {curriculum_count} عنصر")
    print(f"🧠 المعرفة الشاملة: {comprehensive_count} عنصر")
    print(f"💡 المجموع المضاف: {curriculum_count + comprehensive_count} عنصر معرفي")
