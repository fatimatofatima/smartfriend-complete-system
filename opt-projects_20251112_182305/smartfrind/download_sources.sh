#!/bin/bash
set -e

SOURCES_DIR="/opt/smartfrind/knowledge_sources"
cd $SOURCES_DIR

echo "📥 جاري تنزيل المصادر المعرفية..."

# 1. ويكي الكتب العربية (علوم الحاسب)
curl -s "https://ar.wikibooks.org/wiki/علوم_الحاسب" -o computer_science_ar.html 2>/dev/null || echo "⚠️  لم يتم تحميل علوم الحاسب"

# 2. ويكي الكتب الإنجليزية (Programming)
curl -s "https://en.wikibooks.org/wiki/Subject:Computer_programming" -o programming_en.html 2>/dev/null || echo "⚠️  لم يتم تحميل البرمجة"

# 3. مصادر Python الرسمية (بالعربية والإنجليزية)
curl -s "https://docs.python.org/3/tutorial/" -o python_tutorial.html 2>/dev/null || echo "⚠️  لم يتم تحميل Python tutorial"

# 4. Git documentation
curl -s "https://git-scm.com/docs" -o git_docs.html 2>/dev/null || echo "⚠️  لم يتم تحميل Git docs"

# 5. Linux commands reference
curl -s "https://www.gnu.org/software/coreutils/manual/coreutils.html" -o linux_commands.html 2>/dev/null || echo "⚠️  لم يتم تحميل Linux commands"

# 6. SQL tutorial
curl -s "https://www.w3schools.com/sql/" -o sql_tutorial.html 2>/dev/null || echo "⚠️  لم يتم تحميل SQL tutorial"

# 7. الذكاء الاصطناعي (مصادر عربية)
curl -s "https://ar.wikipedia.org/wiki/ذكاء_اصطناعي" -o ai_ar.html 2>/dev/null || echo "⚠️  لم يتم تحميل الذكاء الاصطناعي"

# 8. مصادر تعلم اللغات
curl -s "https://www.duolingo.com/" -o duolingo.html 2>/dev/null || echo "⚠️  لم يتم تحميل Duolingo"

echo "✅ تم تنزيل المصادر الأساسية"

# إنشاء ملفات معرفية مبدئية إذا فشل التحميل
cat > programming_basics.txt << 'TXT'
# أساسيات البرمجة

## ما هي البرمجة؟
البرمجة هي عملية كتابة تعليمات لأجهزة الكمبيوتر لتنفيذ مهام محددة.

## أنواع لغات البرمجة:
1. لغات عالية المستوى: Python, Java, C#
2. لغات منخفضة المستوى: C, C++, Assembly
3. لغات Scripting: JavaScript, PHP, Ruby

## مفاهيم أساسية:
- المتغيرات: تخزين البيانات
- الشروط: if, else, switch
- الحلقات: for, while
- الدوال: reusable code blocks

## Python مثال:
print("Hello World")  # طباعة نص
x = 5  # متغير
if x > 0:  # شرط
    print("Positive")

## Java مثال:
public class Main {
    public static void main(String[] args) {
        System.out.println("Hello World");
    }
}

## JavaScript مثال:
console.log("Hello World");
let name = "John";
if (name === "John") {
    console.log("Hello John");
}
TXT

cat > web_development.txt << 'TXT'
# تطوير الويب

## Frontend Development:
- HTML: هيكل الصفحة
- CSS: التصميم والتنسيق
- JavaScript: التفاعل

## Backend Development:
- Node.js: JavaScript في السيرفر
- Python: Django, Flask
- PHP: Laravel, WordPress
- Java: Spring Boot

## قواعد البيانات:
- MySQL: علائقية
- MongoDB: NoSQL
- PostgreSQL: متقدمة

## أدوات التطوير:
- Git: version control
- Docker: containers
- VS Code: code editor
TXT

cat > artificial_intelligence.txt << 'TXT'
# الذكاء الاصطناعي

## ما هو الذكاء الاصطناعي؟
الذكاء الاصطناعي (AI) هو محاكاة الذكاء البشري في الآلات.

## فروع الذكاء الاصطناعي:
1. التعلم الآلي (Machine Learning)
2. التعلم العميق (Deep Learning)
3. معالجة اللغة الطبيعية (NLP)
4. الرؤية الحاسوبية (Computer Vision)

## تطبيقات الذكاء الاصطناعي:
- المساعدات الافتراضية (Siri, Alexa)
- السيارات ذاتية القيادة
- التوصيات (Netflix, YouTube)
- التشخيص الطبي

## أدوات الذكاء الاصطناعي:
- Python: لغة رئيسية
- TensorFlow: مكتبة من Google
- PyTorch: مكتبة من Facebook
- Scikit-learn: مكتبة تعلم آلي
TXT

cat > languages_learning.txt << 'TXT'
# تعلم اللغات

## اللغة العربية:
- الحروف: 28 حرفاً
- القواعد: الإعراب، النحو، الصرف
- اللهجات: مصرية، خليجية، مغربية

## اللغة الإنجليزية:
- الحروف: 26 حرفاً
- القواعد: الأزمنة، حروف الجر
- النطق: مهم للمحادثة

## اللغة الصينية:
- الحروف: آلاف الأحرف
- النطق: 4 نغمات
- القواعد: بسيطة نسبياً

## نصائح لتعلم اللغات:
1. الممارسة اليومية
2. الاستماع للمتحدثين الأصليين
3. استخدام التطبيقات
4. التحدث بدون خوف من الأخطاء
TXT

cat > linux_commands.txt << 'TXT'
# أوامر Linux الأساسية

## إدارة الملفات:
ls - عرض الملفات
cd - تغيير المجلد
pwd - عرض المسار الحالي
cp - نسخ ملف
mv - نقل/تسمية ملف
rm - حذف ملف
mkdir - إنشاء مجلد

## إدارة العمليات:
ps - عرض العمليات
top - مراقبة النظام
kill - إنهاء عملية

## الشبكات:
ping - اختبار الاتصال
curl - نقل بيانات URL
wget - تنزيل ملفات

## الصلاحيات:
chmod - تغيير الصلاحيات
chown - تغيير المالك
sudo - تنفيذ كمسؤول
TXT

echo "✅ تم إنشاء الملفات المعرفية"
