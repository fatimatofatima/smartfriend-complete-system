import re
from typing import Tuple
from .memory import get_user_conversations

PATTERNS = {
  "greeting": [r"^ *مرحبا", r"^ *اهلا", r"hello", r"^ *hi", r"^ *hey", r"السلام عليكم"],
  "name": [r"اسمك ايه", r"ما اسمك", r"من انت", r"عرفني عن نفسك"],
  "memory": [r"عارفني مين", r"تعرفني", r"محادثاتي", r"ذاكرتي"],
  "help": [r"مساعدة", r"الاوامر", r"help"]
}

def detect_intent(text: str) -> Tuple[str, float]:
    t = text.lower()
    for intent, pats in PATTERNS.items():
        for p in pats:
            if re.search(p, t, re.IGNORECASE):
                return intent, 0.9
    return "general", 0.5

def generate_response(text: str, user_id: int|None=None) -> str:
    intent, _ = detect_intent(text)
    if intent == "greeting":
        return "مرحباً! أنا SmartFrind — مساعد ذكي بذاكرة. كيف أساعدك اليوم؟"
    if intent == "name":
        return ("🧠 **SmartFrind**\n"
                "ذاكرة واعية ◈ منطق ◈ تعلم مستمر\n"
                "كل محادثة بتغذي معرفتي! 💫")
    if intent == "memory" and user_id:
        convs = get_user_conversations(user_id, 3)
        if convs:
            return f"📚 عندي {len(convs)} محادثة معاك محفوظة. بستفيد منها لأكون أدق."
        return "🆕 بداية حلوة! لسه ما في محادثات محفوظة."
    if intent == "help":
        return ("📋 **أوامر سريعة**:\n"
                "• مرحباً — بدء المحادثة\n"
                "• اسمك ايه — تعريف بالنظام\n"
                "• عارفني مين — عرض الذاكرة\n"
                "• اسأل أي سؤال عادي ✨")
    return "سؤالك مهم! اسألني أي حاجة أو جرب: مرحباً / اسمك ايه / عارفني مين / مساعدة."
