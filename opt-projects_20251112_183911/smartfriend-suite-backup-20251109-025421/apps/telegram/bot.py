#!/usr/bin/env python3
# -*- coding: utf-8 -*-
import os
import asyncio
from telegram import Update
from telegram.ext import Application, CommandHandler, MessageHandler, filters, ContextTypes

# استيراد مدير الذكاء الاصطناعي
import sys
sys.path.append('/opt/smartfriend-suite/packages/brain')
from ai_providers import ai_manager

TELEGRAM_TOKEN = os.getenv("TELEGRAM_BOT_TOKEN")

async def start_command(update: Update, context: ContextTypes.DEFAULT_TYPE):
    await update.message.reply_text(
        "مرحباً! أنا SmartFriend Bot 🧠\n"
        "يمكنني مساعدتك في:\n"
        "• الإجابة على الأسئلة\n"
        "• البحث في المعرفة\n"
        "• التحليل الذكي\n\n"
        "اكتب رسالة لبدأ المحادثة!"
    )

async def help_command(update: Update, context: ContextTypes.DEFAULT_TYPE):
    await update.message.reply_text(
        "أوامر متاحة:\n"
        "/start - بدء المحادثة\n"
        "/help - عرض المساعدة\n"
        "/stats - إحصائيات النظام\n\n"
        "أو فقط اكتب سؤالك وسأجيب عليه!"
    )

async def handle_message(update: Update, context: ContextTypes.DEFAULT_TYPE):
    try:
        user_message = update.message.text
        
        # إظهار أن البوت يكتب
        await update.message.chat.send_action(action="typing")
        
        # استخدام الذكاء الاصطناعي للإجابة
        response = await ai_manager.smart_chat(user_message)
        
        if "error" not in response:
            answer = response["content"]
            provider = response.get("provider", "unknown")
            
            # تقصير الإجابة إذا كانت طويلة
            if len(answer) > 4000:
                answer = answer[:4000] + "..."
            
            await update.message.reply_text(
                f"{answer}\n\n(🤖 via {provider})"
            )
        else:
            await update.message.reply_text(
                "عذراً، حدث خطأ في المعالجة. يرجى المحاولة لاحقاً."
            )
            
    except Exception as e:
        await update.message.reply_text("عذراً، حدث خطأ غير متوقع.")

async def error_handler(update: Update, context: ContextTypes.DEFAULT_TYPE):
    print(f"Update {update} caused error {context.error}")

def main():
    if not TELEGRAM_TOKEN:
        print("❌ Telegram token not configured!")
        return
    
    # إنشاء التطبيق
    application = Application.builder().token(TELEGRAM_TOKEN).build()
    
    # إضافة المعالجات
    application.add_handler(CommandHandler("start", start_command))
    application.add_handler(CommandHandler("help", help_command))
    application.add_handler(MessageHandler(filters.TEXT & ~filters.COMMAND, handle_message))
    
    # معالج الأخطاء
    application.add_error_handler(error_handler)
    
    # بدء البوت
    print("🤖 Starting Telegram Bot...")
    application.run_polling(allowed_updates=Update.ALL_TYPES)

if __name__ == "__main__":
    main()
