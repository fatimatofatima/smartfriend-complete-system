#!/usr/bin/env bash
echo "🧪 Testing SmartFriend Unified API..."

# اختبار الصحة
echo "1. Health check:"
curl -s "http://127.0.0.1:8210/health" | jq . || echo "❌ API not running"

# اختبار الإحصائيات
echo -e "\n2. System stats:"
curl -s "http://127.0.0.1:8210/stats" | jq . || echo "❌ Stats endpoint failed"

# اختبار البحث
echo -e "\n3. Testing search:"
curl -s -X POST "http://127.0.0.1:8210/search" \
  -H "Content-Type: application/json" \
  -d '{"query": "python fastapi", "limit": 3}' | jq . || echo "❌ Search failed"

# اختبار الذاكرة
echo -e "\n4. Testing memory:"
curl -s "http://127.0.0.1:8210/memory?limit=5" | jq . || echo "❌ Memory endpoint failed"

echo -e "\n✅ Basic tests completed"
