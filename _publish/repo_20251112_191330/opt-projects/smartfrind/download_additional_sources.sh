#!/bin/bash
set -e

SOURCES_DIR="/opt/smartfrind/knowledge_sources"
cd $SOURCES_DIR

echo "📥 جاري تنزيل مصادر إضافية..."

# مصادر Python متقدمة
cat > python_advanced.txt << 'PYTHON'
# Python المتقدم

## Decorators:
@decorator
def function():
    pass

## Generators:
def my_generator():
    yield 1
    yield 2

## Context Managers:
with open('file.txt', 'r') as f:
    content = f.read()

## Async/Await:
import asyncio
async def main():
    await asyncio.sleep(1)

## Metaclasses:
class Meta(type):
    pass

## Type Hints:
def greet(name: str) -> str:
    return f"Hello {name}"

## Popular Libraries:
- NumPy: الحسابات العلمية
- Pandas: تحليل البيانات
- Matplotlib: الرسم البياني
- Requests: طلبات HTTP
- Django: تطوير الويب
PYTHON

# مصادر الخوارزميات
cat > algorithms.txt << 'ALGO'
# الخوارزميات وهياكل البيانات

## هياكل البيانات:
- المصفوفات (Arrays)
- القوائم المرتبطة (Linked Lists)
- المكدس (Stack)
- الطابور (Queue)
- الأشجار (Trees)
- الرسوم البيانية (Graphs)

## خوارزميات البحث:
- البحث الخطي (Linear Search)
- البحث الثنائي (Binary Search)

## خوارزميات الترتيب:
- Bubble Sort
- Selection Sort
- Insertion Sort
- Merge Sort
- Quick Sort
- Heap Sort

## التعقيد الزمني:
- O(1): ثابت
- O(log n): لوغاريتمي
- O(n): خطي
- O(n²): تربيعي
- O(2ⁿ): أسي
ALGO

# مصادر الأمان السيبراني
cat > cybersecurity.txt << 'SECURITY'
# الأمان السيبراني

## أنواع الهجمات:
- Phishing: الاحتيال الإلكتروني
- Malware: البرمجيات الخبيثة
- DDoS: هجمات الحرمان من الخدمة
- SQL Injection: حقن SQL

## طرق الحماية:
- جدران الحماية (Firewalls)
- أنظمة كشف التسلل (IDS)
- التشفير (Encryption)
- المصادقة متعددة العوامل (MFA)

## أفضل الممارسات:
- تحديث البرامج باستمرار
- استخدام كلمات مرور قوية
- النسخ الاحتياطي المنتظم
- التدريب على الوعي الأمني
SECURITY

# مصادر DevOps
cat > devops.txt << 'DEVOPS'
# DevOps

## الممارسات:
- التكامل المستمر (CI)
- النشر المستمر (CD)
- البنية كرمز (IaC)
- المراقبة والتنبيه

## الأدوات:
- Jenkins: CI/CD
- Kubernetes: إدارة الحاويات
- Terraform: البنية كرمز
- Prometheus: المراقبة
- Grafana: لوحات التحكم

## مفاهيم:
- الحاويات (Containers)
- التكرارية (Microservices)
- البنية غير الخادمية (Serverless)
- التحول الأزرق-الأخضر (Blue-Green)
DEVOPS

echo "✅ تم إنشاء المصادر الإضافية"
