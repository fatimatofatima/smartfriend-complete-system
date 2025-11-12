import os, requests, logging
from telegram.ext import ApplicationBuilder, MessageHandler, filters
logging.basicConfig(level=logging.INFO)

API_URL = os.getenv("SMARTFRIND_API", "http://127.0.0.1:8210")
TKN    = os.getenv("TELEGRAM_BOT_TOKEN", "")

async def handle(update, context):
    if not update.message:
        return
    text = update.message.text or ""
    uid  = str(update.effective_user.id)
    try:
        r = requests.post(f"{API_URL}/ask", json={"question": text, "user_id": uid}, timeout=30)
        r.raise_for_status()
        ans = r.json().get("answer", "(no answer)")
    except Exception as e:
        ans = f"تعذر الاتصال بالـ API: {e}"
    await update.message.reply_text(ans)

def main():
    if not TKN:
        raise SystemExit("TELEGRAM_BOT_TOKEN مفقود.")
    app = ApplicationBuilder().token(TKN).build()
    app.add_handler(MessageHandler(filters.TEXT & ~filters.COMMAND, handle))
    app.run_polling()

if __name__ == "__main__":
    main()
