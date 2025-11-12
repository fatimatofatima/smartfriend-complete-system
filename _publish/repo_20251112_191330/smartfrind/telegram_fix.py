import requests
import logging

def ask_smartfrind(question):
    """إرسال سؤال إلى SmartFrind API"""
    try:
        url = "http://127.0.0.1:8210/ask"
        params = {"q": question}
        
        response = requests.get(url, params=params, timeout=10)
        
        if response.status_code == 200:
            data = response.json()
            return data.get("answer", "⚠️ لم أتمكن من معالجة السؤال")
        else:
            return f"❌ خطأ في الخادم: {response.status_code}"
            
    except Exception as e:
        logging.error(f"Error calling SmartFrind: {e}")
        return "🔄 الخادم غير متاح حالياً، يرجى المحاولة لاحقاً"

# اختبار الوظيفة
if __name__ == "__main__":
    test_questions = ["hello", "مرحبا", "بايثون", "الذكاء الاصطناعي"]
    for q in test_questions:
        print(f"س: {q}")
        print(f"ج: {ask_smartfrind(q)}")
        print("-" * 40)
