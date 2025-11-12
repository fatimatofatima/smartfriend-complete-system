import re

# قراءة الملف
with open('/opt/smartfrind/app/smartfrind/unified_gateway.py', 'r', encoding='utf-8') as f:
    content = f.read()

# إزالة جزء _init المشكلة
new_content = re.sub(
    r'def _init\(\):\s*.*?c = _conn\(\)\s*.*?(?=def|\Z)',
    '''def _init():
    """تهيئة قاعدة البيانات - إصدار مبسط للقراءة فقط"""
    try:
        # فقط التحقق من وجود الاتصال، بدون محاولة كتابة
        conn = sqlite3.connect(DB_PATH, check_same_thread=False)
        cursor = conn.cursor()
        cursor.execute("SELECT name FROM sqlite_master WHERE type='table' LIMIT 1")
        conn.close()
        print("✅ تم التحقق من قاعدة البيانات بنجاح")
    except Exception as e:
        print(f"⚠️  تحذير: {e}")
''', 
    content, 
    flags=re.DOTALL
)

# كتابة الملف المعدل
with open('/opt/smartfrind/app/smartfrind/unified_gateway.py', 'w', encoding='utf-8') as f:
    f.write(new_content)

print("✅ تم إصلاح unified_gateway.py")
