from fastapi import FastAPI
from pydantic import BaseModel
from smart_friend_v26_complete import SmartFriendSystem

app = FastAPI(title="SmartFriend API", version="0.1")

# تهيئة النظام مرة واحدة
system = SmartFriendSystem()

class ChatMsg(BaseModel):
    user_id: str = "default_user"
    text: str

@app.get("/")
def root():
    return {"status": "ok", "msg": "SmartFriend v2.6 API شغال 🎯"}

@app.post("/chat")
def chat(msg: ChatMsg):
    intent = system.classify_intent(msg.text)
    result = system.execute_intent(msg.user_id, msg.text, intent)
    return {
        "intent": intent,
        "result": result
    }

@app.get("/health")
def health():
    ok = system.check_system_integrity()
    return {
        "ok": ok,
        "metrics": system.monitor.metrics
    }
