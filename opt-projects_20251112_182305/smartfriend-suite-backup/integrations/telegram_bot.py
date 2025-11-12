#!/usr/bin/env python3
# -*- coding: utf-8 -*-
import os, logging, requests, traceback
from telegram.ext import Application, CommandHandler, MessageHandler, filters

def cred(name: str, env_fallback: str = "") -> str:
    cd = os.environ.get("CREDENTIALS_DIRECTORY")
    if cd:
        p = os.path.join(cd, name)
        if os.path.exists(p):
            return open(p, "r", encoding="utf-8").read().strip()
    return os.environ.get(env_fallback, "")

BOT_TOKEN = cred("telegram.token", "TELEGRAM_BOT_TOKEN")
HYBRID_API_URL = os.environ.get("HYBRID_API_URL","http://127.0.0.1:8383/think")
GROQ_KEY   = cred("groq.key","GROQ_API_KEY")
OPENAI_KEY = cred("openai.key","OPENAI_API_KEY")
XAI_KEY    = cred("xai.key","XAI_API_KEY")

logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(message)s")

async def start(update, _):
    await update.message.reply_text("جاهز. اكتب سؤالك.")

def call_hybrid(text: str, ctx: dict) -> str:
    try:
        headers = {"Content-Type":"application/json"}
        if GROQ_KEY:   headers["x-groq-key"]   = GROQ_KEY
        if OPENAI_KEY: headers["x-openai-key"] = OPENAI_KEY
        if XAI_KEY:    headers["x-xai-key"]    = XAI_KEY
        r = requests.post(HYBRID_API_URL, json={"text": text, "context": ctx}, headers=headers, timeout=15)
        r.raise_for_status()
        j = r.json()
        return j.get("response",{}).get("text") or "تمت المعالجة."
    except Exception as e:
        logging.error("Hybrid error: %s\n%s", e, traceback.format_exc())
        return "عذراً، حدث خطأ في المعالجة."

async def on_text(update, _):
    msg = update.message
    ctx = {"user_id": update.effective_user.id, "chat_id": update.effective_chat.id, "username": update.effective_user.username}
    await msg.reply_text(call_hybrid(msg.text or "", ctx))

def main():
    if not BOT_TOKEN: raise SystemExit("TELEGRAM_BOT_TOKEN مفقود")
    app = Application.builder().token(BOT_TOKEN).build()
    app.add_handler(CommandHandler("start", start))
    app.add_handler(MessageHandler(filters.TEXT & ~filters.COMMAND, on_text))
    app.run_polling(allowed_updates=["message"])

if __name__ == "__main__":
    main()
