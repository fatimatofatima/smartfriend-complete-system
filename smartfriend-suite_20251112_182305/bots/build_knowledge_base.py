import sqlite3
import json

DB_PATH = "/var/lib/smartfrind/smart_memory.db"

# بيانات معرفية شاملة بالعربية والإنجليزية
KNOWLEDGE_BASE = [
    # البرمجة
    {
        "user_input": "ما هو Python؟",
        "ai_response": "Python هي لغة برمجة عالية المستوى، مفسرة، تفاعلية وكائنية التوجه. تُستخدم في تطوير الويب، تحليل البيانات، الذكاء الاصطناعي وغيرها.",
        "category": "programming"
    },
    {
        "user_input": "ما هي لغة Python؟",
        "ai_response": "Python لغة برمجة سهلة التعلم، تتميز ببساطة syntax وتستخدم في مجالات متعددة مثل web development, data science, AI, automation.",
        "category": "programming"
    },
    {
        "user_input": "python programming",
        "ai_response": "Python is a high-level programming language known for its simplicity and readability. It's widely used in web development, data analysis, AI, and scientific computing.",
        "category": "programming"
    },
    {
        "user_input": "ما هو Git؟",
        "ai_response": "Git هو نظام تحكم في النسخ (version control system) يُستخدم لتتبع التغييرات في ملفات الكمبيوتر وتنسيق العمل بين عدة أشخاص.",
        "category": "tools"
    },
    {
        "user_input": "git version control",
        "ai_response": "Git is a distributed version control system that helps developers track changes in source code during software development.",
        "category": "tools"
    },
    
    # الذكاء الاصطناعي
    {
        "user_input": "ما هو الذكاء الاصطناعي؟",
        "ai_response": "الذكاء الاصطناعي (AI) هو مجال من علوم الكمبيوتر يهتم بإنشاء أنظمة قادرة على أداء مهام تتطلب ذكاءً بشرياً مثل التعلم، التفكير، الإدراك، واتخاذ القرارات.",
        "category": "ai"
    },
    {
        "user_input": "artificial intelligence",
        "ai_response": "Artificial Intelligence (AI) refers to the simulation of human intelligence in machines that are programmed to think and learn like humans.",
        "category": "ai"
    },
    
    # اللغات
    {
        "user_input": "كيف أتعلم لغة جديدة؟",
        "ai_response": "لتعلم لغة جديدة: ابدأ بالأساسيات، مارس يومياً، استخدم التطبيقات، شاهد الأفلام باللغة الهدف، وتحدث مع متحدثين أصليين.",
        "category": "languages"
    },
    {
        "user_input": "learn english",
        "ai_response": "To learn English: start with basic vocabulary, practice daily, watch English movies, use language apps, and speak with native speakers.",
        "category": "languages"
    },
    {
        "user_input": "学习中文",
        "ai_response": "学习中文：从拼音开始，每天练习汉字，听中文音乐，看中国电影，和中国人交流。中文有四个声调，需要特别注意。",
        "category": "languages"
    },
    
    # البرمجة المتقدمة
    {
        "user_input": "ما هي OOP؟",
        "ai_response": "البرمجة كائنية التوجه (OOP) هي نموذج برمجة يعتمد على مفهوم 'الكائنات' التي تحتوي على بيانات وطرق. المبادئ الأساسية: التغليف، الوراثة، تعدد الأشكال.",
        "category": "programming"
    },
    {
        "user_input": "object oriented programming",
        "ai_response": "Object-Oriented Programming (OOP) is a programming paradigm based on the concept of objects, which can contain data and code. Key principles: encapsulation, inheritance, polymorphism.",
        "category": "programming"
    },
    
    # الأدوات والتقنيات
    {
        "user_input": "ما هو Docker؟",
        "ai_response": "Docker هو منصة مفتوحة المصدر لتطوير، شحن، وتشغيل التطبيقات باستخدام الحاويات. يسمح بتغليف التطبيق وكل تبعياته في حاوية موحدة.",
        "category": "devops"
    },
    {
        "user_input": "docker containers",
        "ai_response": "Docker is a platform that uses OS-level virtualization to deliver software in packages called containers. Containers are isolated from each other and bundle their own software, libraries and configuration files.",
        "category": "devops"
    },
    
    # قواعد البيانات
    {
        "user_input": "ما هو SQL؟",
        "ai_response": "SQL (Structured Query Language) هي لغة قياسية لإدارة قواعد البيانات العلائقية. تُستخدم لإنشاء، تعديل، واستعلام البيانات في قواعد البيانات.",
        "category": "database"
    },
    {
        "user_input": "SQL database",
        "ai_response": "SQL (Structured Query Language) is a standard language for managing and manipulating relational databases. It's used for querying, updating, and managing data.",
        "category": "database"
    }
]

def build_knowledge_base():
    conn = sqlite3.connect(DB_PATH)
    cursor = conn.cursor()
    
    # إضافة البيانات المعرفية
    for knowledge in KNOWLEDGE_BASE:
        try:
            cursor.execute("""
                INSERT INTO ai_memory (user_input, ai_response, category)
                VALUES (?, ?, ?)
            """, (knowledge["user_input"], knowledge["ai_response"], knowledge["category"]))
        except Exception as e:
            print(f"⚠️  خطأ في إضافة سجل: {e}")
    
    # حفظ التغييرات
    conn.commit()
    
    # عرض الإحصائيات
    cursor.execute("SELECT COUNT(*) FROM ai_memory")
    total = cursor.fetchone()[0]
    
    cursor.execute("SELECT category, COUNT(*) FROM ai_memory GROUP BY category")
    categories = cursor.fetchall()
    
    print(f"✅ تم بناء قاعدة المعرفة!")
    print(f"📊 إجمالي السجلات: {total}")
    print("📁 التصنيفات:")
    for category, count in categories:
        print(f"   {category}: {count} سجل")
    
    conn.close()

if __name__ == "__main__":
    build_knowledge_base()
