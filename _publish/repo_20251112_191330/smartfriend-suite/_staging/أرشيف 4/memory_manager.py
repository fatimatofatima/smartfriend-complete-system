import sqlite3
import os
import math

# --- إعدادات الذاكرة والتحكم في الحجم ---

DB_NAME = "data_home.db"
MAX_CAPACITY_GB = 50 
STOP_THRESHOLD_GB = 25 
BYTES_IN_GB = 1024 * 1024 * 1024

# --- وظائف الذاكرة الأساسية ---

def initialize_data_home():
    """
    يقوم بإنشاء ملف قاعدة البيانات وجدول 'knowledge_base' إذا لم يكن موجوداً.
    """
    print(f"جاري تهيئة الذاكرة (Data Home) للمشروع: {DB_NAME}")
    try:
        conn = sqlite3.connect(DB_NAME)
        cursor = conn.cursor()
        
        cursor.execute("""
            CREATE TABLE IF NOT EXISTS knowledge_base (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                raw_data TEXT,
                category TEXT NOT NULL,
                analysis_summary TEXT,
                confidence_score REAL,
                source_link TEXT,
                date_learned TIMESTAMP DEFAULT CURRENT_TIMESTAMP
            );
        """)
        
        conn.commit()
        print("✅ تم تهيئة الذاكرة بنجاح")
        
    except Exception as e:
        print(f"❌ حدث خطأ في قاعدة البيانات: {e}")
    finally:
        if conn:
            conn.close()

def check_memory_usage():
    """
    وظيفة الوعي بالموارد: تتحقق من حجم ملف قاعدة البيانات.
    """
    if not os.path.exists(DB_NAME):
        print(f"💡 الملف {DB_NAME} غير موجود بعد، الحجم صفر. يمكن الاستمرار في جمع البيانات.")
        return False
    
    file_size = os.path.getsize(DB_NAME)
    file_size_gb = file_size / BYTES_IN_GB
    
    stop_threshold_gb = STOP_THRESHOLD_GB
    limit_bytes = STOP_THRESHOLD_GB * BYTES_IN_GB
    
    print("-" * 50)
    print(f"سعة الذاكرة المراقبة: {file_size_gb:.4f} جيجابايت")
    print(f"الحد المعرفي للتوقف: {stop_threshold_gb} جيجابايت")
    print("-" * 50)
    
    if file_size >= limit_bytes:
        print("🛑 تنبيه الوعي بالموارد: وصل حجم الذاكرة إلى الحد المعرفي.")
        print("⚠️ يجب إيقاف السبايدر والبدء في تحليل وتصفية الخبرات الحالية.")
        return True
    else:
        percent_used = (file_size_gb / MAX_CAPACITY_GB) * 100
        percent_remaining_to_stop = ((stop_threshold_gb - file_size_gb) / stop_threshold_gb) * 100
        
        print(f"✅ سعة الذاكرة المستهلكة من الحد الأقصى ({MAX_CAPACITY_GB}GB): {percent_used:.2f}%")
        print(f"متبقي حتى حد التوقف المعرفي ({stop_threshold_gb}GB): {percent_remaining_to_stop:.2f}%")
        print("يمكن لنموذج الصديق الاستمرار في جمع البيانات باستخدام السبايدر.")
        return False

# --- اختبار الوظائف ---
if __name__ == "__main__":
    initialize_data_home()
    check_memory_usage()
