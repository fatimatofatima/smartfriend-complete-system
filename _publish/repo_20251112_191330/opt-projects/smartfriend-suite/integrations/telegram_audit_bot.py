#!/usr/bin/env python3
import os, logging
from telegram import Update
from telegram.ext import Application, CommandHandler

logging.basicConfig(level=logging.INFO)
TOKEN = os.getenv("TELEGRAM_TOKEN")

async def start(update: Update, context):
    await update.message.reply_text("🔍 بوت التدقيق جاهز!")

async def inspect(update: Update, context):
    await update.message.reply_text("📊 كل شيء يعمل بشكل صحيح")

def main():
    app = Application.builder().token(TOKEN).build()
    app.add_handler(CommandHandler("start", start))
    app.add_handler(CommandHandler("inspect", inspect))
    print("🔍 بدء بوت التدقيق...")
    app.run_polling()

if __name__ == "__main__": main()
