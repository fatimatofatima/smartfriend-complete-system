import os, logging, re
from telegram import Update
from telegram.ext import Application, CommandHandler, MessageHandler, filters, ContextTypes
from smartfrind.core import connect, now, extract_entities, ConsciousMemory, MemoryType, remember, log_interaction, recall_recent, search_semantic
from smartfrind.modules.awareness import Awareness
from smartfrind.modules.cognition import Router
from smartfrind.modules.short_memory import ShortMemory

logging.basicConfig(level=logging.INFO)
log = logging.getLogger("smartfrind.bot")
TOKEN = os.getenv("TELEGRAM_BOT_TOKEN")
if not TOKEN:
    raise SystemExit("TELEGRAM_BOT_TOKEN غير مضبوط في البيئة")

aw = Awareness(); router = Router(); stm = ShortMemory(maxlen=10); con = connect()

async def _reply(update: Update, text: str): await update.message.reply_text(text)

async def cmd_start(update: Update, context: ContextTypes.DEFAULT_TYPE):
    log_interaction(con, str(update.effective_user.id), "user", update.message.text or "/start")
    hb = aw.heartbeat()
    await _reply(update, "مرحبًا! 🤖 أنا SmartFrind — جاهز وبوعي 💡.\n"
                         "• قل: «احفظ …» لتخزين معلومة\n"
                         "• قل: «ابحث عن …» للبحث الدلالي في الذاكرة وقاعدة المعرفة")

def _is_search(text:str)->bool:
    t = text.strip().lower()
    return t.startswith("ابحث") or t.startswith("دور ") or t.startswith("search ")

def _extract_query(text:str)->str:
    t = text.strip()
    t = re.sub(r"^(ابحث( عن)?|دور( على)?|search)\s*","",t, flags=re.IGNORECASE)
    return t.strip()

async def on_message(update: Update, context: ContextTypes.DEFAULT_TYPE):
    u = update.effective_user; text = (update.message.text or "").strip(); uid = str(u.id)
    log_interaction(con, uid, "user", text); stm.add(uid, "user", text)

    if _is_search(text):
        q = _extract_query(text)
        hits = search_semantic(con, q, topk=5, scope="both")
        if not hits:
            return await _reply(update, f"🔎 لا نتائج لـ: {q}")
        lines = [f"• {h['type']}#{h['id']} — {h['score']}: {h['preview']}" for h in hits]
        return await _reply(update, "نتائج البحث:\n" + "\n".join(lines))

    # باقي النوايا البسيطة
    t = text.lower()
    if "اسمك" in t or "من انت" in t: return await _reply(update, "أنا SmartFrind مساعدك الذكي ✨.")
    if text.startswith("/start"): return await cmd_start(update, context)
    if "افتكر" in t or "احفظ" in t or "تذكر" in t:
        ents = extract_entities(text)
        mid = remember(con, ConsciousMemory(user_id=uid, content=text, memory_type=MemoryType.EPISODIC, importance=0.6, tags="user"))
        return await _reply(update, f"تم الحفظ (ID={mid}). كيانات: {', '.join(ents) if ents else 'لا يوجد'}")
    if "انا مين" in t or "عارفني" in t or "who am i" in t:
        rec = recall_recent(con, uid, limit=5)
        if rec:
            recent_lines = "\n".join([f"- {r[0]}: {r[1][:80]}" for r in rec])
        else:
            recent_lines = "لا يوجد سجّل حديث بعد."
        return await _reply(update, f"📇 آخر تفاعلاتك:\n{recent_lines}")

    beat = aw.heartbeat()
    return await _reply(update, f"سمعتك: «{text}» ✅\nنبضة وعي: load={beat.get('load1')} uptime={beat.get('uptime_sec')}s")

def main():
    app = Application.builder().token(TOKEN).build()
    app.add_handler(CommandHandler("start", cmd_start))
    app.add_handler(MessageHandler(filters.TEXT & ~filters.COMMAND, on_message))
    log.info("Bot starting…"); app.run_polling(drop_pending_updates=True)

if __name__ == "__main__": main()
