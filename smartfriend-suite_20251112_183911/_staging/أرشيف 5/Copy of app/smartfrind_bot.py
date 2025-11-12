#!/usr/bin/env python3
import os, logging
from telegram import Update
from telegram.ext import Application, CommandHandler, MessageHandler, filters, ContextTypes
logging.basicConfig(level=logging.INFO)
log = logging.getLogger("smartfrind.bot")
TOKEN = os.getenv("TELEGRAM_BOT_TOKEN")
async def start(update: Update, context: ContextTypes.DEFAULT_TYPE):
    user = update.effective_user
    await update.message.reply_text(
        f"🎉 أهلاً {user.first_name}!\n"
        f"🤖 أنا SmartFrind — النظام الذكي المتكامل\n"
        f"جرّب: /whoami — أو ابعت أي رسالة."
    )
async def whoami(update: Update, context: ContextTypes.DEFAULT_TYPE):
    u = update.effective_user
    await update.message.reply_text(f"👤 @{u.username or 'غير معروف'} (ID: {u.id})")
async def echo(update: Update, context: ContextTypes.DEFAULT_TYPE):
    txt = update.message.text or ""
    await update.message.reply_text(f'📨 رسالتك: "{txt}"')
def main():
    if not TOKEN:
        log.error("TELEGRAM_BOT_TOKEN غير موجود"); return
    app = Application.builder().token(TOKEN).build()
    app.add_handler(CommandHandler("start", start))
    app.add_handler(CommandHandler("whoami", whoami))
    app.add_handler(MessageHandler(filters.TEXT & ~filters.COMMAND, echo))
    log.info("تشغيل البوت…"); app.run_polling(drop_pending_updates=True)
if __name__ == "__main__": main()
