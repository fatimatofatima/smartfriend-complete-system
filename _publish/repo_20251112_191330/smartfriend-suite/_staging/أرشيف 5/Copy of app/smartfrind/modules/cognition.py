import re
class Router:
    def route(self, text:str)->str:
        t = text.strip().lower()
        if re.search(r'\b(start|/start)\b', t): return "greet"
        if "اسمك" in t or "من انت" in t: return "who"
        if "افتكر" in t or "تذكر" in t or "احفظ" in t: return "remember"
        if "انا مين" in t or "عارفني" in t or "who am i" in t: return "whoami"
        if "اخر محادثه" in t or "اخر رسائل" in t: return "recent"
        return "chat"
