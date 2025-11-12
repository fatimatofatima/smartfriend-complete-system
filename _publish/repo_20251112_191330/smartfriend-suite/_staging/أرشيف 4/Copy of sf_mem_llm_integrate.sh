#!/usr/bin/env bash
# ============================================================================
# sf_mem_llm_integrate.sh — دمج ذاكرة دائمة + ترقية API + ترقيع البوت
# ◈ لا يستبدل TELEGRAM_BOT_TOKEN مطلقًا ولا يطبعه
# ◈ يضيف متغيّرات الذاكرة/LLM فقط لو كانت غائبة
# ◈ نسخ احتياطي قبل أي تعديل + فحوص صحة بعديّة
# ============================================================================

set -Eeuo pipefail
export LC_ALL=C

say(){ echo "[$(date +%H:%M:%S)] $*"; }
ok(){  echo "✅ $*"; }
warn(){ echo "⚠️ $*" >&2; }
bad(){ echo "❌ $*" >&2; }

APP=smartfrind
ROOT=/opt/$APP
APPD=$ROOT/app
PKG=$APPD/$APP
ENVF=$ROOT/.env
DATAD=$ROOT/data
API_PY=$PKG/api.py
BOT_PY=$PKG/bot.py
MEM_PY=$PKG/memory.py

# -------- تحضيرات --------
say "تهيئة مجلدات"
sudo install -d -m 0755 "$DATAD" "$PKG"
sudo touch "$ENVF"; sudo chmod 600 "$ENVF"
ok "جاهز"

# عدم تكرار أسطر .env وعدم طباعة القيم
safe_append_env_kv(){ # safe_append_env_kv KEY VALUE
  local k="$1" v="$2"
  sudo grep -qE "^${k}=" "$ENVF" && return 0
  [[ -n "$v" ]] || { warn "${k} غير موجود ولم تُمرَّر قيمة. تجاهلت."; return 0; }
  echo "${k}=${v}" | sudo tee -a "$ENVF" >/dev/null
}

# -------- كتابة memory.py (SQLite WAL + thread-safe) --------
say "كتابة وحدة الذاكرة"
sudo tee "$MEM_PY" >/dev/null <<'PY'
import os, sqlite3, time
from typing import List, Optional

DB_PATH = os.getenv("MEMORY_DB", "/opt/smartfrind/data/memory.sqlite")

def get_connection():
    conn = sqlite3.connect(DB_PATH, check_same_thread=False)
    try:
        conn.execute("PRAGMA journal_mode=WAL;")
        conn.execute("PRAGMA synchronous=NORMAL;")
    except Exception:
        pass
    return conn

def init_memory():
    try:
        with get_connection() as conn:
            conn.execute("""
                CREATE TABLE IF NOT EXISTS user_memories(
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    user_id TEXT NOT NULL,
                    memory_type TEXT NOT NULL,
                    content TEXT NOT NULL,
                    timestamp INTEGER NOT NULL,
                    importance INTEGER DEFAULT 1
                )
            """)
            conn.execute("CREATE INDEX IF NOT EXISTS idx_um ON user_memories(user_id, memory_type, timestamp)")
            conn.commit()
        print("memory: ready")
    except Exception as e:
        print(f"memory: init error: {e}")

def add_memory(user_id: str, memory_type: str, content: str, importance: int = 1) -> bool:
    try:
        with get_connection() as conn:
            conn.execute(
                "INSERT INTO user_memories(user_id, memory_type, content, timestamp, importance) VALUES(?,?,?,?,?)",
                (user_id, memory_type, content, int(time.time()), importance)
            )
            conn.commit()
        return True
    except Exception as e:
        print(f"memory: add error: {e}")
        return False

def get_user_memories(user_id: str, memory_type: Optional[str] = None, limit: int = 20) -> List[str]:
    try:
        with get_connection() as conn:
            if memory_type:
                cur = conn.execute(
                    "SELECT content FROM user_memories WHERE user_id=? AND memory_type=? ORDER BY timestamp DESC LIMIT ?",
                    (user_id, memory_type, limit)
                )
            else:
                cur = conn.execute(
                    "SELECT content FROM user_memories WHERE user_id=? ORDER BY timestamp DESC LIMIT ?",
                    (user_id, limit)
                )
            return [r[0] for r in cur.fetchall()]
    except Exception as e:
        print(f"memory: query error: {e}")
        return []

def get_user_context(user_id: str) -> str:
    notes = get_user_memories(user_id, "note", 10)
    chats = get_user_memories(user_id, "chat", 5)
    parts = []
    if notes:
        parts.append("📝 ملاحظات المستخدم:")
        parts.extend(f"- {n}" for n in notes)
    if chats:
        parts.append("💬 محادثة سابقة:")
        parts.extend(chats[-3:])
    return "\n".join(parts) if parts else "لا توجد معلومات سابقة."

init_memory()
PY
ok "memory.py جاهز"

# -------- متغيّرات البيئة غير الحسّاسة فقط --------
say "تحديث .env (بدون مساس بالتوكن)"
safe_append_env_kv MEMORY_DB "/opt/smartfrind/data/memory.sqlite"
safe_append_env_kv LLM_BASE_URL "https://api.openai.com/v1"
safe_append_env_kv LLM_MODEL "gpt-4o-mini"
ok ".env جاهز"

# -------- نسخ احتياطي لملفات حرجة --------
ts="$(date +%Y%m%d_%H%M%S)"
[[ -f "$API_PY" ]] && sudo cp "$API_PY" "${API_PY}.bak.${ts}" || true
[[ -f "$BOT_PY" ]] && sudo cp "$BOT_PY" "${BOT_PY}.bak.${ts}" || true

# -------- ترقية API --------
say "ترقية API"
sudo tee "$API_PY" >/dev/null <<'PY'
from fastapi import FastAPI, HTTPException
from pydantic import BaseModel
import os, requests
from .memory import add_memory, get_user_memories, get_user_context

app = FastAPI(title="SmartFrind API", version="2.0")

class AskRequest(BaseModel):
    question: str
    user_id: str = "anonymous"

class MemoryRequest(BaseModel):
    user_id: str
    content: str
    memory_type: str = "note"

def call_llm_api(prompt: str, context: str = "") -> str:
    api_key = os.getenv("LLM_API_KEY")
    if not api_key:
        return f"🧠 سؤالك: {prompt}\n\n📚 السياق:\n{context}" if context else f"🧠 سؤالك: {prompt}"
    try:
        base = os.getenv("LLM_BASE_URL", "https://api.openai.com/v1").rstrip("/")
        model = os.getenv("LLM_MODEL", "gpt-4o-mini")
        full = f"السياق:\n{context}\n\nالسؤال: {prompt}" if context else prompt
        r = requests.post(
            f"{base}/chat/completions",
            headers={"Authorization": f"Bearer {api_key}", "Content-Type": "application/json"},
            json={"model": model, "messages":[
                {"role":"system","content":"أنت مساعد عربي دقيق. استعمل السياق."},
                {"role":"user","content": full}
            ], "max_tokens": 500, "temperature": 0.7},
            timeout=30
        )
        r.raise_for_status()
        return r.json()["choices"][0]["message"]["content"]
    except Exception as e:
        return f"❌ تعذر الاتصال: {e}\n\nسؤالك: {prompt}"

@app.get("/health")
def health():
    return {"status":"healthy","version":"2.0","features":["memory","llm_fallback","context_aware"]}

@app.post("/ask")
def ask(req: AskRequest):
    uid = (req.user_id or "anonymous").strip()
    q = req.question.strip()

    if q.startswith("/remember ") or q.startswith("احفظ "):
        content = q.split(" ", 1)[1].strip()
        return {"success": add_memory(uid, "note", content),
                "answer": "✅ تم حفظ المعلومة."}

    if q in ["/whoami","/memory","مين انا","من أنا","ذاكرتي"]:
        mem = get_user_memories(uid, "note", 15)
        if not mem:
            return {"success": True, "answer": "📝 لا توجد معلومات. استخدم /remember لحفظ بيانات."}
        return {"success": True, "answer": "📝 معلوماتك المخزنة:\n" + "\n".join(f"• {m}" for m in mem)}

    if q.startswith("/forget "):
        return {"success": True, "answer": "⚙️ المسح قيد التطوير."}

    ctx = get_user_context(uid)
    add_memory(uid, "chat", f"س: {q}")
    a = call_llm_api(q, ctx)
    add_memory(uid, "chat", f"ج: {a}")
    return {"success": True, "answer": a}

@app.get("/user/{user_id}/memories")
def get_mem(user_id: str, memory_type: str | None = None, limit: int = 20):
    return {"user_id": user_id, "memories": get_user_memories(user_id, memory_type, limit)}

@app.post("/memory")
def add_mem(req: MemoryRequest):
    if add_memory(req.user_id, req.memory_type, req.content):
        return {"success": True, "message": "تمت الإضافة"}
    raise HTTPException(status_code=500, detail="فشل في الإضافة")

@app.get("/")
def root():
    return {"message":"SmartFrind 2.0","features":["ذاكرة دائمة","سياق ذكي","LLM Fallback"]}
PY
ok "API مُحدّث"

# -------- ترقيع البوت لإرسال user_id إن أمكن --------
if [[ -f "$BOT_PY" ]]; then
  say "ترقيع bot.py"
  python3 - <<'PY'
import re, sys, pathlib
p = pathlib.Path("/opt/smartfrind/app/smartfrind/bot.py")
s = p.read_text(encoding="utf-8")
orig = s
s = re.sub(r'json\s*=\s*\{\s*"question"\s*:\s*text\s*\}',
           'json={"question": text, "user_id": str(update.effective_user.id)}', s)
if s != orig:
    p.with_suffix(".py.bak.patch").write_text(orig, encoding="utf-8")
    p.write_text(s, encoding="utf-8")
    print("patched: payload with user_id")
else:
    print("info: لم أجد النمط المتوقع، تركته كما هو.")
PY
  ok "انتهى فحص bot.py"
else
  warn "bot.py غير موجود — تجاوزت الترقيع"
fi

# -------- إعادة تشغيل --------
say "إعادة تشغيل الخدمات"
sudo systemctl daemon-reload
sudo systemctl restart smartfrind-api || bad "API فشل إعادة التشغيل"
# البوت فقط إن وُجد
systemctl list-units --type=service --all | grep -q smartfrind-bot && sudo systemctl restart smartfrind-bot || true

# -------- فحوص صحة ذكية --------
wait_ok(){
  local name="$1" url="$2"
  for i in {1..25}; do
    curl -fsS "$url" >/dev/null && { ok "$name OK"; return 0; }
    sleep 0.6
  done
  bad "$name FAIL"; exit 1
}

say "فحوص /health و/ask"
wait_ok "API /health"  "http://127.0.0.1:8000/health"
curl -fsS -X POST http://127.0.0.1:8000/ask \
  -H 'Content-Type: application/json' \
  -d '{"question":"/whoami","user_id":"test_user_123"}' >/dev/null && ok "/whoami OK"

curl -fsS -X POST http://127.0.0.1:8000/ask \
  -H 'Content-Type: application/json' \
  -d '{"question":"/remember اسمي أحمد وأعمل مبرمج وأعيش في دبي","user_id":"test_user_123"}' >/dev/null && ok "/remember OK"

curl -fsS -X POST http://127.0.0.1:8000/ask \
  -H 'Content-Type: application/json' \
  -d '{"question":"/whoami","user_id":"test_user_123"}' | python3 -m json.tool

ok "اكتمل الدمج دون أي طباعة لقيم حسّاسة"
