#!/usr/bin/env python3
import os
import logging
import requests
import time
from telegram import Update
from telegram.ext import Application, CommandHandler, MessageHandler, filters, ContextTypes

# التهيئة
def load_token():
    """تحميل التوكن من ملف آمن"""
    token_path = "/etc/ai-secrets/main.token"
    if os.path.exists(token_path):
        with open(token_path, 'r') as f:
            return f.read().strip()
    return os.getenv('TG_MAIN', '')

BOT_TOKEN = load_token()
UNIFIED_API = "http://127.0.0.1:8220"
MEMORY_API = "http://127.0.0.1:8220"

logging.basicConfig(
    level=logging.INFO,
    format='%(asctime)s - %(name)s - %(levelname)s - %(message)s'
)
logger = logging.getLogger(__name__)

async def start(update: Update, context: ContextTypes.DEFAULT_TYPE):
    """رسالة الترحيب"""
    user = update.effective_user
    await update.message.reply_text(
        f"👋 أهلًا {user.first_name}!\n\n"
        "أنا SmartFrind البوت الذكي 🤖\n"
        "بقدر أساعدك في:\n"
        "• البحث والإجابة على الأسئلة 🔍\n"
        "• قراءة الصور والملفات 📄\n"
        "• حفظ المعلومات المهمة 💾\n\n"
        "💡 فقط اكتب سؤالك أو أرسل صورة!"
    )

async def help_cmd(update: Update, context: ContextTypes.DEFAULT_TYPE):
    """الأوامر المتاحة"""
    help_text = """
🛠 **الأوامر المتاحة:**

/start - بدء المحادثة
/help - عرض هذه المساعدة  
/status - حالة النظام
/memory - معلومات الذاكرة

💡 **للاستخدام:**
• اكتب سؤالك مباشرة
• أرسل صورة لقراءة النص
• أرسل ملف لتحليله
"""
    await update.message.reply_text(help_text, parse_mode='Markdown')

async def status(update: Update, context: ContextTypes.DEFAULT_TYPE):
    """حالة النظام"""
    try:
        # فحص الخدمات
        services_status = {}
        for service, url in [("Memory", MEMORY_API), ("Unified", UNIFIED_API)]:
            try:
                response = requests.get(f"{url}/health", timeout=5)
                services_status[service] = "🟢 نشط" if response.status_code == 200 else "🔴 متوقف"
            except:
                services_status[service] = "🔴 غير متصل"
        
        status_text = "📊 **حالة النظام:**\n"
        for service, status in services_status.items():
            status_text += f"• {service}: {status}\n"
        
        status_text += f"\n🆔 الإصدار: 2.0\n⏰ الوقت: {time.strftime('%Y-%m-%d %H:%M:%S')}"
        
        await update.message.reply_text(status_text, parse_mode='Markdown')
    except Exception as e:
        await update.message.reply_text("❌ تعذر الحصول على حالة النظام")

def call_unified_api(text: str, user_id: int, message_type="text"):
    """استدعاء API الموحد"""
    try:
        payload = {
            "text": text,
            "type": message_type,
            "context": {
                "user_id": user_id,
                "bot_name": "SmartFrind",
                "source": "telegram",
                "timestamp": time.time()
            }
        }
        
        response = requests.post(
            f"{UNIFIED_API}/process",
            json=payload,
            timeout=30,
            headers={"Content-Type": "application/json"}
        )
        
        if response.status_code == 200:
            data = response.json()
            return data.get("response", "لم أتمكن من معالجة طلبك.")
        else:
            return f"عذرًا، حدث خطأ في الخادم (Code: {response.status_code})"
            
    except requests.exceptions.Timeout:
        return "⏰ تجاوز الوقت المحدد للاستجابة. يرجى المحاولة مرة أخرى."
    except requests.exceptions.ConnectionError:
        return "🔌 تعذر الاتصال بالخادم. يرجى المحاولة لاحقًا."
    except Exception as e:
        logger.error(f"API Error: {e}")
        return "❌ حدث خطأ غير متوقع في المعالجة."

async def handle_text(update: Update, context: ContextTypes.DEFAULT_TYPE):
    """معالجة الرسائل النصية"""
    user_text = update.message.text
    user_id = update.effective_user.id
    
    if not user_text.strip():
        await update.message.reply_text("📝 يرجى إدخال نص للبحث.")
        return
    
    # إرسال رسالة الانتظار
    processing_msg = await update.message.reply_text("🔍 جاري البحث والمعالجة...")
    
    try:
        # استدعاء API
        response_text = call_unified_api(user_text, user_id, "text")
        
        # حذف رسالة الانتظار وإرسال الرد
        await processing_msg.delete()
        
        # تقسيم الرد إذا كان طويلاً
        if len(response_text) > 4000:
            chunks = [response_text[i:i+4000] for i in range(0, len(response_text), 4000)]
            for chunk in chunks:
                await update.message.reply_text(chunk)
        else:
            await update.message.reply_text(response_text)
            
    except Exception as e:
        logger.error(f"Error in handle_text: {e}")
        await processing_msg.delete()
        await update.message.reply_text("❌ حدث خطأ أثناء المعالجة.")

async def handle_photo(update: Update, context: ContextTypes.DEFAULT_TYPE):
    """معالجة الصور"""
    try:
        photo = update.message.photo[-1]
        photo_file = await photo.get_file()
        
        processing_msg = await update.message.reply_text("🖼️ جاري تحليل الصورة...")
        
        # هنا يمكن إضافة معالجة الصور عبر OCR
        await processing_msg.edit_text("📸 تم استقبال الصورة بنجاح!\n\n" 
                                      "⏳ ميزة قراءة النص من الصور قيد التطوير...\n"
                                      "💡 يمكنك إرسال النص مباشرة للبحث.")
        
    except Exception as e:
        logger.error(f"Error handling photo: {e}")
        await update.message.reply_text("❌ تعذر تحليل الصورة.")

async def error_handler(update: Update, context: ContextTypes.DEFAULT_TYPE):
    """معالج الأخطاء"""
    logger.error(f"Exception while handling an update: {context.error}")
    
    try:
        await update.message.reply_text(
            "⚠️ عذرًا، حدث خطأ غير متوقع.\n"
            "يرجى المحاولة مرة أخرى أو الاتصال بالدعم."
        )
    except:
        pass

def main():
    """الدالة الرئيسية"""
    if not BOT_TOKEN:
        logger.error("❌ توكن البوت مفقود!")
        return
    
    try:
        # إنشاء التطبيق
        app = Application.builder().token(BOT_TOKEN).build()
        
        # إضافة المعالجات
        app.add_handler(CommandHandler("start", start))
        app.add_handler(CommandHandler("help", help_cmd))
        app.add_handler(CommandHandler("status", status))
        app.add_handler(MessageHandler(filters.TEXT & ~filters.COMMAND, handle_text))
        app.add_handler(MessageHandler(filters.PHOTO, handle_photo))
        
        # معالج الأخطاء
        app.add_error_handler(error_handler)
        
        logger.info("🤖 بدء تشغيل SmartFrind Bot v2...")
        app.run_polling(
            drop_pending_updates=True,
            allowed_updates=Update.ALL_TYPES
        )
        
    except Exception as e:
        logger.error(f"Failed to start bot: {e}")

if __name__ == "__main__":
    main()
