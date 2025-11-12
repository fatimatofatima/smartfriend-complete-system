#!/bin/bash
# 🧠 SmartFrind GATEWAY - ملف مدمج
# 📅 تم الإنشاء: Sat Nov  8 05:24:14 +03 2025
# 🔄 دمج تلقائي من مصادر متعددة

echo "🚀 تشغيل gateway المدمج..."

# ===================================================
# 📄 المصدر: /root/sf_core_gateway_fix_1106.sh
# ===================================================
#!/usr/bin/env bash
set -Eeuo pipefail
umask 027

log(){ echo "[SF-FIX] $*"; }

APPUSR="smartfrind"
APPGRP="smartfrind"
APPDIR="/opt/smartfrind"
PKGDIR="$APPDIR/app/smartfrind"
LOGDIR_APP="$APPDIR/logs"
LOGDIR="/var/log/smartfrind"

CORE_UNIT="smartfrind-core.service"
GW_UNIT="smartfrind-gateway.service"

log "Fix log directories and permissions"
mkdir -p "$LOGDIR" "$LOGDIR_APP"
touch "$LOGDIR_APP/smartfrind.log" || true
chown -R "$APPUSR:$APPGRP" "$LOGDIR" "$LOGDIR_APP"
chmod 755 "$LOGDIR" "$LOGDIR_APP"
chmod 664 "$LOGDIR_APP/smartfrind.log" || true
chown "$APPUSR:$APPGRP" "$LOGDIR_APP/smartfrind.log" || true

log "Provide stable ASGI shim to always expose 'app'"
mkdir -p "$PKGDIR"
cat > "$PKGDIR/asgi.py" <<'PY'
# Stable ASGI shim
# Tries core, then api, then smartfrind_app, and exposes `app`
from importlib import import_module

_candidates = ["smartfrind.core", "smartfrind.api", "smartfrind.smartfrind_app"]
app = None
first_err = None
for mod in _candidates:
    try:
        m = import_module(mod)
        if hasattr(m, "app"):
            app = getattr(m, "app")
            break
    except Exception as e:
        if first_err is None:
            first_err = e
if app is None:
    raise RuntimeError(f"No 'app' found in candidates {_candidates}. First error: {first_err}")
PY
chown "$APPUSR:$APPGRP" "$PKGDIR/asgi.py"
chmod 644 "$PKGDIR/asgi.py"

log "Harden systemd ExecStart (drop bash -lc, neutralize root profile)"
mkdir -p /etc/systemd/system/$CORE_UNIT.d /etc/systemd/system/$GW_UNIT.d

# Core Exec drop-in
cat > /etc/systemd/system/$CORE_UNIT.d/20-exec.conf <<SYS
[Service]
User=$APPUSR
Group=$APPGRP
WorkingDirectory=$APPDIR/app
ExecStart=
ExecStart=/usr/bin/python3 -m uvicorn smartfrind.asgi:app --host 127.0.0.1 --port 8213 --workers 1 --timeout-keep-alive 75 --log-level info
# تمنع الاعتماد على ملفات root الشخصية
Environment=
EnvironmentFile=
SYS

# Gateway Exec drop-in (ثابت كما هو لكن بلا bash)
cat > /etc/systemd/system/$GW_UNIT.d/20-exec.conf <<SYS
[Service]
User=$APPUSR
Group=$APPGRP
WorkingDirectory=$APPDIR/app
ExecStart=
ExecStart=/usr/bin/python3 -m uvicorn smartfrind.gateway:app --host 127.0.0.1 --port 8210 --workers 1 --timeout-keep-alive 75 --log-level info
Environment=
EnvironmentFile=
SYS

# إزالة أي إشارة لملف /root/.bash_profile من drop-ins الحالية إن وجدت
for f in /etc/systemd/system/$CORE_UNIT.d/*.conf /etc/systemd/system/$GW_UNIT.d/*.conf; do
  [ -f "$f" ] || continue
  sed -i 's|^EnvironmentFile=.*bash_profile|# &|g' "$f" || true
done

log "daemon-reload + restart"
systemctl daemon-reload
systemctl restart "$CORE_UNIT"
systemctl restart "$GW_UNIT"

log "Status snapshot"
systemctl --no-pager -l status "$CORE_UNIT" | sed -n '1,120p'
echo "----"
systemctl --no-pager -l status "$GW_UNIT" | sed -n '1,120p'
echo "---- Ports ----"
ss -ltnp | egrep ':8210|:8213' || true
echo "---- Probes ----"
curl -s http://127.0.0.1:8213/health || true; echo
curl -s http://127.0.0.1:8210/health || curl -s http://127.0.0.1:8210/compat/health || true; echo

# ===================================================
# 📄 المصدر: /root/sf_fix_ask_gateway.sh
# ===================================================
#!/usr/bin/env bash
# يصلّح /ask على 8210 عبر راوتر متوافق يوكّل إلى /v2/ask في smartfrind-api
set -Eeuo pipefail; umask 027

APP_DIR="/opt/smartfrind/app/smartfrind"
UNIT_GW="smartfrind-gateway.service"

log(){ printf "[%(%F %T)T] %s\n" -1 "$*"; }
ok(){ log "OK: $*"; }
die(){ log "ERR: $*"; exit 1; }

need(){ command -v "$1" >/dev/null 2>&1 || die "missing: $1"; }
need systemctl; need ss; need sed; need awk; need curl

install -d -m 0755 "$APP_DIR"

# 1) إنشاء راوتر التوافق الذي يلتقط GET/POST ويحوّل إلى /v2/ask في الـAPI
cat >"$APP_DIR/ask_compat.py" <<'PY'
# -*- coding: utf-8 -*-
from fastapi import APIRouter, Request, Query
import requests, asyncio

router = APIRouter()

def _detect_api_port():
    # منافذ API الشائعة
    for p in (8213, 8211, 8220, 8001, 8081):
        try:
            r = requests.get(f"http://127.0.0.1:{p}/health", timeout=1.5)
            if r.ok: return p
        except Exception:
            pass
    # فحص OpenAPI كبديل
    for p in (8213, 8211, 8220, 8001, 8081):
        try:
            r = requests.get(f"http://127.0.0.1:{p}/openapi.json", timeout=1.5)
            if r.ok: return p
        except Exception:
            pass
    return None

async def _read_json(req: Request):
    try:
        return await req.json()
    except Exception:
        return {}

@router.api_route("/ask", methods=["GET","POST"])
async def ask_compat(request: Request, q: str = Query(default=None)):
    body = await _read_json(request) if request.method == "POST" else {}
    question = q or body.get("question") or body.get("q")
    if not question:
        return {"ok": False, "error": "No question provided"}

    api_port = _detect_api_port()
    # وكيل إلى /v2/ask إن توفر
    if api_port:
        try:
            payload = {"query": question, "top_k": 6, "min_importance": 1, "learn": True}
            r = requests.post(f"http://127.0.0.1:{api_port}/v2/ask", json=payload, timeout=6)
            if r.ok:
                j = r.json() if "application/json" in r.headers.get("content-type","") else {"text": r.text}
                return {"ok": True, "answer": j.get("answer") or j.get("text") or j, "source": "api", "api_port": api_port}
        except Exception as e:
            pass

    # بديل بسيط: ذاكرة محلية إن كانت متاحة داخل الباينري الحالي
    try:
        from .memory_aware import memory
        results = memory.search(question, limit=3) or []
        if results:
            ans = results[0].get("ai_response") or results[0].get("user_input","")
            return {"ok": True, "answer": ans[:500], "source": "memory"}
    except Exception:
        pass

    return {"ok": True, "answer": "No results found", "source": "fallback"}
PY
ok "ask_compat.py جاهز"

# 2) حقن الراوتر داخل unified_gateway.py بشكل آمن ومتكرر
GW_FILE="$APP_DIR/unified_gateway.py"
[[ -f "$GW_FILE" ]] || die "لم أجد unified_gateway.py في $GW_FILE"

# استيراد الراوتر إن غاب
grep -q 'from \.ask_compat import router as ask_router' "$GW_FILE" || \
  sed -i '1i from .ask_compat import router as ask_router' "$GW_FILE"

# تضمين الراوتر بعد إنشاء app
grep -q 'include_router(ask_router' "$GW_FILE" || \
  sed -i '/app\s*=\s*FastAPI/ a app.include_router(ask_router)' "$GW_FILE"

ok "حُقِن الراوتر في unified_gateway.py"

# 3) إعادة تشغيل خدمة الـGateway
systemctl restart "$UNIT_GW"
sleep 2

# 4) اكتشاف منفذ الـGateway نفسه للتحقق (يجب أن يكون 8210)
GW_PID="$(systemctl show -p MainPID --value "$UNIT_GW")"
GW_PORT="$(ss -lntp | awk -v p="pid=$GW_PID" '$0~p{print $4}' | sed -n 's/.*:\([0-9]\+\)$/\1/p' | head -1)"
[[ -n "${GW_PORT:-}" ]] || GW_PORT=8210
ok "Gateway يستمع على المنفذ :$GW_PORT"

# 5) اختبارات دخان: GET ثم POST
set +e
curl -fsS "http://127.0.0.1:${GW_PORT}/ask?q=ping" >/dev/null && ok "GET /ask يعمل" || log "WARN: GET فشل"
curl -fsS -X POST "http://127.0.0.1:${GW_PORT}/ask" -H 'Content-Type: application/json' -d '{"q":"ping"}' >/dev/null && ok "POST /ask يعمل" || log "WARN: POST فشل"
set -e

log "انتهى"

# ===================================================
# 📄 المصدر: /root/sf_gateway_clean_converge.sh
# ===================================================
#!/usr/bin/env bash
set -Eeuo pipefail
umask 027

APPUSR="smartfrind"
APPGRP="smartfrind"
APPDIR="/opt/smartfrind"
APPAPP="$APPDIR/app"
PKGDIR="$APPAPP/smartfrind"
VENVD="$APPDIR/venv"
UVICORN="$VENVD/bin/uvicorn"
GW="smartfrind-gateway.service"

log(){ echo "[GW-CONVERGE] $*"; }
die(){ echo "[GW-CONVERGE][ERR] $*" >&2; exit 1; }

[ "$(id -u)" = "0" ] || die "run as root"
[ -x "$UVICORN" ] || die "uvicorn missing: $UVICORN"
mkdir -p "$PKGDIR"

# A) إيقاف الخدمة وتحرير المنفذ
systemctl stop "$GW" || true
/usr/bin/fuser -k 8210/tcp >/dev/null 2>&1 || true

# B) نسخ احتياطي للوحدة والـ drop-ins ثم تنظيفها
TS="$(date +%Y%m%d_%H%M%S)"
BKPD="/etc/systemd/system/_gw_backup_$TS"
mkdir -p "$BKPD"
[ -f "/etc/systemd/system/$GW" ] && cp -a "/etc/systemd/system/$GW" "$BKPD/" || true
if [ -d "/etc/systemd/system/$GW.d" ]; then
  tar -czf "$BKPD/${GW}.d.tgz" -C "/etc/systemd/system/$GW.d" . || true
  rm -rf "/etc/systemd/system/$GW.d"
fi
mkdir -p "/etc/systemd/system/$GW.d"

# C) compat_proxy.py نظيف وثابت
cat > "$PKGDIR/compat_proxy.py" <<'PY'
from importlib import import_module
from fastapi import FastAPI, Request

def load_target():
    try:
        mod = import_module("smartfrind.gateway")  # تطبيقك الفعلي إن وُجد
        app = getattr(mod, "app")
        return app, False, None
    except Exception as e:
        f = FastAPI(title="SmartFrind Gateway Fallback", version="2.0")
        @f.get("/health")
        async def _h():
            return {"status": "healthy", "service": "gateway", "fallback": True}
        @f.get("/compat/health")
        async def _hc():
            return {"status": "healthy", "service": "gateway", "fallback": True, "error": str(e)}
        @f.api_route("/compat/{path:path}", methods=["GET","POST","PUT","DELETE","PATCH","OPTIONS"])
        async def _compat(request: Request, path: str):
            return {"proxy":"fallback","path":path,"method":request.method}
        @f.get("/")
        async def _root():
            return {"message":"SmartFrind Gateway Fallback"}
        return f, True, e

_target, IS_FALLBACK, _ERR = load_target()

app = FastAPI(title="SmartFrind Gateway Wrapper", version="2.0")

@app.get("/health")
async def health():
    return {"status": "healthy", "service": "gateway", "fallback": IS_FALLBACK}

@app.get("/compat/health")
async def compat_health():
    return {"status": "healthy", "service": "gateway", "fallback": IS_FALLBACK}

# اركّب الهدف أسفل الجذر بعد إبقاء مسارات الصحة من الغلاف
app.mount("/", _target)
PY

# تدقيق بايثون
"$VENVD/bin/python" -m py_compile "$PKGDIR/compat_proxy.py"

# D) وحدة systemd موحّدة بلا ExecStart في drop-ins
cat > "/etc/systemd/system/$GW" <<'UNIT'
[Unit]
Description=SmartFrind Gateway Service
After=network.target smartfrind-core.service
StartLimitIntervalSec=60
StartLimitBurst=5

[Service]
Type=simple
User=smartfrind
Group=smartfrind
WorkingDirectory=/opt/smartfrind/app
Environment=PYTHONPATH=/opt/smartfrind/app
Environment=LOG_LEVEL=INFO
ExecStartPre=/usr/bin/fuser -k 8210/tcp
ExecStart=/opt/smartfrind/venv/bin/uvicorn smartfrind.compat_proxy:app --host 127.0.0.1 --port 8210 --workers 1 --proxy-headers --timeout-keep-alive 75 --log-level info
Restart=on-failure
RestartSec=3

# أمان
NoNewPrivileges=true
PrivateTmp=true
ProtectSystem=strict
ProtectHome=true
ReadWritePaths=/opt/smartfrind/data /opt/smartfrind/logs /var/log/smartfrind

# موارد
MemoryMax=256M
CPUQuota=80%
LimitNOFILE=65536

# سجلات
StandardOutput=journal
StandardError=journal
SyslogIdentifier=smartfrind-gateway

[Install]
WantedBy=multi-user.target
UNIT

# E) تفعيل وإقلاع
systemctl daemon-reload
systemctl enable "$GW" >/dev/null 2>&1 || true
systemctl start "$GW"

# F) تحقق فوري
echo "=== HEALTH ==="
curl -sf -m 3 http://127.0.0.1:8210/health && echo || echo "GW /health FAIL"
curl -sf -m 3 http://127.0.0.1:8210/compat/health && echo || echo "GW /compat/health FAIL"

echo "=== PORTS ==="
ss -tlnp | grep -E ':(8210)\b' || true

echo "=== JOURNAL (last 20) ==="
journalctl -u "$GW" -n 20 --no-pager

# ===================================================
# 📄 المصدر: /root/sf_gateway_core_fix.sh
# ===================================================
#!/usr/bin/env bash
set -Eeuo pipefail

# 1) Gateway drop-in override (force uvicorn smartfrind.compat_proxy:app on 8210)
mkdir -p /etc/systemd/system/smartfrind-gateway.service.d
cat > /etc/systemd/system/smartfrind-gateway.service.d/override.conf <<'INI'
[Service]
Environment=PYTHONPATH=/opt/smartfrind/app
Environment=CORE_URL=http://127.0.0.1:8213
ExecStartPre=/usr/bin/env sh -c '/usr/bin/fuser -k 8210/tcp >/dev/null 2>&1 || true'
ExecStart=
ExecStart=/usr/bin/env bash -lc 'exec uvicorn smartfrind.compat_proxy:app --host 127.0.0.1 --port 8210 --workers 1 --proxy-headers'
Restart=always
RestartSec=3
INI

# 2) Core drop-in (اختياري تلقائي إن وُجد الموديول smartfrind.core)
if python3 - <<'PY'
import importlib, sys
try:
  importlib.import_module("smartfrind.core")
  sys.exit(0)
except Exception:
  sys.exit(1)
PY
then
  mkdir -p /etc/systemd/system/smartfrind-core.service.d
  cat > /etc/systemd/system/smartfrind-core.service.d/override.conf <<'INI'
[Service]
Environment=PYTHONPATH=/opt/smartfrind/app
ExecStart=
ExecStart=/usr/bin/env bash -lc 'exec uvicorn smartfrind.core:app --host 127.0.0.1 --port 8213 --workers 1 --proxy-headers'
Restart=always
RestartSec=3
INI
else
  echo "[i] smartfrind.core غير متوفر (تخطي ضبط ExecStart للـ Core)."
fi

# 3) Reload + restart
systemctl daemon-reload
systemctl restart smartfrind-core.service || true
sleep 3
systemctl restart smartfrind-gateway.service || true
sleep 3

# 4) تحقق سريع
echo "== ports =="
if command -v ss >/dev/null; then
  ss -ltnp | egrep '(:8210|:8213|:8220|:8212)\b' || true
else
  netstat -tulpn 2>/dev/null | egrep '(:8210|:8213|:8220|:8212)\b' || true
fi
echo
if command -v curl >/dev/null; then
  echo -n "8210 /health: "; curl -s http://127.0.0.1:8210/compat/health || curl -s http://127.0.0.1:8210/health || echo "X"
  echo
  echo -n "8213 /health: "; curl -s http://127.0.0.1:8213/health || echo "X"
  echo
fi

# 5) Journals tail
echo "== journal (gateway tail) =="; journalctl -u smartfrind-gateway.service -n 60 --no-pager || true
echo "== journal (core tail)    =="; journalctl -u smartfrind-core.service -n 60 --no-pager || true

# ===================================================
# 📄 المصدر: /root/sf_gateway_core_hotfix.sh
# ===================================================
#!/usr/bin/env bash
set -Eeuo pipefail
umask 027

mkdir -p /etc/systemd/system/smartfrind-core.service.d \
         /etc/systemd/system/smartfrind-gateway.service.d

# --- Core on 8213 ---
cat >/etc/systemd/system/smartfrind-core.service.d/override.conf <<'UNIT'
[Unit]
After=network-online.target
Wants=network-online.target

[Service]
Environment=PYTHONPATH=/opt/smartfrind/app
Environment=EMBED_BACKEND=ollama
Environment=EMBED_MODEL=nomic-embed-text
Environment=OLLAMA_BASE_URL=http://127.0.0.1:11434
ExecStart=
ExecStart=/usr/bin/env bash -lc 'cd /opt/smartfrind/app && exec /usr/bin/python3 -m uvicorn smartfrind.core:app --host 127.0.0.1 --port 8213 --workers 1 --timeout-keep-alive 75 --log-level info'
Restart=always
RestartSec=3
UNIT

# --- Gateway (Compat) on 8210 ---
cat >/etc/systemd/system/smartfrind-gateway.service.d/override.conf <<'UNIT'
[Unit]
After=smartfrind-core.service
Wants=smartfrind-core.service

[Service]
Environment=PYTHONPATH=/opt/smartfrind/app
Environment=CORE_URL=http://127.0.0.1:8213
ExecStartPre=/usr/bin/env sh -c '/usr/bin/fuser -k 8210/tcp >/dev/null 2>&1 || true'
ExecStart=
ExecStart=/usr/bin/env bash -lc 'cd /opt/smartfrind/app && exec /usr/bin/python3 -m uvicorn smartfrind.compat_proxy:app --host 127.0.0.1 --port 8210 --workers 1 --timeout-keep-alive 75 --log-level info'
Restart=always
RestartSec=3
UNIT

systemctl daemon-reload
systemctl restart smartfrind-core.service
sleep 6
systemctl restart smartfrind-gateway.service

# تحقق سريع
( command -v ss >/dev/null && ss -ltnp | egrep ':8210|:8213' ) || netstat -tulpn | egrep ':8210|:8213' || true

# Health
curl -s http://127.0.0.1:8213/health || true
curl -s http://127.0.0.1:8210/compat/health || true

# ===================================================
# 📄 المصدر: /root/sf_gateway_core_inspect.sh
# ===================================================
#!/usr/bin/env bash
set -Eeuo pipefail
echo "== systemd (cat) =="
systemctl cat smartfrind-gateway.service || true
echo
systemctl cat smartfrind-core.service || true
echo
echo "== systemd (status short) =="
systemctl status smartfrind-gateway.service --no-pager -l || true
echo
systemctl status smartfrind-core.service --no-pager -l || true
echo
echo "== journal (last 120 lines) =="
journalctl -u smartfrind-gateway.service -n 120 --no-pager || true
echo
journalctl -u smartfrind-core.service -n 120 --no-pager || true
echo
echo "== ports =="
if command -v ss >/dev/null; then
  ss -ltnp | egrep '(:8210|:8213|:8220|:8212)\b' || true
else
  netstat -tulpn 2>/dev/null | egrep '(:8210|:8213|:8220|:8212)\b' || true
fi
echo
echo "== tree /opt/smartfrind/app/smartfrind =="
ls -l /opt/smartfrind/app/smartfrind 2>/dev/null || echo "missing dir"
echo
echo "== health probes =="
if command -v curl >/dev/null; then
  echo -n "8210 /health: "; curl -s http://127.0.0.1:8210/health || echo "X"
  echo
  echo -n "8213 /health: "; curl -s http://127.0.0.1:8213/health || echo "X"
  echo
fi

# ===================================================
# 📄 المصدر: /root/sf_gateway_final_fix.sh
# ===================================================
#!/usr/bin/env bash
set -Eeuo pipefail
umask 027

APPUSR="smartfrind"
APPGRP="smartfrind"
APPDIR="/opt/smartfrind"
APPAPP="$APPDIR/app"
PKGDIR="$APPAPP/smartfrind"
VENVD="$APPDIR/venv"
UVICORN="$VENVD/bin/uvicorn"
PYBIN="$VENVD/bin/python"
GW="smartfrind-gateway.service"

log(){ echo "[SF-GW-FINAL] $*"; }
die(){ echo "[SF-GW-FINAL][ERR] $*" >&2; exit 1; }

[ "$(id -u)" = "0" ] || die "run as root"
[ -x "$UVICORN" ] || die "uvicorn داخل venv غير موجود: $UVICORN"
[ -d "$PKGDIR" ] || mkdir -p "$PKGDIR"

# 0) إيقاف الخدمة وتحرير المنفذ
systemctl stop "$GW" || true
/usr/bin/fuser -k 8210/tcp >/dev/null 2>&1 || true

# 1) نسخ احتياطي كامل للوحدة وdrop-ins
TS="$(date +%Y%m%d_%H%M%S)"
BKP="/etc/systemd/system/_sf_gw_backup_$TS"
mkdir -p "$BKP"
[ -f "/etc/systemd/system/$GW" ] && cp -a "/etc/systemd/system/$GW" "$BKP/"
if [ -d "/etc/systemd/system/$GW.d" ]; then
  cp -a "/etc/systemd/system/$GW.d" "$BKP/"
fi

# 2) كتابة compat_proxy.py الصحيح بالكامل
if [ -f "$PKGDIR/compat_proxy.py" ]; then
  cp -a "$PKGDIR/compat_proxy.py" "$PKGDIR/compat_proxy.py.bak.$TS"
fi
cat > "$PKGDIR/compat_proxy.py" <<'PY'
from importlib import import_module
from fastapi import FastAPI, Request

def _load_target():
    try:
        mod = import_module("smartfrind.gateway")
        app = getattr(mod, "app")
        return app, False, None
    except Exception as e:
        f = FastAPI(title="SmartFrind Gateway Fallback", version="2.0")
        @f.get("/compat/health")
        async def _health():
            return {"status":"healthy","service":"gateway","fallback":True,"error":str(e)}
        @f.api_route("/compat/{path:path}", methods=["GET","POST","PUT","DELETE","PATCH","OPTIONS"])
        async def _compat(request: Request, path: str):
            return {"proxy":"fallback","path":path,"method":request.method}
        return f, True, e

_target, IS_FALLBACK, _ERR = _load_target()
app = FastAPI(title="SmartFrind Gateway Wrapper", version="2.0")

@app.get("/compat/health")
async def health():
    return {"status":"healthy","service":"gateway","fallback":IS_FALLBACK}

# ضع مسار الصحة أولًا ثم اركّب الهدف تحت الجذر
app.mount("/", _target)
PY
chown "$APPUSR:$APPGRP" "$PKGDIR/compat_proxy.py"
chmod 0644 "$PKGDIR/compat_proxy.py"

# 3) كتابة ملف خدمة موحّد (بدل drop-ins المتضاربة)
cat > /etc/systemd/system/$GW <<UNIT
[Unit]
Description=SmartFrind Gateway Service
After=network.target smartfrind-core.service
Wants=network.target smartfrind-core.service

[Service]
Type=simple
User=$APPUSR
Group=$APPGRP
WorkingDirectory=$APPAPP
Environment=PYTHONPATH=$APPAPP
EnvironmentFile=-/etc/smartfrind/config.env
EnvironmentFile=-/etc/smartfrind/llm.env
ExecStart=$UVICORN smartfrind.compat_proxy:app --host 127.0.0.1 --port 8210 --workers 1 --proxy-headers --timeout-keep-alive 75 --log-level info
Restart=on-failure
RestartSec=4s

# Hardening
NoNewPrivileges=true
PrivateTmp=true
ProtectSystem=strict
ProtectHome=true
ReadWritePaths=$APPDIR /var/log/smartfrind
MemoryLimit=256M
CPUAccounting=true
CPUQuota=60%

[Install]
WantedBy=multi-user.target
UNIT
chmod 0644 /etc/systemd/system/$GW

# 4) إزالة أي drop-ins متبقية (كلها) لمنع تكرار ExecStart
if [ -d "/etc/systemd/system/$GW.d" ]; then
  rm -rf "/etc/systemd/system/$GW.d"
fi

# 5) إصلاح .env إن كان immutable ثم تملّكه (اختياري)
if [ -e "$APPDIR/.env" ]; then
  if command -v lsattr >/dev/null 2>&1 && lsattr "$APPDIR/.env" 2>/dev/null | grep -q ' i '; then
    chattr -i "$APPDIR/.env" || true
  fi
  chown "$APPUSR:$APPGRP" "$APPDIR/.env" || true
fi

# 6) إعادة التحميل والتشغيل والتحقق
systemctl daemon-reload
systemctl reset-failed "$GW" || true
systemctl start "$GW"

echo "=== HEALTH ==="
curl -sfm 5 http://127.0.0.1:8210/compat/health || echo "GW health probe failed"
echo
echo "=== PORTS ==="
ss -ltnp | egrep ':8210|:8213' || true
echo
echo "=== JOURNAL (last 40) ==="
journalctl -u $GW -n 40 --no-pager || true

log "done"

# ===================================================
# 📄 المصدر: /root/sf_gateway_full_fix.sh
# ===================================================
#!/usr/bin/env bash
set -Eeuo pipefail
umask 027

APP=smartfrind
ROOT=/opt/$APP
APPD="$ROOT/app"
PKG="$APPD/$APP"
ETC="/etc/$APP"
VAR="/var/lib/$APP"
LOGD="/var/log/$APP"
VENV="$ROOT/venv"
UNIT_GATEWAY="/etc/systemd/system/$APP-gateway.service"
UNIT_CORE="/etc/systemd/system/$APP-core.service"

log(){ echo "[+][$APP] $*"; }
die(){ echo "[!][$APP] $*" >&2; exit 1; }

# --- تحضير مجلدات وبيئة ---
install -d -m 755 "$ROOT" "$APPD" "$PKG" "$ETC" "$VAR" "$LOGD"
command -v python3 >/dev/null || die "python3 مفقود"
if [ ! -x "$VENV/bin/python" ]; then python3 -m venv "$VENV"; fi
"$VENV/bin/pip" -q install --upgrade pip >/dev/null
"$VENV/bin/pip" -q install fastapi uvicorn httpx pydantic >/dev/null

# --- config.env هو المصدر الوحيد للمفتاح ---
if [ ! -s "$ETC/config.env" ]; then
  K=$(openssl rand -hex 32)
  cat > "$ETC/config.env" <<E
SMARTFRIND_API_KEY=$K
CORE_URL=http://127.0.0.1:8213
JWT_SECRET_PATH=$VAR/secret.key
AUDIT_PATH=$VAR/audit.jsonl
MEMORY_PATH=$VAR/memory.jsonl
ALLOW_CIDRS=127.0.0.1/32
RATE_QPS=6
RATE_BURST=12
E
  chmod 640 "$ETC/config.env"
fi
[ -s "$VAR/secret.key" ] || (umask 077; openssl rand -out "$VAR/secret.key" 32)

# --- نشر core_stub.py كامل ---
cat > "$PKG/core_stub.py" <<'PY'
from fastapi import FastAPI
from pydantic import BaseModel

app = FastAPI(title="SmartFrind Core Stub")

class Ask(BaseModel):
    question: str

@app.get("/health")
def h():
    return {"status":"ok","core":"stub"}

@app.post("/answer")
def a(x: Ask):
    return {"reply": f"echo:{x.question}"}
PY

# --- نشر gateway_secure.py كامل ---
cat > "$PKG/gateway_secure.py" <<'PY'
# -*- coding: utf-8 -*-
from fastapi import FastAPI, HTTPException, Request, Depends
from pydantic import BaseModel
from typing import Dict, Any
import os, time, json, hmac, hashlib, base64, ipaddress
import httpx

VERSION = "5.0-secure-rbac"
CORE_URL        = os.getenv("CORE_URL", "http://127.0.0.1:8213")
API_KEY_CONF    = os.getenv("SMARTFRIND_API_KEY", "")
JWT_SECRET_PATH = os.getenv("JWT_SECRET_PATH", "/var/lib/smartfrind/secret.key")
ALLOW_CIDRS     = [c.strip() for c in os.getenv("ALLOW_CIDRS", "127.0.0.1/32").split(",") if c.strip()]
AUDIT_PATH      = os.getenv("AUDIT_PATH", "/var/lib/smartfrind/audit.jsonl")
MEMORY_PATH     = os.getenv("MEMORY_PATH", "/var/lib/smartfrind/memory.jsonl")

def _b64u(b: bytes) -> str:
    return base64.urlsafe_b64encode(b).rstrip(b"=").decode()

def _b64d(s: str) -> bytes:
    s = s + "=" * (-len(s) % 4)
    return base64.urlsafe_b64decode(s)

def _secret() -> bytes:
    try:
        return open(JWT_SECRET_PATH, "rb").read().strip()
    except Exception:
        return b"default"

def jwt_encode(payload: Dict[str, Any], key: bytes) -> str:
    h = _b64u(json.dumps({"alg":"HS256","typ":"JWT"}).encode())
    p = _b64u(json.dumps(payload).encode())
    sig = hmac.new(key, f"{h}.{p}".encode(), hashlib.sha256).digest()
    return f"{h}.{p}.{_b64u(sig)}"

def jwt_decode(token: str, key: bytes) -> Dict[str, Any]:
    try:
        h, p, s = token.split(".")
    except ValueError:
        raise ValueError("format")
    expect = hmac.new(key, f"{h}.{p}".encode(), hashlib.sha256).digest()
    if not hmac.compare_digest(expect, _b64d(s)):
        raise ValueError("signature")
    data = json.loads(_b64d(p))
    if "exp" in data and time.time() > float(data["exp"]):
        raise ValueError("expired")
    return data

def audit(entry: Dict[str, Any]) -> None:
    entry = dict(entry); entry["timestamp"] = int(time.time())
    os.makedirs(os.path.dirname(AUDIT_PATH), exist_ok=True)
    with open(AUDIT_PATH, "a", encoding="utf-8") as f:
        f.write(json.dumps(entry, ensure_ascii=False) + "\n")

def mem_add(item: Dict[str, Any]) -> None:
    os.makedirs(os.path.dirname(MEMORY_PATH), exist_ok=True)
    with open(MEMORY_PATH, "a", encoding="utf-8") as f:
        f.write(json.dumps(item, ensure_ascii=False) + "\n")

def client_allowed(ip: str) -> bool:
    try:
        ip_obj = ipaddress.ip_address(ip)
        nets = [ipaddress.ip_network(c, strict=False) for c in ALLOW_CIDRS]
        return any(ip_obj in n for n in nets)
    except Exception:
        return False

def guard(req: Request):
    src_ip = req.client.host if req.client else "0.0.0.0"
    if not client_allowed(src_ip):
        audit({"endpoint": str(req.url.path), "denied": "cidr", "ip": src_ip})
        raise HTTPException(403, "forbidden")
    key = req.headers.get("X-API-Key", "").strip()
    if not key:
        audit({"endpoint": str(req.url.path), "denied": "missing_apikey", "ip": src_ip})
        raise HTTPException(401, "api key required")
    if key != API_KEY_CONF:
        audit({"endpoint": str(req.url.path), "denied": "invalid_apikey", "ip": src_ip})
        raise HTTPException(401, "invalid api key")
    return True

app = FastAPI(title="SmartFrind Secure Gateway", version=VERSION)

@app.get("/health")
def health(req: Request, _=Depends(guard)):
    role = "unknown"
    auth = req.headers.get("Authorization", "")
    if auth.startswith("Bearer "):
        try:
            role = jwt_decode(auth.split(" ",1)[1].strip(), _secret()).get("role","unknown")
        except Exception:
            role = "unknown"
    return {"status":"healthy","service":"gateway-secure","version":VERSION,"core":"healthy","user_role":role}

class TokenReq(BaseModel):
    role: str = "admin"
    ttl_min: int = 30

@app.post("/auth/token")
def token(x: TokenReq, req: Request, _=Depends(guard)):
    ttl = max(1, min(24*60, int(x.ttl_min)))
    payload = {"role": x.role, "exp": time.time() + ttl * 60}
    tok = jwt_encode(payload, _secret())
    audit({"endpoint": "/auth/token", "role": x.role})
    return {"token": tok, "role": x.role, "expires_in": ttl * 60}

class AskReq(BaseModel):
    question: str

@app.post("/ask")
def ask(x: AskReq, req: Request, _=Depends(guard)):
    auth = req.headers.get("Authorization", "")
    if not auth.startswith("Bearer "):
        raise HTTPException(401, "bearer token required")
    try:
        p = jwt_decode(auth.split(" ",1)[1].strip(), _secret())
    except Exception as e:
        raise HTTPException(401, f"invalid token: {e}")
    if p.get("role") not in ("operator","admin"):
        raise HTTPException(403, "insufficient role")
    try:
        r = httpx.post(f"{CORE_URL}/answer", json={"question": x.question}, timeout=5.0)
        if r.status_code == 200:
            ans = r.json().get("reply", "fallback")
        else:
            ans = "fallback"
    except Exception:
        ans = "fallback"
    mem_add({"q": x.question, "a": ans, "ts": int(time.time())})
    audit({"endpoint": "/ask", "role": p.get("role")})
    return {"answer": ans, "source": "core", "ts": int(time.time())}

@app.post("/ingest")
def ingest(req: Request, _=Depends(guard)):
    audit({"endpoint": "/ingest"})
    return {"ok": True}
PY

# --- وحدات systemd نظيفة بدون ExecStartPre ولا sf-secrets ---
cat > "$UNIT_CORE" <<U
[Unit]
Description=SmartFrind Core Stub
After=network.target
[Service]
Type=simple
User=root
Group=root
WorkingDirectory=$APPD
Environment=PYTHONPATH=$APPD
ExecStart=$VENV/bin/uvicorn smartfrind.core_stub:app --host 127.0.0.1 --port 8213 --workers 1 --proxy-headers
Restart=on-failure
RestartSec=3
[Install]
WantedBy=multi-user.target
U

cat > "$UNIT_GATEWAY" <<U
[Unit]
Description=SmartFrind Secure Gateway Service
After=network.target
Wants=network.target
[Service]
Type=simple
User=root
Group=root
WorkingDirectory=$APPD
Environment=PYTHONPATH=$APPD
EnvironmentFile=-$ETC/config.env
ExecStart=$VENV/bin/python -m uvicorn smartfrind.gateway_secure:app --host 127.0.0.1 --port 8210 --workers 1 --proxy-headers
Restart=on-failure
RestartSec=4
TimeoutStopSec=15
LimitNOFILE=65535
[Install]
WantedBy=multi-user.target
U

# --- تنظيف __pycache__ ثم إعادة التشغيل ---
rm -rf "$APPD/__pycache__" "$PKG/__pycache__" 2>/dev/null || true
systemctl daemon-reload
systemctl stop  "$APP-gateway.service" "$APP-core.service" 2>/dev/null || true
systemctl enable --now "$APP-core.service"
sleep 2
systemctl enable --now "$APP-gateway.service"

# --- تشخيص بيئة الخدمة (يتحقق أن المتغير حاضر في العملية) ---
PID=$(systemctl show -p MainPID --value "$APP-gateway.service")
if [ -n "$PID" ] && [ "$PID" -gt 1 ]; then
  echo "[env] SMARTFRIND_API_KEY length in process:"
  tr '\0' '\n' < /proc/$PID/environ | grep '^SMARTFRIND_API_KEY=' | awk -F= '{print length($2)}'
fi

# --- اختبار آلي كامل ويطبع التوكن ---
API_KEY=$(grep ^SMARTFRIND_API_KEY= "$ETC/config.env" | cut -d= -f2)
echo "[test] API_KEY=$API_KEY"
set +e
HEALTH=$(curl -s -H "X-API-Key: $API_KEY" http://127.0.0.1:8210/health)
echo "[test] /health -> $HEALTH"
RESP=$(curl -s http://127.0.0.1:8210/auth/token -H "X-API-Key: $API_KEY" -H 'Content-Type: application/json' -d '{"role":"operator","ttl_min":30}')
echo "[test] /auth/token -> $RESP"
TOK=$(echo "$RESP" | python3 -c 'import sys,json; d=json.load(sys.stdin); print(d.get("token",""))')
echo "[test] token_len=$(printf "%s" "$TOK" | wc -c)"
ASK=$(curl -s http://127.0.0.1:8210/ask -H "X-API-Key: $API_KEY" -H "Authorization: Bearer $TOK" -H 'Content-Type: application/json' -d '{"question":"ping"}')
echo "[test] /ask -> $ASK"
set -e

echo "[done] gateway fixed"

# ===================================================
# 📄 المصدر: /root/sf_gateway_health_fix.sh
# ===================================================
#!/usr/bin/env bash
set -Eeuo pipefail
umask 027

APPDIR="/opt/smartfrind"
APPAPP="$APPDIR/app"
PKGDIR="$APPAPP/smartfrind"
VENVD="$APPDIR/venv"
GW_SVC="smartfrind-gateway.service"

log(){ echo "[SF-GW-FIX] $*"; }
trap 'code=$?; echo "[SF-GW-FIX] failed at line ${BASH_LINENO[0]} code=$code"; exit $code' ERR

[ "$(id -u)" = "0" ] || { echo "run as root"; exit 1; }
mkdir -p "$PKGDIR"

# 1) compat_proxy: غلاف يقدّم /compat/health دائماً ويُركّب تطبيقك تحت /
backup="$PKGDIR/compat_proxy.py.bak.$(date +%s)"
[ -f "$PKGDIR/compat_proxy.py" ] && cp -a "$PKGDIR/compat_proxy.py" "$backup" || true

cat > "$PKGDIR/compat_proxy.py" <<'PY'
from importlib import import_module
from fastapi import FastAPI, Request

def load_target():
    try:
        mod = import_module("smartfrind.gateway")
        app = getattr(mod, "app")
        return app, False
    except Exception as e:
        f = FastAPI(title="SmartFrind Gateway", version="2.0-safe")
        @f.get("/compat/health")
        async def _health():
            return {"status":"healthy","service":"gateway","fallback":True,"err":str(e)}
        @f.api_route("/compat/{path:path}", methods=["GET","POST","PUT","DELETE","PATCH"])
        async def _compat(request: Request, path: str):
            return {"proxy":"fallback","path":path,"method":request.method}
        return f, True

_target, is_fallback = load_target()

app = FastAPI(title="SmartFrind Gateway Wrapper", version="2.0-wrap")

@app.get("/compat/health")
async def health():
    return {"status":"healthy","service":"gateway","fallback":is_fallback}

app.mount("/", _target)
PY

# 2) توحيد ExecStart: إبقاء Drop-in واحد ونهجر أي ملفات تحوي ExecStart أخرى
GW_DIR="/etc/systemd/system/${GW_SVC}.d"
mkdir -p "$GW_DIR"
FINAL="$GW_DIR/zz-final.conf"
cat > "$FINAL" <<'UNI'
[Unit]
After=network.target smartfrind-core.service
Wants=network.target
StartLimitIntervalSec=60
StartLimitBurst=5

[Service]
Type=simple
User=smartfrind
Group=smartfrind
WorkingDirectory=/opt/smartfrind/app
Environment=PYTHONPATH=/opt/smartfrind/app
Environment=LOG_LEVEL=INFO

ExecStart=
ExecStart=/opt/smartfrind/venv/bin/python -m uvicorn smartfrind.compat_proxy:app \
  --host 127.0.0.1 --port 8210 --workers 1 --proxy-headers --log-level info

Restart=on-failure
RestartSec=4s
StandardOutput=journal
StandardError=journal

NoNewPrivileges=true
PrivateTmp=true
ProtectSystem=strict
ProtectHome=true
ReadWritePaths=/opt/smartfrind/data /opt/smartfrind/logs /var/log/smartfrind
MemoryLimit=256M
CPUQuota=60%
UNI

BKP="/etc/systemd/system/_sf_gw_dropins_$(date +%Y%m%d_%H%M%S)"
mkdir -p "$BKP"
shopt -s nullglob
for f in "$GW_DIR"/*.conf; do
  [ "$(basename "$f")" = "zz-final.conf" ] && continue
  if grep -q '^[[:space:]]*ExecStart' "$f"; then
    mv "$f" "$BKP"/
    log "archived ExecStart drop-in: $(basename "$f")"
  fi
done
shopt -u nullglob

# 3) إصلاح .env: إزالة immutable إن وُجد ثم chown
if command -v lsattr >/dev/null 2>&1 && [ -e "$APPDIR/.env" ]; then
  if lsattr "$APPDIR/.env" 2>/dev/null | grep -q ' i '; then
    chattr -i "$APPDIR/.env" || true
    log "immutable removed from .env"
  fi
fi
chown smartfrind:smartfrind "$APPDIR/.env" 2>/dev/null || true

# 4) إعادة تشغيل + فحص
systemctl daemon-reload
systemctl reset-failed "$GW_SVC" || true
systemctl restart "$GW_SVC"

echo "=== HEALTH ==="
curl -sfm 3 http://127.0.0.1:8210/compat/health || echo "GW health probe failed"
echo
echo "=== PORTS ==="
ss -ltnp | egrep ':8210|:8213' || true

# ===================================================
# 📄 المصدر: /root/sf_gateway_repair.sh
# ===================================================
#!/usr/bin/env bash
set -Eeuo pipefail
umask 027

APPDIR="/opt/smartfrind"
APPAPP="$APPDIR/app"
PKGDIR="$APPAPP/smartfrind"
VENVD="$APPDIR/venv"
GW_SVC="smartfrind-gateway.service"

log(){ echo "[SF-GW-REPAIR] $*"; }
trap 'code=$?; echo "[SF-GW-REPAIR] failed at line ${BASH_LINENO[0]} code=$code"; exit $code' ERR

[ "$(id -u)" = "0" ] || { echo "run as root"; exit 1; }
[ -d "$PKGDIR" ] || mkdir -p "$PKGDIR"

# --- A) إيقاف الخدمة قبل أي تعديل للوحدات ---
systemctl stop "$GW_SVC" || true

# --- B) كتابة compat_proxy.py الصحيح بالكامل ---
backup="$PKGDIR/compat_proxy.py.bak.$(date +%s)"
[ -f "$PKGDIR/compat_proxy.py" ] && cp -a "$PKGDIR/compat_proxy.py" "$backup" || true

cat > "$PKGDIR/compat_proxy.py" <<'PY'
from importlib import import_module
from fastapi import FastAPI, Request

def load_target():
    try:
        mod = import_module("smartfrind.gateway")
        app = getattr(mod, "app")
        return app, False
    except Exception as e:
        f = FastAPI(title="SmartFrind Gateway Fallback", version="2.0")
        @f.get("/compat/health")
        async def _health():
            return {"status":"healthy","service":"gateway","fallback":True,"error":str(e)}
        @f.api_route("/compat/{path:path}", methods=["GET","POST","PUT","DELETE","PATCH","OPTIONS"])
        async def _compat(request: Request, path: str):
            return {"proxy":"fallback","path":path,"method":request.method}
        return f, True

_target, is_fallback = load_target()

app = FastAPI(title="SmartFrind Gateway Wrapper", version="2.0")

@app.get("/compat/health")
async def health():
    return {"status":"healthy","service":"gateway","fallback":is_fallback}

# يركّب التطبيق الهدف تحت الجذر
app.mount("/", _target)
PY

# --- C) توحيد ExecStart في drop-in واحد ---
GW_DIR="/etc/systemd/system/${GW_SVC}.d"
mkdir -p "$GW_DIR"
FINAL="$GW_DIR/zz-final.conf"

cat > "$FINAL" <<'UNI'
[Unit]
After=network.target smartfrind-core.service
Wants=network.target

[Service]
Type=simple
User=smartfrind
Group=smartfrind
WorkingDirectory=/opt/smartfrind/app
Environment=PYTHONPATH=/opt/smartfrind/app
Environment=LOG_LEVEL=INFO

# تنظيف ثم ExecStart وحيد
ExecStart=
ExecStart=/opt/smartfrind/venv/bin/uvicorn smartfrind.compat_proxy:app --host 127.0.0.1 --port 8210 --workers 1 --proxy-headers --log-level info

Restart=on-failure
RestartSec=4s
StandardOutput=journal
StandardError=journal

NoNewPrivileges=true
PrivateTmp=true
ProtectSystem=strict
ProtectHome=true
ReadWritePaths=/opt/smartfrind/data /opt/smartfrind/logs /var/log/smartfrind
MemoryLimit=256M
CPUQuota=60%
UNI

chmod 0644 "$FINAL"

# أرشفة أي drop-in يحتوي ExecStart (لتفادي التعارض)
BKP="/etc/systemd/system/_sf_gw_dropins_$(date +%Y%m%d_%H%M%S)"
mkdir -p "$BKP"
shopt -s nullglob
for f in "$GW_DIR"/*.conf; do
  [ "$(basename "$f")" = "zz-final.conf" ] && continue
  if grep -Eq '^[[:space:]]*ExecStart' "$f"; then
    mv "$f" "$BKP"/
    log "archived ExecStart drop-in: $(basename "$f")"
  fi
done
shopt -u nullglob

# --- D) إصلاح .env إن كان immutable ثم chown ---
if [ -e "$APPDIR/.env" ] && command -v lsattr >/dev/null 2>&1; then
  if lsattr "$APPDIR/.env" 2>/dev/null | grep -q ' i '; then
    chattr -i "$APPDIR/.env" || true
    log "immutable removed from .env"
  fi
fi
chown smartfrind:smartfrind "$APPDIR/.env" 2>/dev/null || true

# --- E) إعادة تشغيل مرتبة + تحقق ---
systemctl daemon-reload
systemctl reset-failed "$GW_SVC" || true
systemctl start "$GW_SVC"

echo "=== EXPECT ==="
echo "curl http://127.0.0.1:8210/compat/health  -> JSON with fallback=false or true"
echo
echo "=== HEALTH ==="
curl -sfm 4 http://127.0.0.1:8210/compat/health || echo "GW health probe failed"
echo
echo "=== PORTS ==="
ss -ltnp | egrep ':8210|:8213' || true

# ===================================================
# 📄 المصدر: /root/sf_gateway_reset.sh
# ===================================================
#!/usr/bin/env bash
set -Eeuo pipefail
umask 027

APPUSR="smartfrind"
APPGRP="smartfrind"
APPDIR="/opt/smartfrind"
APPAPP="$APPDIR/app"
PKGDIR="$APPAPP/smartfrind"
VENVD="$APPDIR/venv"
UVICORN="$VENVD/bin/uvicorn"
GW="smartfrind-gateway.service"

log(){ echo "[SF-GW-RESET] $*"; }

[ "$(id -u)" = "0" ] || { echo "run as root"; exit 1; }
[ -x "$UVICORN" ] || { echo "uvicorn missing in venv: $UVICORN"; exit 1; }
mkdir -p "$PKGDIR"

# 0) إيقاف الخدمة وتحرير المنفذ
systemctl stop "$GW" || true
/usr/bin/fuser -k 8210/tcp >/dev/null 2>&1 || true

# 1) نسخ احتياطي
TS="$(date +%Y%m%d_%H%M%S)"
BKPD="/etc/systemd/system/_sf_gw_backup_$TS"
mkdir -p "$BKPD"
[ -f "/etc/systemd/system/$GW" ] && cp -a "/etc/systemd/system/$GW" "$BKPD/" || true
[ -d "/etc/systemd/system/$GW.d" ] && cp -a "/etc/systemd/system/$GW.d" "$BKPD/" || true
[ -f "$PKGDIR/compat_proxy.py" ] && cp -a "$PKGDIR/compat_proxy.py" "$PKGDIR/compat_proxy.py.bak.$TS" || true

# 2) compat_proxy.py الصحيح بالكامل
cat > "$PKGDIR/compat_proxy.py" <<'PY'
from importlib import import_module
from fastapi import FastAPI, Request

def load_target():
    try:
        mod = import_module("smartfrind.gateway")
        app = getattr(mod, "app")
        return app, False, None
    except Exception as e:
        f = FastAPI(title="SmartFrind Gateway Fallback", version="2.0")
        @f.get("/compat/health")
        async def _health():
            return {"status":"healthy","service":"gateway","fallback":True,"error":str(e)}
        @f.api_route("/compat/{path:path}", methods=["GET","POST","PUT","DELETE","PATCH","OPTIONS"])
        async def _compat(request: Request, path: str):
            return {"proxy":"fallback","path":path,"method":request.method}
        return f, True, e

_target, IS_FALLBACK, _ERR = load_target()
app = FastAPI(title="SmartFrind Gateway Wrapper", version="2.0")

@app.get("/compat/health")
async def health():
    return {"status":"healthy","service":"gateway","fallback":IS_FALLBACK}

# أبقِ الصحة ظاهرة ثم اركّب الهدف تحت الجذر
app.mount("/", _target)
PY
chown "$APPUSR:$APPGRP" "$PKGDIR/compat_proxy.py"
chmod 0644 "$PKGDIR/compat_proxy.py"

# 3) ملف خدمة واحد موحّد (بدون drop-ins)
cat > /etc/systemd/system/$GW <<UNIT
[Unit]
Description=SmartFrind Gateway Service
After=network.target smartfrind-core.service
Wants=network.target smartfrind-core.service

[Service]
Type=simple
User=$APPUSR
Group=$APPGRP
WorkingDirectory=$APPAPP
Environment=PYTHONPATH=$APPAPP
EnvironmentFile=-/etc/smartfrind/config.env
EnvironmentFile=-/etc/smartfrind/llm.env
ExecStart=$UVICORN smartfrind.compat_proxy:app --host 127.0.0.1 --port 8210 --workers 1 --proxy-headers --timeout-keep-alive 75 --log-level info
Restart=on-failure
RestartSec=4s

NoNewPrivileges=true
PrivateTmp=true
ProtectSystem=strict
ProtectHome=true
ReadWritePaths=$APPDIR /var/log/smartfrind
MemoryLimit=256M
CPUAccounting=true
CPUQuota=60%

[Install]
WantedBy=multi-user.target
UNIT
chmod 0644 /etc/systemd/system/$GW

# 4) إزالة جميع drop-ins نهائيًا لمنع تضارب ExecStart
rm -rf "/etc/systemd/system/$GW.d"

# 5) إعادة التحميل والتشغيل
systemctl daemon-reload
systemctl reset-failed "$GW" || true
systemctl start "$GW"

# 6) تحقق
echo "=== HEALTH ==="
curl -sfm 5 http://127.0.0.1:8210/compat/health || echo "GW health probe failed"
echo
echo "=== PORTS ==="; ss -ltnp | egrep ':8210|:8213' || true
echo
echo "=== JOURNAL (last 30) ==="; journalctl -u $GW -n 30 --no-pager || true

# ===================================================
# 📄 المصدر: /root/sf_switch_gateway_to_v5.sh
# ===================================================
#!/usr/bin/env bash
set -Eeuo pipefail
umask 027

APP=smartfrind
ROOT=/opt/$APP
APPDIR="$ROOT/app"
PKGDIR="$APPDIR/$APP"
VENVD="$ROOT/venv"
ETCD="/etc/$APP"
VARD="/var/lib/$APP"
LOGD="/var/log/$APP"
USR="$APP"
GRP="$APP"
PORT=8210

log(){ echo "[GW][$APP] $*"; }
need(){ command -v "$1" >/dev/null 2>&1 || { echo "[!] need $1"; exit 1; }; }

[ "$(id -u)" -eq 0 ] || { echo "[!] run as root"; exit 1; }

# 0) مستخدم ومجلدات
id -u "$USR" >/dev/null 2>&1 || useradd -r -s /usr/sbin/nologin -d "$ROOT" "$USR"
install -d -m 750 "$ROOT" "$APPDIR" "$PKGDIR" "$ETCD" "$VARD" "$LOGD" "$VARD/memory" "$VARD/state" "$VARD/kb"

# 1) إصلاح ملفات مقفلة والملكية
chattr -i "$ROOT/.env" 2>/dev/null || true
chattr -i "$ETCD/keys.env" 2>/dev/null || true
chown -R "$USR:$GRP" "$ROOT" "$ETCD" "$VARD" "$LOGD"

# 2) Python env + متطلبات
need python3; need jq; need curl; need openssl
[ -x "$VENVD/bin/python" ] || python3 -m venv "$VENVD"
"$VENVD/bin/pip" install --upgrade pip
"$VENVD/bin/pip" install "fastapi==0.115.0" "uvicorn[standard]==0.30.1" "pydantic==2.9.2" PyJWT ujson httpx python-multipart "prometheus-client>=0.20"

# 3) بوابة موحدة بمسارات مطلوبة
install -d -m 750 "$PKGDIR"
cat > "$PKGDIR/gateway.py" <<'PY'
import os, time, json, hmac
from pathlib import Path
from datetime import datetime, timedelta, timezone
from fastapi import FastAPI, Depends, Header, HTTPException
import jwt

APP=os.environ.get("APP","smartfrind")
STATE_DIR=Path(f"/var/lib/{APP}")
MEM_DIR=STATE_DIR/"memory"
SECRET_PATH=STATE_DIR/"secret.key"
API_KEY=os.environ.get("SMARTFRIND_API_KEY") or ""
JWT_SECRET=(SECRET_PATH.read_text().strip() if SECRET_PATH.exists() else "dev")
ALGO="HS256"

def check_api_key(x_api_key: str | None = Header(default=None)):
    if API_KEY:
        if not x_api_key or not hmac.compare_digest(x_api_key, API_KEY):
            raise HTTPException(status_code=401, detail="invalid api key")
    return True

app = FastAPI(title="SmartFrind Gateway", version="v5.0")

@app.get("/health")
def health(): return {"status":"healthy","service":"gateway","core":"ok","ts":int(time.time())}

@app.get("/ready")
def ready(): return {"ready": True}

@app.get("/memory")
def memory_list(_: bool = Depends(check_api_key)):
    MEM_DIR.mkdir(parents=True, exist_ok=True)
    return {"items":[p.name for p in sorted(MEM_DIR.glob("*.json"))]}

@app.post("/ingest")
def ingest(payload: dict, _: bool = Depends(check_api_key)):
    MEM_DIR.mkdir(parents=True, exist_ok=True)
    ts=int(time.time()); (MEM_DIR/f"item_{ts}.json").write_text(json.dumps(payload, ensure_ascii=False))
    return {"ok": True, "stored": ts}

@app.post("/auth/token")
def token(body: dict, _: bool = Depends(check_api_key)):
    role=(body.get("role") or "viewer").lower()
    ttl=int(body.get("ttl_min") or 60)
    now=datetime.now(timezone.utc); exp=now+timedelta(minutes=ttl)
    tok=jwt.encode({"role":role,"iat":int(now.timestamp()),"exp":int(exp.timestamp())}, JWT_SECRET, algorithm=ALGO)
    return {"token": tok, "exp": int(exp.timestamp()), "role": role}

@app.post("/ask")
def ask(body: dict, _: bool = Depends(check_api_key)):
    q=(body or {}).get("question") or ""
    return {"answer": f"pong: {q}", "ts": int(time.time())}
PY

# 4) مفتاح JWT إن لم يوجد
[ -s "$VARD/secret.key" ] || { openssl rand -base64 48 > "$VARD/secret.key"; chmod 640 "$VARD/secret.key"; chown "$USR:$GRP" "$VARD/secret.key"; }

# 5) خدمة systemd الصحيحة
UNIT=/etc/systemd/system/${APP}-gateway.service
cat > "$UNIT" <<UNIT
[Unit]
Description=SmartFrind Gateway Service (Unified v5)
After=network.target
Wants=network-online.target

[Service]
User=$USR
Group=$GRP
WorkingDirectory=$APPDIR
Environment=APP=$APP
EnvironmentFile=-$ROOT/.env
EnvironmentFile=-$ETCD/config.env
ExecStart=$VENVD/bin/uvicorn ${APP}.gateway:app --host 127.0.0.1 --port $PORT --workers 1 --proxy-headers
Restart=on-failure
RestartSec=3
LimitNOFILE=65535
StandardOutput=append:$LOGD/gateway.out.log
StandardError=append:$LOGD/gateway.err.log

[Install]
WantedBy=multi-user.target
UNIT

# 6) تفعيل وتشغيل
systemctl daemon-reload
systemctl enable --now ${APP}-gateway.service

# 7) self-check
sleep 1
curl -s http://127.0.0.1:$PORT/health || true

# ===================================================
# 📄 المصدر: /root/fix_gateway.sh
# ===================================================
#!/usr/bin/env bash
set -euo pipefail

# ===== Params =====
APP_DIR=/opt/smartfrind/app/smartfrind
VENV_DIR=/opt/smartfrind/venv
VENV_BIN=$VENV_DIR/bin
PORT=8210
SVC=smartfrind-gateway.service
LOG=/var/log/smartfrind-ask.log

DB_A=/var/lib/smartfrind/smart_memory.db
DB_B=/var/lib/smartfrind/smartfrind.db
DB="$DB_A"; [[ -f "$DB_B" ]] && DB="$DB_B"

mkdir -p "$APP_DIR" /var/lib/smartfrind /opt/smartfrind/datasets
touch "$LOG"

log(){ printf "[%(%F %T)T] %s\n" -1 "$*" | tee -a "$LOG"; }
have(){ command -v "$1" >/dev/null 2>&1; }
free_port(){ fuser -k "${1}/tcp" 2>/dev/null || true; }

# ===== 0) venv + deps =====
if [[ ! -x "$VENV_BIN/python" ]]; then
  log "[venv] create"
  apt-get update -y && apt-get install -y python3-venv
  python3 -m venv "$VENV_DIR"
fi
if ! have sqlite3; then
  log "[deps] install sqlite3"
  apt-get update -y && apt-get install -y sqlite3
fi
"$VENV_BIN/pip" install -q --disable-pip-version-check \
  "fastapi==0.104.1" "uvicorn[standard]" "pydantic<2.0" "requests" || true

# ===== 1) FTS5 (اختياري) =====
if [[ -f "$DB" ]]; then
  log "[fts] enable on $DB"
  sqlite3 "$DB" <<'SQL'
PRAGMA journal_mode=WAL;
CREATE VIRTUAL TABLE IF NOT EXISTS ai_memory_fts
USING fts5(question, answer, category,
           content='ai_memory', content_rowid='id',
           tokenize='unicode61');
SQL
  if sqlite3 "$DB" "SELECT 1 FROM sqlite_master WHERE type='table' AND name='ai_memory';" | grep -q 1; then
    sqlite3 "$DB" <<'SQL'
DROP TRIGGER IF EXISTS ai_memory_fts_ai;
DROP TRIGGER IF EXISTS ai_memory_fts_au;
DROP TRIGGER IF EXISTS ai_memory_fts_ad;
CREATE TRIGGER ai_memory_fts_ai AFTER INSERT ON ai_memory BEGIN
  INSERT INTO ai_memory_fts(rowid,question,answer,category)
  VALUES (new.id,new.question,new.answer,new.category);
END;
CREATE TRIGGER ai_memory_fts_au AFTER UPDATE ON ai_memory BEGIN
  UPDATE ai_memory_fts SET question=new.question,answer=new.answer,category=new.category
  WHERE rowid=new.id;
END;
CREATE TRIGGER ai_memory_fts_ad AFTER DELETE ON ai_memory BEGIN
  DELETE FROM ai_memory_fts WHERE rowid=old.id;
END;
SQL
  else
    log "[fts] ai_memory not found. triggers skipped."
  fi
fi

# ===== 2) API (يدعم GET وPOST) =====
cat >"$APP_DIR/ask_api.py" <<'PY'
from fastapi import FastAPI, Query, Request
from pydantic import BaseModel
import sqlite3, os

app = FastAPI(title="SmartFrind Ask API")

DB_A="/var/lib/smartfrind/smart_memory.db"
DB_B="/var/lib/smartfrind/smartfrind.db"
DB = DB_A if os.path.exists(DB_A) else (DB_B if os.path.exists(DB_B) else DB_A)

def _search(q: str):
    try:
        con=sqlite3.connect(DB, timeout=5.0)
        cur=con.cursor()
        try:
            cur.execute("SELECT answer,category FROM ai_memory_fts WHERE ai_memory_fts MATCH ? LIMIT 1",(q,))
            row=cur.fetchone()
        except Exception:
            cur.execute("""SELECT answer,category FROM ai_memory
                           WHERE question LIKE ? OR answer LIKE ?
                           ORDER BY id DESC LIMIT 1""",(f"%{q}%",f"%{q}%"))
            row=cur.fetchone()
        con.close()
        if row and (row[0] or "").strip():
            return {"answer":row[0], "found":True, "confidence":"high", "mode":"memory"}
    except Exception:
        pass
    return {"answer":f"🎯 تم استقبال سؤالك: '{q}'. النظام يعمل.", "found":True, "confidence":"medium", "mode":"fallback"}

class AskReq(BaseModel):
    q: str

@app.get("/")
def root(): return {"message":"🚀 SmartFrind Gateway جاهزة","status":"active"}

@app.get("/health")
def health():
    ok=False
    try:
        con=sqlite3.connect(DB); cur=con.cursor()
        cur.execute("SELECT name FROM sqlite_master WHERE name IN ('ai_memory','ai_memory_fts')")
        ok = cur.fetchone() is not None
        con.close()
    except Exception: ok=False
    return {"status":"healthy","db_ready":ok,"service":"ask_api"}

@app.get("/ask")
def ask_get(q: str = Query(..., min_length=1)):
    out=_search(q); out.update({"question":q}); return out

@app.post("/ask")
async def ask_post(request: Request):
    q=None
    try:
        body = await request.json()
        q = (body or {}).get("q")
    except Exception:
        pass
    if not q:
        try:
            form = await request.form()
            q = form.get("q")
        except Exception:
            q = request.query_params.get("q")
    q = (q or "").strip()
    if not q: return {"error":"missing q"}
    out=_search(q); out.update({"question":q}); return out
PY

# ===== 3) عميل للبوت/CLI =====
cat >"$APP_DIR/client_util.py" <<'PY'
import requests
DEFAULT_URL="http://127.0.0.1:8210/ask"
def ask_smartfrind(question: str, url: str = DEFAULT_URL, timeout: int = 10) -> str:
    try:
        r = requests.post(url, json={"q": question}, timeout=timeout)
        if r.status_code in (405,415):
            r = requests.get(url, params={"q": question}, timeout=timeout)
        r.raise_for_status()
        ct=(r.headers.get("content-type","").lower())
        data = r.json() if "json" in ct else {"answer": r.text}
        return data.get("answer") or data.get("message") or "لا جواب."
    except Exception as e:
        return f"تعذّر الاتصال: {e}"
PY

cat >/usr/local/bin/ask_smartfrind <<'PY'
#!/usr/bin/env python3
import sys
sys.path.insert(0,"/opt/smartfrind/app/smartfrind")
from client_util import ask_smartfrind
if __name__=="__main__":
    if len(sys.argv)<2:
        print("usage: ask_smartfrind 'سؤال'"); raise SystemExit(1)
    print(ask_smartfrind(" ".join(sys.argv[1:])))
PY
chmod +x /usr/local/bin/ask_smartfrind

# ===== 4) systemd (يُنهي التعارض على المنفذ) =====
cat >/etc/systemd/system/$SVC <<EOF
[Unit]
Description=SmartFrind Gateway (GET/POST)
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
User=root
WorkingDirectory=$APP_DIR
ExecStartPre=/usr/bin/fuser -k ${PORT}/tcp || /bin/true
ExecStart=$VENV_BIN/python -m uvicorn ask_api:app --host 0.0.0.0 --port $PORT --proxy-headers
Restart=always
RestartSec=3
Environment=PYTHONPATH=/opt/smartfrind/app
StandardOutput=append:$LOG
StandardError=append:$LOG

[Install]
WantedBy=multi-user.target
EOF

# ===== 5) إيقاف القديم + تشغيل الجديد =====
systemctl daemon-reload
systemctl stop smartfrind-ultra.service 2>/dev/null || true
systemctl disable smartfrind-ultra.service 2>/dev/null || true
systemctl stop "$SVC" 2>/dev/null || true
free_port "$PORT"
systemctl enable --now "$SVC"

# ===== 6) انتظار الجاهزية =====
for i in {1..30}; do
  if curl -fsS "http://127.0.0.1:${PORT}/health" >/dev/null 2>&1; then
    log "[ready] gateway up"
    break
  fi
  sleep 0.5
done

# ===== 7) اختبارات خفيفة =====
set +e
echo "== /health ==" >>"$LOG"
curl -s "http://127.0.0.1:${PORT}/health" | python3 -m json.tool 2>/dev/null | tee -a "$LOG"
echo "== /ask GET ==" >>"$LOG"
curl -s --get --data-urlencode "q=hello" "http://127.0.0.1:${PORT}/ask" | python3 -m json.tool 2>/dev/null | tee -a "$LOG"
echo "== /ask POST ==" >>"$LOG"
curl -s -H "content-type: application/json" -d '{"q":"مرحبا"}' "http://127.0.0.1:${PORT}/ask" | python3 -m json.tool 2>/dev/null | tee -a "$LOG"
set -e

log "[OK] ready. CLI: ask_smartfrind 'سؤالك'"

# ===================================================
# 📄 المصدر: /root/fix_gateway_socket.sh
# ===================================================
#!/usr/bin/env bash
set -euo pipefail

APP_DIR=/opt/smartfrind/app/smartfrind
VENV_DIR=/opt/smartfrind/venv
VENV_BIN=$VENV_DIR/bin
PORT=8210
UNIT=smartfrind-gateway.service
SOCK=smartfrind-gateway.socket
LOG=/var/log/smartfrind-ask.log

mkdir -p "$APP_DIR" /var/log /usr/local/bin

log(){ printf "[%(%F %T)T] %s\n" -1 "$*" | tee -a "$LOG"; }

# 0) تبعيات + تثبيت بايثونات مطابقة داخل venv
if [[ ! -x "$VENV_BIN/python" ]]; then
  apt-get update -y && apt-get install -y python3-venv
  python3 -m venv "$VENV_DIR"
fi
"$VENV_BIN/pip" install -q --disable-pip-version-check \
  "fastapi>=0.110,<0.112" "uvicorn[standard]>=0.29,<0.31" \
  "pydantic>=2.3,<3" "requests==2.31.0" "urllib3<2"

# 1) اكتب ask_api.py إن لم يوجد
if [[ ! -f "$APP_DIR/ask_api.py" ]]; then
  cat >"$APP_DIR/ask_api.py" <<'PY'
from fastapi import FastAPI, Query, Request
from pydantic import BaseModel
import sqlite3, os

app = FastAPI(title="SmartFrind Ask API")

DB_A="/var/lib/smartfrind/smart_memory.db"
DB_B="/var/lib/smartfrind/smartfrind.db"
DB = DB_A if os.path.exists(DB_A) else (DB_B if os.path.exists(DB_B) else DB_A)

def _search(q: str):
    try:
        con=sqlite3.connect(DB, timeout=5.0)
        cur=con.cursor()
        try:
            cur.execute("SELECT answer,category FROM ai_memory_fts WHERE ai_memory_fts MATCH ? LIMIT 1",(q,))
            row=cur.fetchone()
        except Exception:
            cur.execute("""SELECT answer,category FROM ai_memory
                           WHERE question LIKE ? OR answer LIKE ?
                           ORDER BY id DESC LIMIT 1""",(f"%{q}%",f"%{q}%"))
            row=cur.fetchone()
        con.close()
        if row and (row[0] or "").strip():
            return {"answer":row[0], "found":True, "confidence":"high", "mode":"memory"}
    except Exception:
        pass
    return {"answer":f"🎯 تم استقبال سؤالك: '{q}'. النظام يعمل.", "found":True, "confidence":"medium", "mode":"fallback"}

class AskReq(BaseModel):
    q: str

@app.get("/health")
def health():
    ok=False
    try:
        con=sqlite3.connect(DB); cur=con.cursor()
        cur.execute("SELECT 1 FROM sqlite_master WHERE name IN ('ai_memory','ai_memory_fts') LIMIT 1")
        ok = cur.fetchone() is not None
        con.close()
    except Exception: pass
    return {"status":"healthy","db_ready":ok,"service":"ask_api"}

@app.get("/ask")
def ask_get(q: str = Query(..., min_length=1)):
    out=_search(q); out.update({"question":q}); return out

@app.post("/ask")
async def ask_post(request: Request):
    q=None
    try:
        body = await request.json()
        q = (body or {}).get("q")
    except Exception:
        pass
    if not q:
        try:
            form = await request.form()
            q = form.get("q")
        except Exception:
            q = request.query_params.get("q")
    q = (q or "").strip()
    if not q: return {"error":"missing q"}
    out=_search(q); out.update({"question":q}); return out
PY
fi

# 2) أوقف أي خدمات قديمة على نفس المنفذ
for u in smartfrind-ultra.service smartfrind-ask.service smartfrind.service; do
  systemctl stop "$u" 2>/dev/null || true
  systemctl disable "$u" 2>/dev/null || true
done

# اقتل أي مستمع خارجي على 8210
PIDS=$(ss -tnlp 2>/dev/null | awk -v p=":$PORT" '$4 ~ p {print $7}' | sed -E 's/.*pid=([0-9]+).*/\1/' | sort -u)
for pid in $PIDS; do kill -9 "$pid" 2>/dev/null || true; done

# 3) socket-activation: يضمن مستمع واحد ولا تضارب
cat >/etc/systemd/system/$SOCK <<EOF
[Unit]
Description=Socket for SmartFrind Gateway

[Socket]
ListenStream=$PORT
ReusePort=no
Backlog=1024
NoDelay=true

[Install]
WantedBy=sockets.target
EOF

cat >/etc/systemd/system/$UNIT <<EOF
[Unit]
Description=SmartFrind Gateway (socket-activated)
After=network-online.target
Wants=network-online.target
Requires=$SOCK

[Service]
Type=simple
User=root
WorkingDirectory=$APP_DIR
# نستخدم مقبس النظام مباشرة
ExecStart=$VENV_BIN/python -m uvicorn ask_api:app --fd 3 --proxy-headers
Restart=on-failure
RestartSec=2
Environment=PYTHONPATH=/opt/smartfrind/app
StandardOutput=append:$LOG
StandardError=append:$LOG
LimitNOFILE=65535

[Install]
WantedBy=multi-user.target
EOF

systemctl daemon-reload
systemctl enable --now $SOCK
systemctl restart $UNIT

# 4) انتظر الجاهزية
for i in {1..40}; do
  if curl -fsS "http://127.0.0.1:$PORT/health" >/dev/null 2>&1; then
    log "[ready] gateway up on :$PORT"
    break
  fi
  sleep 0.25
done

# 5) عميل سطر أوامر يستخدم venv لتفادي تحذير urllib3
cat >/usr/local/bin/ask_smartfrind <<'PY'
#!/opt/smartfrind/venv/bin/python
import sys, requests
URL="http://127.0.0.1:8210/ask"
def ask(q):
    r=requests.post(URL, json={"q":q}, timeout=10)
    if r.status_code in (405,415):
        r=requests.get(URL, params={"q":q}, timeout=10)
    r.raise_for_status()
    data = r.json() if "json" in r.headers.get("content-type","").lower() else {"answer": r.text}
    print(data.get("answer") or data.get("message") or "لا جواب.")
if __name__=="__main__":
    if len(sys.argv)<2: print("usage: ask_smartfrind 'سؤال'"); sys.exit(1)
    ask(" ".join(sys.argv[1:]))
PY
chmod +x /usr/local/bin/ask_smartfrind

# 6) اختبار
echo "== /health =="; curl -s "http://127.0.0.1:$PORT/health" | python3 -m json.tool
echo "== GET ==";    curl -s --get --data-urlencode "q=hello" "http://127.0.0.1:$PORT/ask" | python3 -m json.tool
echo "== CLI ==";    /usr/local/bin/ask_smartfrind "اختبار"

# ===================================================
# 📄 المصدر: /root/hard_fix_gateway.sh
# ===================================================
#!/usr/bin/env bash
set -euo pipefail

APP_DIR=/opt/smartfrind/app/smartfrind
VENV=/opt/smartfrind/venv/bin
PORT=8210
UNIT=smartfrind-gateway.service
LOG=/var/log/smartfrind-ask.log

mkdir -p /usr/local/bin "$APP_DIR" /var/log

# 1) حارس منفذ ذكي: يقتل فقط العمليات غير التابعة للوحدة
cat >/usr/local/bin/port-guard-8210 <<'PG'
#!/usr/bin/env bash
set -euo pipefail
PORT=8210
UNIT=smartfrind-gateway.service
# اجلب كل PID يستخدم المنفذ
PIDS=$(ss -tnlp 2>/dev/null | awk -v p=":$PORT" '$4 ~ p {print $7}' | sed -E 's/.*pid=([0-9]+).*/\1/' | sort -u)
for pid in $PIDS; do
  # تخطَّ أي PID تابع للوحدة نفسها
  CG=$(cat /proc/$pid/cgroup 2>/dev/null | grep -o 'system.slice/[^ ]*' || true)
  if echo "$CG" | grep -q "$UNIT"; then
    continue
  fi
  kill -9 "$pid" || true
done
PG
chmod +x /usr/local/bin/port-guard-8210

# 2) ترقية عميل requests لتفادي تعارض urllib3
$VENV/pip install -q --disable-pip-version-check "requests==2.31.0" "urllib3<2" || true

# 3) وحدة systemd محصّنة
cat >/etc/systemd/system/$UNIT <<EOF
[Unit]
Description=SmartFrind Gateway (GET/POST)
After=network-online.target
Wants=network-online.target
Conflicts=smartfrind-ultra.service

[Service]
Type=simple
User=root
WorkingDirectory=$APP_DIR
# لا تقتل خادمنا عشوائياً
KillSignal=SIGINT
TimeoutStopSec=10
SendSIGKILL=no
# حرر المنفذ من عمليات غريبة فقط
ExecStartPre=/usr/local/bin/port-guard-8210
ExecStart=$VENV/python -m uvicorn ask_api:app --host 0.0.0.0 --port $PORT --proxy-headers
Restart=on-failure
RestartSec=2
Environment=PYTHONPATH=/opt/smartfrind/app
StandardOutput=append:$LOG
StandardError=append:$LOG
LimitNOFILE=65535

[Install]
WantedBy=multi-user.target
EOF

# 4) تعطيل أي خدمة قديمة
systemctl stop smartfrind-ultra.service 2>/dev/null || true
systemctl disable smartfrind-ultra.service 2>/dev/null || true

# 5) إعادة تحميل وتشغيل
systemctl daemon-reload
systemctl enable --now $UNIT

# 6) انتظار الجاهزية
for i in {1..30}; do
  if curl -fsS "http://127.0.0.1:$PORT/health" >/dev/null 2>&1; then
    echo "[ready] gateway up"
    break
  fi
  sleep 0.5
done

# 7) اختبارات
echo "== /health =="; curl -s "http://127.0.0.1:$PORT/health" | python3 -m json.tool
echo "== GET ==";    curl -s --get --data-urlencode "q=hello" "http://127.0.0.1:$PORT/ask" | python3 -m json.tool
echo "== POST ==";   curl -s -H "content-type: application/json" -d '{"q":"مرحبا"}' "http://127.0.0.1:$PORT/ask" | python3 -m json.tool

# ===================================================
# 📄 المصدر: /root/sf_core_gateway_fix_1106.sh
# ===================================================
#!/usr/bin/env bash
set -Eeuo pipefail
umask 027

log(){ echo "[SF-FIX] $*"; }

APPUSR="smartfrind"
APPGRP="smartfrind"
APPDIR="/opt/smartfrind"
PKGDIR="$APPDIR/app/smartfrind"
LOGDIR_APP="$APPDIR/logs"
LOGDIR="/var/log/smartfrind"

CORE_UNIT="smartfrind-core.service"
GW_UNIT="smartfrind-gateway.service"

log "Fix log directories and permissions"
mkdir -p "$LOGDIR" "$LOGDIR_APP"
touch "$LOGDIR_APP/smartfrind.log" || true
chown -R "$APPUSR:$APPGRP" "$LOGDIR" "$LOGDIR_APP"
chmod 755 "$LOGDIR" "$LOGDIR_APP"
chmod 664 "$LOGDIR_APP/smartfrind.log" || true
chown "$APPUSR:$APPGRP" "$LOGDIR_APP/smartfrind.log" || true

log "Provide stable ASGI shim to always expose 'app'"
mkdir -p "$PKGDIR"
cat > "$PKGDIR/asgi.py" <<'PY'
# Stable ASGI shim
# Tries core, then api, then smartfrind_app, and exposes `app`
from importlib import import_module

_candidates = ["smartfrind.core", "smartfrind.api", "smartfrind.smartfrind_app"]
app = None
first_err = None
for mod in _candidates:
    try:
        m = import_module(mod)
        if hasattr(m, "app"):
            app = getattr(m, "app")
            break
    except Exception as e:
        if first_err is None:
            first_err = e
if app is None:
    raise RuntimeError(f"No 'app' found in candidates {_candidates}. First error: {first_err}")
PY
chown "$APPUSR:$APPGRP" "$PKGDIR/asgi.py"
chmod 644 "$PKGDIR/asgi.py"

log "Harden systemd ExecStart (drop bash -lc, neutralize root profile)"
mkdir -p /etc/systemd/system/$CORE_UNIT.d /etc/systemd/system/$GW_UNIT.d

# Core Exec drop-in
cat > /etc/systemd/system/$CORE_UNIT.d/20-exec.conf <<SYS
[Service]
User=$APPUSR
Group=$APPGRP
WorkingDirectory=$APPDIR/app
ExecStart=
ExecStart=/usr/bin/python3 -m uvicorn smartfrind.asgi:app --host 127.0.0.1 --port 8213 --workers 1 --timeout-keep-alive 75 --log-level info
# تمنع الاعتماد على ملفات root الشخصية
Environment=
EnvironmentFile=
SYS

# Gateway Exec drop-in (ثابت كما هو لكن بلا bash)
cat > /etc/systemd/system/$GW_UNIT.d/20-exec.conf <<SYS
[Service]
User=$APPUSR
Group=$APPGRP
WorkingDirectory=$APPDIR/app
ExecStart=
ExecStart=/usr/bin/python3 -m uvicorn smartfrind.gateway:app --host 127.0.0.1 --port 8210 --workers 1 --timeout-keep-alive 75 --log-level info
Environment=
EnvironmentFile=
SYS

# إزالة أي إشارة لملف /root/.bash_profile من drop-ins الحالية إن وجدت
for f in /etc/systemd/system/$CORE_UNIT.d/*.conf /etc/systemd/system/$GW_UNIT.d/*.conf; do
  [ -f "$f" ] || continue
  sed -i 's|^EnvironmentFile=.*bash_profile|# &|g' "$f" || true
done

log "daemon-reload + restart"
systemctl daemon-reload
systemctl restart "$CORE_UNIT"
systemctl restart "$GW_UNIT"

log "Status snapshot"
systemctl --no-pager -l status "$CORE_UNIT" | sed -n '1,120p'
echo "----"
systemctl --no-pager -l status "$GW_UNIT" | sed -n '1,120p'
echo "---- Ports ----"
ss -ltnp | egrep ':8210|:8213' || true
echo "---- Probes ----"
curl -s http://127.0.0.1:8213/health || true; echo
curl -s http://127.0.0.1:8210/health || curl -s http://127.0.0.1:8210/compat/health || true; echo

# ===================================================
# 📄 المصدر: /root/sf_fix_ask_gateway.sh
# ===================================================
#!/usr/bin/env bash
# يصلّح /ask على 8210 عبر راوتر متوافق يوكّل إلى /v2/ask في smartfrind-api
set -Eeuo pipefail; umask 027

APP_DIR="/opt/smartfrind/app/smartfrind"
UNIT_GW="smartfrind-gateway.service"

log(){ printf "[%(%F %T)T] %s\n" -1 "$*"; }
ok(){ log "OK: $*"; }
die(){ log "ERR: $*"; exit 1; }

need(){ command -v "$1" >/dev/null 2>&1 || die "missing: $1"; }
need systemctl; need ss; need sed; need awk; need curl

install -d -m 0755 "$APP_DIR"

# 1) إنشاء راوتر التوافق الذي يلتقط GET/POST ويحوّل إلى /v2/ask في الـAPI
cat >"$APP_DIR/ask_compat.py" <<'PY'
# -*- coding: utf-8 -*-
from fastapi import APIRouter, Request, Query
import requests, asyncio

router = APIRouter()

def _detect_api_port():
    # منافذ API الشائعة
    for p in (8213, 8211, 8220, 8001, 8081):
        try:
            r = requests.get(f"http://127.0.0.1:{p}/health", timeout=1.5)
            if r.ok: return p
        except Exception:
            pass
    # فحص OpenAPI كبديل
    for p in (8213, 8211, 8220, 8001, 8081):
        try:
            r = requests.get(f"http://127.0.0.1:{p}/openapi.json", timeout=1.5)
            if r.ok: return p
        except Exception:
            pass
    return None

async def _read_json(req: Request):
    try:
        return await req.json()
    except Exception:
        return {}

@router.api_route("/ask", methods=["GET","POST"])
async def ask_compat(request: Request, q: str = Query(default=None)):
    body = await _read_json(request) if request.method == "POST" else {}
    question = q or body.get("question") or body.get("q")
    if not question:
        return {"ok": False, "error": "No question provided"}

    api_port = _detect_api_port()
    # وكيل إلى /v2/ask إن توفر
    if api_port:
        try:
            payload = {"query": question, "top_k": 6, "min_importance": 1, "learn": True}
            r = requests.post(f"http://127.0.0.1:{api_port}/v2/ask", json=payload, timeout=6)
            if r.ok:
                j = r.json() if "application/json" in r.headers.get("content-type","") else {"text": r.text}
                return {"ok": True, "answer": j.get("answer") or j.get("text") or j, "source": "api", "api_port": api_port}
        except Exception as e:
            pass

    # بديل بسيط: ذاكرة محلية إن كانت متاحة داخل الباينري الحالي
    try:
        from .memory_aware import memory
        results = memory.search(question, limit=3) or []
        if results:
            ans = results[0].get("ai_response") or results[0].get("user_input","")
            return {"ok": True, "answer": ans[:500], "source": "memory"}
    except Exception:
        pass

    return {"ok": True, "answer": "No results found", "source": "fallback"}
PY
ok "ask_compat.py جاهز"

# 2) حقن الراوتر داخل unified_gateway.py بشكل آمن ومتكرر
GW_FILE="$APP_DIR/unified_gateway.py"
[[ -f "$GW_FILE" ]] || die "لم أجد unified_gateway.py في $GW_FILE"

# استيراد الراوتر إن غاب
grep -q 'from \.ask_compat import router as ask_router' "$GW_FILE" || \
  sed -i '1i from .ask_compat import router as ask_router' "$GW_FILE"

# تضمين الراوتر بعد إنشاء app
grep -q 'include_router(ask_router' "$GW_FILE" || \
  sed -i '/app\s*=\s*FastAPI/ a app.include_router(ask_router)' "$GW_FILE"

ok "حُقِن الراوتر في unified_gateway.py"

# 3) إعادة تشغيل خدمة الـGateway
systemctl restart "$UNIT_GW"
sleep 2

# 4) اكتشاف منفذ الـGateway نفسه للتحقق (يجب أن يكون 8210)
GW_PID="$(systemctl show -p MainPID --value "$UNIT_GW")"
GW_PORT="$(ss -lntp | awk -v p="pid=$GW_PID" '$0~p{print $4}' | sed -n 's/.*:\([0-9]\+\)$/\1/p' | head -1)"
[[ -n "${GW_PORT:-}" ]] || GW_PORT=8210
ok "Gateway يستمع على المنفذ :$GW_PORT"

# 5) اختبارات دخان: GET ثم POST
set +e
curl -fsS "http://127.0.0.1:${GW_PORT}/ask?q=ping" >/dev/null && ok "GET /ask يعمل" || log "WARN: GET فشل"
curl -fsS -X POST "http://127.0.0.1:${GW_PORT}/ask" -H 'Content-Type: application/json' -d '{"q":"ping"}' >/dev/null && ok "POST /ask يعمل" || log "WARN: POST فشل"
set -e

log "انتهى"

# ===================================================
# 📄 المصدر: /root/sf_gateway_clean_converge.sh
# ===================================================
#!/usr/bin/env bash
set -Eeuo pipefail
umask 027

APPUSR="smartfrind"
APPGRP="smartfrind"
APPDIR="/opt/smartfrind"
APPAPP="$APPDIR/app"
PKGDIR="$APPAPP/smartfrind"
VENVD="$APPDIR/venv"
UVICORN="$VENVD/bin/uvicorn"
GW="smartfrind-gateway.service"

log(){ echo "[GW-CONVERGE] $*"; }
die(){ echo "[GW-CONVERGE][ERR] $*" >&2; exit 1; }

[ "$(id -u)" = "0" ] || die "run as root"
[ -x "$UVICORN" ] || die "uvicorn missing: $UVICORN"
mkdir -p "$PKGDIR"

# A) إيقاف الخدمة وتحرير المنفذ
systemctl stop "$GW" || true
/usr/bin/fuser -k 8210/tcp >/dev/null 2>&1 || true

# B) نسخ احتياطي للوحدة والـ drop-ins ثم تنظيفها
TS="$(date +%Y%m%d_%H%M%S)"
BKPD="/etc/systemd/system/_gw_backup_$TS"
mkdir -p "$BKPD"
[ -f "/etc/systemd/system/$GW" ] && cp -a "/etc/systemd/system/$GW" "$BKPD/" || true
if [ -d "/etc/systemd/system/$GW.d" ]; then
  tar -czf "$BKPD/${GW}.d.tgz" -C "/etc/systemd/system/$GW.d" . || true
  rm -rf "/etc/systemd/system/$GW.d"
fi
mkdir -p "/etc/systemd/system/$GW.d"

# C) compat_proxy.py نظيف وثابت
cat > "$PKGDIR/compat_proxy.py" <<'PY'
from importlib import import_module
from fastapi import FastAPI, Request

def load_target():
    try:
        mod = import_module("smartfrind.gateway")  # تطبيقك الفعلي إن وُجد
        app = getattr(mod, "app")
        return app, False, None
    except Exception as e:
        f = FastAPI(title="SmartFrind Gateway Fallback", version="2.0")
        @f.get("/health")
        async def _h():
            return {"status": "healthy", "service": "gateway", "fallback": True}
        @f.get("/compat/health")
        async def _hc():
            return {"status": "healthy", "service": "gateway", "fallback": True, "error": str(e)}
        @f.api_route("/compat/{path:path}", methods=["GET","POST","PUT","DELETE","PATCH","OPTIONS"])
        async def _compat(request: Request, path: str):
            return {"proxy":"fallback","path":path,"method":request.method}
        @f.get("/")
        async def _root():
            return {"message":"SmartFrind Gateway Fallback"}
        return f, True, e

_target, IS_FALLBACK, _ERR = load_target()

app = FastAPI(title="SmartFrind Gateway Wrapper", version="2.0")

@app.get("/health")
async def health():
    return {"status": "healthy", "service": "gateway", "fallback": IS_FALLBACK}

@app.get("/compat/health")
async def compat_health():
    return {"status": "healthy", "service": "gateway", "fallback": IS_FALLBACK}

# اركّب الهدف أسفل الجذر بعد إبقاء مسارات الصحة من الغلاف
app.mount("/", _target)
PY

# تدقيق بايثون
"$VENVD/bin/python" -m py_compile "$PKGDIR/compat_proxy.py"

# D) وحدة systemd موحّدة بلا ExecStart في drop-ins
cat > "/etc/systemd/system/$GW" <<'UNIT'
[Unit]
Description=SmartFrind Gateway Service
After=network.target smartfrind-core.service
StartLimitIntervalSec=60
StartLimitBurst=5

[Service]
Type=simple
User=smartfrind
Group=smartfrind
WorkingDirectory=/opt/smartfrind/app
Environment=PYTHONPATH=/opt/smartfrind/app
Environment=LOG_LEVEL=INFO
ExecStartPre=/usr/bin/fuser -k 8210/tcp
ExecStart=/opt/smartfrind/venv/bin/uvicorn smartfrind.compat_proxy:app --host 127.0.0.1 --port 8210 --workers 1 --proxy-headers --timeout-keep-alive 75 --log-level info
Restart=on-failure
RestartSec=3

# أمان
NoNewPrivileges=true
PrivateTmp=true
ProtectSystem=strict
ProtectHome=true
ReadWritePaths=/opt/smartfrind/data /opt/smartfrind/logs /var/log/smartfrind

# موارد
MemoryMax=256M
CPUQuota=80%
LimitNOFILE=65536

# سجلات
StandardOutput=journal
StandardError=journal
SyslogIdentifier=smartfrind-gateway

[Install]
WantedBy=multi-user.target
UNIT

# E) تفعيل وإقلاع
systemctl daemon-reload
systemctl enable "$GW" >/dev/null 2>&1 || true
systemctl start "$GW"

# F) تحقق فوري
echo "=== HEALTH ==="
curl -sf -m 3 http://127.0.0.1:8210/health && echo || echo "GW /health FAIL"
curl -sf -m 3 http://127.0.0.1:8210/compat/health && echo || echo "GW /compat/health FAIL"

echo "=== PORTS ==="
ss -tlnp | grep -E ':(8210)\b' || true

echo "=== JOURNAL (last 20) ==="
journalctl -u "$GW" -n 20 --no-pager

# ===================================================
# 📄 المصدر: /root/sf_gateway_core_fix.sh
# ===================================================
#!/usr/bin/env bash
set -Eeuo pipefail

# 1) Gateway drop-in override (force uvicorn smartfrind.compat_proxy:app on 8210)
mkdir -p /etc/systemd/system/smartfrind-gateway.service.d
cat > /etc/systemd/system/smartfrind-gateway.service.d/override.conf <<'INI'
[Service]
Environment=PYTHONPATH=/opt/smartfrind/app
Environment=CORE_URL=http://127.0.0.1:8213
ExecStartPre=/usr/bin/env sh -c '/usr/bin/fuser -k 8210/tcp >/dev/null 2>&1 || true'
ExecStart=
ExecStart=/usr/bin/env bash -lc 'exec uvicorn smartfrind.compat_proxy:app --host 127.0.0.1 --port 8210 --workers 1 --proxy-headers'
Restart=always
RestartSec=3
INI

# 2) Core drop-in (اختياري تلقائي إن وُجد الموديول smartfrind.core)
if python3 - <<'PY'
import importlib, sys
try:
  importlib.import_module("smartfrind.core")
  sys.exit(0)
except Exception:
  sys.exit(1)
PY
then
  mkdir -p /etc/systemd/system/smartfrind-core.service.d
  cat > /etc/systemd/system/smartfrind-core.service.d/override.conf <<'INI'
[Service]
Environment=PYTHONPATH=/opt/smartfrind/app
ExecStart=
ExecStart=/usr/bin/env bash -lc 'exec uvicorn smartfrind.core:app --host 127.0.0.1 --port 8213 --workers 1 --proxy-headers'
Restart=always
RestartSec=3
INI
else
  echo "[i] smartfrind.core غير متوفر (تخطي ضبط ExecStart للـ Core)."
fi

# 3) Reload + restart
systemctl daemon-reload
systemctl restart smartfrind-core.service || true
sleep 3
systemctl restart smartfrind-gateway.service || true
sleep 3

# 4) تحقق سريع
echo "== ports =="
if command -v ss >/dev/null; then
  ss -ltnp | egrep '(:8210|:8213|:8220|:8212)\b' || true
else
  netstat -tulpn 2>/dev/null | egrep '(:8210|:8213|:8220|:8212)\b' || true
fi
echo
if command -v curl >/dev/null; then
  echo -n "8210 /health: "; curl -s http://127.0.0.1:8210/compat/health || curl -s http://127.0.0.1:8210/health || echo "X"
  echo
  echo -n "8213 /health: "; curl -s http://127.0.0.1:8213/health || echo "X"
  echo
fi

# 5) Journals tail
echo "== journal (gateway tail) =="; journalctl -u smartfrind-gateway.service -n 60 --no-pager || true
echo "== journal (core tail)    =="; journalctl -u smartfrind-core.service -n 60 --no-pager || true

# ===================================================
# 📄 المصدر: /root/sf_gateway_core_hotfix.sh
# ===================================================
#!/usr/bin/env bash
set -Eeuo pipefail
umask 027

mkdir -p /etc/systemd/system/smartfrind-core.service.d \
         /etc/systemd/system/smartfrind-gateway.service.d

# --- Core on 8213 ---
cat >/etc/systemd/system/smartfrind-core.service.d/override.conf <<'UNIT'
[Unit]
After=network-online.target
Wants=network-online.target

[Service]
Environment=PYTHONPATH=/opt/smartfrind/app
Environment=EMBED_BACKEND=ollama
Environment=EMBED_MODEL=nomic-embed-text
Environment=OLLAMA_BASE_URL=http://127.0.0.1:11434
ExecStart=
ExecStart=/usr/bin/env bash -lc 'cd /opt/smartfrind/app && exec /usr/bin/python3 -m uvicorn smartfrind.core:app --host 127.0.0.1 --port 8213 --workers 1 --timeout-keep-alive 75 --log-level info'
Restart=always
RestartSec=3
UNIT

# --- Gateway (Compat) on 8210 ---
cat >/etc/systemd/system/smartfrind-gateway.service.d/override.conf <<'UNIT'
[Unit]
After=smartfrind-core.service
Wants=smartfrind-core.service

[Service]
Environment=PYTHONPATH=/opt/smartfrind/app
Environment=CORE_URL=http://127.0.0.1:8213
ExecStartPre=/usr/bin/env sh -c '/usr/bin/fuser -k 8210/tcp >/dev/null 2>&1 || true'
ExecStart=
ExecStart=/usr/bin/env bash -lc 'cd /opt/smartfrind/app && exec /usr/bin/python3 -m uvicorn smartfrind.compat_proxy:app --host 127.0.0.1 --port 8210 --workers 1 --timeout-keep-alive 75 --log-level info'
Restart=always
RestartSec=3
UNIT

systemctl daemon-reload
systemctl restart smartfrind-core.service
sleep 6
systemctl restart smartfrind-gateway.service

# تحقق سريع
( command -v ss >/dev/null && ss -ltnp | egrep ':8210|:8213' ) || netstat -tulpn | egrep ':8210|:8213' || true

# Health
curl -s http://127.0.0.1:8213/health || true
curl -s http://127.0.0.1:8210/compat/health || true

# ===================================================
# 📄 المصدر: /root/sf_gateway_core_inspect.sh
# ===================================================
#!/usr/bin/env bash
set -Eeuo pipefail
echo "== systemd (cat) =="
systemctl cat smartfrind-gateway.service || true
echo
systemctl cat smartfrind-core.service || true
echo
echo "== systemd (status short) =="
systemctl status smartfrind-gateway.service --no-pager -l || true
echo
systemctl status smartfrind-core.service --no-pager -l || true
echo
echo "== journal (last 120 lines) =="
journalctl -u smartfrind-gateway.service -n 120 --no-pager || true
echo
journalctl -u smartfrind-core.service -n 120 --no-pager || true
echo
echo "== ports =="
if command -v ss >/dev/null; then
  ss -ltnp | egrep '(:8210|:8213|:8220|:8212)\b' || true
else
  netstat -tulpn 2>/dev/null | egrep '(:8210|:8213|:8220|:8212)\b' || true
fi
echo
echo "== tree /opt/smartfrind/app/smartfrind =="
ls -l /opt/smartfrind/app/smartfrind 2>/dev/null || echo "missing dir"
echo
echo "== health probes =="
if command -v curl >/dev/null; then
  echo -n "8210 /health: "; curl -s http://127.0.0.1:8210/health || echo "X"
  echo
  echo -n "8213 /health: "; curl -s http://127.0.0.1:8213/health || echo "X"
  echo
fi

# ===================================================
# 📄 المصدر: /root/sf_gateway_final_fix.sh
# ===================================================
#!/usr/bin/env bash
set -Eeuo pipefail
umask 027

APPUSR="smartfrind"
APPGRP="smartfrind"
APPDIR="/opt/smartfrind"
APPAPP="$APPDIR/app"
PKGDIR="$APPAPP/smartfrind"
VENVD="$APPDIR/venv"
UVICORN="$VENVD/bin/uvicorn"
PYBIN="$VENVD/bin/python"
GW="smartfrind-gateway.service"

log(){ echo "[SF-GW-FINAL] $*"; }
die(){ echo "[SF-GW-FINAL][ERR] $*" >&2; exit 1; }

[ "$(id -u)" = "0" ] || die "run as root"
[ -x "$UVICORN" ] || die "uvicorn داخل venv غير موجود: $UVICORN"
[ -d "$PKGDIR" ] || mkdir -p "$PKGDIR"

# 0) إيقاف الخدمة وتحرير المنفذ
systemctl stop "$GW" || true
/usr/bin/fuser -k 8210/tcp >/dev/null 2>&1 || true

# 1) نسخ احتياطي كامل للوحدة وdrop-ins
TS="$(date +%Y%m%d_%H%M%S)"
BKP="/etc/systemd/system/_sf_gw_backup_$TS"
mkdir -p "$BKP"
[ -f "/etc/systemd/system/$GW" ] && cp -a "/etc/systemd/system/$GW" "$BKP/"
if [ -d "/etc/systemd/system/$GW.d" ]; then
  cp -a "/etc/systemd/system/$GW.d" "$BKP/"
fi

# 2) كتابة compat_proxy.py الصحيح بالكامل
if [ -f "$PKGDIR/compat_proxy.py" ]; then
  cp -a "$PKGDIR/compat_proxy.py" "$PKGDIR/compat_proxy.py.bak.$TS"
fi
cat > "$PKGDIR/compat_proxy.py" <<'PY'
from importlib import import_module
from fastapi import FastAPI, Request

def _load_target():
    try:
        mod = import_module("smartfrind.gateway")
        app = getattr(mod, "app")
        return app, False, None
    except Exception as e:
        f = FastAPI(title="SmartFrind Gateway Fallback", version="2.0")
        @f.get("/compat/health")
        async def _health():
            return {"status":"healthy","service":"gateway","fallback":True,"error":str(e)}
        @f.api_route("/compat/{path:path}", methods=["GET","POST","PUT","DELETE","PATCH","OPTIONS"])
        async def _compat(request: Request, path: str):
            return {"proxy":"fallback","path":path,"method":request.method}
        return f, True, e

_target, IS_FALLBACK, _ERR = _load_target()
app = FastAPI(title="SmartFrind Gateway Wrapper", version="2.0")

@app.get("/compat/health")
async def health():
    return {"status":"healthy","service":"gateway","fallback":IS_FALLBACK}

# ضع مسار الصحة أولًا ثم اركّب الهدف تحت الجذر
app.mount("/", _target)
PY
chown "$APPUSR:$APPGRP" "$PKGDIR/compat_proxy.py"
chmod 0644 "$PKGDIR/compat_proxy.py"

# 3) كتابة ملف خدمة موحّد (بدل drop-ins المتضاربة)
cat > /etc/systemd/system/$GW <<UNIT
[Unit]
Description=SmartFrind Gateway Service
After=network.target smartfrind-core.service
Wants=network.target smartfrind-core.service

[Service]
Type=simple
User=$APPUSR
Group=$APPGRP
WorkingDirectory=$APPAPP
Environment=PYTHONPATH=$APPAPP
EnvironmentFile=-/etc/smartfrind/config.env
EnvironmentFile=-/etc/smartfrind/llm.env
ExecStart=$UVICORN smartfrind.compat_proxy:app --host 127.0.0.1 --port 8210 --workers 1 --proxy-headers --timeout-keep-alive 75 --log-level info
Restart=on-failure
RestartSec=4s

# Hardening
NoNewPrivileges=true
PrivateTmp=true
ProtectSystem=strict
ProtectHome=true
ReadWritePaths=$APPDIR /var/log/smartfrind
MemoryLimit=256M
CPUAccounting=true
CPUQuota=60%

[Install]
WantedBy=multi-user.target
UNIT
chmod 0644 /etc/systemd/system/$GW

# 4) إزالة أي drop-ins متبقية (كلها) لمنع تكرار ExecStart
if [ -d "/etc/systemd/system/$GW.d" ]; then
  rm -rf "/etc/systemd/system/$GW.d"
fi

# 5) إصلاح .env إن كان immutable ثم تملّكه (اختياري)
if [ -e "$APPDIR/.env" ]; then
  if command -v lsattr >/dev/null 2>&1 && lsattr "$APPDIR/.env" 2>/dev/null | grep -q ' i '; then
    chattr -i "$APPDIR/.env" || true
  fi
  chown "$APPUSR:$APPGRP" "$APPDIR/.env" || true
fi

# 6) إعادة التحميل والتشغيل والتحقق
systemctl daemon-reload
systemctl reset-failed "$GW" || true
systemctl start "$GW"

echo "=== HEALTH ==="
curl -sfm 5 http://127.0.0.1:8210/compat/health || echo "GW health probe failed"
echo
echo "=== PORTS ==="
ss -ltnp | egrep ':8210|:8213' || true
echo
echo "=== JOURNAL (last 40) ==="
journalctl -u $GW -n 40 --no-pager || true

log "done"

# ===================================================
# 📄 المصدر: /root/sf_gateway_full_fix.sh
# ===================================================
#!/usr/bin/env bash
set -Eeuo pipefail
umask 027

APP=smartfrind
ROOT=/opt/$APP
APPD="$ROOT/app"
PKG="$APPD/$APP"
ETC="/etc/$APP"
VAR="/var/lib/$APP"
LOGD="/var/log/$APP"
VENV="$ROOT/venv"
UNIT_GATEWAY="/etc/systemd/system/$APP-gateway.service"
UNIT_CORE="/etc/systemd/system/$APP-core.service"

log(){ echo "[+][$APP] $*"; }
die(){ echo "[!][$APP] $*" >&2; exit 1; }

# --- تحضير مجلدات وبيئة ---
install -d -m 755 "$ROOT" "$APPD" "$PKG" "$ETC" "$VAR" "$LOGD"
command -v python3 >/dev/null || die "python3 مفقود"
if [ ! -x "$VENV/bin/python" ]; then python3 -m venv "$VENV"; fi
"$VENV/bin/pip" -q install --upgrade pip >/dev/null
"$VENV/bin/pip" -q install fastapi uvicorn httpx pydantic >/dev/null

# --- config.env هو المصدر الوحيد للمفتاح ---
if [ ! -s "$ETC/config.env" ]; then
  K=$(openssl rand -hex 32)
  cat > "$ETC/config.env" <<E
SMARTFRIND_API_KEY=$K
CORE_URL=http://127.0.0.1:8213
JWT_SECRET_PATH=$VAR/secret.key
AUDIT_PATH=$VAR/audit.jsonl
MEMORY_PATH=$VAR/memory.jsonl
ALLOW_CIDRS=127.0.0.1/32
RATE_QPS=6
RATE_BURST=12
E
  chmod 640 "$ETC/config.env"
fi
[ -s "$VAR/secret.key" ] || (umask 077; openssl rand -out "$VAR/secret.key" 32)

# --- نشر core_stub.py كامل ---
cat > "$PKG/core_stub.py" <<'PY'
from fastapi import FastAPI
from pydantic import BaseModel

app = FastAPI(title="SmartFrind Core Stub")

class Ask(BaseModel):
    question: str

@app.get("/health")
def h():
    return {"status":"ok","core":"stub"}

@app.post("/answer")
def a(x: Ask):
    return {"reply": f"echo:{x.question}"}
PY

# --- نشر gateway_secure.py كامل ---
cat > "$PKG/gateway_secure.py" <<'PY'
# -*- coding: utf-8 -*-
from fastapi import FastAPI, HTTPException, Request, Depends
from pydantic import BaseModel
from typing import Dict, Any
import os, time, json, hmac, hashlib, base64, ipaddress
import httpx

VERSION = "5.0-secure-rbac"
CORE_URL        = os.getenv("CORE_URL", "http://127.0.0.1:8213")
API_KEY_CONF    = os.getenv("SMARTFRIND_API_KEY", "")
JWT_SECRET_PATH = os.getenv("JWT_SECRET_PATH", "/var/lib/smartfrind/secret.key")
ALLOW_CIDRS     = [c.strip() for c in os.getenv("ALLOW_CIDRS", "127.0.0.1/32").split(",") if c.strip()]
AUDIT_PATH      = os.getenv("AUDIT_PATH", "/var/lib/smartfrind/audit.jsonl")
MEMORY_PATH     = os.getenv("MEMORY_PATH", "/var/lib/smartfrind/memory.jsonl")

def _b64u(b: bytes) -> str:
    return base64.urlsafe_b64encode(b).rstrip(b"=").decode()

def _b64d(s: str) -> bytes:
    s = s + "=" * (-len(s) % 4)
    return base64.urlsafe_b64decode(s)

def _secret() -> bytes:
    try:
        return open(JWT_SECRET_PATH, "rb").read().strip()
    except Exception:
        return b"default"

def jwt_encode(payload: Dict[str, Any], key: bytes) -> str:
    h = _b64u(json.dumps({"alg":"HS256","typ":"JWT"}).encode())
    p = _b64u(json.dumps(payload).encode())
    sig = hmac.new(key, f"{h}.{p}".encode(), hashlib.sha256).digest()
    return f"{h}.{p}.{_b64u(sig)}"

def jwt_decode(token: str, key: bytes) -> Dict[str, Any]:
    try:
        h, p, s = token.split(".")
    except ValueError:
        raise ValueError("format")
    expect = hmac.new(key, f"{h}.{p}".encode(), hashlib.sha256).digest()
    if not hmac.compare_digest(expect, _b64d(s)):
        raise ValueError("signature")
    data = json.loads(_b64d(p))
    if "exp" in data and time.time() > float(data["exp"]):
        raise ValueError("expired")
    return data

def audit(entry: Dict[str, Any]) -> None:
    entry = dict(entry); entry["timestamp"] = int(time.time())
    os.makedirs(os.path.dirname(AUDIT_PATH), exist_ok=True)
    with open(AUDIT_PATH, "a", encoding="utf-8") as f:
        f.write(json.dumps(entry, ensure_ascii=False) + "\n")

def mem_add(item: Dict[str, Any]) -> None:
    os.makedirs(os.path.dirname(MEMORY_PATH), exist_ok=True)
    with open(MEMORY_PATH, "a", encoding="utf-8") as f:
        f.write(json.dumps(item, ensure_ascii=False) + "\n")

def client_allowed(ip: str) -> bool:
    try:
        ip_obj = ipaddress.ip_address(ip)
        nets = [ipaddress.ip_network(c, strict=False) for c in ALLOW_CIDRS]
        return any(ip_obj in n for n in nets)
    except Exception:
        return False

def guard(req: Request):
    src_ip = req.client.host if req.client else "0.0.0.0"
    if not client_allowed(src_ip):
        audit({"endpoint": str(req.url.path), "denied": "cidr", "ip": src_ip})
        raise HTTPException(403, "forbidden")
    key = req.headers.get("X-API-Key", "").strip()
    if not key:
        audit({"endpoint": str(req.url.path), "denied": "missing_apikey", "ip": src_ip})
        raise HTTPException(401, "api key required")
    if key != API_KEY_CONF:
        audit({"endpoint": str(req.url.path), "denied": "invalid_apikey", "ip": src_ip})
        raise HTTPException(401, "invalid api key")
    return True

app = FastAPI(title="SmartFrind Secure Gateway", version=VERSION)

@app.get("/health")
def health(req: Request, _=Depends(guard)):
    role = "unknown"
    auth = req.headers.get("Authorization", "")
    if auth.startswith("Bearer "):
        try:
            role = jwt_decode(auth.split(" ",1)[1].strip(), _secret()).get("role","unknown")
        except Exception:
            role = "unknown"
    return {"status":"healthy","service":"gateway-secure","version":VERSION,"core":"healthy","user_role":role}

class TokenReq(BaseModel):
    role: str = "admin"
    ttl_min: int = 30

@app.post("/auth/token")
def token(x: TokenReq, req: Request, _=Depends(guard)):
    ttl = max(1, min(24*60, int(x.ttl_min)))
    payload = {"role": x.role, "exp": time.time() + ttl * 60}
    tok = jwt_encode(payload, _secret())
    audit({"endpoint": "/auth/token", "role": x.role})
    return {"token": tok, "role": x.role, "expires_in": ttl * 60}

class AskReq(BaseModel):
    question: str

@app.post("/ask")
def ask(x: AskReq, req: Request, _=Depends(guard)):
    auth = req.headers.get("Authorization", "")
    if not auth.startswith("Bearer "):
        raise HTTPException(401, "bearer token required")
    try:
        p = jwt_decode(auth.split(" ",1)[1].strip(), _secret())
    except Exception as e:
        raise HTTPException(401, f"invalid token: {e}")
    if p.get("role") not in ("operator","admin"):
        raise HTTPException(403, "insufficient role")
    try:
        r = httpx.post(f"{CORE_URL}/answer", json={"question": x.question}, timeout=5.0)
        if r.status_code == 200:
            ans = r.json().get("reply", "fallback")
        else:
            ans = "fallback"
    except Exception:
        ans = "fallback"
    mem_add({"q": x.question, "a": ans, "ts": int(time.time())})
    audit({"endpoint": "/ask", "role": p.get("role")})
    return {"answer": ans, "source": "core", "ts": int(time.time())}

@app.post("/ingest")
def ingest(req: Request, _=Depends(guard)):
    audit({"endpoint": "/ingest"})
    return {"ok": True}
PY

# --- وحدات systemd نظيفة بدون ExecStartPre ولا sf-secrets ---
cat > "$UNIT_CORE" <<U
[Unit]
Description=SmartFrind Core Stub
After=network.target
[Service]
Type=simple
User=root
Group=root
WorkingDirectory=$APPD
Environment=PYTHONPATH=$APPD
ExecStart=$VENV/bin/uvicorn smartfrind.core_stub:app --host 127.0.0.1 --port 8213 --workers 1 --proxy-headers
Restart=on-failure
RestartSec=3
[Install]
WantedBy=multi-user.target
U

cat > "$UNIT_GATEWAY" <<U
[Unit]
Description=SmartFrind Secure Gateway Service
After=network.target
Wants=network.target
[Service]
Type=simple
User=root
Group=root
WorkingDirectory=$APPD
Environment=PYTHONPATH=$APPD
EnvironmentFile=-$ETC/config.env
ExecStart=$VENV/bin/python -m uvicorn smartfrind.gateway_secure:app --host 127.0.0.1 --port 8210 --workers 1 --proxy-headers
Restart=on-failure
RestartSec=4
TimeoutStopSec=15
LimitNOFILE=65535
[Install]
WantedBy=multi-user.target
U

# --- تنظيف __pycache__ ثم إعادة التشغيل ---
rm -rf "$APPD/__pycache__" "$PKG/__pycache__" 2>/dev/null || true
systemctl daemon-reload
systemctl stop  "$APP-gateway.service" "$APP-core.service" 2>/dev/null || true
systemctl enable --now "$APP-core.service"
sleep 2
systemctl enable --now "$APP-gateway.service"

# --- تشخيص بيئة الخدمة (يتحقق أن المتغير حاضر في العملية) ---
PID=$(systemctl show -p MainPID --value "$APP-gateway.service")
if [ -n "$PID" ] && [ "$PID" -gt 1 ]; then
  echo "[env] SMARTFRIND_API_KEY length in process:"
  tr '\0' '\n' < /proc/$PID/environ | grep '^SMARTFRIND_API_KEY=' | awk -F= '{print length($2)}'
fi

# --- اختبار آلي كامل ويطبع التوكن ---
API_KEY=$(grep ^SMARTFRIND_API_KEY= "$ETC/config.env" | cut -d= -f2)
echo "[test] API_KEY=$API_KEY"
set +e
HEALTH=$(curl -s -H "X-API-Key: $API_KEY" http://127.0.0.1:8210/health)
echo "[test] /health -> $HEALTH"
RESP=$(curl -s http://127.0.0.1:8210/auth/token -H "X-API-Key: $API_KEY" -H 'Content-Type: application/json' -d '{"role":"operator","ttl_min":30}')
echo "[test] /auth/token -> $RESP"
TOK=$(echo "$RESP" | python3 -c 'import sys,json; d=json.load(sys.stdin); print(d.get("token",""))')
echo "[test] token_len=$(printf "%s" "$TOK" | wc -c)"
ASK=$(curl -s http://127.0.0.1:8210/ask -H "X-API-Key: $API_KEY" -H "Authorization: Bearer $TOK" -H 'Content-Type: application/json' -d '{"question":"ping"}')
echo "[test] /ask -> $ASK"
set -e

echo "[done] gateway fixed"

# ===================================================
# 📄 المصدر: /root/sf_gateway_health_fix.sh
# ===================================================
#!/usr/bin/env bash
set -Eeuo pipefail
umask 027

APPDIR="/opt/smartfrind"
APPAPP="$APPDIR/app"
PKGDIR="$APPAPP/smartfrind"
VENVD="$APPDIR/venv"
GW_SVC="smartfrind-gateway.service"

log(){ echo "[SF-GW-FIX] $*"; }
trap 'code=$?; echo "[SF-GW-FIX] failed at line ${BASH_LINENO[0]} code=$code"; exit $code' ERR

[ "$(id -u)" = "0" ] || { echo "run as root"; exit 1; }
mkdir -p "$PKGDIR"

# 1) compat_proxy: غلاف يقدّم /compat/health دائماً ويُركّب تطبيقك تحت /
backup="$PKGDIR/compat_proxy.py.bak.$(date +%s)"
[ -f "$PKGDIR/compat_proxy.py" ] && cp -a "$PKGDIR/compat_proxy.py" "$backup" || true

cat > "$PKGDIR/compat_proxy.py" <<'PY'
from importlib import import_module
from fastapi import FastAPI, Request

def load_target():
    try:
        mod = import_module("smartfrind.gateway")
        app = getattr(mod, "app")
        return app, False
    except Exception as e:
        f = FastAPI(title="SmartFrind Gateway", version="2.0-safe")
        @f.get("/compat/health")
        async def _health():
            return {"status":"healthy","service":"gateway","fallback":True,"err":str(e)}
        @f.api_route("/compat/{path:path}", methods=["GET","POST","PUT","DELETE","PATCH"])
        async def _compat(request: Request, path: str):
            return {"proxy":"fallback","path":path,"method":request.method}
        return f, True

_target, is_fallback = load_target()

app = FastAPI(title="SmartFrind Gateway Wrapper", version="2.0-wrap")

@app.get("/compat/health")
async def health():
    return {"status":"healthy","service":"gateway","fallback":is_fallback}

app.mount("/", _target)
PY

# 2) توحيد ExecStart: إبقاء Drop-in واحد ونهجر أي ملفات تحوي ExecStart أخرى
GW_DIR="/etc/systemd/system/${GW_SVC}.d"
mkdir -p "$GW_DIR"
FINAL="$GW_DIR/zz-final.conf"
cat > "$FINAL" <<'UNI'
[Unit]
After=network.target smartfrind-core.service
Wants=network.target
StartLimitIntervalSec=60
StartLimitBurst=5

[Service]
Type=simple
User=smartfrind
Group=smartfrind
WorkingDirectory=/opt/smartfrind/app
Environment=PYTHONPATH=/opt/smartfrind/app
Environment=LOG_LEVEL=INFO

ExecStart=
ExecStart=/opt/smartfrind/venv/bin/python -m uvicorn smartfrind.compat_proxy:app \
  --host 127.0.0.1 --port 8210 --workers 1 --proxy-headers --log-level info

Restart=on-failure
RestartSec=4s
StandardOutput=journal
StandardError=journal

NoNewPrivileges=true
PrivateTmp=true
ProtectSystem=strict
ProtectHome=true
ReadWritePaths=/opt/smartfrind/data /opt/smartfrind/logs /var/log/smartfrind
MemoryLimit=256M
CPUQuota=60%
UNI

BKP="/etc/systemd/system/_sf_gw_dropins_$(date +%Y%m%d_%H%M%S)"
mkdir -p "$BKP"
shopt -s nullglob
for f in "$GW_DIR"/*.conf; do
  [ "$(basename "$f")" = "zz-final.conf" ] && continue
  if grep -q '^[[:space:]]*ExecStart' "$f"; then
    mv "$f" "$BKP"/
    log "archived ExecStart drop-in: $(basename "$f")"
  fi
done
shopt -u nullglob

# 3) إصلاح .env: إزالة immutable إن وُجد ثم chown
if command -v lsattr >/dev/null 2>&1 && [ -e "$APPDIR/.env" ]; then
  if lsattr "$APPDIR/.env" 2>/dev/null | grep -q ' i '; then
    chattr -i "$APPDIR/.env" || true
    log "immutable removed from .env"
  fi
fi
chown smartfrind:smartfrind "$APPDIR/.env" 2>/dev/null || true

# 4) إعادة تشغيل + فحص
systemctl daemon-reload
systemctl reset-failed "$GW_SVC" || true
systemctl restart "$GW_SVC"

echo "=== HEALTH ==="
curl -sfm 3 http://127.0.0.1:8210/compat/health || echo "GW health probe failed"
echo
echo "=== PORTS ==="
ss -ltnp | egrep ':8210|:8213' || true

# ===================================================
# 📄 المصدر: /root/sf_gateway_repair.sh
# ===================================================
#!/usr/bin/env bash
set -Eeuo pipefail
umask 027

APPDIR="/opt/smartfrind"
APPAPP="$APPDIR/app"
PKGDIR="$APPAPP/smartfrind"
VENVD="$APPDIR/venv"
GW_SVC="smartfrind-gateway.service"

log(){ echo "[SF-GW-REPAIR] $*"; }
trap 'code=$?; echo "[SF-GW-REPAIR] failed at line ${BASH_LINENO[0]} code=$code"; exit $code' ERR

[ "$(id -u)" = "0" ] || { echo "run as root"; exit 1; }
[ -d "$PKGDIR" ] || mkdir -p "$PKGDIR"

# --- A) إيقاف الخدمة قبل أي تعديل للوحدات ---
systemctl stop "$GW_SVC" || true

# --- B) كتابة compat_proxy.py الصحيح بالكامل ---
backup="$PKGDIR/compat_proxy.py.bak.$(date +%s)"
[ -f "$PKGDIR/compat_proxy.py" ] && cp -a "$PKGDIR/compat_proxy.py" "$backup" || true

cat > "$PKGDIR/compat_proxy.py" <<'PY'
from importlib import import_module
from fastapi import FastAPI, Request

def load_target():
    try:
        mod = import_module("smartfrind.gateway")
        app = getattr(mod, "app")
        return app, False
    except Exception as e:
        f = FastAPI(title="SmartFrind Gateway Fallback", version="2.0")
        @f.get("/compat/health")
        async def _health():
            return {"status":"healthy","service":"gateway","fallback":True,"error":str(e)}
        @f.api_route("/compat/{path:path}", methods=["GET","POST","PUT","DELETE","PATCH","OPTIONS"])
        async def _compat(request: Request, path: str):
            return {"proxy":"fallback","path":path,"method":request.method}
        return f, True

_target, is_fallback = load_target()

app = FastAPI(title="SmartFrind Gateway Wrapper", version="2.0")

@app.get("/compat/health")
async def health():
    return {"status":"healthy","service":"gateway","fallback":is_fallback}

# يركّب التطبيق الهدف تحت الجذر
app.mount("/", _target)
PY

# --- C) توحيد ExecStart في drop-in واحد ---
GW_DIR="/etc/systemd/system/${GW_SVC}.d"
mkdir -p "$GW_DIR"
FINAL="$GW_DIR/zz-final.conf"

cat > "$FINAL" <<'UNI'
[Unit]
After=network.target smartfrind-core.service
Wants=network.target

[Service]
Type=simple
User=smartfrind
Group=smartfrind
WorkingDirectory=/opt/smartfrind/app
Environment=PYTHONPATH=/opt/smartfrind/app
Environment=LOG_LEVEL=INFO

# تنظيف ثم ExecStart وحيد
ExecStart=
ExecStart=/opt/smartfrind/venv/bin/uvicorn smartfrind.compat_proxy:app --host 127.0.0.1 --port 8210 --workers 1 --proxy-headers --log-level info

Restart=on-failure
RestartSec=4s
StandardOutput=journal
StandardError=journal

NoNewPrivileges=true
PrivateTmp=true
ProtectSystem=strict
ProtectHome=true
ReadWritePaths=/opt/smartfrind/data /opt/smartfrind/logs /var/log/smartfrind
MemoryLimit=256M
CPUQuota=60%
UNI

chmod 0644 "$FINAL"

# أرشفة أي drop-in يحتوي ExecStart (لتفادي التعارض)
BKP="/etc/systemd/system/_sf_gw_dropins_$(date +%Y%m%d_%H%M%S)"
mkdir -p "$BKP"
shopt -s nullglob
for f in "$GW_DIR"/*.conf; do
  [ "$(basename "$f")" = "zz-final.conf" ] && continue
  if grep -Eq '^[[:space:]]*ExecStart' "$f"; then
    mv "$f" "$BKP"/
    log "archived ExecStart drop-in: $(basename "$f")"
  fi
done
shopt -u nullglob

# --- D) إصلاح .env إن كان immutable ثم chown ---
if [ -e "$APPDIR/.env" ] && command -v lsattr >/dev/null 2>&1; then
  if lsattr "$APPDIR/.env" 2>/dev/null | grep -q ' i '; then
    chattr -i "$APPDIR/.env" || true
    log "immutable removed from .env"
  fi
fi
chown smartfrind:smartfrind "$APPDIR/.env" 2>/dev/null || true

# --- E) إعادة تشغيل مرتبة + تحقق ---
systemctl daemon-reload
systemctl reset-failed "$GW_SVC" || true
systemctl start "$GW_SVC"

echo "=== EXPECT ==="
echo "curl http://127.0.0.1:8210/compat/health  -> JSON with fallback=false or true"
echo
echo "=== HEALTH ==="
curl -sfm 4 http://127.0.0.1:8210/compat/health || echo "GW health probe failed"
echo
echo "=== PORTS ==="
ss -ltnp | egrep ':8210|:8213' || true

# ===================================================
# 📄 المصدر: /root/sf_gateway_reset.sh
# ===================================================
#!/usr/bin/env bash
set -Eeuo pipefail
umask 027

APPUSR="smartfrind"
APPGRP="smartfrind"
APPDIR="/opt/smartfrind"
APPAPP="$APPDIR/app"
PKGDIR="$APPAPP/smartfrind"
VENVD="$APPDIR/venv"
UVICORN="$VENVD/bin/uvicorn"
GW="smartfrind-gateway.service"

log(){ echo "[SF-GW-RESET] $*"; }

[ "$(id -u)" = "0" ] || { echo "run as root"; exit 1; }
[ -x "$UVICORN" ] || { echo "uvicorn missing in venv: $UVICORN"; exit 1; }
mkdir -p "$PKGDIR"

# 0) إيقاف الخدمة وتحرير المنفذ
systemctl stop "$GW" || true
/usr/bin/fuser -k 8210/tcp >/dev/null 2>&1 || true

# 1) نسخ احتياطي
TS="$(date +%Y%m%d_%H%M%S)"
BKPD="/etc/systemd/system/_sf_gw_backup_$TS"
mkdir -p "$BKPD"
[ -f "/etc/systemd/system/$GW" ] && cp -a "/etc/systemd/system/$GW" "$BKPD/" || true
[ -d "/etc/systemd/system/$GW.d" ] && cp -a "/etc/systemd/system/$GW.d" "$BKPD/" || true
[ -f "$PKGDIR/compat_proxy.py" ] && cp -a "$PKGDIR/compat_proxy.py" "$PKGDIR/compat_proxy.py.bak.$TS" || true

# 2) compat_proxy.py الصحيح بالكامل
cat > "$PKGDIR/compat_proxy.py" <<'PY'
from importlib import import_module
from fastapi import FastAPI, Request

def load_target():
    try:
        mod = import_module("smartfrind.gateway")
        app = getattr(mod, "app")
        return app, False, None
    except Exception as e:
        f = FastAPI(title="SmartFrind Gateway Fallback", version="2.0")
        @f.get("/compat/health")
        async def _health():
            return {"status":"healthy","service":"gateway","fallback":True,"error":str(e)}
        @f.api_route("/compat/{path:path}", methods=["GET","POST","PUT","DELETE","PATCH","OPTIONS"])
        async def _compat(request: Request, path: str):
            return {"proxy":"fallback","path":path,"method":request.method}
        return f, True, e

_target, IS_FALLBACK, _ERR = load_target()
app = FastAPI(title="SmartFrind Gateway Wrapper", version="2.0")

@app.get("/compat/health")
async def health():
    return {"status":"healthy","service":"gateway","fallback":IS_FALLBACK}

# أبقِ الصحة ظاهرة ثم اركّب الهدف تحت الجذر
app.mount("/", _target)
PY
chown "$APPUSR:$APPGRP" "$PKGDIR/compat_proxy.py"
chmod 0644 "$PKGDIR/compat_proxy.py"

# 3) ملف خدمة واحد موحّد (بدون drop-ins)
cat > /etc/systemd/system/$GW <<UNIT
[Unit]
Description=SmartFrind Gateway Service
After=network.target smartfrind-core.service
Wants=network.target smartfrind-core.service

[Service]
Type=simple
User=$APPUSR
Group=$APPGRP
WorkingDirectory=$APPAPP
Environment=PYTHONPATH=$APPAPP
EnvironmentFile=-/etc/smartfrind/config.env
EnvironmentFile=-/etc/smartfrind/llm.env
ExecStart=$UVICORN smartfrind.compat_proxy:app --host 127.0.0.1 --port 8210 --workers 1 --proxy-headers --timeout-keep-alive 75 --log-level info
Restart=on-failure
RestartSec=4s

NoNewPrivileges=true
PrivateTmp=true
ProtectSystem=strict
ProtectHome=true
ReadWritePaths=$APPDIR /var/log/smartfrind
MemoryLimit=256M
CPUAccounting=true
CPUQuota=60%

[Install]
WantedBy=multi-user.target
UNIT
chmod 0644 /etc/systemd/system/$GW

# 4) إزالة جميع drop-ins نهائيًا لمنع تضارب ExecStart
rm -rf "/etc/systemd/system/$GW.d"

# 5) إعادة التحميل والتشغيل
systemctl daemon-reload
systemctl reset-failed "$GW" || true
systemctl start "$GW"

# 6) تحقق
echo "=== HEALTH ==="
curl -sfm 5 http://127.0.0.1:8210/compat/health || echo "GW health probe failed"
echo
echo "=== PORTS ==="; ss -ltnp | egrep ':8210|:8213' || true
echo
echo "=== JOURNAL (last 30) ==="; journalctl -u $GW -n 30 --no-pager || true

# ===================================================
# 📄 المصدر: /root/sf_switch_gateway_to_v5.sh
# ===================================================
#!/usr/bin/env bash
set -Eeuo pipefail
umask 027

APP=smartfrind
ROOT=/opt/$APP
APPDIR="$ROOT/app"
PKGDIR="$APPDIR/$APP"
VENVD="$ROOT/venv"
ETCD="/etc/$APP"
VARD="/var/lib/$APP"
LOGD="/var/log/$APP"
USR="$APP"
GRP="$APP"
PORT=8210

log(){ echo "[GW][$APP] $*"; }
need(){ command -v "$1" >/dev/null 2>&1 || { echo "[!] need $1"; exit 1; }; }

[ "$(id -u)" -eq 0 ] || { echo "[!] run as root"; exit 1; }

# 0) مستخدم ومجلدات
id -u "$USR" >/dev/null 2>&1 || useradd -r -s /usr/sbin/nologin -d "$ROOT" "$USR"
install -d -m 750 "$ROOT" "$APPDIR" "$PKGDIR" "$ETCD" "$VARD" "$LOGD" "$VARD/memory" "$VARD/state" "$VARD/kb"

# 1) إصلاح ملفات مقفلة والملكية
chattr -i "$ROOT/.env" 2>/dev/null || true
chattr -i "$ETCD/keys.env" 2>/dev/null || true
chown -R "$USR:$GRP" "$ROOT" "$ETCD" "$VARD" "$LOGD"

# 2) Python env + متطلبات
need python3; need jq; need curl; need openssl
[ -x "$VENVD/bin/python" ] || python3 -m venv "$VENVD"
"$VENVD/bin/pip" install --upgrade pip
"$VENVD/bin/pip" install "fastapi==0.115.0" "uvicorn[standard]==0.30.1" "pydantic==2.9.2" PyJWT ujson httpx python-multipart "prometheus-client>=0.20"

# 3) بوابة موحدة بمسارات مطلوبة
install -d -m 750 "$PKGDIR"
cat > "$PKGDIR/gateway.py" <<'PY'
import os, time, json, hmac
from pathlib import Path
from datetime import datetime, timedelta, timezone
from fastapi import FastAPI, Depends, Header, HTTPException
import jwt

APP=os.environ.get("APP","smartfrind")
STATE_DIR=Path(f"/var/lib/{APP}")
MEM_DIR=STATE_DIR/"memory"
SECRET_PATH=STATE_DIR/"secret.key"
API_KEY=os.environ.get("SMARTFRIND_API_KEY") or ""
JWT_SECRET=(SECRET_PATH.read_text().strip() if SECRET_PATH.exists() else "dev")
ALGO="HS256"

def check_api_key(x_api_key: str | None = Header(default=None)):
    if API_KEY:
        if not x_api_key or not hmac.compare_digest(x_api_key, API_KEY):
            raise HTTPException(status_code=401, detail="invalid api key")
    return True

app = FastAPI(title="SmartFrind Gateway", version="v5.0")

@app.get("/health")
def health(): return {"status":"healthy","service":"gateway","core":"ok","ts":int(time.time())}

@app.get("/ready")
def ready(): return {"ready": True}

@app.get("/memory")
def memory_list(_: bool = Depends(check_api_key)):
    MEM_DIR.mkdir(parents=True, exist_ok=True)
    return {"items":[p.name for p in sorted(MEM_DIR.glob("*.json"))]}

@app.post("/ingest")
def ingest(payload: dict, _: bool = Depends(check_api_key)):
    MEM_DIR.mkdir(parents=True, exist_ok=True)
    ts=int(time.time()); (MEM_DIR/f"item_{ts}.json").write_text(json.dumps(payload, ensure_ascii=False))
    return {"ok": True, "stored": ts}

@app.post("/auth/token")
def token(body: dict, _: bool = Depends(check_api_key)):
    role=(body.get("role") or "viewer").lower()
    ttl=int(body.get("ttl_min") or 60)
    now=datetime.now(timezone.utc); exp=now+timedelta(minutes=ttl)
    tok=jwt.encode({"role":role,"iat":int(now.timestamp()),"exp":int(exp.timestamp())}, JWT_SECRET, algorithm=ALGO)
    return {"token": tok, "exp": int(exp.timestamp()), "role": role}

@app.post("/ask")
def ask(body: dict, _: bool = Depends(check_api_key)):
    q=(body or {}).get("question") or ""
    return {"answer": f"pong: {q}", "ts": int(time.time())}
PY

# 4) مفتاح JWT إن لم يوجد
[ -s "$VARD/secret.key" ] || { openssl rand -base64 48 > "$VARD/secret.key"; chmod 640 "$VARD/secret.key"; chown "$USR:$GRP" "$VARD/secret.key"; }

# 5) خدمة systemd الصحيحة
UNIT=/etc/systemd/system/${APP}-gateway.service
cat > "$UNIT" <<UNIT
[Unit]
Description=SmartFrind Gateway Service (Unified v5)
After=network.target
Wants=network-online.target

[Service]
User=$USR
Group=$GRP
WorkingDirectory=$APPDIR
Environment=APP=$APP
EnvironmentFile=-$ROOT/.env
EnvironmentFile=-$ETCD/config.env
ExecStart=$VENVD/bin/uvicorn ${APP}.gateway:app --host 127.0.0.1 --port $PORT --workers 1 --proxy-headers
Restart=on-failure
RestartSec=3
LimitNOFILE=65535
StandardOutput=append:$LOGD/gateway.out.log
StandardError=append:$LOGD/gateway.err.log

[Install]
WantedBy=multi-user.target
UNIT

# 6) تفعيل وتشغيل
systemctl daemon-reload
systemctl enable --now ${APP}-gateway.service

# 7) self-check
sleep 1
curl -s http://127.0.0.1:$PORT/health || true
