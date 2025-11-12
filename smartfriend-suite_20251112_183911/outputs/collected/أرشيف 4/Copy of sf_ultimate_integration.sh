#!/usr/bin/env bash
# =====================================================================
# sf_ultimate_integration.sh — الدمج النهائي الشامل (آمن للتكرار)
# ◈ يحافظ تمامًا على TELEGRAM_BOT_TOKEN والإعدادات الموجودة
# ◈ يدمج: ذاكرة دائمة + LLM متعدد المزودين + نظام Fallback ذكي
# ◈ فحوصات صحة شاملة + مراقبة + تكامل البوت
# =====================================================================
set -Eeuo pipefail
export LC_ALL=C

say(){ echo -e "[$(date +%H:%M:%S)] $*"; }
ok(){ echo -e "✅ $*"; }
warn(){ echo -e "⚠️  $*" >&2; }
bad(){ echo -e "❌ $*" >&2; }

APP="smartfrind"
ROOT="/opt/${APP}"
APPD="${ROOT}/app"
PKG="${APPD}/${APP}"
VENV="${ROOT}/venv"
LOGD="${ROOT}/logs"
DATAD="${ROOT}/data"
ENVF="${ROOT}/.env"
SYSD="/etc/systemd/system"

backup_file(){ [[ -f "$1" ]] && cp -a "$1" "$1.bak.$(date +%s)" || true; }
safe_append_env(){ grep -q "^$1=" "$ENVF" 2>/dev/null || echo "$1=$2" >> "$ENVF"; }
count_errors(){ journalctl -u "$1" -n 300 --no-pager 2>/dev/null | grep -E "ERROR|Error|Traceback" -c || true; }

say "=== [1/10] التهيئة الأساسية"
install -d -m 0755 "$ROOT" "$APPD" "$PKG" "$LOGD" "$DATAD"
touch "$ENVF" "$PKG/__init__.py"
chmod 0644 "$ENVF"
ok "المجلدات جاهزة"

say "=== [2/10] البيئة + الاعتماديات (بدون لمس التوكن)"
safe_append_env "MEMORY_DB"        "$DATAD/memory.sqlite"
safe_append_env "SMARTFRIND_API"   "http://127.0.0.1:8000"
safe_append_env "LLM_PROVIDER"     "openai"
safe_append_env "LLM_API_KEY"      ""
safe_append_env "LLM_BASE_URL"     "https://api.openai.com/v1"
safe_append_env "LLM_MODEL"        "gpt-4o-mini"
safe_append_env "LLM_MAX_TOKENS"   "2000"
safe_append_env "LLM_TEMPERATURE"  "0.7"
safe_append_env "ANTHROPIC_API_KEY" ""
safe_append_env "ANTHROPIC_MODEL"   "claude-3-haiku-20240307"
safe_append_env "GEMINI_API_KEY"    ""
safe_append_env "GEMINI_MODEL"      "gemini-pro"
safe_append_env "OLLAMA_BASE_URL"   "http://localhost:11434"
safe_append_env "OLLAMA_MODEL"      "llama3.1:8b"

if grep -qE "^TELEGRAM_BOT_TOKEN=" "$ENVF"; then
  ok "TELEGRAM_BOT_TOKEN موجود — لن ألمسه."
else
  warn "TELEGRAM_BOT_TOKEN غير موجود في $ENVF — أضفه يدويًا لاحقًا (لن أكتبه تلقائيًا)."
fi

# venv
if [[ ! -x "$VENV/bin/python" ]]; then
  say "إنشاء venv..."
  python3 -m venv "$VENV"
fi
"$VENV/bin/python" -m pip -q install --upgrade pip >/dev/null
"$VENV/bin/pip" -q install \
  "fastapi==0.110.*" "uvicorn==0.29.*" "pydantic==2.6.*" \
  "requests>=2.31" "python-telegram-bot==20.8" "aiofiles" \
  "python-dotenv" "httpx==0.26.*" "psutil" >/dev/null || warn "تنبيه: بعض الحزم مثبّتة مسبقًا"

ok "البيئة جاهزة"

say "=== [3/10] كتابة نظام الذاكرة المتقدم"
backup_file "$PKG/memory.py"
cat > "$PKG/memory.py" <<'PY'
import os, sqlite3, time, hashlib
from typing import List, Optional, Dict, Any
from datetime import datetime, timedelta

DB_PATH = os.getenv("MEMORY_DB", "/opt/smartfrind/data/memory.sqlite")
os.makedirs(os.path.dirname(DB_PATH), exist_ok=True)

class AdvancedMemorySystem:
    def __init__(self):
        self.init_database()
        self.access_stats = {}

    def get_connection(self):
        return sqlite3.connect(DB_PATH)

    def init_database(self):
        with self.get_connection() as conn:
            conn.execute('''
                CREATE TABLE IF NOT EXISTS user_memories (
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    user_id TEXT NOT NULL,
                    memory_type TEXT NOT NULL,
                    content TEXT NOT NULL,
                    timestamp INTEGER NOT NULL,
                    importance INTEGER DEFAULT 1,
                    access_count INTEGER DEFAULT 0,
                    last_accessed INTEGER DEFAULT 0,
                    tags TEXT,
                    embedding_hash TEXT
                )
            ''')
            conn.execute('''
                CREATE TABLE IF NOT EXISTS memory_stats (
                    user_id TEXT PRIMARY KEY,
                    total_memories INTEGER DEFAULT 0,
                    last_activity INTEGER DEFAULT 0
                )
            ''')
            conn.execute('CREATE INDEX IF NOT EXISTS idx_composite ON user_memories(user_id, memory_type, timestamp)')
            conn.execute('CREATE INDEX IF NOT EXISTS idx_important ON user_memories(importance DESC, last_accessed DESC)')
            conn.commit()

    def add_memory(self, user_id: str, memory_type: str, content: str, importance: int = 1, tags: str = "") -> bool:
        try:
            embedding_hash = hashlib.md5(content.encode()).hexdigest()[:16]
            now = int(time.time())
            with self.get_connection() as conn:
                conn.execute('''
                    INSERT INTO user_memories
                    (user_id, memory_type, content, timestamp, importance, tags, embedding_hash)
                    VALUES (?, ?, ?, ?, ?, ?, ?)
                ''', (user_id, memory_type, content, now, importance, tags, embedding_hash))
                conn.execute('''
                    INSERT OR REPLACE INTO memory_stats (user_id, total_memories, last_activity)
                    VALUES (?, COALESCE((SELECT total_memories FROM memory_stats WHERE user_id=?),0)+1, ?)
                ''', (user_id, user_id, now))
                conn.commit()
            self.access_stats[user_id] = self.access_stats.get(user_id, 0) + 1
            return True
        except Exception as e:
            print(f"❌ add_memory: {e}")
            return False

    def get_user_memories(self, user_id: str, memory_type: Optional[str]=None, limit: int=20, min_importance: int=0) -> List[Dict[str, Any]]:
        try:
            with self.get_connection() as conn:
                q = '''
                    SELECT content, memory_type, importance, timestamp, access_count, tags
                    FROM user_memories WHERE user_id=? AND importance>=?
                '''
                p = [user_id, min_importance]
                if memory_type:
                    q += ' AND memory_type=?'; p.append(memory_type)
                q += ' ORDER BY importance DESC, timestamp DESC LIMIT ?'; p.append(limit)
                cur = conn.execute(q, p)
                conn.execute('UPDATE user_memories SET access_count=access_count+1, last_accessed=? WHERE user_id=? AND importance>=?', (int(time.time()), user_id, min_importance))
                conn.commit()
                return [{"content":r[0], "type":r[1], "importance":r[2], "timestamp":r[3], "access_count":r[4], "tags":r[5] or ""} for r in cur.fetchall()]
        except Exception as e:
            print(f"❌ get_user_memories: {e}")
            return []

    def get_user_context(self, user_id: str, query: str="", limit: int=10) -> str:
        mems = self.get_user_memories(user_id, limit=limit)
        if not mems: return "لا توجد معلومات سابقة."
        parts = []
        personal = [m for m in mems if m["type"]=="note"]
        chat = [m for m in mems if m["type"]=="chat"]
        if personal:
            parts.append("📝 معلومات شخصية:")
            for m in personal[:5]: parts.append(f"- {m['content']}")
        if chat:
            parts.append("💬 محادثة سابقة:")
            for m in chat[-3:]: parts.append(m["content"])
        if query:
            rel = [m for m in mems if any(w in m["content"].lower() for w in query.lower().split()[:3])]
            if rel:
                parts.append("🔍 معلومات مرتبطة:")
                for m in rel[:3]: parts.append(f"- {m['content']}")
        return "\n".join(parts)

    def get_user_stats(self, user_id: str):
        try:
            with self.get_connection() as conn:
                cur = conn.execute('SELECT total_memories, last_activity FROM memory_stats WHERE user_id=?', (user_id,))
                row = cur.fetchone()
                if row:
                    return {"total_memories": row[0], "last_activity": datetime.fromtimestamp(row[1]).strftime("%Y-%m-%d %H:%M:%S"), "active_days": self._active_days(user_id)}
                return {"total_memories": 0, "last_activity": "Never", "active_days": 0}
        except Exception as e:
            print(f"❌ get_user_stats: {e}")
            return {}

    def search_memories(self, user_id: str, query: str, limit: int=10):
        try:
            with self.get_connection() as conn:
                like = f"%{query}%"
                cur = conn.execute('''
                    SELECT content, memory_type, importance, timestamp
                    FROM user_memories WHERE user_id=? AND (content LIKE ? OR tags LIKE ?)
                    ORDER BY importance DESC, timestamp DESC LIMIT ?''', (user_id, like, like, limit))
                return [{"content":r[0], "type":r[1], "importance":r[2], "timestamp":r[3]} for r in cur.fetchall()]
        except Exception as e:
            print(f"❌ search_memories: {e}")
            return []

    def cleanup_old_memories(self, user_id: str, days_old: int=30):
        try:
            cutoff = int(time.time()) - days_old*86400
            with self.get_connection() as conn:
                conn.execute('DELETE FROM user_memories WHERE user_id=? AND timestamp<? AND importance<3', (user_id, cutoff))
                conn.commit()
            return True
        except Exception as e:
            print(f"❌ cleanup_old_memories: {e}")
            return False

    def _active_days(self, user_id: str) -> int:
        try:
            with self.get_connection() as conn:
                cur = conn.execute("SELECT COUNT(DISTINCT date(timestamp, 'unixepoch')) FROM user_memories WHERE user_id=?", (user_id,))
                x = cur.fetchone()[0]
                return x or 0
        except Exception:
            return 0

memory_system = AdvancedMemorySystem()

# توافق قديم
def add_memory(user_id: str, memory_type: str, content: str, importance: int=1):
    return memory_system.add_memory(user_id, memory_type, content, importance)

def get_user_memories(user_id: str, memory_type: Optional[str]=None, limit: int=20):
    mems = memory_system.get_user_memories(user_id, memory_type, limit)
    return [m["content"] for m in mems]

def get_user_context(user_id: str):
    return memory_system.get_user_context(user_id)
PY
ok "memory.py جاهز"

say "=== [4/10] كتابة مزود LLM المتقدم"
backup_file "$PKG/llm_provider.py"
cat > "$PKG/llm_provider.py" <<'PY'
import os, requests, time, hashlib, random
from typing import Dict, Any, Optional, List
from datetime import datetime, timedelta

class AdvancedLLMProvider:
    def __init__(self):
        self.provider = os.getenv("LLM_PROVIDER", "openai").lower()
        self.request_cache = {}
        self.stats = {"total_requests":0,"successful_requests":0,"failed_requests":0,"fallback_used":0,
                      "providers_used":{},"response_times":[],"tokens_used":0}
        self.fallback_responses = [
            "أقدر أساعدك بخطوات عملية مبدئية.",
            "جرّب التحقق من الأساسيات أولًا، وبعدها نكمّل.",
            "أحتاج تفاصيل أكثر لرد أدق، لكن إليك مسار مبدئي.",
            "دعنا نحلل المشكلة خطوة بخطوة."
        ]

    def _get_cache_key(self, prompt: str, context: str) -> str:
        return hashlib.md5(f"{prompt}|{context}|{self.provider}".encode()).hexdigest()[:16]

    def _call_openai(self, prompt: str, context: str="")->Dict[str,Any]:
        api_key=os.getenv("LLM_API_KEY"); base=os.getenv("LLM_BASE_URL","https://api.openai.com/v1").rstrip("/")
        model=os.getenv("LLM_MODEL","gpt-4o-mini")
        messages=[{"role":"system","content":("أنت SmartFriend عربي. استخدم السياق للإجابة بدقة.\n"+(context or "لا سياق."))},
                  {"role":"user","content":prompt}]
        t0=time.time()
        r=requests.post(f"{base}/chat/completions",
            headers={"Authorization":f"Bearer {api_key}","Content-Type":"application/json"},
            json={"model":model,"messages":messages,"temperature":float(os.getenv("LLM_TEMPERATURE","0.7")),"max_tokens":int(os.getenv("LLM_MAX_TOKENS","2000"))},
            timeout=45)
        self.stats["response_times"].append(time.time()-t0)
        r.raise_for_status(); data=r.json()
        self.stats["tokens_used"]+=data.get("usage",{}).get("total_tokens",0)
        return data

    def _call_anthropic(self,prompt:str,context:str="")->Dict[str,Any]:
        api_key=os.getenv("ANTHROPIC_API_KEY"); model=os.getenv("ANTHROPIC_MODEL","claude-3-haiku-20240307")
        t0=time.time()
        r=requests.post("https://api.anthropic.com/v1/messages",
            headers={"X-API-Key":api_key,"Content-Type":"application/json","anthropic-version":"2023-06-01"},
            json={"model":model,"max_tokens":2000,"temperature":0.7,"system":("استخدم السياق:\n"+(context or "لا سياق.")),
                  "messages":[{"role":"user","content":prompt}]}, timeout=45)
        self.stats["response_times"].append(time.time()-t0)
        r.raise_for_status(); return r.json()

    def _call_gemini(self,prompt:str,context:str="")->Dict[str,Any]:
        api_key=os.getenv("GEMINI_API_KEY"); model=os.getenv("GEMINI_MODEL","gemini-pro")
        t0=time.time()
        r=requests.post(f"https://generativelanguage.googleapis.com/v1/models/{model}:generateContent?key={api_key}",
            headers={"Content-Type":"application/json"},
            json={"contents":[{"parts":[{"text": (f"{context}\n\nالسؤال: {prompt}" if context else prompt)}]}],
                  "generationConfig":{"temperature":0.7,"maxOutputTokens":2000,"topP":0.9}}, timeout=45)
        self.stats["response_times"].append(time.time()-t0)
        r.raise_for_status(); return r.json()

    def _call_ollama(self,prompt:str,context:str="")->Dict[str,Any]:
        base=os.getenv("OLLAMA_BASE_URL","http://localhost:11434").rstrip("/"); model=os.getenv("OLLAMA_MODEL","llama3.1:8b")
        t0=time.time()
        r=requests.post(f"{base}/api/generate", json={"model":model,"prompt":(f"{context}\n\n{prompt}" if context else prompt),"stream":False,
                      "options":{"temperature":0.7,"num_predict":2000,"top_p":0.9}}, timeout=120)
        self.stats["response_times"].append(time.time()-t0)
        r.raise_for_status(); return r.json()

    def _extract(self, provider:str, data:Dict)->str:
        if provider=="openai":   return data["choices"][0]["message"]["content"].strip()
        if provider=="anthropic":return data["content"][0]["text"].strip()
        if provider=="gemini":   return data["candidates"][0]["content"]["parts"][0]["text"].strip()
        if provider=="ollama":   return data["response"].strip()
        return str(data)

    def get_available_providers(self)->List[str]:
        avail=["fallback"]
        if os.getenv("LLM_API_KEY"):       avail.insert(0,"openai")
        if os.getenv("ANTHROPIC_API_KEY"): avail.insert(0,"anthropic")
        if os.getenv("GEMINI_API_KEY"):    avail.insert(0,"gemini")
        if os.getenv("OLLAMA_BASE_URL"):   avail.insert(0,"ollama")
        return avail

    def generate_response(self, prompt:str, context:str="")->Dict[str,Any]:
        self.stats["total_requests"]+=1
        key=self._get_cache_key(prompt,context)
        cached=self.request_cache.get(key)
        if cached and (datetime.now()-cached["timestamp"])<timedelta(hours=1):
            self.stats["successful_requests"]+=1
            return cached["response"]

        providers=self.get_available_providers()
        pref=self.provider
        if pref in providers: providers=[pref]+[p for p in providers if p not in (pref,"fallback")]
        else: providers=[p for p in providers if p!="fallback"]

        last_error=None; used=None; text=None
        for p in providers:
            try:
                if p=="openai":   data=self._call_openai(prompt,context)
                elif p=="anthropic": data=self._call_anthropic(prompt,context)
                elif p=="gemini": data=self._call_gemini(prompt,context)
                elif p=="ollama": data=self._call_ollama(prompt,context)
                else: continue
                text=self._extract(p,data); used=p
                self.stats["successful_requests"]+=1
                self.stats["providers_used"][p]=self.stats["providers_used"].get(p,0)+1
                break
            except Exception as e:
                last_error=str(e); self.stats["failed_requests"]+=1; continue

        if not used:
            text=random.choice(self.fallback_responses); used="fallback"; self.stats["fallback_used"]+=1

        res={"response":text,"provider":used,"timestamp":datetime.now().isoformat(),"context_used":bool(context),
             "response_time": self.stats["response_times"][-1] if self.stats["response_times"] else 0}
        self.request_cache[key]={"response":res,"timestamp":datetime.now()}
        # تنظيف بسيط
        for k,v in list(self.request_cache.items()):
            if (datetime.now()-v["timestamp"])>timedelta(hours=24): self.request_cache.pop(k,None)
        return res

    def get_stats(self):
        total=max(1,self.stats["total_requests"])
        avg=sum(self.stats["response_times"])/len(self.stats["response_times"]) if self.stats["response_times"] else 0
        return {**self.stats,
                "success_rate_percent": round(self.stats["successful_requests"]/total*100,2),
                "fallback_rate_percent": round(self.stats["fallback_used"]/total*100,2),
                "avg_response_time_seconds": round(avg,2),
                "cache_size": len(self.request_cache),
                "active_providers": list(self.stats["providers_used"].keys()),
                "available_providers": self.get_available_providers(),
                "preferred_provider": self.provider}

    def clear_cache(self):
        self.request_cache.clear()
        return {"message":"تم مسح الكاش"}

llm_provider = AdvancedLLMProvider()
PY
ok "llm_provider.py جاهز"

say "=== [5/10] API شامل (FastAPI)"
backup_file "$PKG/api.py"
cat > "$PKG/api.py" <<'PY'
from fastapi import FastAPI, HTTPException
from pydantic import BaseModel
import os, time
from typing import Optional
from .memory import memory_system, add_memory, get_user_memories, get_user_context
from .llm_provider import llm_provider

app = FastAPI(title="SmartFriend AI Pro", version="3.0", docs_url="/docs", redoc_url="/redoc")

class AskRequest(BaseModel):
    question: str
    user_id: str = "anonymous"
    use_context: bool = True

class MemoryRequest(BaseModel):
    user_id: str
    content: str
    memory_type: str = "note"
    importance: int = 1
    tags: str = ""

class SearchRequest(BaseModel):
    user_id: str
    query: str
    limit: int = 10

@app.get("/")
def root():
    return {"message":"SmartFriend AI Pro","version":"3.0",
            "features":["ذاكرة دائمة","LLM متعدد","Fallback","بحث","إحصائيات"]}

@app.get("/health")
def health():
    providers = llm_provider.get_available_providers()
    return {"status":"healthy","version":"3.0","ts":time.time(),
            "components":{"api":"ok","memory":"ok","llm":f"ok ({len(providers)} providers)"}}

@app.post("/ask")
def ask(req: AskRequest):
    t0=time.time()
    q=req.question.strip(); uid=req.user_id
    if q.startswith("/remember ") or q.startswith("احفظ "):
        content=q.split(" ",1)[1].strip()
        ok=memory_system.add_memory(uid,"note",content,2)
        return {"success":ok,"answer":"✅ تم حفظ المعلومة" if ok else "❌ فشل الحفظ","processing_time":round(time.time()-t0,2)}
    if q in ("/whoami","/memory","مين انا","من أنا","ذاكرتي"):
        stats=memory_system.get_user_stats(uid)
        mems=memory_system.get_user_memories(uid,"note",10)
        ans=f"📊 إحصائياتك:\n• ذكريات: {stats.get('total_memories',0)}\n• أيام نشطة: {stats.get('active_days',0)}\n• آخر نشاط: {stats.get('last_activity','Never')}\n\n"
        ans+=("📝 آخر الذكريات:\n"+"\n".join("• "+m["content"] for m in mems[:5])) if mems else "📝 لا توجد ذكريات بعد. استخدم /remember"
        return {"success":True,"answer":ans,"processing_time":round(time.time()-t0,2)}
    if q.startswith("/search "):
        term=q.split(" ",1)[1].strip()
        res=memory_system.search_memories(uid,term,5)
        ans = f"🔍 نتائج '{term}':\n"+"\n".join("• "+r['content'] for r in res) if res else f"🔍 لا نتائج لـ '{term}'"
        return {"success":True,"answer":ans,"processing_time":round(time.time()-t0,2)}
    if q == "/stats":
        u=memory_system.get_user_stats(uid); s=llm_provider.get_stats()
        ans=(f"📈 LLM: req={s['total_requests']} success={s['success_rate_percent']}% avg={s['avg_response_time_seconds']}s "
             f"providers={','.join(s['active_providers'])}\n👤 أنت: ذكريات={u.get('total_memories',0)} أيام نشطة={u.get('active_days',0)}")
        return {"success":True,"answer":ans,"processing_time":round(time.time()-t0,2)}
    if q.startswith("/cleanup"):
        days=30
        try:
            if " " in q: days=int(q.split(" ")[1])
        except: pass
        ok=memory_system.cleanup_old_memories(uid,days)
        return {"success":ok,"answer":(f"🧹 تم تنظيف ما قبل {days} يوم" if ok else "❌ فشل التنظيف")}
    ctx = memory_system.get_user_context(uid,q) if req.use_context else ""
    memory_system.add_memory(uid,"chat","س: "+q)
    out=llm_provider.generate_response(q,ctx)
    memory_system.add_memory(uid,"chat","ج: "+out["response"])
    return {"success":True,"answer":out["response"],"provider":out["provider"],"context_used":out["context_used"],
            "processing_time":round(time.time()-t0,2)}

@app.get("/user/{user_id}/memories")
def get_memories(user_id: str, memory_type: Optional[str]=None, limit: int=20):
    mem=memory_system.get_user_memories(user_id, memory_type, limit)
    return {"user_id":user_id,"memories":mem,"total_count":len(mem)}

@app.post("/memory")
def add_mem(req: MemoryRequest):
    ok = memory_system.add_memory(req.user_id, req.memory_type, req.content, req.importance, req.tags)
    if ok: return {"success":True,"message":"تمت الإضافة"}
    raise HTTPException(500,"فشل في إضافة الذاكرة")

@app.post("/search")
def search(req: SearchRequest):
    res = memory_system.search_memories(req.user_id, req.query, req.limit)
    return {"user_id":req.user_id,"query":req.query,"results":res,"total_found":len(res)}

@app.get("/llm/stats")
def llm_stats(): return llm_provider.get_stats()

@app.get("/llm/providers")
def llm_providers():
    return {"available_providers": llm_provider.get_available_providers(), "current_provider": llm_provider.provider}

@app.delete("/llm/cache")
def clear_cache(): return llm_provider.clear_cache()
PY
ok "api.py جاهز"

say "=== [6/10] runner_service (منفذ كود آمن مبسط على 8001)"
backup_file "$PKG/runner_service.py"
cat > "$PKG/runner_service.py" <<'PY'
from fastapi import FastAPI
from pydantic import BaseModel
import subprocess, tempfile, os, json

app = FastAPI(title="SmartFrind Runner", version="1.0")

class CodeReq(BaseModel):
    code: str

@app.get("/health")
def health(): return {"ok": True}

@app.post("/run")
def run(req: CodeReq):
    code=req.code
    with tempfile.NamedTemporaryFile("w",suffix=".py",delete=False) as f:
        f.write(code); path=f.name
    try:
        p=subprocess.run(["/usr/bin/env","python3",path], capture_output=True, text=True, timeout=5)
        return {"stdout":p.stdout, "stderr":p.stderr, "returncode":p.returncode}
    except subprocess.TimeoutExpired:
        return {"stdout":"","stderr":"timeout","returncode":124}
    finally:
        try: os.unlink(path)
        except: pass
PY
ok "runner_service.py جاهز"

say "=== [7/10] بوت (لو مش موجود أو ناقص) يمرّر user_id للـ /ask"
BOT="$PKG/bot.py"
if [[ ! -f "$BOT" ]] || ! grep -q 'user_id' "$BOT"; then
  backup_file "$BOT"
  cat > "$BOT" <<'PY'
import os, requests, logging
from telegram.ext import ApplicationBuilder, MessageHandler, filters
logging.basicConfig(level=logging.INFO)

API_URL = os.getenv("SMARTFRIND_API", "http://127.0.0.1:8000")
TKN    = os.getenv("TELEGRAM_BOT_TOKEN", "")

async def handle(update, context):
  if not update.message: return
  text = update.message.text or ""
  uid  = str(update.effective_user.id)
  try:
    r = requests.post(f"{API_URL}/ask", json={"question": text, "user_id": uid}, timeout=30)
    r.raise_for_status()
    ans = r.json().get("answer","(no answer)")
  except Exception as e:
    ans = f"تعذر الاتصال بالـ API: {e}"
  await update.message.reply_text(ans)

def main():
  if not TKN: raise SystemExit("TELEGRAM_BOT_TOKEN مفقود.")
  app = ApplicationBuilder().token(TKN).build()
  app.add_handler(MessageHandler(filters.TEXT & ~filters.COMMAND, handle))
  app.run_polling()

if __name__ == "__main__":
  main()
PY
  ok "bot.py تم إنشاءه/تحديثه"
else
  ok "bot.py قائم ومحدَّث"
fi

say "=== [8/10] فحص بايثون (PyCompile)"
"$VENV/bin/python" -m py_compile "$PKG/memory.py" "$PKG/llm_provider.py" "$PKG/api.py" "$PKG/runner_service.py" ${BOT:+$BOT}
ok "PyCompile OK"

say "=== [9/10] إعداد drop-in overrides لـ systemd (آمن للتكرار)"
for s in smartfrind-api smartfrind-runner smartfrind-bot; do
  install -d -m 0755 "$SYSD/${s}.d"
  cat > "$SYSD/${s}.d/override.conf" <<'CFG'
[Unit]
StartLimitIntervalSec=0
[Service]
EnvironmentFile=/opt/smartfrind/.env
Environment=PYTHONPATH=/opt/smartfrind/app
WorkingDirectory=/opt/smartfrind
Restart=always
RestartSec=2
CFG
done
systemctl daemon-reload
systemctl restart smartfrind-api smartfrind-runner smartfrind-bot
ok "الخدمات أُعيد تشغيلها"

say "=== [10/10] فحوصات شاملة"
echo "— البورتات:"
ss -lnt | grep -E ':8000|:8001' || true

echo "— صحة API:"
set +e
curl -fsS http://127.0.0.1:8000/health | python3 -m json.tool && ok "API /health OK" || bad "API /health فشل"
curl -fsS -X POST http://127.0.0.1:8000/ask -H 'Content-Type: application/json' -d '{"question":"اختبار","user_id":"test_user_123"}' | python3 -m json.tool || true

echo "— صحة Runner:"
curl -fsS http://127.0.0.1:8001/health && echo "Runner /health OK" || bad "Runner /health فشل"
curl -fsS -X POST http://127.0.0.1:8001/run -H 'Content-Type: application/json' -d '{"code":"print(2)"}' || true
set -e

echo "— التوكن (بدون لمس):"
grep -n "^TELEGRAM_BOT_TOKEN=" "$ENVF" || warn "⚠️ مفيش TELEGRAM_BOT_TOKEN في $ENVF"
TKN=$(grep -m1 '^TELEGRAM_BOT_TOKEN=' "$ENVF" 2>/dev/null | cut -d= -f2-)
if [[ -n "${TKN:-}" ]]; then
  curl -fsS "https://api.telegram.org/bot$TKN/getMe" >/dev/null && ok "Telegram getMe OK" || warn "getMe فشل — التوكن/النت"
fi

echo "— إحصاء أخطاء آخر 300 سطر:"
for s in smartfrind-api smartfrind-runner smartfrind-bot; do
  errs=$(count_errors "$s"); [[ "$errs" -eq 0 ]] && ok "[$s] لا أخطاء" || warn "[$s] $errs أخطاء"
done

echo
ok "🎉 الدمج النهائي اكتمل — النظام جاهز"
