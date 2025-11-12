#!/bin/bash
# سكربت اختبار السبايدر

echo "🧪 اختبار السبايدر الذكي..."

# اختبار قاعدة البيانات
python3 -c "
import sqlite3
conn = sqlite3.connect('/var/lib/smartfrind/smart_memory.db')
cursor = conn.cursor()
cursor.execute('SELECT COUNT(*) FROM ai_memory')
count = cursor.fetchone()[0]
print(f'📊 عدد السجلات في الذاكرة: {count}')
conn.close()
"

# اختبار الواجهات
echo "🌐 اختبار واجهات السبايدر..."

# اختبار مصادر الزحف
curl -s "http://127.0.0.1:8210/spider/sources" | python3 -m json.tool

# اختبار إحصائيات الذاكرة  
curl -s "http://127.0.0.1:8210/memory/stats" | python3 -m json.tool

echo "✅ اكتمل الاختبار"
