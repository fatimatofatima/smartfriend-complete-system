#!/bin/bash
# 🧠 SmartFrind MONITOR - ملف مدمج
# 📅 تم الإنشاء: Sat Nov  8 05:25:25 +03 2025
# 🔄 دمج تلقائي من مصادر متعددة

echo "🚀 تشغيل monitor المدمج..."

# ===================================================
# 📄 المصدر: /root/sf_ai_monitor.sh
# ===================================================
#!/bin/bash
echo "=== 🧠 مراقب النظام الذكي ==="
echo ""

# حالة الخدمات
echo "🔧 حالة الخدمات:"
systemctl is-active smartfrind-ai-gateway.service >/dev/null && echo "✅ AI Gateway: نشط" || echo "❌ AI Gateway: متوقف"
systemctl is-active smartfrind-gateway.service >/dev/null && echo "✅ Legacy Gateway: نشط" || echo "❌ Legacy Gateway: متوقف"

# حالة الـ APIs
echo ""
echo "🌐 حالة الـ APIs:"
curl -s http://127.0.0.1:8211/ping >/dev/null && echo "✅ API الذكي (8211): يعمل" || echo "❌ API الذكي (8211): لا يعمل"
curl -s http://127.0.0.1:8210/ping >/dev/null && echo "✅ API التقليدي (8210): يعمل" || echo "❌ API التقليدي (8210): لا يعمل"

# إحصائيات
echo ""
echo "📊 الإحصائيات:"
if curl -s http://127.0.0.1:8211/health >/dev/null; then
    stats=$(curl -s http://127.0.0.1:8211/health)
    echo "   الذكريات: $(echo $stats | python3 -c "import json,sys; d=json.load(sys.stdin); print(d.get('stats',{}).get('total_memories',0))")"
    echo "   المعرفة: $(echo $stats | python3 -c "import json,sys; d=json.load(sys.stdin); print(d.get('stats',{}).get('knowledge_items',0))")"
    echo "   التصنيفات: $(echo $stats | python3 -c "import json,sys; d=json.load(sys.stdin); print(d.get('stats',{}).get('categories_count',0))")"
fi

echo ""
echo "🔗 الروابط:"
echo "   API الذكي: http://127.0.0.1:8211"
echo "   API التقليدي: http://127.0.0.1:8210"

# ===================================================
# 📄 المصدر: /root/sf_monitor.sh
# ===================================================
#!/bin/bash
echo "=== 🧠 مراقب النظام الذكي ==="

# حالة الخدمة
if systemctl is-active smartfrind-gateway.service >/dev/null; then
    echo "🔧 الخدمة: ✅ نشطة"
else
    echo "🔧 الخدمة: ❌ متوقفة"
fi

# حالة الـ API
if curl -s http://127.0.0.1:8210/ping >/dev/null; then
    echo "🌐 الـ API: ✅ يعمل"
    # جلب الإحصائيات
    health=$(curl -s http://127.0.0.1:8210/health)
    memories=$(echo "$health" | jq -r '.total_memories // 0')
    version=$(echo "$health" | jq -r '.version // "unknown"')
    
    echo "📊 الإصدار: $version"
    echo "💾 الذكريات: $memories"
    
    # عرض آخر الذكريات
    echo -e "\n🕒 آخر الذكريات:"
    memories_data=$(curl -s "http://127.0.0.1:8210/ai/recall?limit=3")
    echo "$memories_data" | jq -r '.results[]? | "   • \(.input[0:30])... → \(.response[0:30])..."' 2>/dev/null || echo "   ⏳ لا توجد ذكريات بعد"
else
    echo "🌐 الـ API: ❌ لا يعمل"
fi

echo -e "\n🔗 الروابط:"
echo "   http://127.0.0.1:8210 - الواجهة الرئيسية"
echo "   http://127.0.0.1:8210/health - حالة النظام"
echo "   http://127.0.0.1:8210/ai/memory/stats - إحصائيات الذاكرة"

# ===================================================
# 📄 المصدر: /root/disk_monitor.sh
# ===================================================
#!/bin/bash
THRESHOLD=80
CURRENT_USAGE=$(df / | awk 'NR==2 {print $5}' | sed 's/%//')

echo "📊 استخدام المساحة الحالي: $CURRENT_USAGE%"

if [ "$CURRENT_USAGE" -gt "$THRESHOLD" ]; then
    echo "🚨 تنبيه: المساحة منخفضة! بدء التنظيف..."
    /root/cleanup_memory.sh
    
    # إشعار إضافي
    wall "🚨 انتباه: مساحة السيرفر منخفضة ($CURRENT_USAGE%). تم تنفيذ التنظيف التلقائي."
fi

# ===================================================
# 📄 المصدر: /root/sf_ai_monitor.sh
# ===================================================
#!/bin/bash
echo "=== 🧠 مراقب النظام الذكي ==="
echo ""

# حالة الخدمات
echo "🔧 حالة الخدمات:"
systemctl is-active smartfrind-ai-gateway.service >/dev/null && echo "✅ AI Gateway: نشط" || echo "❌ AI Gateway: متوقف"
systemctl is-active smartfrind-gateway.service >/dev/null && echo "✅ Legacy Gateway: نشط" || echo "❌ Legacy Gateway: متوقف"

# حالة الـ APIs
echo ""
echo "🌐 حالة الـ APIs:"
curl -s http://127.0.0.1:8211/ping >/dev/null && echo "✅ API الذكي (8211): يعمل" || echo "❌ API الذكي (8211): لا يعمل"
curl -s http://127.0.0.1:8210/ping >/dev/null && echo "✅ API التقليدي (8210): يعمل" || echo "❌ API التقليدي (8210): لا يعمل"

# إحصائيات
echo ""
echo "📊 الإحصائيات:"
if curl -s http://127.0.0.1:8211/health >/dev/null; then
    stats=$(curl -s http://127.0.0.1:8211/health)
    echo "   الذكريات: $(echo $stats | python3 -c "import json,sys; d=json.load(sys.stdin); print(d.get('stats',{}).get('total_memories',0))")"
    echo "   المعرفة: $(echo $stats | python3 -c "import json,sys; d=json.load(sys.stdin); print(d.get('stats',{}).get('knowledge_items',0))")"
    echo "   التصنيفات: $(echo $stats | python3 -c "import json,sys; d=json.load(sys.stdin); print(d.get('stats',{}).get('categories_count',0))")"
fi

echo ""
echo "🔗 الروابط:"
echo "   API الذكي: http://127.0.0.1:8211"
echo "   API التقليدي: http://127.0.0.1:8210"

# ===================================================
# 📄 المصدر: /root/sf_monitor.sh
# ===================================================
#!/bin/bash
echo "=== 🧠 مراقب النظام الذكي ==="

# حالة الخدمة
if systemctl is-active smartfrind-gateway.service >/dev/null; then
    echo "🔧 الخدمة: ✅ نشطة"
else
    echo "🔧 الخدمة: ❌ متوقفة"
fi

# حالة الـ API
if curl -s http://127.0.0.1:8210/ping >/dev/null; then
    echo "🌐 الـ API: ✅ يعمل"
    # جلب الإحصائيات
    health=$(curl -s http://127.0.0.1:8210/health)
    memories=$(echo "$health" | jq -r '.total_memories // 0')
    version=$(echo "$health" | jq -r '.version // "unknown"')
    
    echo "📊 الإصدار: $version"
    echo "💾 الذكريات: $memories"
    
    # عرض آخر الذكريات
    echo -e "\n🕒 آخر الذكريات:"
    memories_data=$(curl -s "http://127.0.0.1:8210/ai/recall?limit=3")
    echo "$memories_data" | jq -r '.results[]? | "   • \(.input[0:30])... → \(.response[0:30])..."' 2>/dev/null || echo "   ⏳ لا توجد ذكريات بعد"
else
    echo "🌐 الـ API: ❌ لا يعمل"
fi

echo -e "\n🔗 الروابط:"
echo "   http://127.0.0.1:8210 - الواجهة الرئيسية"
echo "   http://127.0.0.1:8210/health - حالة النظام"
echo "   http://127.0.0.1:8210/ai/memory/stats - إحصائيات الذاكرة"

# ===================================================
# 📄 المصدر: /root/smartfrind_monitor.sh
# ===================================================
#!/usr/bin/env bash
# مراقب نهائي لـ SmartFrind Gateway
echo "=== SmartFrind Gateway Monitor ==="
echo "الوقت: $(date)"
echo ""

# حالة الخدمة
echo "🔧 حالة الخدمة:"
systemctl is-active smartfrind-gateway.service && echo "✅ نشطة" || echo "❌ غير نشطة"

# فحص الصحة
echo ""
echo "❤️  فحص الصحة:"
health=$(curl -s http://127.0.0.1:8210/health)
echo "$health" | jq '.' 2>/dev/null || echo "$health"

# الذاكرة
echo ""
echo "🧠 الذاكرة:"
memory=$(curl -s http://127.0.0.1:8210/memory)
count=$(echo "$memory" | jq '.count' 2>/dev/null || echo "unknown")
echo "عدد العناصر: $count"

# اختبار سؤال
echo ""
echo "❓ اختبار السؤال:"
answer=$(curl -s -X POST http://127.0.0.1:8210/ask \
  -H "Content-Type: application/json" \
  -d '{"question":"كيف حالك؟"}' | jq '.answer, .source' 2>/dev/null)
echo "الإجابة: $answer"

# استخدام الموارد
echo ""
echo "📊 استخدام الموارد:"
ps aux | grep uvicorn | grep -v grep | awk '{print "ذاكرة: " $6/1024 " MB", "معالج: " $3 "%"}'
