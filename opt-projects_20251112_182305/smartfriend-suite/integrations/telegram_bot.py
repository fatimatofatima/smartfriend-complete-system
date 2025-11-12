#!/usr/bin/env python3
import os, logging
from telegram import Update
from telegram.ext import Application, CommandHandler

logging.basicConfig(level=logging.INFO)
TOKEN = os.getenv("TELEGRAM_TOKEN")

async def start(update: Update, context):
    await update.message.reply_text("🚀 البوت الرئيسي يعمل!")

async def status(update: Update, context):
    await update.message.reply_text("✅ النظام جاهز")

def main():
    app = Application.builder().token(TOKEN).build()
    app.add_handler(CommandHandler("start", start))
    app.add_handler(CommandHandler("status", status))
    print("🤖 بدء البوت الرئيسي...")
    app.run_polling()

if __name__ == "__main__": main()
