#!/usr/bin/env python3
import os, logging, asyncio
from telegram import Update
from telegram.ext import Application, CommandHandler, MessageHandler, filters, ContextTypes
import httpx

logging.basicConfig(level=logging.INFO)
logger = logging.getLogger("main_bot")

TOKEN = os.getenv("TELEGRAM_BOT_TOKEN")
UNIFIED_API = os.getenv("UNIFIED_API", "http://127.0.0.1:8220")

async def start(update: Update, context: ContextTypes.DEFAULT_TYPE):
    user = update.effective_user
    await update.message.reply_text(
        f"🦊 أهلاً {user.first_name}!\n"
        "أنا SmartFriend - المساعد الذكي المتكامل\n\n"
        "الأوامر المتاحة:\n"
        "/start - رسالة الترحيب\n"
        "/ask <سؤال> - اسأل أي سؤال\n" 
        "/health - حالة النظام\n"
        "/factory <نص> - تحليل سلوكي"
    )

async def ask_question(update: Update, context: ContextTypes.DEFAULT_TYPE):
    try:
        question = ' '.join(context.args) if context.args else "hello"
        
        async with httpx.AsyncClient() as client:
            response = await client.post(
                f"{UNIFIED_API}/ask",
                json={"question": question},
                timeout=10.0
            )
            result = response.json()
            
        answer = result.get("answer", "لا توجد إجابة")
        await update.message.reply_text(f"🧠 الإجابة:\n{answer}")
        
    except Exception as e:
        await update.message.reply_text(f"❌ حدث خطأ: {str(e)}")

async def health_check(update: Update, context: ContextTypes.DEFAULT_TYPE):
    try:
        async with httpx.AsyncClient() as client:
            response = await client.get(f"{UNIFIED_API}/health", timeout=5.0)
            status = response.json()
            
        health_text = "✅ النظام شغال تمام\n"
        health_text += f"🔄 الذاكرة: {status.get('services', {}).get('memory', 'unknown')}\n"
        health_text += f"🏭 المصنع: {status.get('services', {}).get('factory', 'unknown')}"
        
        await update.message.reply_text(health_text)
        
    except Exception as e:
        await update.message.reply_text("❌ النظام مش شغال")

async def factory_analyze(update: Update, context: ContextTypes.DEFAULT_TYPE):
    try:
        text = ' '.join(context.args) if context.args else "test"
        
        async with httpx.AsyncClient() as client:
            response = await client.post(
                f"{UNIFIED_API}/factory/analyze",
                json={"text": text, "user_id": update.effective_user.id},
                timeout=10.0
            )
            result = response.json()
            
        analysis = f"📊 تحليل المصنع:\n{result.get('result', 'no analysis')}"
        await update.message.reply_text(analysis)
        
    except Exception as e:
        await update.message.reply_text(f"❌ خطأ في المصنع: {str(e)}")

async def handle_message(update: Update, context: ContextTypes.DEFAULT_TYPE):
    text = update.message.text
    await update.message.reply_text(f"📝 رسالتك: '{text}'\n\nاستخدم /ask لأسئلة ذكية")

def main():
    if not TOKEN:
        logger.error("مفيش توكن تليجرام!")
        return
        
    app = Application.builder().token(TOKEN).build()
    
    # handlers
    app.add_handler(CommandHandler("start", start))
    app.add_handler(CommandHandler("ask", ask_question))
    app.add_handler(CommandHandler("health", health_check))
    app.add_handler(CommandHandler("factory", factory_analyze))
    app.add_handler(MessageHandler(filters.TEXT & ~filters.COMMAND, handle_message))
    
    logger.info("تشغيل البوت...")
    app.run_polling(drop_pending_updates=True)

if __name__ == "__main__":
    main()
