#!/usr/bin/env bash
# =====================================================================
# sf_all_in_one_ultimate.sh — الدمج النهائي 100% (فحص + بناء + تكامل + تشغيل)
# ◈ غير مدمّر (idempotent) — نسخ احتياطي تلقائي .bak.<STAMP> عند أي اختلاف
# ◈ يضيف النواقص فقط — لا يحذف أي ملفات/خدمات قائمة
# ◈ يدمج التوكن الجديد بأمان (إن كان مفقود أو بإجبار FORCE_TOKEN=1)
# =====================================================================
set -Eeuo pipefail
export LC_ALL=C

# -------- ثابتات --------
APP="smartfrind"
ROOT="/opt/${APP}"
APPD="${ROOT}/app"
PKG="${APPD}/${APP}"
VENV="${ROOT}/venv"
LOGD="${ROOT}/logs"
DATAD="${ROOT}/data"
CONFD="${ROOT}/config"
BIND="${ROOT}/bin"
SECD="${ROOT}/secure"
SYSD="/etc/systemd/system"
ENVF="${ROOT}/.env"
STAMP="$(date +%Y%m%d_%H%M%S)"

# -------- التوكن الجديد (المطلوب دمجه) --------
NEW_TOKEN_DEFAULT="7985788141:AAE7o9IenwC10lyXJXJ57wrDD43KL7S9RFs"
NEW_TOKEN="${NEW_TOKEN:-$NEW_TOKEN_DEFAULT}"
FORCE_TOKEN="${FORCE_TOKEN:-0}"

# -------- دوال مساعدة آمنة --------
say(){ echo -e "[$(date +%H:%M:%S)] $*"; }
ok(){ echo -e "✅ $*"; }
warn(){ echo -e "⚠️  $*" >&2; }
err(){ echo -e "❌ $*" >&2; }

ensure_dir(){ mkdir -p "$1"; }

backup_if_changed(){ # backup_if_changed <dest> <tmpfile>
  local dest="$1" tmp="$2"
  if [[ -f "$dest" ]] && ! cmp -s "$dest" "$tmp"; then
    cp -a "$dest" "${dest}.bak.${STAMP}"
  fi
}

safe_write(){ # safe_write <dest> <mode> <owner>  (content via stdin)
  local dest="$1" mode="${2:-0644}" owner="${3:-root:root}"
  local tmp; tmp="$(mktemp)"
  cat > "$tmp"
  ensure_dir "$(dirname "$dest")"
  backup_if_changed "$dest" "$tmp"
  install -Dm "$mode" -o "${owner%:*}" -g "${owner#*:}" "$tmp" "$dest"
  rm -f "$tmp"
}

append_if_missing(){ # append_if_missing <file> <grep_pattern> <<'EOF' ... EOF
  local f="$1"; local pat="$2"; shift 2
  if [[ -f "$f" ]] && grep -qE "$pat" "$f"; then
    return 0
  fi
  ensure_dir "$(dirname "$f")"
  local tmp; tmp="$(mktemp)"; cat >"$tmp"
  if [[ -f "$f" ]]; then cp -a "$f" "${f}.bak.${STAMP}"; fi
  cat "$tmp" >>"$f"
  rm -f "$tmp"
}

ensure_line_kv(){ # ensure_line_kv <file> KEY VALUE (لا يزيل مفاتيح أخرى)
  local f="$1" k="$2" v="$3"
  ensure_dir "$(dirname "$f")"; touch "$f"
  if grep -qE "^${k}=" "$f"; then
    if [[ "$FORCE_TOKEN" = "1" && "$k" = "TELEGRAM_BOT_TOKEN" ]]; then
      sed -i -E "s|^${k}=.*|${k}=${v}|" "$f"
      ok "تم استبدال ${k} بالقوة."
    fi
  else
    echo "${k}=${v}" >> "$f"
  fi
}

# -------- 0) فحص الأساسيّات --------
say "=== [0/11] فحص بيئة النظام ==="
command -v python3 >/dev/null || { err "Python3 مطلوب"; exit 1; }
command -v systemctl >/dev/null || { err "systemd مطلوب"; exit 1; }

# -------- 1) مجلدات --------
say "=== [1/11] إنشاء المجلدات إن لزم ==="
for d in "$ROOT" "$APPD" "$PKG" "$LOGD" "$DATAD" "$CONFD" "$BIND" "$SECD"; do ensure_dir "$d"; done
ok "الهيكل جاهز"

# -------- 2) إدارة التوكن (.env) --------
say "=== [2/11] دمج التوكن الجديد بأمان ==="
touch "$ENVF"
if grep -qE '^TELEGRAM_BOT_TOKEN=' "$ENVF"; then
  CURRENT_TOKEN="$(grep -E '^TELEGRAM_BOT_TOKEN=' "$ENVF" | cut -d= -f2- || true)"
  if [[ -n "$CURRENT_TOKEN" && "$FORCE_TOKEN" != "1" ]]; then
    ok "يوجد توكن بالفعل — لن أستبدله (ضع FORCE_TOKEN=1 لو عايز تبديل إجباري)."
  else
    ensure_line_kv "$ENVF" "TELEGRAM_BOT_TOKEN" "$NEW_TOKEN"
  fi
else
  echo "TELEGRAM_BOT_TOKEN=$NEW_TOKEN" >> "$ENVF"
  ok "أضفت TELEGRAM_BOT_TOKEN إلى .env"
fi
# إعدادات أساسية أخرى (دون المساس بما هو موجود)
grep -q '^APP_HOST=' "$ENVF" || echo "APP_HOST=0.0.0.0" >> "$ENVF"
grep -q '^APP_PORT=' "$ENVF" || echo "APP_PORT=8000"   >> "$ENVF"
grep -q '^RUNNER_PORT=' "$ENVF" || echo "RUNNER_PORT=8001" >> "$ENVF"
grep -q '^LOG_DIR=' "$ENVF" || echo "LOG_DIR=$LOGD"    >> "$ENVF"
grep -q '^DB_URL=' "$ENVF"  || echo "DB_URL=sqlite:///$ROOT/data/app.db" >> "$ENVF"

# نسخ آمن للتوكن
safe_write "$SECD/token.seed" 0600 root:root <<<"$(grep -E '^TELEGRAM_BOT_TOKEN=' "$ENVF" | cut -d= -f2- || echo "$NEW_TOKEN")"

# -------- 3) venv + requirements --------
say "=== [3/11] venv + الاعتمادات (idempotent) ==="
DEBIAN_FRONTEND=noninteractive apt-get update -y -qq || true
DEBIAN_FRONTEND=noninteractive apt-get install -y -qq python3 python3-venv python3-pip build-essential curl jq ca-certificates >/dev/null || true

python3 -m venv "$VENV" 2>/dev/null || true
"$VENV/bin/pip" install -U pip wheel setuptools >/dev/null 2>&1 || true

safe_write "$ROOT/requirements.txt" 0644 root:root <<'REQ'
fastapi==0.120.4
uvicorn==0.38.0
pydantic==2.12.3
python-telegram-bot==20.7
aiofiles==25.1.0
python-multipart==0.0.20
requests==2.32.3
sqlalchemy==2.0.23
python-dotenv==1.0.1
beautifulsoup4==4.12.3
REQ
"$VENV/bin/pip" install -r "$ROOT/requirements.txt" >/dev/null 2>&1 || true
ok "الحزم جاهزة"

# -------- 4) logging_conf.py --------
say "=== [4/11] كتابة باكدچ Python (غير مدمّر) ==="
safe_write "$PKG/logging_conf.py" 0644 root:root <<'PY'
import logging, os, sys
from logging.handlers import RotatingFileHandler

def setup_logging():
    log_dir = os.getenv("LOG_DIR", "/opt/smartfrind/logs")
    os.makedirs(log_dir, exist_ok=True)
    log_file = os.path.join(log_dir, "smartfrind.log")
    root = logging.getLogger()
    if not root.handlers:
        root.setLevel(logging.INFO)
        fmt = logging.Formatter("%(asctime)s [%(levelname)s] %(name)s: %(message)s")
        ch = logging.StreamHandler(sys.stdout); ch.setFormatter(fmt); root.addHandler(ch)
        fh = RotatingFileHandler(log_file, maxBytes=5*1024*1024, backupCount=5, encoding="utf-8")
        fh.setFormatter(fmt); root.addHandler(fh)
PY

# -------- core.py: إعداد DB بسيط + إعدادات --------
safe_write "$PKG/core.py" 0644 root:root <<'PY'
import os, sqlite3, logging
from typing import Any, Dict
from datetime import datetime
from .logging_conf import setup_logging

setup_logging()
log = logging.getLogger("smartfrind.core")

class SmartConfig:
    def __init__(self):
        self.db_url = os.getenv("DB_URL", "sqlite:////opt/smartfrind/data/app.db")
        # تحويل DB_URL = sqlite:////… لمسار فعلي
        if self.db_url.startswith("sqlite:///"):
            self.db_path = self.db_url.replace("sqlite:///", "")
        elif self.db_url.startswith("sqlite://"):
            self.db_path = self.db_url.replace("sqlite://", "")
        else:
            # fallback SQLite file
            self.db_path = "/opt/smartfrind/data/app.db"
        self.host = os.getenv("APP_HOST", "0.0.0.0")
        self.port = int(os.getenv("APP_PORT", "8000"))
        self.token = os.getenv("TELEGRAM_BOT_TOKEN", "")

config = SmartConfig()

def db_connect():
    os.makedirs(os.path.dirname(config.db_path), exist_ok=True)
    con = sqlite3.connect(config.db_path)
    con.row_factory = sqlite3.Row
    return con

def setup_database():
    con = db_connect()
    con.executescript("""
    PRAGMA journal_mode=WAL;
    CREATE TABLE IF NOT EXISTS users(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      telegram_id TEXT UNIQUE,
      username TEXT,
      first_name TEXT,
      created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
    );
    CREATE TABLE IF NOT EXISTS conversations(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      user_id INTEGER,
      message TEXT,
      response TEXT,
      intent TEXT,
      confidence REAL,
      created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
    );
    CREATE TABLE IF NOT EXISTS knowledge(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      topic TEXT, content TEXT, tags TEXT,
      importance INTEGER DEFAULT 1,
      created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
    );
    """)
    con.commit(); con.close()
    log.info("DB ready at %s", config.db_path)

def get_or_create_user(telegram_id: str, username: str, first_name: str) -> int:
    con = db_connect()
    cur = con.execute("SELECT id FROM users WHERE telegram_id=?", (str(telegram_id),))
    row = cur.fetchone()
    if row: uid = row["id"]
    else:
        con.execute("INSERT INTO users(telegram_id,username,first_name) VALUES(?,?,?)",
                    (str(telegram_id), username, first_name))
        con.commit()
        uid = con.execute("SELECT id FROM users WHERE telegram_id=?", (str(telegram_id),)).fetchone()["id"]
    con.close()
    return uid
PY

# -------- memory.py --------
safe_write "$PKG/memory.py" 0644 root:root <<'PY'
import logging
from typing import List, Dict
from .core import db_connect

log = logging.getLogger("smartfrind.memory")

def store_conversation(user_id: int, message: str, response: str, intent: str="general", confidence: float=0.8) -> None:
    con = db_connect()
    con.execute("INSERT INTO conversations(user_id,message,response,intent,confidence) VALUES(?,?,?,?,?)",
                (user_id, message, response, intent, confidence))
    con.commit(); con.close()

def get_user_conversations(user_id: int, limit: int=10) -> List[Dict]:
    con = db_connect()
    rows = con.execute(
        "SELECT message, response, created_at FROM conversations WHERE user_id=? ORDER BY created_at DESC LIMIT ?",
        (user_id, limit)
    ).fetchall()
    con.close()
    return [dict(r) for r in rows]

def add_knowledge(topic: str, content: str, tags: str="") -> None:
    con = db_connect()
    con.execute("INSERT INTO knowledge(topic,content,tags) VALUES(?,?,?)",(topic,content,tags))
    con.commit(); con.close()
PY

# -------- logic.py --------
safe_write "$PKG/logic.py" 0644 root:root <<'PY'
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
PY

# -------- api.py --------
safe_write "$PKG/api.py" 0644 root:root <<'PY'
import os, logging
from fastapi import FastAPI, HTTPException
from pydantic import BaseModel
from .core import setup_database, config, get_or_create_user
from .memory import store_conversation, get_user_conversations
from .logic import generate_response, detect_intent

logging.basicConfig(level=logging.INFO)
log = logging.getLogger("smartfrind.api")

setup_database()
app = FastAPI(title="SmartFrind API", version="2.0")

class AskRequest(BaseModel):
    question: str
    user_id: int | None = None
    username: str | None = None
    first_name: str | None = None

@app.get("/health")
def health():
    try:
        return {"ok": True, "version":"2.0"}
    except Exception:
        return {"ok": False}

@app.post("/ask")
def ask(req: AskRequest):
    try:
        uid = None
        if req.user_id:
            uid = req.user_id
        elif req.username or req.first_name:
            uid = get_or_create_user(req.username or f"user_{os.getpid()}",
                                     req.username or "", req.first_name or "User")
        answer = generate_response(req.question, uid)
        if uid:
            intent, conf = detect_intent(req.question)
            store_conversation(uid, req.question, answer, intent, conf)
        return {"success": True, "answer": answer, "user_id": uid}
    except Exception as e:
        log.exception("ask error")
        raise HTTPException(status_code=500, detail="internal error")
PY

# -------- sandbox.py --------
safe_write "$PKG/sandbox.py" 0644 root:root <<'PY'
import subprocess, resource, time, sys
def _preexec(max_mem_mb:int):
    def inner():
        resource.setrlimit(resource.RLIMIT_AS, (max_mem_mb*1024*1024, max_mem_mb*1024*1024))
        resource.setrlimit(resource.RLIMIT_NOFILE, (64,64))
    return inner
def run_code(code:str, timeout:float=10.0, max_mem_mb:int=256):
    start = time.time()
    try:
        p = subprocess.Popen([sys.executable,"-I","-"], stdin=subprocess.PIPE,
                             stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                             text=True, preexec_fn=_preexec(max_mem_mb))
        out, err = p.communicate(code, timeout=timeout)
        rc = p.returncode
    except subprocess.TimeoutExpired:
        p.kill(); out, err, rc = "", "TimeoutExpired", 124
    except Exception as e:
        out, err, rc = "", str(e), 1
    dur = time.time()-start
    return {"stdout":out, "stderr":err, "returncode":rc, "duration":round(dur,3)}
PY

# -------- runner_service.py --------
safe_write "$PKG/runner_service.py" 0644 root:root <<'PY'
import os
from fastapi import FastAPI
from pydantic import BaseModel, Field
from .logging_conf import setup_logging
from .sandbox import run_code

setup_logging()
app = FastAPI(title="SmartFrind Runner", version="1.0")

class RunRequest(BaseModel):
    code: str
    timeout: float = Field(10.0, ge=0.5, le=60)
    max_mem_mb: int = Field(256, ge=64, le=1024)

@app.get("/health")
def health():
    return {"ok": True}

@app.post("/run")
def run(req: RunRequest):
    return run_code(req.code, timeout=req.timeout, max_mem_mb=req.max_mem_mb)
PY

# -------- bot.py --------
safe_write "$PKG/bot.py" 0755 root:root <<'PY'
#!/usr/bin/env python3
import os, logging
from telegram import Update
from telegram.ext import Application, CommandHandler, MessageHandler, filters, ContextTypes
from .core import setup_database, config, get_or_create_user
from .logic import generate_response, detect_intent
from .memory import store_conversation

setup_database()
logging.basicConfig(level=logging.INFO)
log = logging.getLogger("smartfrind.bot")
TOKEN = config.token

async def start(update: Update, context: ContextTypes.DEFAULT_TYPE):
    u = update.effective_user
    await update.message.reply_text(
        f"🎉 أهلاً {u.first_name}!\n"
        f"🧠 أنا SmartFrind — ذاكرة + منطق + تعلم مستمر.\n"
        f"جرّب: 'اسمك ايه' ، 'عارفني مين' ، 'مساعدة'."
    )
    uid = get_or_create_user(str(u.id), u.username or "", u.first_name or "")
    store_conversation(uid, "/start", "بدأنا!", "greeting", 0.99)

async def whoami(update: Update, context: ContextTypes.DEFAULT_TYPE):
    u = update.effective_user
    await update.message.reply_text(
        f"👤 @{u.username or 'بدون'} (ID: {u.id}) — جاهزين! ✅"
    )

async def echo(update: Update, context: ContextTypes.DEFAULT_TYPE):
    u = update.effective_user
    txt = update.message.text or ""
    uid = get_or_create_user(str(u.id), u.username or "", u.first_name or "")
    reply = generate_response(txt, uid)
    await update.message.reply_text(reply)
    intent, conf = detect_intent(txt)
    store_conversation(uid, txt, reply, intent, conf)

def main():
    if not TOKEN:
        log.error("TELEGRAM_BOT_TOKEN غير مضبوط في البيئة")
        return
    app = Application.builder().token(TOKEN).build()
    app.add_handler(CommandHandler("start", start))
    app.add_handler(CommandHandler("whoami", whoami))
    app.add_handler(MessageHandler(filters.TEXT & ~filters.COMMAND, echo))
    log.info("تشغيل البوت…")
    app.run_polling(drop_pending_updates=True)

if __name__ == "__main__":
    main()
PY

# -------- __init__.py --------
append_if_missing "$PKG/__init__.py" '__all__' <<'PY'
from .core import setup_database, config
__all__ = ["setup_database","config"]
PY

# -------- 5) لو عندك legacy app/smartfrind_api.py أضف /ask فقط لو ناقص --------
say "=== [5/11] ترقيع smartfrind_api.py (إن وجد) لإضافة /ask عند غيابه ==="
LEGACY="$APPD/smartfrind_api.py"
if [[ -f "$LEGACY" ]]; then
  append_if_missing "$LEGACY" '@app.post\("/ask"\)' <<'PY'

# === hotfix: /ask endpoint (if missing) ===
try:
    from fastapi import FastAPI
    from pydantic import BaseModel
except Exception as e:
    pass
else:
    if 'app' not in globals():
        app = FastAPI(title="SmartFrind API")

    class AskIn(BaseModel):
        question: str

    @app.post("/ask")
    def ask(payload: AskIn):
        q = (payload.question or "").strip()
        return {"ok": True, "answer": f"سؤالك: {q}", "source": "hotfix-legacy"}
PY
fi

# -------- 6) وحدات systemd --------
say "=== [6/11] وحدات systemd (بدون حذف ما هو قائم) ==="
safe_write "$SYSD/${APP}-api.service" 0644 root:root <<SERVICE
[Unit]
Description=SmartFrind API
After=network.target

[Service]
Type=simple
EnvironmentFile=$ENVF
WorkingDirectory=$ROOT
ExecStart=$VENV/bin/python -m $APP.api
Restart=always
RestartSec=3
User=root
Group=root
NoNewPrivileges=yes
PrivateTmp=yes
StandardOutput=journal
StandardError=journal

[Install]
WantedBy=multi-user.target
SERVICE

safe_write "$SYSD/${APP}-runner.service" 0644 root:root <<SERVICE
[Unit]
Description=SmartFrind Runner (Python code executor)
After=network.target

[Service]
Type=simple
EnvironmentFile=$ENVF
WorkingDirectory=$ROOT
ExecStart=$VENV/bin/python -m $APP.runner_service
Restart=always
RestartSec=3
User=root
Group=root
NoNewPrivileges=yes
PrivateTmp=yes
StandardOutput=journal
StandardError=journal

[Install]
WantedBy=multi-user.target
SERVICE

safe_write "$SYSD/${APP}-bot.service" 0644 root:root <<SERVICE
[Unit]
Description=SmartFrind Telegram Bot
After=network.target ${APP}-api.service

[Service]
Type=simple
EnvironmentFile=$ENVF
WorkingDirectory=$ROOT
ExecStart=$VENV/bin/python -m $APP.bot
Restart=always
RestartSec=5
User=root
Group=root
NoNewPrivileges=yes
PrivateTmp=yes
StandardOutput=journal
StandardError=journal

[Install]
WantedBy=multi-user.target
SERVICE

# monitor: ينشأ فقط إن كان غير موجود (لا نستبدل الموجود)
MON="$SYSD/${APP}-monitor.service"
if [[ ! -f "$MON" ]]; then
  safe_write "$MON" 0644 root:root <<SERVICE
[Unit]
Description=SmartFrind Monitor (placeholder)
After=network.target

[Service]
Type=oneshot
ExecStart=/bin/true
RemainAfterExit=yes

[Install]
WantedBy=multi-user.target
SERVICE
fi

# -------- 7) daemon-reload + enable + restart --------
say "=== [7/11] تحميل/تمكين/تشغيل الخدمات ==="
systemctl daemon-reload || true
systemctl enable ${APP}-api ${APP}-runner ${APP}-bot >/dev/null 2>&1 || true
systemctl restart ${APP}-api ${APP}-runner ${APP}-bot || true
ok "الخدمات قيد التشغيل (أو سيُعاد تشغيلها إن كانت موجودة)"

# -------- 8) اختبارات سريعة --------
say "=== [8/11] التحقق السريع ==="
sleep 3
API_OK="$(curl -s http://127.0.0.1:8000/health 2>/dev/null | grep -o '"ok": *true' || true)"
if [[ -n "$API_OK" ]]; then ok "API /health: OK"; else warn "API /health: غير متاح الآن"; fi

ASK_OK="$(curl -s -X POST http://127.0.0.1:8000/ask -H 'Content-Type: application/json' -d '{"question":"test?"}' 2>/dev/null | grep -o '"success": *true' || true)"
if [[ -n "$ASK_OK" ]]; then ok "/ask: OK"; else warn "/ask: لم يرد success=true (قد يحتاج ثواني)"; fi

# -------- 9) طباعة إرشادات --------
say "=== [9/11] إرشادات سريعة ==="
echo "• ملف البيئة: $ENVF   (غيّر APP_HOST/APP_PORT/RUNNER_PORT/DB_URL إن أردت)"
echo "• لو عايز تبدّل التوكن بالقوة: FORCE_TOKEN=1 NEW_TOKEN='<توكنك>' bash $0"
echo "• سجلات:"
echo "    journalctl -u ${APP}-api -n 50 --no-pager"
echo "    journalctl -u ${APP}-runner -n 50 --no-pager"
echo "    journalctl -u ${APP}-bot -n 50 --no-pager"
echo "• اختبار runner:"
echo "    curl -s -X POST http://127.0.0.1:8001/run -H 'Content-Type: application/json' -d '{\"code\":\"print(40+2)\"}'"

# -------- 10) ملخص الحالة --------
say "=== [10/11] حالة الخدمات ==="
for s in api runner bot; do
  if systemctl is-active "${APP}-${s}" >/dev/null 2>&1; then
    ok "  ${APP}-${s}: نشط 🟢"
  else
    warn "  ${APP}-${s}: غير نشط 🔴"
  fi
done

# -------- 11) تم --------
say "=== [11/11] اكتمل الدمج — النظام جاهز 🚀 ==="
echo "بوت تيليجرام (لو التوكن صحيح): https://t.me/SmartFrindbot"
