import sqlite3
import os

# مسارات قواعد البيانات
SOURCE_DB = "/var/lib/smartfrind/memory.db"
TARGET_DB = "/var/lib/smartfrind/smart_memory.db"

def transfer_data():
    print("🔍 فحص قواعد البيانات...")
    
    if not os.path.exists(SOURCE_DB):
        print(f"❌ قاعدة البيانات المصدر غير موجودة: {SOURCE_DB}")
        return False
    
    if not os.path.exists(TARGET_DB):
        print(f"❌ قاعدة البيانات الهدف غير موجودة: {TARGET_DB}")
        return False
    
    try:
        # الاتصال بقاعدة البيانات المصدر
        source_conn = sqlite3.connect(SOURCE_DB)
        source_cursor = source_conn.cursor()
        
        # الاتصال بقاعدة البيانات الهدف
        target_conn = sqlite3.connect(TARGET_DB)
        target_cursor = target_conn.cursor()
        
        # فحص الجداول في المصدر
        source_cursor.execute("SELECT name FROM sqlite_master WHERE type='table'")
        source_tables = source_cursor.fetchall()
        print(f"📊 الجداول في المصدر: {source_tables}")
        
        # البحث عن البيانات في memory.db
        for table_info in source_tables:
            table_name = table_info[0]
            if 'memory' in table_name.lower() or 'ai' in table_name.lower():
                print(f"🔍 فحص جدول: {table_name}")
                
                # جلب عدد السجلات
                source_cursor.execute(f"SELECT COUNT(*) FROM {table_name}")
                count = source_cursor.fetchone()[0]
                print(f"   عدد السجلات: {count}")
                
                # جلب عينة من البيانات
                source_cursor.execute(f"SELECT * FROM {table_name} LIMIT 3")
                sample = source_cursor.fetchall()
                print(f"   عينة: {sample}")
                
                # إذا كان هذا الجدول يحتوي على البيانات المطلوبة
                if count > 10:  # إذا كان فيه بيانات كافية
                    print(f"🎯 نقل البيانات من {table_name}...")
                    
                    # جلب جميع البيانات
                    source_cursor.execute(f"SELECT * FROM {table_name}")
                    rows = source_cursor.fetchall()
                    
                    # جلب أسماء الأعمدة
                    source_cursor.execute(f"PRAGMA table_info({table_name})")
                    columns = [col[1] for col in source_cursor.fetchall()]
                    print(f"   الأعمدة: {columns}")
                    
                    # محاولة مطابقة الأعمدة مع الجدول الهدف
                    for row in rows:
                        try:
                            # إذا كان الجدول يحتوي على أعمدة متوافقة
                            if len(columns) >= 2:
                                user_input = row[1] if len(row) > 1 else ""
                                ai_response = row[2] if len(row) > 2 else ""
                                category = row[3] if len(row) > 3 else "general"
                                
                                # إدخال في الجدول الهدف
                                target_cursor.execute("""
                                    INSERT INTO ai_memory (user_input, ai_response, category)
                                    VALUES (?, ?, ?)
                                """, (user_input, ai_response, category))
                        
                        except Exception as e:
                            print(f"   ⚠️  خطأ في نقل سجل: {e}")
                            continue
                    
                    print(f"✅ تم نقل {len(rows)} سجل من {table_name}")
        
        # حفظ التغييرات في الهدف
        target_conn.commit()
        
        # التحقق من النتيجة
        target_cursor.execute("SELECT COUNT(*) FROM ai_memory")
        final_count = target_cursor.fetchone()[0]
        print(f"🎉 العدد النهائي في smart_memory.db: {final_count} سجل")
        
        # إغلاق الاتصالات
        source_conn.close()
        target_conn.close()
        
        return True
        
    except Exception as e:
        print(f"❌ خطأ في نقل البيانات: {e}")
        return False

if __name__ == "__main__":
    if transfer_data():
        print("✅ تم نقل البيانات بنجاح!")
    else:
        print("❌ فشل نقل البيانات")
