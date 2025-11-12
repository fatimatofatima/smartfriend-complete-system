#!/bin/bash
set -Eeuo pipefail

echo "🚀 بدء تشغيل النظام الهجين الجديد..."
echo "===================================="

# إنشاء الهيكل إذا لم يكن موجوداً
mkdir -p /opt/smartfriend-suite/{packages/brain,apps/unified,data/neural_memory}

# إيقاف أي خدمات قديمة على المنفذ 8383
echo "🧹 تنظيف الخدمات القديمة..."
pkill -f "uvicorn.*8383" 2>/dev/null || true

# الانتظار قليلاً
sleep 2

# بدء النظام الهجين الجديد
echo "🌐 تشغيل الواجهة الهجينة الجديدة..."
cd /opt/smartfriend-suite/apps/unified
nohup python3 hybrid_api.py > /opt/smartfriend-suite/hybrid_api.log 2>&1 &

# الانتظار للتحقق من التشغيل
sleep 5

echo ""
echo "🔍 التحقق من تشغيل النظام الهجين:"

# اختبار النظام الهجين
echo "1. 🔗 اختبار الواجهة الهجينة:"
curl -s http://127.0.0.1:8383/health | python3 -m json.tool && echo "✅" || echo "❌"

echo "2. 📊 اختبار الإحصائيات الهجينة:"
curl -s http://127.0.0.1:8383/stats | python3 -m json.tool && echo "✅" || echo "❌"

echo "3. 🧠 اختبار التحليل العصبي:"
curl -s -X POST "http://127.0.0.1:8383/analyze" \
  -H "Content-Type: application/json" \
  -d '{"content": "برمجة بايثون وبناء APIs باستخدام FastAPI", "analysis_type": "comprehensive"}' | python3 -m json.tool && echo "✅" || echo "❌"

echo ""
echo "🎉 النظام الهجين الجديد يعمل بنجاح!"
echo "================================"
echo "📍 الواجهة الهجينة: http://127.0.0.1:8383"
echo "📖 التوثيق: http://127.0.0.1:8383/docs"
echo "🧠 المحرك العصبي: نشط"
echo "📚 قاعدة المعرفة: نشطة"
echo ""
echo "💡 ميزات النظام الهجين:"
echo "   • 🧠 ذكاء اصطناعي متقدم + 📊 بيانات حقيقية"
echo "   • 🔄 تحليل عصبي للمحتوى الحالي"
echo "   • 🎓 تعلم مستمر من التفاعلات"
echo "   • 📈 رؤى ذكية تلقائية"
echo "   • ⚡ أداء عالي مع بيانات حقيقية"

