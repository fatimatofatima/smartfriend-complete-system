import os, logging, requests, json
from telegram import Update
from telegram.ext import Application, CommandHandler, MessageHandler, filters, ContextTypes

PORT=os.getenv("APP_PORT","8210")
API=f"http://127.0.0.1:{PORT}"
BOT_TOKEN=os.getenv("TG_BOT_TOKEN","").strip()
ALLOWED=set([s.strip() for s in os.getenv("TG_ALLOWED_USER_IDS","").split(",") if s.strip()])
DEFAULT_USER=os.getenv("TG_DEFAULT_USER_ID","angel")

logging.basicConfig(level=logging.INFO)
LOG=logging.getLogger("telebot")

def allowed(u: Update)->bool:
    uid=str(u.effective_user.id) if u.effective_user else ""
    return (not ALLOWED) or (uid in ALLOWED)

def _post(path, payload, timeout=60):
    r=requests.post(f"{API}{path}", json=payload, timeout=timeout)
    r.raise_for_status()
    return r.json()

async def start(update: Update, ctx: ContextTypes.DEFAULT_TYPE):
    if not allowed(update): return
    await update.message.reply_text("جاهز. استخدم: /ask نص | /remember نص | /whoami | /health")

async def health(update: Update, ctx: ContextTypes.DEFAULT_TYPE):
    if not allowed(update): return
    try:
        r=requests.get(f"{API}/health", timeout=8).json()
        await update.message.reply_text(f"health: {r.get('status','unknown')}")
    except Exception as e:
        await update.message.reply_text(f"خطأ: {e}")

async def remember(update: Update, ctx: ContextTypes.DEFAULT_TYPE):
    if not allowed(update): return
    text=" ".join(ctx.args).strip()
    if not text:
        return await update.message.reply_text("اكتب: /remember نص")
    try:
        j=_post("/ask", {"user_id":DEFAULT_USER, "question":f"/remember {text}"}, timeout=15)
        ok=j.get("ok"); content=j.get("content") or j.get("answer") or ""
        await update.message.reply_text(content if ok else "تعذّر الحفظ")
    except Exception as e:
        await update.message.reply_text(f"خطأ: {e}")

async def whoami(update: Update, ctx: ContextTypes.DEFAULT_TYPE):
    if not allowed(update): return
    try:
        j=_post("/ask", {"user_id":DEFAULT_USER, "question":"/whoami"}, timeout=15)
        ctx_str=j.get("context") or j.get("answer") or ""
        await update.message.reply_text(ctx_str[:4000] if ctx_str else "لا سياق.")
    except Exception as e:
        await update.message.reply_text(f"خطأ: {e}")

async def ask(update: Update, ctx: ContextTypes.DEFAULT_TYPE):
    if not allowed(update): return
    q=" ".join(ctx.args).strip()
    if not q:
        return await update.message.reply_text("اكتب: /ask سؤالك")
    try:
        j=_post("/ask", {"user_id":DEFAULT_USER, "question":q}, timeout=120)
        ans=j.get("answer") or ""
        await update.message.reply_text(ans[:4000] if ans else "لا رد.")
    except Exception as e:
        await update.message.reply_text(f"خطأ: {e}")

async def text_passthrough(update: Update, ctx: ContextTypes.DEFAULT_TYPE):
    if not allowed(update): return
    ctx.args=[update.message.text]
    await ask(update, ctx)

def main():
    if not BOT_TOKEN: raise SystemExit("TG_BOT_TOKEN غير مضبوط")
    app=Application.builder().token(BOT_TOKEN).build()
    app.add_handler(CommandHandler("start", start))
    app.add_handler(CommandHandler("health", health))
    app.add_handler(CommandHandler("remember", remember))
    app.add_handler(CommandHandler("whoami", whoami))
    app.add_handler(CommandHandler("ask", ask))
    app.add_handler(MessageHandler(filters.TEXT & ~filters.COMMAND, text_passthrough))
    app.run_polling(allowed_updates=Update.ALL_TYPES)

if __name__=="__main__": main()
