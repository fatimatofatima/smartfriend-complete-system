#!/bin/bash
echo "🚀 بدء النظام المعرفي المتكامل..."

# تشغيل النظام الأساسي (الحالي)
systemctl start sf-hybrid.service sf-smartfrind.service sf-smartfactory.service

# تهيئة النظام المعرفي الجديد
python3 /opt/smartfriend-suite/cognitive_system/consciousness/self_awareness.py

# بدء المراقبة في الخلفية
python3 /opt/smartfriend-suite/cognitive_system/brain/self_monitor.py &

echo "✅ النظام المعرفي المتكامل جاهز"
echo "🧠 الوعي: /opt/smartfriend-suite/cognitive_system/consciousness/"
echo "📊 المراقبة: /opt/smartfriend-suite/cognitive_system/brain/"
echo "💾 الذاكرة: /opt/smartfriend-suite/cognitive_system/memory/"
