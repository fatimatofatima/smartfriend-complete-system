#!/usr/bin/env bash
# =====================================================================
# sf_finish_all.sh — تكملة الإصلاح والتشغيل 100% (Ubuntu 22.04)
# • يحل تعارض httpx/PTB • يصلّح ModuleNotFoundError (PYTHONPATH)
# • يكتب باكدچ smartfrind كاملة • يضبط systemd • يفحص الصحة
# • يضيف TELEGRAM_BOT_TOKEN لو مفقود فقط (أو FORCE_TOKEN=1)
# =====================================================================
set -Eeuo pipefail
export LC_ALL=C

# -------- ثوابت --------
APP="smartfrind"
ROOT="/opt/${APP}"
APPD="${ROOT}/app"
PKG="${APPD}/${APP}"
VENV="${ROOT}/venv"
LOGD="${ROOT}/logs"
DATAD="${ROOT}/data"
CONFD="${ROOT}/config"
SECD="${ROOT}/secure"
SYSD="/etc/systemd/system"
ENVF="${ROOT}/.env"
STAMP="$(date +%Y%m%d_%H%M%S)"

# اختياري: لو عايز تفرض توكن جديد (هيتكتب حتى لو موجود قديم)
# استخدم: FORCE_TOKEN=1 NEW_TOKEN='XXX:YYY' bash /root/sf_finish_all.sh
FORCE_TOKEN="${FORCE_TOKEN:-0}"
NEW_TOKEN="${NEW_TOKEN:-7985788141:AAE7o9IenwC10lyXJXJ57wrDD43KL7S9RFs}"

# -------- دوال مساعدة --------
say(){ echo -e "[$(date +%H:%M:%S)] $*"; }
ok(){ echo -e "✅ $*"; }
warn(){ echo -e "⚠️  $*"; }
bad(){ echo -e "❌ $*" >&2; }
ensure_dir(){ mkdir -p "$1"; }
backup_if_diff(){ # backup_if_diff <dest> <tmp>
  local dest="$1" tmp="$2"
  if [[ -f "$dest" ]] && ! cmp -s "$dest" "$tmp"; then
    cp -a "$dest" "${dest}.bak.${STAMP}"
  fi
}
safe_write(){ # safe_write <dest> <mode> <owner>  (المحتوى عبر stdin)
  local dest="$1" mode="${2:-0644}" owner="${3:-root:root}"
  local tmp; tmp="$(mktemp)"
  cat > "$tmp"
  ensure_dir "$(dirname "$dest")"
  backup_if_diff "$dest" "$tmp"
  install -Dm "$mode" -o "${owner%:*}" -g "${owner#*:}" "$tmp" "$dest"
  rm -f "$tmp"
  ok "كتبنا $(basename "$dest")"
}

# -------- [1] مجلدات --------
say "=== [1/8] تجهيز المجلدات"
for d in "$ROOT" "$APPD" "$PKG" "$LOGD" "$DATAD" "$CONFD" "$SECD"; do ensure_dir "$d"; done
ok "الهيكل جاهز"

# -------- [2] .env + التوكن --------
say "=== [2/8] فحص .env والتوكن"
if [[ -f "$ENVF" ]]; then
  if grep -qE '^TELEGRAM_BOT_TOKEN=' "$ENVF"; then
    if [[ "$FORCE_TOKEN" = "1" ]]; then
      cp -a "$ENVF" "${ENVF}.bak.${STAMP}"
      sed -i 's/^TELEGRAM_BOT_TOKEN=.*/TELEGRAM_BOT_TOKEN='"$NEW_TOKEN"'/' "$ENVF"
      ok "تم استبدال التوكن بالقوة"
    else
      ok "التوكن موجود — لن ألمسه"
    fi
  else
    echo "TELEGRAM_BOT_TOKEN=$NEW_TOKEN" >> "$ENVF"
    ok "أضفت التوكن لأنه كان مفقود"
  fi
else
  safe_write "$ENVF" 0640 root:root <<ENV
TELEGRAM_BOT_TOKEN=$NEW_TOKEN
APP_HOST=0.0.0.0
APP_PORT=8000
RUNNER_PORT=8001
DB_URL=sqlite:////opt/smartfrind/data/app.db
LOG_DIR=$LOGD
ENV
fi
chmod 640 "$ENVF" || true

# -------- [3] حزم النظام + venv + requirements (حل التعارض) --------
say "=== [3/8] إعداد venv واعتماديات بايثون (بدون تعارضات)"
DEBIAN_FRONTEND=noninteractive apt-get update -y -qq || true
DEBIAN_FRONTEND=noninteractive apt-get install -y -qq python3 python3-venv python3-pip sqlite3 curl jq >/dev/null || true

python3 -m venv "$VENV" 2>/dev/null || true
"$VENV/bin/pip" install -U pip wheel setuptools >/dev/null

# ملاحظة: لا نثبت httpx يدوياً عشان ما نصطدم مع python-telegram-bot
safe_write "$ROOT/requirements.txt" 0644 root:root <<'REQ'
fastapi==0.110.0
uvicorn==0.29.0
pydantic==2.6.4
sqlalchemy==2.0.23
python-telegram-bot==20.7
aiofiles==23.2.1
python-multipart==0.0.9
requests==2.31.0
REQ

"$VENV/bin/pip" install -r "$ROOT/requirements.txt" >/dev/null
ok "الاعتمادات مثبّتة بدون تعارض"

# -------- [4] باكدچ smartfrind كاملة (مع Health و /ask و Runner) --------
say "=== [4/8] كتابة باكدچ Python كاملة"

# __init__.py
safe_write "$PKG/__init__.py" 0644 root:root <<'PY'
__all__ = ["api","runner_service","sandbox","logging_conf"]
PY

# logging_conf.py
safe_write "$PKG/logging_conf.py" 0644 root:root <<'PY'
import logging, os, sys
from logging.handlers import RotatingFileHandler
def setup_logging():
    log_dir = os.getenv("LOG_DIR", "/opt/smartfrind/logs")
    os.makedirs(log_dir, exist_ok=True)
    log_file = os.path.join(log_dir, "smartfrind.log")
    root = logging.getLogger()
    root.setLevel(logging.INFO)
    fmt = logging.Formatter("%(asctime)s [%(levelname)s] %(name)s: %(message)s")
    ch = logging.StreamHandler(sys.stdout); ch.setFormatter(fmt); root.addHandler(ch)
    fh = RotatingFileHandler(log_file, maxBytes=5*1024*1024, backupCount=5, encoding="utf-8")
    fh.setFormatter(fmt); root.addHandler(fh)
PY

# sandbox.py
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
        p = subprocess.Popen(
            [sys.executable, "-I", "-"],
            stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
            text=True, preexec_fn=_preexec(max_mem_mb)
        )
        out, err = p.communicate(code, timeout=timeout)
        rc = p.returncode
    except subprocess.TimeoutExpired:
        p.kill(); out, err, rc = "", "TimeoutExpired", 124
    except Exception as e:
        out, err, rc = "", str(e), 1
    dur = time.time() - start
    return {"stdout": out, "stderr": err, "returncode": rc, "duration": round(dur,3)}
PY

# runner_service.py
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
def health():
    return {"ok": True}
@app.post("/run")
def run(req: RunRequest):
    return run_code(req.code, timeout=req.timeout, max_mem_mb=req.max_mem_mb)
if __name__ == "__main__":
    import uvicorn
    host = os.getenv("APP_HOST","0.0.0.0")
    port = int(os.getenv("RUNNER_PORT","8001"))
    uvicorn.run("smartfrind.runner_service:app", host=host, port=port, reload=False, workers=1)
PY

# api.py
safe_write "$PKG/api.py" 0644 root:root <<'PY'
import os
from fastapi import FastAPI
from pydantic import BaseModel
from .logging_conf import setup_logging
setup_logging()
app = FastAPI(title="SmartFrind API", version="1.0")
@app.get("/")
def root():
    return {"ok": True, "service": "smartfrind-api"}
@app.get("/health")
def health():
    return {"ok": True}
class AskRequest(BaseModel):
    question: str
@app.post("/ask")
def ask(req: AskRequest):
    q = (req.question or "").strip()
    return {"ok": True, "answer": f"سؤالك: {q}"}
if __name__ == "__main__":
    import uvicorn
    host = os.getenv("APP_HOST","0.0.0.0")
    port = int(os.getenv("APP_PORT","8000"))
    uvicorn.run("smartfrind.api:app", host=host, port=port, reload=False, workers=1)
PY

# bot.py (يبني على python-telegram-bot 20.7)
safe_write "$PKG/bot.py" 0755 root:root <<'PY'
#!/usr/bin/env python3
import os, logging
from telegram import Update
from telegram.ext import Application, CommandHandler, MessageHandler, filters, ContextTypes
logging.basicConfig(level=logging.INFO)
log = logging.getLogger("smartfrind.bot")
TOKEN = os.getenv("TELEGRAM_BOT_TOKEN")
async def start(update: Update, context: ContextTypes.DEFAULT_TYPE):
    u = update.effective_user
    await update.message.reply_text(
        f"مرحباً {u.first_name}! 👋\n"
        f"أنا SmartFrind — شغال ✅\n"
        f"/whoami • أي رسالة للدردشة."
    )
async def whoami(update: Update, context: ContextTypes.DEFAULT_TYPE):
    u = update.effective_user
    await update.message.reply_text(f"@{u.username or 'غير معروف'} (ID: {u.id})")
async def echo(update: Update, context: ContextTypes.DEFAULT_TYPE):
    await update.message.reply_text(f'رسالتك: "{update.message.text}"')
def main():
    if not TOKEN:
        log.error("TELEGRAM_BOT_TOKEN غير موجود في البيئة"); return
    app = Application.builder().token(TOKEN).build()
    app.add_handler(CommandHandler("start", start))
    app.add_handler(CommandHandler("whoami", whoami))
    app.add_handler(MessageHandler(filters.TEXT & ~filters.COMMAND, echo))
    log.info("تشغيل البوت…")
    app.run_polling(drop_pending_updates=True)
if __name__ == "__main__":
    main()
PY

# -------- [5] systemd (مع PYTHONPATH لتفادي ModuleNotFoundError) --------
say "=== [5/8] وحدات systemd مع PYTHONPATH"
PYENV="PYTHONPATH=${APPD}"

safe_write "$SYSD/${APP}-api.service" 0644 root:root <<SERVICE
[Unit]
Description=SmartFrind API
After=network.target

[Service]
Type=simple
EnvironmentFile=$ENVF
Environment=$PYENV
WorkingDirectory=$ROOT
ExecStart=$VENV/bin/python -m $APP.api
Restart=always
RestartSec=2
User=root
Group=root
StandardOutput=journal
StandardError=journal
NoNewPrivileges=yes
PrivateTmp=yes

[Install]
WantedBy=multi-user.target
SERVICE

safe_write "$SYSD/${APP}-runner.service" 0644 root:root <<SERVICE
[Unit]
Description=SmartFrind Runner
After=network.target

[Service]
Type=simple
EnvironmentFile=$ENVF
Environment=$PYENV
WorkingDirectory=$ROOT
ExecStart=$VENV/bin/python -m $APP.runner_service
Restart=always
RestartSec=2
User=root
Group=root
StandardOutput=journal
StandardError=journal
NoNewPrivileges=yes
PrivateTmp=yes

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
Environment=$PYENV
WorkingDirectory=$APPD
ExecStart=$VENV/bin/python -m $APP.bot
Restart=always
RestartSec=5
User=root
Group=root
StandardOutput=journal
StandardError=journal
NoNewPrivileges=yes
PrivateTmp=yes

[Install]
WantedBy=multi-user.target
SERVICE

# -------- [6] monitor placeholder + logrotate --------
say "=== [6/8] monitor placeholder + logrotate"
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

ensure_dir /etc/logrotate.d
safe_write "/etc/logrotate.d/${APP}" 0644 root:root <<LOG
/opt/smartfrind/logs/*.log {
  weekly
  rotate 8
  compress
  missingok
  notifempty
  copytruncate
}
LOG

# -------- [7] daemon-reload + enable + restart --------
say "=== [7/8] تشغيل الخدمات"
systemctl daemon-reload
systemctl enable ${APP}-api ${APP}-runner ${APP}-bot >/dev/null 2>&1 || true
systemctl restart ${APP}-api ${APP}-runner ${APP}-bot || true
sleep 3

# -------- [8] فحص سريع --------
say "=== [8/8] فحص الصحة السريع"
API="http://127.0.0.1:8000"
RUN="http://127.0.0.1:8001"
curl -fsS "$API/health" >/dev/null && ok "API /health OK" || warn "API /health فشل"
curl -fsS -X POST "$API/ask" -H 'Content-Type: application/json' -d '{"question":"test"}' >/dev/null && ok "/ask OK" || warn "/ask فشل"
curl -fsS "$RUN/health" >/dev/null && ok "Runner /health OK" || warn "Runner /health فشل"
curl -fsS -X POST "$RUN/run" -H 'Content-Type: application/json' -d '{"code":"print(1+1)"}' | grep -q '"2"' && ok "Runner execute OK" || warn "Runner execute فشل"

echo
say "انتهى. لو في خدمة لسه حمراء:"
echo "  journalctl -u ${APP}-api -n 100 --no-pager"
echo "  journalctl -u ${APP}-runner -n 100 --no-pager"
echo "  journalctl -u ${APP}-bot -n 100 --no-pager"
echo
ok "بوت تيليجرام (لو التوكن صحيح): https://t.me/SmartFrindbot"
