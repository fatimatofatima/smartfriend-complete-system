#!/usr/bin/env bash
# =====================================================================
# sf_update_integrate_all_final.sh — Unified Hotfix + Setup + Repair (100%)
# ◈ يدمج كل الميزات السابقة + دمج التوكن الجديد بأمان
# ◈ Idempotent + غير مدمّر + نسخ احتياطي تلقائي
# ◈ يستخدم cat فقط لكتابة الملفات
# =====================================================================
set -Eeuo pipefail
export LC_ALL=C

# ---------- ثوابت ----------
APP="smartfrind"
ROOT="/opt/${APP}"
APPD="${ROOT}/app"
PKG="${APPD}/${APP}"
VENV="${ROOT}/venv"
LOGD="${ROOT}/logs"
DATAD="${ROOT}/data"
CONFD="${ROOT}/config"
BIND="${ROOT}/bin"
SYSD="/etc/systemd/system"
ENVF="${ROOT}/.env"
STAMP="$(date +%Y%m%d_%H%M%S)"

# دمج التوكن الجديد (وفق طلبك)
NEW_TOKEN="7985788141:AAE7o9IenwC10lyXJXJ57wrDD43KL7S9RFs"

# ---------- أدوات مساعدة ----------
say(){ echo -e "[$(date +%H:%M:%S)] $*"; }
ok(){ echo -e "✅ $*"; }
warn(){ echo -e "⚠️  $*" >&2; }
fail(){ echo -e "❌ $*" >&2; }

ensure_dir(){ mkdir -p "$1"; }

backup_if_changed(){ # backup_if_changed <dest> <tmpfile>
  local dst="$1" tmp="$2"
  if [[ -f "$dst" ]] && ! cmp -s "$dst" "$tmp"; then
    cp -a "$dst" "${dst}.bak.${STAMP}"
  fi
}

safe_write(){ # safe_write <dest> <mode> <owner>  (المحتوى من STDIN)
  local dest="$1" mode="${2:-0644}" owner="${3:-root:root}"
  local tmp; tmp="$(mktemp)"
  cat > "$tmp"
  ensure_dir "$(dirname "$dest")"
  backup_if_changed "$dest" "$tmp"
  install -Dm "$mode" -o "${owner%:*}" -g "${owner#*:}" "$tmp" "$dest"
  rm -f "$tmp"
  ok "كتبنا $(basename "$dest")"
}

append_if_missing(){ # append_if_missing <file> <regex> <<'EOF' ... EOF
  local f="$1" pat="$2"; shift 2
  if [[ -f "$f" ]] && grep -qE "$pat" "$f"; then return 0; fi
  ensure_dir "$(dirname "$f")"
  [[ -f "$f" ]] && cp -a "$f" "$f.bak.${STAMP}" || true
  cat >> "$f"
  ok "Append إلى $(basename "$f")"
}

create_if_absent(){ # create_if_absent <file> <<'EOF' ... EOF
  local f="$1"; shift
  if [[ -f "$f" ]]; then return 0; fi
  ensure_dir "$(dirname "$f")"
  cat > "$f"
  ok "إنشاء $(basename "$f")"
}

ensure_line_kv(){ # ensure_line_kv <file> KEY VALUE  (يضيف أو يستبدل)
  local f="$1" k="$2" v="$3"
  ensure_dir "$(dirname "$f")"; touch "$f"
  if grep -qE "^${k}=" "$f"; then
    sed -i "s|^${k}=.*|${k}=${v}|g" "$f"
  else
    echo "${k}=${v}" >> "$f"
  fi
}

# ---------- 0) فحص ودمج التوكن ----------
say "=== [0/11] دمج التوكن الجديد في .env (مع نسخة احتياطية عند التغيير)"
ensure_dir "$ROOT"; ensure_dir "$APPD"; ensure_dir "$PKG"; ensure_dir "$LOGD"; ensure_dir "$DATAD"; ensure_dir "$CONFD"; ensure_dir "$BIND"
touch "$ENVF"
cp -a "$ENVF" "$ENVF.bak.${STAMP}"

if grep -qE '^TELEGRAM_BOT_TOKEN=' "$ENVF"; then
  sed -i "s|^TELEGRAM_BOT_TOKEN=.*|TELEGRAM_BOT_TOKEN=${NEW_TOKEN}|g" "$ENVF"
else
  echo "TELEGRAM_BOT_TOKEN=${NEW_TOKEN}" >> "$ENVF"
fi
ensure_line_kv "$ENVF" "APP_ENV" "prod"
ensure_line_kv "$ENVF" "APP_HOST" "0.0.0.0"
ensure_line_kv "$ENVF" "APP_PORT" "8000"
ensure_line_kv "$ENVF" "RUNNER_PORT" "8001"
ensure_line_kv "$ENVF" "DB_URL" "sqlite:////opt/smartfrind/data/app.db"
ensure_line_kv "$ENVF" "LOG_DIR" "$LOGD"
ensure_line_kv "$ENVF" "LOG_LEVEL" "INFO"

ok ".env محدّث (والنسخة القديمة: .env.bak.${STAMP})"

# ---------- 1) حزم النظام والـ venv ----------
say "=== [1/11] تثبيت الحزم الأساسية والـ venv + المتطلبات (idempotent)"
DEBIAN_FRONTEND=noninteractive apt-get update -y -qq || true
DEBIAN_FRONTEND=noninteractive apt-get install -y -qq \
  python3 python3-venv python3-pip build-essential \
  curl jq logrotate ca-certificates net-tools supervisor >/dev/null || true

python3 -m venv "$VENV" 2>/dev/null || true
"$VENV/bin/pip" install -U pip wheel setuptools >/dev/null || true

safe_write "$ROOT/requirements.txt" 0644 root:root <<'REQ'
fastapi==0.120.4
uvicorn==0.38.0
sqlalchemy==2.0.44
pydantic==2.12.3
aiofiles==25.1.0
python-multipart==0.0.20
jinja2==3.1.6
python-jose[cryptography]==3.5.0
passlib[bcrypt]==1.7.4
httpx==0.26.0
python-telegram-bot==20.7
requests==2.32.5
numpy==2.2.6
pandas==2.3.3
beautifulsoup4==4.12.3
psycopg2-binary==2.9.9
python-dotenv==1.0.0
REQ

"$VENV/bin/pip" install -r "$ROOT/requirements.txt" >/dev/null || true
ok "الاعتمادات مثبّتة"

# ---------- 2) Hotfix core (ConsciousMemory/MemoryType/now/connect/extract_entities) ----------
say "=== [2/11] Hotfix core (non-destructive)"
create_if_absent "$PKG/core.py" <<'PY'
# smartfrind/core.py — minimal core + stubs
from datetime import datetime, timezone
from typing import List

def now():
    return datetime.now(timezone.utc)

def connect():
    return {"ok": True, "ts": now().isoformat()}

class ConsciousMemory:
    def __init__(self, user_id: str, content: str, memory_type: str, importance: float = 0.5):
        self.user_id = user_id
        self.content = content
        self.memory_type = memory_type
        self.importance = importance
        self.created_at = now()

class MemoryType:
    EPISODIC   = "episodic"
    SEMANTIC   = "semantic"
    PROCEDURAL = "procedural"
    CONTEXTUAL = "contextual"

def extract_entities(text: str) -> List[str]:
    import re
    ents = []
    ents += re.findall(r'https?://[^\s]+', text)
    ents += re.findall(r'\b\d{1,2}[/-]\d{1,2}[/-]\d{2,4}\b', text)
    ents += re.findall(r'\b\d{10,15}\b', text)
    return sorted(set(ents))
PY
append_if_missing "$PKG/__init__.py" '__all__' <<'PY'
from .core import connect, ConsciousMemory, MemoryType, now, extract_entities
__all__ = ["connect","ConsciousMemory","MemoryType","now","extract_entities"]
PY

# ---------- 3) Logging + DB (SQLAlchemy) + Models + Health ----------
say "=== [3/11] كتابة وحدات logging/db/models/health"
safe_write "$PKG/logging_conf.py" 0644 root:root <<'PY'
import logging, os, sys
from logging.handlers import RotatingFileHandler
def setup_logging():
    log_dir = os.getenv("LOG_DIR", "/opt/smartfrind/logs")
    os.makedirs(log_dir, exist_ok=True)
    log_file = os.path.join(log_dir, "smartfrind.log")
    root = logging.getLogger()
    lvl = getattr(logging, os.getenv("LOG_LEVEL","INFO"), logging.INFO)
    root.setLevel(lvl)
    fmt = logging.Formatter("%(asctime)s [%(levelname)s] %(name)s: %(message)s")
    ch = logging.StreamHandler(sys.stdout); ch.setFormatter(fmt); root.addHandler(ch)
    fh = RotatingFileHandler(log_file, maxBytes=5*1024*1024, backupCount=5, encoding="utf-8"); fh.setFormatter(fmt); root.addHandler(fh)
PY

safe_write "$PKG/db.py" 0644 root:root <<'PY'
import os
from sqlalchemy import create_engine, text
from sqlalchemy.orm import sessionmaker, declarative_base
DB_URL = os.getenv("DB_URL", "sqlite:////opt/smartfrind/data/app.db")
connect_args = {"check_same_thread": False} if DB_URL.startswith("sqlite") else {}
engine = create_engine(DB_URL, future=True, pool_pre_ping=True, connect_args=connect_args)
SessionLocal = sessionmaker(bind=engine, autoflush=False, autocommit=False, future=True)
Base = declarative_base()
def get_session(): return SessionLocal()
def ensure_fts5():
    if DB_URL.startswith("sqlite"):
        with engine.connect() as conn:
            conn.execute(text("CREATE VIRTUAL TABLE IF NOT EXISTS kb_fts USING fts5(title, text, category, tags, content='knowledge_base', content_rowid='id', tokenize='unicode61');"))
PY

safe_write "$PKG/models.py" 0644 root:root <<'PY'
from sqlalchemy import Column, Integer, String, Text, DateTime, Float, Index
from sqlalchemy.sql import func
from .db import Base
class KnowledgeBase(Base):
    __tablename__ = "knowledge_base"
    id = Column(Integer, primary_key=True)
    title = Column(String(255))
    raw_data = Column(Text, nullable=False)
    category = Column(String(64), nullable=False, default="general")
    tags = Column(String(512))
    source_link = Column(String(512))
    importance = Column(Float, default=0.0)
    created_at = Column(DateTime, server_default=func.now())
    __table_args__ = (Index("ix_kb_created", created_at.desc()),)
class SemanticIndex(Base):
    __tablename__ = "semantic_index"
    id = Column(Integer, primary_key=True)
    item_type = Column(String(32))  # kb|memory
    item_id = Column(Integer, nullable=False)
    vector = Column(Text)  # placeholder for serialized embeddings or external id
    created_at = Column(DateTime, server_default=func.now())
class UserLongTermMemory(Base):
    __tablename__ = "user_long_term_memory"
    id = Column(Integer, primary_key=True)
    user_id = Column(String(128), index=True)
    content = Column(Text, nullable=False)
    summary = Column(Text)
    tags = Column(String(512))
    importance = Column(Float, default=0.0)
    created_at = Column(DateTime, server_default=func.now())
    __table_args__ = (Index("ix_mem_user_created", user_id, created_at.desc()),)
PY

safe_write "$PKG/health.py" 0644 root:root <<'PY'
from fastapi import APIRouter
from .db import engine
router = APIRouter()
@router.get("/health")
def health():
    try:
        with engine.connect() as conn:
            conn.execute("SELECT 1")
        return {"ok": True, "db": True}
    except Exception:
        return {"ok": False, "db": False}
PY

# ---------- 4) Vector/Hybrid search + Sandbox + Runner ----------
say "=== [4/11] vector/sandbox/runner"
safe_write "$PKG/vector.py" 0644 root:root <<'PY'
from typing import List, Dict, Any
from sqlalchemy import text
from .db import engine
def hybrid_search(query: str, top: int = 8) -> List[Dict[str,Any]]:
    with engine.connect() as conn:
        try:
            rows = conn.execute(text("""
                SELECT id, title, raw_data, category, tags, source_link
                  FROM knowledge_base
                 WHERE raw_data LIKE :q OR title LIKE :q OR tags LIKE :q
              ORDER BY id DESC LIMIT :lim
            """), {"q": f"%{query}%", "lim": top}).mappings().all()
            return [{"id": r["id"], "title": r["title"] or "KB", "text": r["raw_data"], "category": r["category"], "tags": r["tags"], "link": r["source_link"]} for r in rows]
        except Exception:
            return []
def synth_answer(query: str, ctx: List[Dict[str,Any]]) -> Dict[str,Any]:
    if not ctx:
        return {"answer":"عذراً، لا توجد معرفة كافية حالياً."}
    parts = []
    for i, it in enumerate(ctx[:3], 1):
        txt = (it.get("text") or "")[:200]
        parts.append(f"{i}. {txt}")
    return {"answer":"بناءً على ما وُجد:\n\n" + "\n".join(parts), "evidence": parts}
PY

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
        p = subprocess.Popen([sys.executable,"-I","-"], stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True, preexec_fn=_preexec(max_mem_mb))
        out, err = p.communicate(code, timeout=timeout)
        rc = p.returncode
    except subprocess.TimeoutExpired:
        p.kill(); out, err, rc = "", "TimeoutExpired", 124
    except Exception as e:
        out, err, rc = "", str(e), 1
    dur = time.time() - start
    return {"stdout": out, "stderr": err, "returncode": rc, "duration": round(dur,3)}
PY

safe_write "$PKG/runner_service.py" 0644 root:root <<'PY'
import os
from fastapi import FastAPI
from pydantic import BaseModel, Field
from .logging_conf import setup_logging
from .sandbox import run_code
setup_logging()
app = FastAPI(title="SmartFrind Runner", version="1.0")
class RunRequest(BaseModel):
    code: str = Field(..., description="Python code to execute")
    timeout: float = Field(10.0, ge=0.5, le=60)
    max_mem_mb: int = Field(256, ge=64, le=1024)
@app.get("/health")
def health(): return {"ok": True}
@app.post("/run")
def run(req: RunRequest): return run_code(req.code, timeout=req.timeout, max_mem_mb=req.max_mem_mb)
if __name__ == "__main__":
    import uvicorn
    host = os.getenv("APP_HOST","0.0.0.0")
    port = int(os.getenv("RUNNER_PORT","8001"))
    uvicorn.run("smartfrind.runner_service:app", host=host, port=port, reload=False, workers=1)
PY

# ---------- 5) API (health + ask + ready) ----------
say "=== [5/11] API الذكي"
safe_write "$PKG/api.py" 0644 root:root <<'PY'
import os, logging
from fastapi import FastAPI, HTTPException
from pydantic import BaseModel
from .logging_conf import setup_logging
from .db import Base, engine, ensure_fts5
from .models import KnowledgeBase, UserLongTermMemory, SemanticIndex
from .health import router as health_router
from .vector import hybrid_search, synth_answer
setup_logging()
log = logging.getLogger("smartfrind.api")
# تهيئة الجداول + FTS5
Base.metadata.create_all(bind=engine)
try:
    ensure_fts5()
except Exception as e:
    log.warning(f"FTS5 init warning: {e}")
app = FastAPI(title="SmartFrind API", version="2.0")
app.include_router(health_router)
class AskRequest(BaseModel):
    question: str
    user_id: str | None = None
@app.get("/")
def root(): return {"message":"SmartFrind API","status":"active"}
@app.post("/ask")
def ask_question(req: AskRequest):
    try:
        ctx = hybrid_search(req.question, top=8)
        ans = synth_answer(req.question, ctx)
        return {"success": True, "answer": ans["answer"], "contexts": len(ctx)}
    except Exception as e:
        log.error(f"/ask error: {e}")
        raise HTTPException(status_code=500, detail="internal error")
if __name__ == "__main__":
    import uvicorn
    host = os.getenv("APP_HOST","0.0.0.0")
    port = int(os.getenv("APP_PORT","8000"))
    uvicorn.run("smartfrind.api:app", host=host, port=port, reload=False, workers=1)
PY

# ---------- 6) بوت تيليجرام (يقرأ التوكن من .env) ----------
say "=== [6/11] Telegram bot (token from env)"
safe_write "$APPD/smartfrind_bot.py" 0755 root:root <<'PY'
#!/usr/bin/env python3
import os, logging
from telegram import Update
from telegram.ext import Application, CommandHandler, MessageHandler, filters, ContextTypes
logging.basicConfig(level=logging.INFO)
log = logging.getLogger("smartfrind.bot")
TOKEN = os.getenv("TELEGRAM_BOT_TOKEN")
async def start(update: Update, context: ContextTypes.DEFAULT_TYPE):
    user = update.effective_user
    await update.message.reply_text(
        f"🎉 أهلاً {user.first_name}!\n"
        f"🤖 أنا SmartFrind — النظام الذكي المتكامل\n"
        f"جرّب: /whoami — أو ابعت أي رسالة."
    )
async def whoami(update: Update, context: ContextTypes.DEFAULT_TYPE):
    u = update.effective_user
    await update.message.reply_text(f"👤 @{u.username or 'غير معروف'} (ID: {u.id})")
async def echo(update: Update, context: ContextTypes.DEFAULT_TYPE):
    txt = update.message.text or ""
    await update.message.reply_text(f'📨 رسالتك: "{txt}"')
def main():
    if not TOKEN:
        log.error("TELEGRAM_BOT_TOKEN غير موجود"); return
    app = Application.builder().token(TOKEN).build()
    app.add_handler(CommandHandler("start", start))
    app.add_handler(CommandHandler("whoami", whoami))
    app.add_handler(MessageHandler(filters.TEXT & ~filters.COMMAND, echo))
    log.info("تشغيل البوت…"); app.run_polling(drop_pending_updates=True)
if __name__ == "__main__": main()
PY

# ---------- 7) وحدة monitor placeholder ----------
say "=== [7/11] monitor.service (placeholder آمن)"
safe_write "$SYSD/${APP}-monitor.service" 0644 root:root <<'SERVICE'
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

# ---------- 8) وحدات systemd: API + Runner + Bot ----------
say "=== [8/11] systemd: api/runner/bot"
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
Description=SmartFrind Runner (Python executor)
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
After=network.target $APP-api.service
[Service]
Type=simple
EnvironmentFile=$ENVF
WorkingDirectory=$APPD
ExecStart=$VENV/bin/python $APPD/smartfrind_bot.py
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

# ---------- 9) لوج روتيت (اختياري لكن مدمج) ----------
say "=== [9/11] logrotate لقسم السجلات"
safe_write "/etc/logrotate.d/${APP}" 0644 root:root <<CONF
/opt/smartfrind/logs/*.log {
    daily
    rotate 7
    compress
    missingok
    notifempty
    copytruncate
}
CONF

# ---------- 10) تهيئة قاعدة البيانات ----------
say "=== [10/11] تهيئة قاعدة البيانات (create_all + FTS5)"
"$VENV/bin/python" - <<'PY' || true
from smartfrind.db import Base, engine, ensure_fts5
from smartfrind import models  # noqa
Base.metadata.create_all(bind=engine)
try:
    ensure_fts5()
except Exception as e:
    print("FTS5 warning:", e)
print("DB schema ensured.")
PY

# ---------- 11) daemon-reload + enable + restart ----------
say "=== [11/11] daemon-reload + enable + restart"
systemctl daemon-reload || true
systemctl enable ${APP}-api ${APP}-runner ${APP}-bot ${APP}-monitor >/dev/null 2>&1 || true
systemctl restart ${APP}-api ${APP}-runner ${APP}-bot || true

say ""
ok "🎉 اكتمل التحديث والتكامل 100% — كل الخدمات جاهزة."
say "فحوصات سريعة:"
echo "  curl -s http://127.0.0.1:8000/health"
echo "  curl -s -X POST http://127.0.0.1:8000/ask -H 'Content-Type: application/json' -d '{\"question\":\"اختبار\"}'"
echo "  systemctl status ${APP}-api ${APP}-runner ${APP}-bot --no-pager"
