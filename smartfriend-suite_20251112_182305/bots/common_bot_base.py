#!/usr/bin/env python3
import os, logging, requests
from telegram import Update
from telegram.ext import Application, CommandHandler, MessageHandler, ContextTypes, filters

SEC_DIR = "/etc/ai-secrets"
def read_secret(name: str) -> str:
    try:
        with open(os.path.join(SEC_DIR, name), "r") as f:
            return f.read().strip()
    except Exception:
        return ""

MEMORY_API = os.environ.get("MEMORY_API", "http://127.0.0.1:8220")
HYBRID_API  = os.environ.get("HYBRID_API", "http://127.0.0.1:8220")

logging.basicConfig(level=logging.INFO)
log = logging.getLogger("sfbot")

async def start_cmd(update: Update, ctx: ContextTypes.DEFAULT_TYPE):
    await update.message.reply_text("جاهز. أوامر: /whoami /status")

async def whoami_cmd(update: Update, ctx: ContextTypes.DEFAULT_TYPE):
    try:
        r = requests.get(f"{MEMORY_API}/whoami", timeout=5)
        await update.message.reply_text(r.text[:1000])
    except Exception as e:
        await update.message.reply_text(f"whoami error: {e}")

async def status_cmd(update: Update, ctx: ContextTypes.DEFAULT_TYPE):
    try:
        h = requests.get(f"{HYBRID_API}/health", timeout=5).text
    except Exception as e:
        h = f"hybrid err: {e}"
    try:
        m = requests.get(f"{MEMORY_API}/health", timeout=5).text
    except Exception as e:
        m = f"memory err: {e}"
    await update.message.reply_text(f"hybrid={h}\nmemory={m}"[:1000])

def build_app(token: str) -> Application:
    return Application.builder().token(token).build()

def wire(app: Application):
    app.add_handler(CommandHandler("start", start_cmd))
    app.add_handler(CommandHandler("whoami", whoami_cmd))
    app.add_handler(CommandHandler("status", status_cmd))
    app.add_handler(MessageHandler(filters.TEXT & ~filters.COMMAND, start_cmd))
