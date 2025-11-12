#!/usr/bin/env python3
import os
import logging
import requests
from telegram import Update
from telegram.ext import Application, CommandHandler, MessageHandler, filters, ContextTypes

def load_credential(name):
    cred_dir = "/etc/ai-secrets"
    cred_path = os.path.join(cred_dir, name)
    if os.path.exists(cred_path):
        with open(cred_path, 'r') as f:
            return f.read().strip()
    return ""

BOT_TOKEN = load_credential("smartfrind.token")
GROQ_API_KEY = load_credential("groq.key")
HYBRID_API = "http://127.0.0.1:8383"

logging.basicConfig(level=logging.INFO)
logger = logging.getLogger(__name__)

async def start(update: Update, context: ContextTypes.DEFAULT_TYPE):
    await update.message.reply_text(
        "👋 أهلًا! أنا SmartFrind البوت الذكي الرئيسي.\n"
        "أساعدك في البحث والإجابة على الأسئلة باستخدام الذكاء الاصطناعي.\n\n"
        "💡 فقط اكتب سؤالك وسأجيبك فورًا!"
    )

def call_hybrid_api(text: str, user_id: int):
    try:
        payload = {
            "text": text, 
            "context": {
                "user_id": user_id,
                "bot_name": "SmartFrind",
                "source": "telegram"
            }
        }
        response = requests.post(f"{HYBRID_API}/think", json=payload, timeout=30)
        if response.status_code == 200:
            data = response.json()
            return data.get("response", {}).get("text", "لم أتمكن من معالجة سؤالك.")
        return "عذرًا، حدث خطأ في الخادم."
    except Exception as e:
        logger.error(f"API Error: {e}")
        return "عذرًا، تعذر الاتصال بالنظام."

async def handle_message(update: Update, context: ContextTypes.DEFAULT_TYPE):
    user_text = update.message.text
    user_id = update.effective_user.id
    
    if not user_text.strip():
        await update.message.reply_text("📝 يرجى إدخال نص للبحث.")
        return
    
    processing_msg = await update.message.reply_text("🔍 جاري البحث والمعالجة...")
    
    try:
        response_text = call_hybrid_api(user_text, user_id)
        await processing_msg.delete()
        await update.message.reply_text(response_text)
    except Exception as e:
        logger.error(f"Error: {e}")
        await processing_msg.delete()
        await update.message.reply_text("❌ حدث خطأ غير متوقع.")

def main():
    if not BOT_TOKEN:
        logger.error("❌ توكن SmartFrind مفقود!")
        return
    
    app = Application.builder().token(BOT_TOKEN).build()
    app.add_handler(CommandHandler("start", start))
    app.add_handler(MessageHandler(filters.TEXT & ~filters.COMMAND, handle_message))
    
    logger.info("🤖 بدء تشغيل SmartFrind Bot...")
    app.run_polling(drop_pending_updates=True)

if __name__ == "__main__":
    main()
