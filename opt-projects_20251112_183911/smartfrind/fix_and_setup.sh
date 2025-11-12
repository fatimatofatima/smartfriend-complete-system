#!/bin/bash

echo "🔧 تصحيح هيكل قاعدة البيانات..."

# إصلاح الجدول ليتوافق مع السبايدر
sqlite3 /var/lib/smartfrind/smart_memory.db << 'SQL'
-- إضافة الأعمدة المفقودة إذا لم تكن موجودة
ALTER TABLE ai_memory ADD COLUMN question TEXT;
ALTER TABLE ai_memory ADD COLUMN answer TEXT;
ALTER TABLE ai_memory ADD COLUMN content_hash TEXT;

-- تحديث البيانات الحالية
UPDATE ai_memory SET question = category WHERE question IS NULL;
UPDATE ai_memory SET answer = content WHERE answer IS NULL;

-- إنشاء فهرس للمحتوى المكرر
CREATE INDEX IF NOT EXISTS idx_content_hash ON ai_memory(content_hash);
SQL

echo "✅ تم تصحيح هيكل قاعدة البيانات"

# تشغيل التهيئة السريعة مرة أخرى
python3 /opt/smartfrind/quick_init.py

# اختبار السبايدر مباشرة
echo "🚀 اختبار السبايدر المباشر..."
python3 /opt/smartfrind/smart_spider.py

echo "🎉 اكتمل التصحيح والإعداد!"
