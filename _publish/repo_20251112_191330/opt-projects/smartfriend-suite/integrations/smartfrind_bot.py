#!/usr/bin/env python3
import os, logging, requests, time
from telegram import Update
from telegram.ext import Application, CommandHandler, MessageHandler, ContextTypes, filters

SEC = "/etc/ai-secrets"
def read(p):
    try:
        with open(os.path.join(SEC, p), 'r') as f:
            return f.read().strip()
    except:
        return ""

BOT_TOKEN = read("smartfrind.token")
HYBRID_API = "http://127.0.0.1:8383"
MEMORY_API = "http://127.0.0.1:8214"

logging.basicConfig(level=logging.INFO)
log = logging.getLogger("smartfrind")

async def start(update: Update, ctx: ContextTypes.DEFAULT_TYPE):
    await update.message.reply_text(
        "👋 أنا SmartFrind. اكتب سؤالك.\n"
        "أوامر: /whoami /status /remember /recall /forget"
    )

async def whoami(update: Update, ctx: ContextTypes.DEFAULT_TYPE):
    try:
        r = requests.get(f"{MEMORY_API}/whoami", timeout=5).json()
        await update.message.reply_text(f"🤖 SmartFrind - الهوية: {r.get('name', 'Unknown')}")
    except Exception as e:
        await update.message.reply_text(f"❌ خطأ في الاتصال: {e}")

async def status(update: Update, ctx: ContextTypes.DEFAULT_TYPE):
    try:
        hybrid = requests.get(f"{HYBRID_API}/health", timeout=5).json()
        memory = requests.get(f"{MEMORY_API}/health", timeout=5).json()
        status_msg = f"📊 حالة النظام:\n"
        status_msg += f"✅ Hybrid: {hybrid.get('status', 'unknown')}\n"
        status_msg += f"✅ Memory: {memory.get('status', 'unknown')}\n"
        status_msg += f"💾 الذكريات: {memory.get('memory_items', 0)}"
        await update.message.reply_text(status_msg)
    except Exception as e:
        await update.message.reply_text(f"❌ خطأ في الحالة: {e}")

async def remember(update: Update, ctx: ContextTypes.DEFAULT_TYPE):
    try:
        user_input = ' '.join(ctx.args)
        if not user_input:
            await update.message.reply_text("📝 Usage: /remember شيء تريد تذكره")
            return
        
        user_id = str(update.effective_user.id)
        memory_data = {
            "user_id": user_id,
            "content": user_input,
            "memory_type": "user_memory"
        }
        
        response = requests.post(f"{MEMORY_API}/memory", json=memory_data, timeout=5)
        if response.status_code == 200:
            await update.message.reply_text("✅ تم حفظ الذكرى بنجاح!")
        else:
            await update.message.reply_text("❌ فشل في حفظ الذكرى")
            
    except Exception as e:
        await update.message.reply_text(f"❌ خطأ: {e}")

async def recall(update: Update, ctx: ContextTypes.DEFAULT_TYPE):
    try:
        search_query = ' '.join(ctx.args)
        if not search_query:
            await update.message.reply_text("🔍 Usage: /recall كلمة للبحث")
            return
        
        user_id = str(update.effective_user.id)
        response = requests.get(f"{MEMORY_API}/memory/search?q={search_query}&user_id={user_id}", timeout=5)
        
        if response.status_code == 200:
            results = response.json()
            memories = results.get('memories', [])
            if memories:
                response_text = "🔍 الذكريات الموجودة:\n"
                for i, memory in enumerate(memories[:5], 1):
                    response_text += f"{i}. {memory.get('content', '')}\n"
                await update.message.reply_text(response_text)
            else:
                await update.message.reply_text("❌ لا توجد ذكريات مطابقة")
        else:
            await update.message.reply_text("❌ فشل في البحث")
            
    except Exception as e:
        await update.message.reply_text(f"❌ خطأ: {e}")

async def forget(update: Update, ctx: ContextTypes.DEFAULT_TYPE):
    try:
        if not ctx.args:
            await update.message.reply_text("🗑️ Usage: /forget <memory_id>")
            return
        
        memory_id = ctx.args[0]
        response = requests.delete(f"{MEMORY_API}/memory/{memory_id}", timeout=5)
        
        if response.status_code == 200:
            await update.message.reply_text("✅ تم حذف الذكرى بنجاح!")
        else:
            await update.message.reply_text("❌ فشل في حذف الذكرى")
            
    except Exception as e:
        await update.message.reply_text(f"❌ خطأ: {e}")

async def handle_message(update: Update, ctx: ContextTypes.DEFAULT_TYPE):
    user_msg = update.message.text
    user_id = update.effective_user.id
    
    try:
        # حفظ في الذاكرة
        memory_data = {
            "user_id": str(user_id),
            "content": user_msg,
            "memory_type": "interaction"
        }
        requests.post(f"{MEMORY_API}/memory", json=memory_data, timeout=5)
        
        # معالجة عبر Hybrid API
        hybrid_data = {
            "query": user_msg,
            "user_id": str(user_id),
            "context": "smartfrind_bot"
        }
        response = requests.post(f"{HYBRID_API}/chat", json=hybrid_data, timeout=30)
        
        if response.status_code == 200:
            result = response.json()
            reply = result.get('response', 'لم أستطع معالجة سؤالك.')
        else:
            reply = "⚠️ خدمة المعالجة غير متاحة حالياً."
            
    except Exception as e:
        log.error(f"Error: {e}")
        reply = "❌ حدث خطأ في المعالجة."
    
    await update.message.reply_text(reply)

def main():
    if not BOT_TOKEN:
        log.error("❌ No BOT_TOKEN found")
        return
    
    app = Application.builder().token(BOT_TOKEN).build()
    
    # إضافة جميع handlers
    app.add_handler(CommandHandler("start", start))
    app.add_handler(CommandHandler("whoami", whoami))
    app.add_handler(CommandHandler("status", status))
    app.add_handler(CommandHandler("remember", remember))
    app.add_handler(CommandHandler("recall", recall))
    app.add_handler(CommandHandler("forget", forget))
    app.add_handler(MessageHandler(filters.TEXT & ~filters.COMMAND, handle_message))
    
    log.info("🚀 Starting SmartFrind Bot with all commands...")
    app.run_polling()

if __name__ == "__main__":
    main()
