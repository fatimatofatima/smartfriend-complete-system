import sqlite3
import requests
import os
import re
import time

DB_PATH = "/var/lib/smartfrind/smart_memory.db"

def get_db_connection():
    return sqlite3.connect(DB_PATH, check_same_thread=False)

def extract_content_from_url(url):
    """استخراج محتوى ذو معنى من URL"""
    try:
        headers = {
            'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36',
            'Accept': 'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8'
        }
        response = requests.get(url, headers=headers, timeout=30)
        response.raise_for_status()
        
        # استخراج النص من HTML
        text = response.text
        
        # إزالة tags
        text = re.sub(r'<script[^>]*>.*?</script>', '', text, flags=re.DOTALL)
        text = re.sub(r'<style[^>]*>.*?</style>', '', text, flags=re.DOTALL)
        text = re.sub(r'<[^>]+>', ' ', text)
        text = re.sub(r'\s+', ' ', text)
        
        return text.strip()
    
    except Exception as e:
        print(f"❌ فشل استخراج من {url}: {e}")
        return None

def create_knowledge_from_urls():
    """إنشاء معرفة من رواقع محددة عالية الجودة"""
    conn = get_db_connection()
    cursor = conn.cursor()
    
    # رواقع معرفية عالية الجودة
    premium_urls = [
        # التعلم العميق والأساس النظري
        {
            'url': 'https://github.com/janishar/mit-deep-learning-book-pdf',
            'name': 'MIT Deep Learning Book',
            'category': 'deep_learning_theory'
        },
        {
            'url': 'https://cs231n.github.io/',
            'name': 'Stanford CS231n Notes', 
            'category': 'computer_vision'
        },
        {
            'url': 'https://web.stanford.edu/class/cs224n/readings.html',
            'name': 'Stanford CS224N Readings',
            'category': 'nlp'
        },
        
        # LLMs والتطبيقات
        {
            'url': 'https://huggingface.co/course/chapter1',
            'name': 'Hugging Face NLP Course',
            'category': 'llm_course'
        },
        {
            'url': 'https://docs.cohere.com/docs',
            'name': 'Cohere Documentation',
            'category': 'llm_apis'
        },
        
        # MLOps والإنتاج
        {
            'url': 'https://kubeflow.org/',
            'name': 'Kubeflow Documentation',
            'category': 'mlops'
        },
        {
            'url': 'https://mlflow.org/docs/latest/index.html',
            'name': 'MLflow Documentation', 
            'category': 'mlops'
        }
    ]
    
    # معرفة ثابتة عالية الجودة (للرواقع التي قد تفشل)
    static_premium_knowledge = [
        # التعلم العميق المتقدم
        {
            'user_input': 'ما هو الفرق بين CNN و Transformer؟',
            'ai_response': """الفرق بين CNN وTransformer:

الشبكات التلافيفية (CNNs):
- مصممة للبيانات الشبكية (الصور)
- تستخدم المرشحات التلافيفية المحلية
- فعالة في استخراج الميزات المكانية
- أمثلة: ResNet, VGG, EfficientNet

نماذج Transformer:
- مصممة للبيانات المتسلسلة (النص)
- تستخدم الاهتمام الذاتي العالمي
- تتعلم العلاقات طويلة المدى
- أمثلة: BERT, GPT, Vision Transformer

الاستخدامات:
- CNNs: الرؤية الحاسوبية التقليدية
- Transformers: NLP، الرؤية الحديثة، البيانات المتسلسلة

الهجينة: Vision Transformers (ViT) تجمع المزايا""",
            'category': 'deep_learning_comparison'
        },
        
        # تقنيات LLM المتقدمة
        {
            'user_input': 'ما هو Fine-tuning وكيف يعمل؟',
            'ai_response': """الضبط الدقيق (Fine-tuning) هو عملية تدريب نموذج مسبق التدريب على بيانات محددة لمهمة معينة.

أنواع Fine-tuning:
1. الضبط الدقيق الكامل:
   - تحديث جميع معاملات النموذج
   - يتطلب بيانات كثيرة
   - دقة عيدة لكن تكلفة مرتفعة

2. الضبط الدقيق الجزئي:
   - تحديث بعض الطبقات فقط
   - توازن بين الدقة والتكلفة

3. P-tuning / Prompt-tuning:
   - تدريب prompts فقط
   - كفاءة عالية
   - مناسب عندما لا يمكن تعديل النموذج

4. LoRA (Low-Rank Adaptation):
   - إضافة طبقات منخفضة الرتبة
   - كفاءة عالية مع الحفاظ على الدقة

التطبيقات:
- التكيف مع مجال معين (طبي، قانوني)
- تحسين الأداء في مهام محددة
- تعديل نمط التوليد""",
            'category': 'llm_techniques'
        },
        
        # MLOps المتقدم
        {
            'user_input': 'كيف أصمم خط أنابيب MLOps كامل؟',
            'ai_response': """تصميم خط أنابيب MLOps كامل:

1. مرحلة التطوير:
   - إصدار البيانات (Data Versioning): DVC
   - التجارب (Experiments): MLflow, Weights & Biases
   - التدريب التلقائي: AutoML، بحث Hyperparameters

2. مرحلة النشر:
   - تعبئة النماذج: Docker
   - إدارة النماذج: MLflow Model Registry
   - النشر: Kubernetes, Kubeflow

3. مرحلة التشغيل:
   - المراقبة: Prometheus, Grafana
   - ك الانزياح: Evidently, Amazon SageMaker Model Monitor
   - إعادة التدريب التلقائي

4. مرحلة الحوكمة:
   - تتبع السلالة (Lineage)
   - التوثيق
   - الامتثال والأمان

أدوات متكاملة: Kubeflow Pipelines, Azure ML, SageMaker Pipelines""",
            'category': 'mlops_advanced'
        },
        
        # تقييم النماذج المتقدم
        {
            'user_input': 'ما هي أحدث طرق تقييم نماذج اللغة؟',
            'ai_response': """أحدث طرق تقييم نماذج اللغة:

1. التقييم الشامل (HELM):
   - تقييم متعدد الأبعاد
   - 16 مهمة أساسية
   - 7 مقاييس جودة
   - تقييم الكفاءة والتكلفة

2. التقييم القائم على LLM:
   - استخدام نماذج لغة كحكام
   - تقييم الجودة الذاتية
   - مقارنة الإجابات

3. التقييم البشري:
   - تقييم الجودة البشرية
   - مقاييس مثل: الدقة، الصلة، الاتساق

4. التقييم الخاص بالمجال:
   - تقييم طبي: MedQA
   - تقييم قانوني: LegalBench
   - تقييم برمجي: HumanEval

5. تقييم السلامة:
   - كشف الانحياز
   - تقييم السميّة
   - اختبارات القوة (Stress tests)""",
            'category': 'evaluation_advanced'
        },
        
        # Data-Centric AI المتقدم
        {
            'user_input': 'كيف أحسن جودة البيانات باستخدام cleanlab؟',
            'ai_response': """تحسين جودة البيانات باستخدام cleanlab:

1. اكتشاف التسميات الخاطئة:
   - تحليل الثقة في التوقعات
   - تحديد العينات المشكوك فيها
   - cleanlab.find_label_issues()

2. تنظيف البيانات:
   - إصلاح التسميات الخاطئة
   - إزالة البيانات المزعجة
   - cleanlab.cleanlab()

3. تقييم جودة البيانات:
   - قياس جودة مجموعة البيانات
   - تحديد مناطق المشكلة
   - cleanlab.dataset.health_summary()

4. التعلم ببيانات ضعيفة:
   - التدريب بوجود تسميات خاطئة
   - cleanlab.classification.CleanLearning

المزايا:
- تحسين دقة النموذج بنسبة 10-30%
- تقليل وقت التنظيف اليدوي
- نماذج أكثر موثوقية

التطبيقات: الصور، النص، البيانات الجدولية""",
            'category': 'data_quality_tools'
        }
    ]
    
    # إضافة المعرفة الثابتة أولاً
    added_count = 0
    for knowledge in static_premium_knowledge:
        try:
            cursor.execute("""
                INSERT INTO ai_memory (user_input, ai_response, category)
                VALUES (?, ?, ?)
            """, (knowledge['user_input'], knowledge['ai_response'], knowledge['category']))
            added_count += 1
        except Exception as e:
            print(f"⚠️ خطأ في إضافة المعرفة الثابتة: {e}")
    
    print(f"✅ تم إضافة {added_count} عنصر معرفي ثابت")
    
    # محاولة استخراج المعرفة من الرواقع
    for url_info in premium_urls:
        print(f"🌐 معالجة: {url_info['name']}")
        
        content = extract_content_from_url(url_info['url'])
        if content:
            # استخراج أقسام مهمة
            sections = re.findall(r'[A-Z][^.!?]*[.!?]', content)
            
            for i, section in enumerate(sections[:20]):  # أول 20 قسم
                if len(section) > 50 and len(section) < 500:
                    # إنشاء سؤال وجواب
                    question = f"ما هو {url_info['name']} في {url_info['category']}؟"
                    answer = f"من {url_info['name']}:\n\n{section}"
                    
                    try:
                        cursor.execute("""
                            INSERT INTO ai_memory (user_input, ai_response, category)
                            VALUES (?, ?, ?)
                        """, (question, answer, url_info['category']))
                        added_count += 1
                    except:
                        pass
        
        time.sleep(2)  # احترام الخوادم
    
    conn.commit()
    
    # الإحصائيات النهائية
    cursor.execute("SELECT COUNT(*) FROM ai_memory")
    total = cursor.fetchone()[0]
    
    print(f"\n🎉 اكتمل التعلم من المصادر الممتازة!")
    print(f"📊 الإجمالي النهائي: {total} سجل معرفي")
    
    conn.close()

if __name__ == "__main__":
    print("🚀 بدء التعلم من المصادر المحددة عالية الجودة...")
    create_knowledge_from_urls()
