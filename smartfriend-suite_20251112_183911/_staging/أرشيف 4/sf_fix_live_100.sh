#!/usr/bin/env bash
# sf_fix_live_100.sh — Finalizer: token rotate + package ensure + PYTHONPATH + health
set -Eeuo pipefail
export LC_ALL=C

APP="smartfrind"
ROOT="/opt/${APP}"
APPD="${ROOT}/app"
PKG="${APPD}/${APP}"
VENV="${ROOT}/venv"
LOGD="${ROOT}/logs"
DATAD="${ROOT}/data"
SYSD="/etc/systemd/system"
ENVF="${ROOT}/.env"
STAMP="$(date +%Y%m%d_%H%M%S)"

# ▼ غيّر NEW_TOKEN لو عندك توكن أحدث من BotFather
NEW_TOKEN="${NEW_TOKEN:-7985788141:AAE7o9IenwC10lyXJXJ57wrDD43KL7S9RFs}"

say(){ echo -e "[$(date +%H:%M:%S)] $*"; }
ok(){ echo -e "✅ $*"; }
warn(){ echo -e "⚠️  $*" >&2; }
bad(){ echo -e "❌ $*" >&2; }
ensure_dir(){ mkdir -p "$1"; }
safe_write(){ # safe_write <dest> <mode> (content via stdin)
  local dest="$1" mode="${2:-0644}" tmp; tmp="$(mktemp)"
  cat > "$tmp"
  ensure_dir "$(dirname "$dest")"
  [[ -f "$dest" ]] && ! cmp -s "$dest" "$tmp" && cp -a "$dest" "${dest}.bak.${STAMP}" || true
  install -Dm "$mode" "$tmp" "$dest"; rm -f "$tmp"
}

say "=== [1/6] تأمين الهيكل والـ venv"
for d in "$ROOT" "$APPD" "$PKG" "$LOGD" "$DATAD"; do ensure_dir "$d"; done
command -v python3 >/dev/null || (apt-get update -y && apt-get install -y python3 python3-venv python3-pip -y)
python3 -m venv "$VENV" 2>/dev/null || true
"$VENV/bin/pip" install -U pip wheel setuptools >/dev/null

say "=== [2/6] تدوير التوكن وكتابته في .env (إجباري لحماية التسريب)"
if [[ -f "$ENVF" ]]; then
  cp -a "$ENVF" "${ENVF}.bak.${STAMP}"
  # احذف أي سطر قديم، ثم اكتب الجديد
  grep -v '^TELEGRAM_BOT_TOKEN=' "$ENVF" > "${ENVF}.tmp" || true
  echo "TELEGRAM_BOT_TOKEN=${NEW_TOKEN}" >> "${ENVF}.tmp"
  # حافظ على باقي المفاتيح أو أضف الافتراضي
  grep -q '^APP_HOST=' "${ENVF}.tmp" || echo "APP_HOST=0.0.0.0" >> "${ENVF}.tmp"
  grep -q '^APP_PORT=' "${ENVF}.tmp" || echo "APP_PORT=8000"     >> "${ENVF}.tmp"
  grep -q '^RUNNER_PORT=' "${ENVF}.tmp" || echo "RUNNER_PORT=8001" >> "${ENVF}.tmp"
  grep -q '^DB_URL=' "${ENVF}.tmp" || echo "DB_URL=sqlite:////opt/smartfrind/data/app.db" >> "${ENVF}.tmp"
  grep -q '^LOG_DIR=' "${ENVF}.tmp" || echo "LOG_DIR=${LOGD}" >> "${ENVF}.tmp"
  mv "${ENVF}.tmp" "$ENVF"
else
  safe_write "$ENVF" 0640 <<ENV
TELEGRAM_BOT_TOKEN=${NEW_TOKEN}
APP_HOST=0.0.0.0
APP_PORT=8000
RUNNER_PORT=8001
DB_URL=sqlite:////opt/smartfrind/data/app.db
LOG_DIR=${LOGD}
ENV
fi
chmod 640 "$ENVF" || true
ok "تم تدوير وكتابة التوكن في .env"

say "=== [3/6] ضمان وجود باكدچ smartfrind (إضافة المفقود فقط)"
# __init__.py
[[ -f "$PKG/__init__.py" ]] || safe_write "$PKG/__init__.py" 0644 <<'PY'
__all__ = ["api","runner_service","sandbox","logging_conf","bot"]
PY

# logging_conf.py
[[ -f "$PKG/logging_conf.py" ]] || safe_write "$PKG/logging_conf.py" 0644 <<'PY'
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
[[ -f "$PKG/sandbox.py" ]] || safe_write "$PKG/sandbox.py" 0644 <<'PY'
import subprocess, resource, time, sys
def _preexec(max_mem_mb:int):
    def inner():
        resource.setrlimit(resource.RLIMIT_AS, (max_mem_mb*1024*1024, max_mem_mb*1024*1024))
        resource.setrlimit(resource.RLIMIT_NOFILE, (64,64))
    return inner
def run_code(code:str, timeout:float=10.0, max_mem_mb:int=256):
    start = time.time()
    try:
        p = subprocess.Popen([sys.executable, "-I", "-"], stdin=subprocess.PIPE,
                             stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True,
                             preexec_fn=_preexec(max_mem_mb))
        out, err = p.communicate(code, timeout=timeout); rc = p.returncode
    except subprocess.TimeoutExpired:
        p.kill(); out, err, rc = "", "TimeoutExpired", 124
    except Exception as e:
        out, err, rc = "", str(e), 1
    dur = time.time() - start
    return {"stdout": out, "stderr": err, "returncode": rc, "duration": round(dur,3)}
PY

# runner_service.py
[[ -f "$PKG/runner_service.py" ]] || safe_write "$PKG/runner_service.py" 0644 <<'PY'
import os
from fastapi import FastAPI
from pydantic import BaseModel, Field
from .logging_conf import setup_logging
from .sandbox import run_code
setup_logging()
app = FastAPI(title="SmartFrind Runner", version="1.0")
class RunRequest(BaseModel):
    code: str = Field(...); timeout: float = Field(10.0, ge=0.5, le=60)
    max_mem_mb: int = Field(256, ge=64, le=1024)
@app.get("/health")
def health(): return {"ok": True}
@app.post("/run")
def run(req: RunRequest): return run_code(req.code, timeout=req.timeout, max_mem_mb=req.max_mem_mb)
if __name__ == "__main__":
    import uvicorn
    uvicorn.run("smartfrind.runner_service:app", host=os.getenv("APP_HOST","0.0.0.0"),
                port=int(os.getenv("RUNNER_PORT","8001")), reload=False, workers=1)
PY

# api.py
[[ -f "$PKG/api.py" ]] || safe_write "$PKG/api.py" 0644 <<'PY'
import os
from fastapi import FastAPI
from pydantic import BaseModel
from .logging_conf import setup_logging
setup_logging()
app = FastAPI(title="SmartFrind API", version="1.0")
@app.get("/"); 
def root(): return {"ok": True, "service": "smartfrind-api"}
@app.get("/health"); 
def health(): return {"ok": True}
class AskRequest(BaseModel): question: str
@app.post("/ask")
def ask(req: AskRequest): return {"ok": True, "answer": f"سؤالك: {(req.question or '').strip()}"}
if __name__ == "__main__":
    import uvicorn
    uvicorn.run("smartfrind.api:app", host=os.getenv("APP_HOST","0.0.0.0"),
                port=int(os.getenv("APP_PORT","8000")), reload=False, workers=1)
PY

# bot.py
[[ -f "$PKG/bot.py" ]] || safe_write "$PKG/bot.py" 0755 <<'PY'
#!/usr/bin/env python3
import os, logging
from telegram import Update
from telegram.ext import Application, CommandHandler, MessageHandler, filters, ContextTypes
logging.basicConfig(level=logging.INFO)
log = logging.getLogger("smartfrind.bot")
TOKEN = os.getenv("TELEGRAM_BOT_TOKEN")
async def start(update: Update, context: ContextTypes.DEFAULT_TYPE):
    u = update.effective_user
    await update.message.reply_text(f"مرحباً {u.first_name}! 👋 أنا SmartFrind.")
async def whoami(update: Update, context: ContextTypes.DEFAULT_TYPE):
    u = update.effective_user; await update.message.reply_text(f"@{u.username or 'unknown'} (ID: {u.id})")
async def echo(update: Update, context: ContextTypes.DEFAULT_TYPE):
    await update.message.reply_text(f'رسالتك: "{update.message.text}"')
def main():
    if not TOKEN: log.error("لا يوجد TELEGRAM_BOT_TOKEN"); return
    app = Application.builder().token(TOKEN).build()
    app.add_handler(CommandHandler("start", start))
    app.add_handler(CommandHandler("whoami", whoami))
    app.add_handler(MessageHandler(filters.TEXT & ~filters.COMMAND, echo))
    log.info("تشغيل البوت…"); app.run_polling(drop_pending_updates=True)
if __name__ == "__main__": main()
PY

say "=== [4/6] حقن PYTHONPATH في وحدات systemd (إن كان ناقص)"
inject_pyenv() {
  local unit="$1"
  if [[ -f "$unit" ]] && ! grep -q '^Environment=PYTHONPATH=/opt/smartfrind/app' "$unit"; then
    # أضف السطر بعد [Service]
    sed -i '/^\[Service\]/a Environment=PYTHONPATH=/opt/smartfrind/app' "$unit"
    ok "أضفنا PYTHONPATH إلى $(basename "$unit")"
  fi
}
inject_pyenv "$SYSD/${APP}-api.service"
inject_pyenv "$SYSD/${APP}-runner.service"
inject_pyenv "$SYSD/${APP}-bot.service"

say "=== [5/6] daemon-reload + restart للخدمات"
systemctl daemon-reload
systemctl enable ${APP}-api ${APP}-runner ${APP}-bot >/dev/null 2>&1 || true
systemctl restart ${APP}-api ${APP}-runner ${APP}-bot || true
sleep 3

say "=== [6/6] فحوصات صحّة سريعة"
API="http://127.0.0.1:8000"; RUN="http://127.0.0.1:8001"
curl -fsS "$API/health" >/dev/null && ok "API /health OK" || bad "API /health FAILED"
curl -fsS -X POST "$API/ask" -H 'Content-Type: application/json' -d '{"question":"اختبار"}' >/dev/null && ok "/ask OK" || warn "/ask فشل"
curl -fsS "$RUN/health" >/dev/null && ok "Runner /health OK" || bad "Runner /health FAILED"
# اختبار التنفيذ: نعتبر نجاح لو returncode=0 و stdout يحتوي 2
out="$(curl -fsS -X POST "$RUN/run" -H 'Content-Type: application/json' -d '{"code":"print(1+1)"}' || true)"
echo "$out" | grep -q '"returncode": *0' && echo "$out" | grep -q '"stdout": *"2' && ok "Runner execute OK" || warn "Runner execute فشل: $out"

echo; ok "تم — لو أي خدمة فيها مشكلة: journalctl -u ${APP}-<api|runner|bot> -n 100 --no-pager"
echo "تذكير أمني: بما إن التوكن ظهر في اللوجز، يفضّل تدويره مجددًا من @BotFather عند أول فرصة."
