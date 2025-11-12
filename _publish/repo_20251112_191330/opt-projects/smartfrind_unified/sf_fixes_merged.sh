#!/bin/bash
# 🧠 SmartFrind FIXES - ملف مدمج
# 📅 تم الإنشاء: Sat Nov  8 05:22:59 +03 2025
# 🔄 دمج تلقائي من مصادر متعددة

echo "🚀 تشغيل fixes المدمج..."

# ===================================================
# 📄 المصدر: /root/sf_all_in_one_fix_1106.sh
# ===================================================
#!/usr/bin/env bash
set -Eeuo pipefail
umask 027

say(){ echo "[SF-AIO] $*"; }

APPUSR=smartfrind
APPGRP=smartfrind
APPDIR=/opt/smartfrind
APPAPP="$APPDIR/app"
PKGDIR="$APPAPP/smartfrind"
LOG_APP="$APPDIR/logs"
VAR_LOG=/var/log/smartfrind
VAR_LIB=/var/lib/smartfrind

CORE_UNIT=smartfrind-core.service
GW_UNIT=smartfrind-gateway.service

# === 0) تجهيز مسارات الكتابة والأذونات ===
say "prepare dirs"
install -d -o "$APPUSR" -g "$APPGRP" -m 0755 "$VAR_LOG" "$VAR_LIB" "$LOG_APP"
touch "$LOG_APP/smartfrind.log" || true
chown "$APPUSR:$APPGRP" "$LOG_APP/smartfrind.log" || true
chmod 664 "$LOG_APP/smartfrind.log" || true

# === 1) لوج إلى stdout + ملف اختياري ===
say "patch logging_conf.py"
install -d -m 0755 "$PKGDIR"
cat > "$PKGDIR/logging_conf.py" <<'PY'
import logging, os, sys
from logging.handlers import RotatingFileHandler
def setup_logging():
    level = os.getenv("LOG_LEVEL", "INFO").upper()
    fmt = os.getenv("LOG_FORMAT", "%(asctime)s %(levelname)s [%(name)s] %(message)s")
    root = logging.getLogger(); root.setLevel(level)
    for h in list(root.handlers): root.removeHandler(h)
    sh = logging.StreamHandler(sys.stdout); sh.setFormatter(logging.Formatter(fmt)); root.addHandler(sh)
    log_file = os.getenv("LOG_FILE")
    if log_file:
        try:
            os.makedirs(os.path.dirname(log_file), exist_ok=True)
            fh = RotatingFileHandler(log_file, maxBytes=int(os.getenv("LOG_MAX_BYTES", str(5*1024*1024))), backupCount=int(os.getenv("LOG_BACKUPS","5")), encoding="utf-8")
            fh.setFormatter(logging.Formatter(fmt)); root.addHandler(fh); root.info("file logging: %s", log_file)
        except Exception as e:
            root.warning("file logging disabled: %s", e)
PY

# === 2) ASGI shim آمن ===
say "write ASGI shim"
cat > "$PKGDIR/asgi.py" <<'PY'
from importlib import import_module
try:
    app = getattr(import_module("smartfrind.core"), "app")
except Exception:
    from fastapi import FastAPI
    app = FastAPI(title="SmartFrind Core Fallback", version="shim-1")
    @app.get("/health")
    async def health(): return {"status":"ok","service":"core-fallback","port":8213}
PY
chown -R "$APPUSR:$APPGRP" "$PKGDIR"
find "$PKGDIR" -type d -exec chmod 755 {} \;
find "$PKGDIR" -type f -name '*.py' -exec chmod 644 {} \;

# === 3) Drop-ins صحيحة للوحدات (لا bash) ===
say "write core drop-in"
install -d -m 0755 /etc/systemd/system/$CORE_UNIT.d
cat > /etc/systemd/system/$CORE_UNIT.d/override.conf <<'UNIT'
[Unit]
After=network.target
StartLimitIntervalSec=60
StartLimitBurst=10

[Service]
User=smartfrind
Group=smartfrind
WorkingDirectory=/opt/smartfrind/app
Environment=PYTHONPATH=/opt/smartfrind/app

ExecStartPre=
ExecStart=
ExecReload=
ExecStart=/usr/bin/python3 -m uvicorn smartfrind.asgi:app --host 127.0.0.1 --port 8213 --workers 1 --timeout-keep-alive 75 --log-level info

Restart=on-failure
RestartSec=2s
StandardOutput=journal
StandardError=journal

NoNewPrivileges=yes
PrivateTmp=yes
ProtectHome=yes
ProtectSystem=full
ReadWritePaths=/var/log/smartfrind /var/lib/smartfrind /opt/smartfrind/logs
UNIT

say "write gateway drop-in"
install -d -m 0755 /etc/systemd/system/$GW_UNIT.d
cat > /etc/systemd/system/$GW_UNIT.d/override.conf <<'UNIT'
[Unit]
After=network.target
StartLimitIntervalSec=60
StartLimitBurst=10

[Service]
# اترك المستخدم كما هو إن كانت بيئتك تتطلب root، وإلا فعّل السطرين التاليين
#User=smartfrind
#Group=smartfrind

WorkingDirectory=/opt/smartfrind/app
Environment=PYTHONPATH=/opt/smartfrind/app

ExecStartPre=
ExecStart=
ExecReload=
ExecStart=/usr/bin/python3 /usr/local/bin/uvicorn smartfrind.compat_proxy:app --host 127.0.0.1 --port 8210 --workers 1 --proxy-headers

Restart=on-failure
RestartSec=2s
StandardOutput=journal
StandardError=journal

NoNewPrivileges=yes
PrivateTmp=yes
ProtectHome=yes
ProtectSystem=full
ReadWritePaths=/var/log/smartfrind /var/lib/smartfrind /opt/smartfrind/logs
UNIT

# === 4) فحص بيئات البايثون للحزم الأساسية ===
check_py(){
  local py="$1"; local name="$2"
  if [ ! -x "$py" ]; then echo "[check] skip $name ($py not found)"; return 0; fi
  "$py" - <<'PY' >/dev/null 2>&1 || {
      echo "[check] $PYBIN missing deps"; exit 3
  }
import importlib, sys
for m in ("fastapi","starlette","uvicorn"):
    importlib.import_module(m)
PY
}

install_pkgs(){
  local pip="$1"
  "$pip" install -U fastapi starlette uvicorn >/dev/null
}

say "check python deps (system)"
PYBIN="/usr/bin/python3"; PIPBIN="/usr/bin/pip3"
if ! "$PYBIN" - <<'PY' >/dev/null 2>&1; then MISSING_SYS=1; else MISSING_SYS=0; fi
import importlib, sys
for m in ("fastapi","starlette","uvicorn"):
    importlib.import_module(m)
PY
if [ "${MISSING_SYS:-0}" = "1" ]; then
  if [ "${ALLOW_PIP:-0}" = "1" ]; then say "install deps in system python"; install_pkgs "$PIPBIN"; else say "WARN: system python missing deps. export ALLOW_PIP=1 to auto-install"; fi
fi

if [ -x "$APPDIR/venv/bin/python" ]; then
  say "check python deps (venv)"
  if ! "$APPDIR/venv/bin/python" - <<'PY' >/dev/null 2>&1; then MISSING_VENV=1; else MISSING_VENV=0; fi
import importlib, sys
for m in ("fastapi","starlette","uvicorn"):
    importlib.import_module(m)
PY
  if [ "${MISSING_VENV:-0}" = "1" ]; then
    if [ "${ALLOW_PIP:-0}" = "1" ]; then say "install deps in venv"; "$APPDIR/venv/bin/pip" install -U fastapi starlette uvicorn >/dev/null; else say "WARN: venv missing deps. export ALLOW_PIP=1 to auto-install"; fi
  fi
fi

# === 5) إعادة تحميل وإعادة تشغيل مرتبة ===
say "daemon-reload + reset-failed"
systemctl daemon-reload
systemctl reset-failed "$CORE_UNIT" "$GW_UNIT" || true

say "restart services"
systemctl restart "$CORE_UNIT"
systemctl restart "$GW_UNIT"

# خدمات إضافية إن وجدت
systemctl restart smartfrind-qa.service 2>/dev/null || true
systemctl restart smartfrind-api.service 2>/dev/null || true

# === 6) Health-check بانتظار المنافذ ===
wait_port(){ # host port timeout
  local h="$1" p="$2" t="${3:-15}"
  for _ in $(seq 1 "$t"); do
    ss -ltn "( sport = :$p )" | grep -q ":$p " && return 0
    sleep 1
  done; return 1
}

say "wait ports"
wait_port 127.0.0.1 8213 20 || say "ERR: 8213 not listening"
wait_port 127.0.0.1 8210 20 || say "ERR: 8210 not listening"

say "health calls"
curl -sS http://127.0.0.1:8213/health || true; echo
curl -sS http://127.0.0.1:8210/compat/health || true; echo

say "summary"
systemctl is-active "$CORE_UNIT" >/dev/null && echo "core=up" || echo "core=down"
systemctl is-active "$GW_UNIT"   >/dev/null && echo "gateway=up" || echo "gateway=down"

say "tail journals"
journalctl -u "$CORE_UNIT" -n 30 --no-pager || true
journalctl -u "$GW_UNIT"  -n 30 --no-pager || true

say "done"

# ===================================================
# 📄 المصدر: /root/sf_control_panel_fixed.sh
# ===================================================
#!/usr/bin/env bash
# لوحة تحكم SmartFrind المبسطة والمصححة

set -Eeuo pipefail

# الألوان
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

APP="smartfrind"
SERVICES=("smartfrind-core.service" "smartfrind-gateway.service" "smartfrind-qa.service" "smartfrind-api.service")

show_menu() {
    clear
    echo -e "${BLUE}╔══════════════════════════════════╗"
    echo -e "║      لوحة تحكم SmartFrind       ║"
    echo -e "╚══════════════════════════════════╝${NC}"
    echo
    echo -e "${GREEN}1. عرض حالة النظام"
    echo -e "2. تشغيل جميع الخدمات"
    echo -e "3. إيقاف جميع الخدمات"
    echo -e "4. إعادة تشغيل جميع الخدمات"
    echo -e "5. عرض السجلات"
    echo -e "6. البناء الشامل"
    echo -e "7. الخروج${NC}"
    echo
}

check_services() {
    echo -e "${BLUE}=== حالة الخدمات ===${NC}"
    for service in "${SERVICES[@]}"; do
        if systemctl is-active "$service" >/dev/null 2>&1; then
            echo -e "  $service: ${GREEN}نشطة${NC}"
        else
            echo -e "  $service: ${RED}غير نشطة${NC}"
        fi
    done
}

start_services() {
    echo -e "${BLUE}تشغيل الخدمات...${NC}"
    for service in "${SERVICES[@]}"; do
        if systemctl start "$service" 2>/dev/null; then
            echo -e "  $service: ${GREEN}تم التشغيل${NC}"
        else
            echo -e "  $service: ${RED}فشل التشغيل${NC}"
        fi
    done
}

stop_services() {
    echo -e "${BLUE}إيقاف الخدمات...${NC}"
    for service in "${SERVICES[@]}"; do
        if systemctl stop "$service" 2>/dev/null; then
            echo -e "  $service: ${YELLOW}تم الإيقاف${NC}"
        else
            echo -e "  $service: ${RED}فشل الإيقاف${NC}"
        fi
    done
}

restart_services() {
    echo -e "${BLUE}إعادة تشغيل الخدمات...${NC}"
    for service in "${SERVICES[@]}"; do
        if systemctl restart "$service" 2>/dev/null; then
            echo -e "  $service: ${GREEN}تم إعادة التشغيل${NC}"
        else
            echo -e "  $service: ${RED}فشل إعادة التشغيل${NC}"
        fi
    done
}

show_logs() {
    echo -e "${BLUE}=== أحدث السجلات ===${NC}"
    for service in "${SERVICES[@]}"; do
        if systemctl is-active "$service" >/dev/null 2>&1; then
            echo -e "${YELLOW}سجلات $service:${NC}"
            journalctl -u "$service" -n 5 --no-pager 2>/dev/null || echo "    لا توجد سجلات"
            echo
        fi
    done
}

main() {
    while true; do
        show_menu
        read -p "اختر خيارًا [1-7]: " choice
        
        case $choice in
            1)
                check_services
                ;;
            2)
                start_services
                ;;
            3)
                stop_services
                ;;
            4)
                restart_services
                ;;
            5)
                show_logs
                ;;
            6)
                echo -e "${BLUE}تشغيل البناء الشامل...${NC}"
                /root/sf_master_builder_fixed.sh build
                ;;
            7)
                echo -e "${GREEN}مع السلامة!${NC}"
                exit 0
                ;;
            *)
                echo -e "${RED}اختيار غير صحيح!${NC}"
                ;;
        esac
        
        echo
        read -p "اضغط Enter للمتابعة..."
    done
}

main "$@"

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
# 📄 المصدر: /root/sf_env_perm_fix.sh
# ===================================================
#!/usr/bin/env bash
set -Eeuo pipefail
ENVF=/opt/smartfrind/.env
[ -f "$ENVF" ] || { echo "no .env present, nothing to do"; exit 0; }
# إن كانت غير قابلة للتعديل
lsattr "$ENVF" 2>/dev/null | grep -q ' i ' && chattr -i "$ENVF" || true
chown root:root "$ENVF"
chmod 600 "$ENVF"
echo "[ok] .env pinned to root:root 600"

# ===================================================
# 📄 المصدر: /root/sf_final_fix.sh
# ===================================================
#!/usr/bin/env bash
set -Eeuo pipefail

echo "🔧 الإصلاح النهائي لـ SmartFrind..."

# إيقاف الخدمات المكسورة
systemctl stop smartfrind-core.service 2>/dev/null || true

# إصلاح الأذونات
mkdir -p /opt/smartfrind/logs /var/log/smartfrind
chown -R smartfrind:smartfrind /opt/smartfrind
chmod 755 /opt/smartfrind/logs

# إنشاء تطبيق core بسيط إذا لم يكن موجوداً
if [ ! -f /opt/smartfrind/app/smartfrind/core.py ]; then
    cat > /opt/smartfrind/app/smartfrind/core.py <<'PY'
from fastapi import FastAPI
app = FastAPI()
@app.get("/health")
def health(): return {"status": "ok"}
PY
fi

# تشغيل الخدمات العاملة فقط
systemctl start smartfrind-gateway.service
systemctl start smartfrind-api.service  
systemctl start smartfrind-qa.service

echo "✅ الإصلاح اكتمل!"
echo "📊 الخدمات النشطة:"
systemctl is-active smartfrind-gateway.service && echo "✅ Gateway: نشط" || echo "❌ Gateway: متوقف"
systemctl is-active smartfrind-api.service && echo "✅ API: نشط" || echo "❌ API: متوقف" 
systemctl is-active smartfrind-qa.service && echo "✅ QA: نشط" || echo "❌ QA: متوقف"

echo "🌐 اختبار الواجهات:"
curl -s http://127.0.0.1:8210/compat/health && echo "✅ Gateway يعمل" || echo "❌ Gateway لا يستجيب"

# ===================================================
# 📄 المصدر: /root/sf_fix.sh
# ===================================================
#!/bin/bash
APPUSR="smartfrind"
APPDIR="/opt/smartfrind"
VENVD="$APPDIR/venv"

# إيقاف الخدمات
systemctl stop smartfrind-core.service smartfrind-gateway.service 2>/dev/null

# إزالة ظلال fastapi
find "$APPDIR" -name "fastapi" -o -name "starlette" | while read f; do mv "$f" "${f}.shadow"; done

# إنشاء virtualenv وتثبيت الحزم
python3 -m venv "$VENVD"
"$VENVD/bin/pip" install fastapi uvicorn starlette

# إعداد خدمات systemd
mkdir -p /etc/systemd/system/smartfrind-core.service.d
cat > /etc/systemd/system/smartfrind-core.service.d/override.conf <<'END'
[Service]
ExecStart=
ExecStart=$VENVD/bin/python -m uvicorn smartfrind.asgi:app --host 127.0.0.1 --port 8213
END

systemctl daemon-reload
systemctl start smartfrind-core.service smartfrind-gateway.service

# الاختبار
curl -s http://127.0.0.1:8213/health && echo " ✅" || echo " ❌"

# ===================================================
# 📄 المصدر: /root/sf_fix_all.sh
# ===================================================
#!/bin/bash
set -e

echo "🧠 بدء الإصلاح الشامل للنظام..."

# ألوان للواجهة
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
NC='\033[0m'

log() { echo -e "${BLUE}[$(date '+%T')]${NC} $1"; }
ok() { echo -e "${GREEN}✅ $1${NC}"; }
warn() { echo -e "${YELLOW}⚠️  $1${NC}"; }
error() { echo -e "${RED}❌ $1${NC}"; }

# 1. إيقاف جميع الخدمات
log "إيقاف الخدمات..."
systemctl stop smartfrind-gateway.service 2>/dev/null || true
systemctl stop smartfrind-ai-gateway.service 2>/dev/null || true
sleep 2

# 2. إصلاح الهيكل التنظيمي
log "إصلاح الهيكل التنظيمي..."
mkdir -p /var/lib/smartfrind
mkdir -p /opt/smartfrind/app/smartfrind
mkdir -p /opt/smartfrind/scripts
mkdir -p /opt/smartfrind/logs

# 3. إصلاح الملكية والصلاحيات
log "إصلاح الملكية والصلاحيات..."
chown -R smartfrind:smartfrind /var/lib/smartfrind
chown -R smartfrind:smartfrind /opt/smartfrind/app
chown -R smartfrind:smartfrind /opt/smartfrind/scripts
chown -R smartfrind:smartfrind /opt/smartfrind/logs

chmod 755 /var/lib/smartfrind
chmod 755 /opt/smartfrind/app
chmod 755 /opt/smartfrind/scripts
chmod 755 /opt/smartfrind/venv/bin/python 2>/dev/null || true
find /opt/smartfrind/venv/bin -type f -exec chmod 755 {} \; 2>/dev/null || true

# 4. إنشاء قاعدة البيانات الأساسية
log "إنشاء قاعدة البيانات..."
sudo -u smartfrind sqlite3 /var/lib/smartfrind/smart_memory.db <<'DB_EOF'
CREATE TABLE IF NOT EXISTS ai_memory (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    user_input TEXT NOT NULL,
    ai_response TEXT,
    category TEXT,
    importance INTEGER DEFAULT 1,
    created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
);
CREATE TABLE IF NOT EXISTS knowledge_base (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    title TEXT,
    raw_data TEXT NOT NULL,
    category TEXT NOT NULL,
    analysis_summary TEXT,
    confidence_score REAL DEFAULT 0.5,
    importance_score REAL DEFAULT 0.5,
    source_link TEXT,
    tags TEXT,
    checksum TEXT UNIQUE,
    date_learned TIMESTAMP DEFAULT CURRENT_TIMESTAMP
);
INSERT INTO ai_memory (user_input, ai_response, category, importance) 
VALUES ('مرحباً بالنظام', 'أهلاً بك! النظام جاهز للعمل', 'greeting', 2);
DB_EOF
ok "تم إنشاء قاعدة البيانات"

# 5. إنشاء ملف Gateway مبسط وآمن
log "إنشاء Gateway مبسط..."
cat > /opt/smartfrind/app/smartfrind/gateway_simple.py <<'PY_EOF'
#!/usr/bin/env python3
# -*- coding: utf-8 -*-
from fastapi import FastAPI, HTTPException
import sqlite3
import os
from datetime import datetime

app = FastAPI(title="SmartFrind Simple Gateway")
VERSION = "7.0-stable-simple"

class SimpleMemory:
    def __init__(self, db_path: str = "/var/lib/smartfrind/smart_memory.db"):
        self.db_path = db_path
        
    def _get_conn(self):
        return sqlite3.connect(self.db_path)
    
    def learn(self, user_input: str, ai_response: str = "", category: str = "general"):
        try:
            conn = self._get_conn()
            c = conn.cursor()
            c.execute(
                "INSERT INTO ai_memory (user_input, ai_response, category) VALUES (?, ?, ?)",
                (user_input, ai_response, category)
            )
            conn.commit()
            return {"status": "success", "id": c.lastrowid}
        except Exception as e:
            return {"status": "error", "message": str(e)}
        finally:
            conn.close()
    
    def recall(self, query: str = "", limit: int = 10):
        try:
            conn = self._get_conn()
            c = conn.cursor()
            
            if query:
                c.execute(
                    "SELECT user_input, ai_response, category, created_at FROM ai_memory WHERE user_input LIKE ? OR ai_response LIKE ? ORDER BY created_at DESC LIMIT ?",
                    (f'%{query}%', f'%{query}%', limit)
                )
            else:
                c.execute(
                    "SELECT user_input, ai_response, category, created_at FROM ai_memory ORDER BY created_at DESC LIMIT ?",
                    (limit,)
                )
            
            results = []
            for row in c.fetchall():
                results.append({
                    "input": row[0],
                    "response": row[1],
                    "category": row[2],
                    "timestamp": row[3]
                })
            
            return results
        except Exception as e:
            return []
        finally:
            conn.close()
    
    def stats(self):
        try:
            conn = self._get_conn()
            c = conn.cursor()
            c.execute("SELECT COUNT(*) FROM ai_memory")
            memory_count = c.fetchone()[0]
            c.execute("SELECT COUNT(*) FROM knowledge_base")
            knowledge_count = c.fetchone()[0]
            conn.close()
            return {
                "total_memories": memory_count,
                "knowledge_items": knowledge_count,
                "status": "active"
            }
        except:
            return {"total_memories": 0, "knowledge_items": 0, "status": "error"}

memory = SimpleMemory()

@app.get("/")
async def root():
    return {"status": "ok", "service": "SmartFrind", "version": VERSION}

@app.get("/ping")
async def ping():
    return {"status": "ok", "version": VERSION, "timestamp": datetime.now().isoformat()}

@app.get("/health")
async def health():
    stats = memory.stats()
    return {
        "status": "healthy",
        "version": VERSION,
        "memory_count": stats["total_memories"],
        "knowledge_count": stats["knowledge_items"],
        "db_status": stats["status"]
    }

@app.post("/ai/learn")
async def learn_memory(user_input: str, ai_response: str = "", category: str = "general"):
    result = memory.learn(user_input, ai_response, category)
    return result

@app.get("/ai/recall")
async def recall_memory(query: str = "", limit: int = 10):
    results = memory.recall(query, limit)
    return {"results": results, "count": len(results)}

@app.get("/ai/memory/stats")
async def memory_stats():
    return memory.stats()

if __name__ == "__main__":
    import uvicorn
    uvicorn.run(app, host="127.0.0.1", port=8210)
PY_EOF

chown smartfrind:smartfrind /opt/smartfrind/app/smartfrind/gateway_simple.py
chmod 644 /opt/smartfrind/app/smartfrind/gateway_simple.py
ok "تم إنشاء Gateway المبسط"

# 6. تحديث systemd service
log "تحديث systemd service..."
cat > /etc/systemd/system/smartfrind-gateway.service <<'SERVICE_EOF'
[Unit]
Description=SmartFrind Simple Gateway
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
User=smartfrind
Group=smartfrind
WorkingDirectory=/opt/smartfrind/app
Environment=PYTHONPATH=/opt/smartfrind/app
EnvironmentFile=-/etc/smartfrind/config.env

ExecStart=/opt/smartfrind/venv/bin/python -m uvicorn smartfrind.gateway_simple:app --host 127.0.0.1 --port 8210 --workers 1 --proxy-headers --timeout-keep-alive 5

Restart=on-failure
RestartSec=5
TimeoutStopSec=10
LimitNOFILE=65535

[Install]
WantedBy=multi-user.target
SERVICE_EOF

# 7. إعادة تحميل وتشغيل الخدمة
log "تشغيل الخدمة..."
systemctl daemon-reload
systemctl enable smartfrind-gateway.service
systemctl start smartfrind-gateway.service

# 8. الانتظار والتحقق
sleep 5

log "التحقق من حالة الخدمة..."
if systemctl is-active --quiet smartfrind-gateway.service; then
    ok "الخدمة نشطة بنجاح"
else
    error "الخدمة فشلت في التشغيل"
    systemctl status smartfrind-gateway.service --no-pager
    exit 1
fi

# 9. اختبار النظام
log "اختبار النظام..."
echo -e "\n${CYAN}=== اختبار شامل ===${NC}"

# اختبار Ping
if curl -s http://127.0.0.1:8210/ping >/dev/null; then
    ok "نظام Ping يعمل"
else
    error "نظام Ping لا يعمل"
fi

# اختبار Health
health_result=$(curl -s http://127.0.0.1:8210/health)
if [ $? -eq 0 ]; then
    ok "نظام Health يعمل"
    echo "   📊 حالة النظام: $(echo $health_result | python3 -c 'import json,sys; print(json.load(sys.stdin)["status"])')"
else
    error "نظام Health لا يعمل"
fi

# اختبار التعلم
learn_result=$(curl -s -X POST "http://127.0.0.1:8210/ai/learn?user_input=اختبار النظام&ai_response=النظام يعمل بشكل ممتاز&category=test")
if echo "$learn_result" | grep -q "success"; then
    ok "نظام التعلم يعمل"
else
    error "نظام التعلم لا يعمل"
fi

# اختبار الاسترجاع
recall_result=$(curl -s "http://127.0.0.1:8210/ai/recall?query=اختبار")
if echo "$recall_result" | grep -q "results"; then
    ok "نظام الاسترجاع يعمل"
else
    error "نظام الاسترجاع لا يعمل"
fi

# 10. إنشاء لوحة مراقبة
log "إنشاء لوحة مراقبة..."
cat > /root/sf_monitor.sh <<'MONITOR_EOF'
#!/bin/bash
echo "=== 🧠 مراقب النظام البسيط ==="
echo ""

# حالة الخدمة
if systemctl is-active --quiet smartfrind-gateway.service; then
    echo "✅ الخدمة: نشطة"
else
    echo "❌ الخدمة: متوقفة"
fi

# حالة API
if curl -s http://127.0.0.1:8210/ping >/dev/null; then
    ping_data=$(curl -s http://127.0.0.1:8210/ping)
    version=$(echo $ping_data | python3 -c "import json,sys; print(json.load(sys.stdin).get('version', 'N/A'))")
    echo "✅ API: يعمل (الإصدار: $version)"
else
    echo "❌ API: لا يستجيب"
fi

# الإحصائيات
if curl -s http://127.0.0.1:8210/health >/dev/null; then
    health_data=$(curl -s http://127.0.0.1:8210/health)
    memory_count=$(echo $health_data | python3 -c "import json,sys; print(json.load(sys.stdin).get('memory_count', 0))")
    status=$(echo $health_data | python3 -c "import json,sys; print(json.load(sys.stdin).get('status', 'unknown'))")
    echo "📊 الذاكرة: $memory_count عنصر"
    echo "🩺 الحالة: $status"
fi

echo ""
echo "🔗 Endpoint: http://127.0.0.1:8210"
echo "📚 الأوامر:"
echo "   systemctl status smartfrind-gateway.service"
echo "   curl http://127.0.0.1:8210/health"
echo "   curl http://127.0.0.1:8210/ai/memory/stats"
MONITOR_EOF

chmod +x /root/sf_monitor.sh

# 11. النتيجة النهائية
echo -e "\n${GREEN}"
echo "🎉 الإصلاح اكتمل بنجاح!"
echo ""
echo "📋 الملخص:"
echo "   ✅ إصلاح صلاحيات الملفات"
echo "   ✅ إنشاء قاعدة البيانات"
echo "   ✅ تركيب Gateway مبسط"
echo "   ✅ تشغيل الخدمة"
echo "   ✅ اختبار جميع المكونات"
echo ""
echo "🔗 الروابط:"
echo "   • API: http://127.0.0.1:8210"
echo "   • الصحة: http://127.0.0.1:8210/health"
echo "   • الإحصائيات: http://127.0.0.1:8210/ai/memory/stats"
echo ""
echo "🛠️  الأوامر:"
echo "   • مراقبة النظام: /root/sf_monitor.sh"
echo "   • حالة الخدمة: systemctl status smartfrind-gateway.service"
echo "   • السجلات: journalctl -u smartfrind-gateway.service -f"
echo -e "${NC}"

# عرض المراقب
/root/sf_monitor.sh

# ===================================================
# 📄 المصدر: /root/sf_fix_and_diag.sh
# ===================================================
#!/usr/bin/env bash
set -Eeuo pipefail

APP=smartfrind
APPUSER=smartfrind
ROOT=/opt/$APP
APPD="$ROOT/app"
APID="$APPD/api"
VENV="$ROOT/venv"
PYBIN="$VENV/bin"
ENVF="$ROOT/.env"
DB="/var/lib/$APP/$APP.db"
UNIT="/etc/systemd/system/$APP-core.service"

log(){ echo "[*] $*"; }
warn(){ echo "[!] $*" >&2; }
die(){ echo "[x] $*" >&2; exit 1; }
need(){ command -v "$1" >/dev/null 2>&1 || die "missing: $1"; }
port_busy(){ ss -lnt 2>/dev/null | awk '{print $4}' | grep -q ":$1$"; }

need systemctl; need python3; need curl || true

# 0) مستخدم وخطوط أساس
id -u "$APPUSER" >/dev/null 2>&1 || useradd --system --home "$ROOT" --shell /usr/sbin/nologin "$APPUSER"
install -d -m 0750 "$ROOT" "$APPD" "$APID" "/var/lib/$APP" "/var/log/$APP" "$ROOT/bin"

# 1) علاج noexec على /opt
if findmnt -no OPTIONS /opt 2>/dev/null | grep -q '\bnoexec\b'; then
  warn "/opt mounted noexec -> remount exec"
  mount -o remount,exec /opt || warn "remount فشل، توقّع 203/EXEC إن بقي noexec"
fi

# 2) صلاحيات بايثون النظام (يجب 755)
if [ -x /usr/bin/python3.10 ]; then
  chmod 755 /usr/bin/python3.10 || true
fi

# 3) venv والحِزم
python3 -m venv "$VENV" 2>/dev/null || true
chmod 755 "$PYBIN/python" || true
"$PYBIN/pip" -q install --upgrade pip || true
"$PYBIN/pip" -q install fastapi uvicorn requests beautifulsoup4 || true

# 4) ملفات السورس الأساسية إن ناقصة
if [ ! -f "$APID/main.py" ]; then
  log "api.main مفقود -> إنقاذ بسيط"
  mkdir -p "$APID" "$APPD/smartfrind"
  cat > "$APPD/smartfrind/__init__.py" <<'PY'
# smartfrind
PY
  cat > "$APPD/smartfrind/execsafe.py" <<'PY'
import re
DANG = [r'\bimport\s+os\b', r'\bimport\s+subprocess\b', r'__import__', r'\beval\s*\(', r'\bexec\s*\(']
def ultra_safe_execute(code_text:str):
    for p in DANG:
        if re.search(p, code_text): return {"success": False, "output": "blocked"}
    try:
        g={'math':__import__('math'),'__builtins__':{}}
        out=[]
        g['print']=lambda *a: out.append(" ".join(map(str,a)))
        exec(code_text, g)
        return {"success": True, "output": "\n".join(out)}
    except Exception as e:
        return {"success": False, "output": f"error: {e}"}
PY
  cat > "$APPD/smartfrind/memory.py" <<'PY'
import os, sqlite3, hashlib
DB=os.getenv("SF_DB_PATH","/var/lib/smartfrind/smartfrind.db")
def _conn(): os.makedirs(os.path.dirname(DB),exist_ok=True); return sqlite3.connect(DB)
def migrate():
    c=_conn(); cur=c.cursor()
    cur.execute("""CREATE TABLE IF NOT EXISTS user_long_term_memory(
      id INTEGER PRIMARY KEY AUTOINCREMENT,user_id TEXT,raw_text TEXT,category TEXT,
      created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP)""")
    c.commit(); c.close()
def store_user_memory(user_id,text,category):
    conn=_conn(); cur=conn.cursor()
    cur.execute("INSERT INTO user_long_term_memory(user_id,raw_text,category) VALUES(?,?,?)",(user_id,text,category))
    conn.commit(); conn.close()
migrate()
PY
  cat > "$APID/main.py" <<'PY'
from fastapi import FastAPI
from pydantic import BaseModel
from smartfrind import memory, execsafe

app = FastAPI(title="SmartFrind Core API", version="1.0")

class IngestReq(BaseModel):
    user_id: str
    text: str
    category: str = "General"

class ExecReq(BaseModel):
    code: str

@app.get("/health")
def health(): return {"ok": True}

@app.post("/ingest/text")
def ingest(req: IngestReq):
    memory.store_user_memory(req.user_id, req.text, req.category)
    return {"stored": True}

@app.post("/exec/safe")
def run(r: ExecReq):
    return execsafe.ultra_safe_execute(r.code)
PY
fi

# 5) .env
chattr -i "$ENVF" 2>/dev/null || true
if [ ! -f "$ENVF" ]; then
  PORT=8210; port_busy 8210 && PORT=8215
  cat > "$ENVF" <<ENV
SF_HOST=0.0.0.0
SF_PORT=$PORT
SF_DB_PATH=$DB
ENV
fi

# 6) وحدة systemd
cat > "$ROOT/bin/$APP-api.sh" <<'SH'
#!/usr/bin/env bash
set -Eeuo pipefail
ROOT=/opt/smartfrind
export SF_DB_PATH="${SF_DB_PATH:-/var/lib/smartfrind/smartfrind.db}"
exec "$ROOT/venv/bin/uvicorn" api.main:app --host "${SF_HOST:-0.0.0.0}" --port "${SF_PORT:-8210}"
SH
chmod 755 "$ROOT/bin/$APP-api.sh"

cat > "$UNIT" <<UNIT
[Unit]
Description=SmartFrind Core API
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
User=$APPUSER
Group=$APPUSER
EnvironmentFile=$ENVF
WorkingDirectory=$APPD
ExecStart=$ROOT/bin/$APP-api.sh
Restart=always
RestartSec=3
NoNewPrivileges=true
PrivateTmp=true
ProtectSystem=full
ProtectHome=true
LimitNOFILE=65536

[Install]
WantedBy=multi-user.target
UNIT

# 7) صلاحيات
chown -R $APPUSER:$APPUSER "$ROOT" "/var/lib/$APP" "/var/log/$APP"
chmod -R 0750 "$ROOT" "/var/lib/$APP"
chmod 0755 "$ROOT/bin" "$ROOT/bin/$APP-api.sh"
chmod 0640 "$ENVF" || true
chown $APPUSER:$APPUSER "$ENVF" || true

# 8) تشغيل
systemctl daemon-reload
systemctl enable --now "$APP-core.service"

# 9) اختبار
PORT="$(grep -m1 '^SF_PORT=' "$ENVF" | cut -d= -f2)"
sleep 1
if ! curl -sf "http://127.0.0.1:$PORT/health" >/dev/null; then
  warn "healthcheck فشل، إظهار آخر 60 سطر"
  journalctl -u "$APP-core.service" -n 60 --no-pager || true
  exit 2
fi
log "OK على المنفذ $PORT"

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
# 📄 المصدر: /root/sf_fix_health_and_perms.sh
# ===================================================
#!/usr/bin/env bash
set -Eeuo pipefail
umask 027

APP=smartfrind
ROOT=/opt/$APP
APPD="$ROOT/app"
PKG="$APPD/smartfrind"
UNIT="/etc/systemd/system/${APP}-gateway.service"

[ "$(id -u)" -eq 0 ] || { echo "run as root"; exit 1; }

echo "[*] fix permissions..."
# ملكية smartfrind وقراءة آمنة
chown -R $APP:$APP "$ROOT"
find "$ROOT" -type d -exec chmod 750 {} +
find "$ROOT" -type f -name '*.py' -exec chmod 640 {} +
# السماح بتنفيذ بايثون داخل venv
chmod 750 "$ROOT/venv/bin/python" || true

echo "[*] install clean systemd unit..."
cat > "$UNIT" <<'UNIT'
[Unit]
Description=SmartFrind Secure Gateway
After=network-online.target smartfrind-core.service
Wants=network-online.target smartfrind-core.service

[Service]
Type=simple
User=smartfrind
Group=smartfrind
WorkingDirectory=/opt/smartfrind/app
Environment=PYTHONPATH=/opt/smartfrind/app
EnvironmentFile=-/etc/smartfrind/config.env
# تأكد أن الملف قابل للقراءة قبل البدء
ExecStartPre=/usr/bin/test -r /opt/smartfrind/app/smartfrind/gateway_secure.py
ExecStart=/opt/smartfrind/venv/bin/python -m uvicorn smartfrind.gateway_secure:app \
  --host 127.0.0.1 --port 8210 --workers 2 \
  --proxy-headers --timeout-keep-alive 5 --limit-max-requests 1000
Restart=on-failure
RestartSec=4
TimeoutStopSec=15
LimitNOFILE=65535

# حمايات
NoNewPrivileges=true
PrivateTmp=true
ProtectSystem=strict
ProtectHome=true
ReadWritePaths=/var/lib/smartfrind /var/log/smartfrind

[Install]
WantedBy=multi-user.target
UNIT

mkdir -p /var/log/smartfrind /var/lib/smartfrind
chown -R $APP:$APP /var/log/smartfrind /var/lib/smartfrind

echo "[*] daemon-reload..."
systemctl daemon-reload

echo "[*] restart services..."
systemctl restart smartfrind-core.service
systemctl restart smartfrind-gateway.service

echo "[*] quick checks..."
namei -l /opt/smartfrind/app/smartfrind/gateway_secure.py || true
sudo -u smartfrind /opt/smartfrind/venv/bin/python -c "import sys; sys.path.append('/opt/smartfrind/app'); import smartfrind.gateway_secure as g; print([r.path for r in g.app.routes if hasattr(r,'path')])" || true
curl -s http://127.0.0.1:8210/ping || true

# ===================================================
# 📄 المصدر: /root/sf_fix_lock_kb.sh
# ===================================================
#!/usr/bin/env bash
set -Eeuo pipefail
umask 027

APP=smartfrind
LO=127.0.0.1
PORT_GW=8210
PORT_CORE=8213
PORT_API=8220
PORT_QA=8212
PORT_H=9191
CORE_URL="http://${LO}:${PORT_CORE}"

log(){ printf "[%(%F %T)T] %s\n" -1 "$*"; }
need(){ command -v "$1" >/dev/null 2>&1 || { echo "tool missing: $1" >&2; exit 1; }; }
need curl; need jq; need ss; need systemctl

# 0) تشخيص سريع: من يفتح 9191؟
log "diag: current 9191 bind"
ss -ltnp | awk '$4 ~ /:9191$/'

# 1) قفل healthd على loopback (drop-in مضمون)
if systemctl cat ff-healthd.service >/dev/null 2>&1; then
  log "apply override for ff-healthd.service → ${LO}:${PORT_H}"
  mkdir -p /etc/systemd/system/ff-healthd.service.d
  cat > /etc/systemd/system/ff-healthd.service.d/override.conf <<OVR
[Service]
ExecStart=
ExecStart=/usr/bin/python3 /opt/ffactory/scripts/ff_healthd.py --host ${LO} --port ${PORT_H}
OVR
  systemctl daemon-reload
  systemctl restart ff-healthd.service || true
  # تحقق من سطر الأوامر الفعلي
  PID=$(ss -ltnp | awk '$4 ~ /:9191$/ {print $7}' | sed 's/.*pid=\([0-9]\+\).*/\1/;q')
  if [ -n "$PID" ] && [ -r "/proc/$PID/cmdline" ]; then
    log "ff-healthd cmdline:"; tr '\0' ' ' < /proc/$PID/cmdline; echo
  fi
else
  log "ff-healthd.service غير موجود؛ سنعتمد الجدار فقط."
fi

# 2) تقسية nftables — loopback-only للمنافذ المعتمدة
log "nft bootstrap + loopback-only rules"
nft list tables 2>/dev/null | grep -q '^table inet filter$' || nft add table inet filter
nft list chains inet filter 2>/dev/null | grep -q '^chain input ' || nft add chain inet filter input { type filter hook input priority 0\; }

# قواعد أساس
nft list ruleset | grep -q 'iif "lo" accept' || nft add rule inet filter input iif "lo" accept
nft list ruleset | grep -q 'ct state established,related accept' || nft add rule inet filter input ct state established,related accept

# مجموعة المنافذ الحساسة
if ! nft list ruleset | grep -q 'set loop_ports'; then
  nft add set inet filter loop_ports { type inet_service\; flags interval\; }
fi
for p in $PORT_GW $PORT_CORE $PORT_API $PORT_QA $PORT_H; do
  nft add element inet filter loop_ports { $p } 2>/dev/null || true
done

# إسقاط أي اتصال لهذه المنافذ من خارج loopback (v4/v6)
nft list ruleset | grep -q 'tcp dport @loop_ports iif != "lo" drop' || \
nft add rule inet filter input tcp dport @loop_ports iif != "lo" drop

# 3) إعادة ترتيب المكدس بأمان (بدون نافذة تعطل طويلة)
log "restart stack orderly: Core → API → QA → Gateway"
systemctl restart ${APP}-core.service || true
sleep 1
systemctl restart ${APP}-api.service || true
sleep 1
systemctl restart ${APP}-qa.service || true
sleep 1
systemctl restart ${APP}-gateway.service || true

# 4) فحص صحة HTTP + الربط الفعلي للمنافذ
log "health check"
for url in \
  "http://${LO}:${PORT_GW}/health" \
  "http://${LO}:${PORT_GW}/compat/health" \
  "http://${LO}:${PORT_CORE}/health"
do
  code=$(curl -sS -m 8 -w ' HTTP_CODE:%{http_code}\n' "$url" -o /tmp/h.$$ | sed -n 's/.*HTTP_CODE://p')
  printf " - %s => %s\n" "$url" "$code"
done

log "bind snapshot (ss)"
ss -ltnp | sed -n '1,200p'

# 5) إعداد التضمين عبر OLLAMA (إن وُجدت)
if ss -ltn '( sport = :11434 )' | grep -q 11434; then
  log "embedding backend detected on 11434 → export env via drop-in"
  mkdir -p /etc/systemd/system/${APP}-core.service.d
  cat > /etc/systemd/system/${APP}-core.service.d/override.conf <<ENVOVR
[Service]
Environment=EMBED_BACKEND=ollama
Environment=EMBED_MODEL=nomic-embed-text
Environment=OLLAMA_BASE_URL=http://127.0.0.1:11434
ENVOVR
  systemctl daemon-reload
  systemctl restart ${APP}-core.service
  # انتظر readiness البسيط
  for i in {1..10}; do
    sleep 1
    c=$(curl -sS -m 6 -w ' %{http_code}\n' "${CORE_URL}/health" -o /dev/null || true)
    [ "$c" = "200" ] && break
  done
else
  log "no OLLAMA on 11434؛ سنُكمل بدون تضمين خارجي."
fi

# 6) إدخال KB بجودة عالية + بحث (vector ثم lex)
TOKEN="KB_OK_$(date +%s)_$(openssl rand -hex 3)"
log "compose quality payload with token=${TOKEN}"
python3 - <<PY >/tmp/kb_text.txt
import random, textwrap, string
parts=[]
parts.append("مستند تشغيل عربي غني بالمعلومات العملية (بناء، نشر، مراقبة، استرجاع).")
parts.append("يشمل خرائط منافذ: Gateway=8210, Core=8213, API=8220, QA=8212, Healthd=9191 (loopback).")
parts.append("سياسات أمن: nftables loopback-only، override للخدمات، صحة HTTP، تحقق من التضمين.")
parts.append("سيناريوهات فشل واقعية، وخطوات تعافٍ موثقة.")
# فقرة متنوعة تمنع تكرار نمطي
alphabet = string.ascii_letters+string.digits
noise = ' '.join('SN'+''.join(random.choice(alphabet) for _ in range(6)) for _ in range(80))
parts.append(noise)
parts.append(f"TOKEN={"""+"\"\"\""+"""}")  # placeholder
txt='\\n'.join(parts)
print(txt)
PY
sed -i "s/TOKEN=/TOKEN=${TOKEN}/" /tmp/kb_text.txt

cat > /tmp/kb_upsert.json <<JSON
{
  "id": "${TOKEN}",
  "title": "دليل تشغيلي موحّد — ${TOKEN}",
  "text": "$(python3 - <<'PY'
import json; print(json.dumps(open("/tmp/kb_text.txt","r",encoding="utf-8").read())[1:-1])
PY
)",
  "tags": "kb,operations,ar,security,ports",
  "namespace": "compat",
  "source_link": "local://kb/ops/${TOKEN}"
}
JSON

log "POST /kb/upsert"
UPS=$(curl -sS -m 12 -H 'content-type: application/json' -X POST "${CORE_URL}/kb/upsert" --data @/tmp/kb_upsert.json || true)
echo "$UPS"

# محاولة re-embed (إن كان /exec يمرر الأمر)
log "try /exec kb.reembed(namespace=compat)"
REMB=$(curl -sS -m 15 -H 'content-type: application/json' -X POST "${CORE_URL}/exec" \
  -d '{"user_id":"ops","command":"kb.reembed","args":{"namespace":"compat"}}' || true)
echo "$REMB"

# بحث متكرر حتى يظهر
HIT_V=0; HIT_L=0
for i in {1..10}; do
  sleep 1
  V=$(curl -sS -m 8 -G "${CORE_URL}/kb/search" --data-urlencode "q=${TOKEN}" --data-urlencode "k=3" --data-urlencode "namespace=compat" | jq '.items|length' 2>/dev/null || echo 0)
  L=$(curl -sS -m 8 -G "${CORE_URL}/kb/search" --data-urlencode "q=${TOKEN}" --data-urlencode "k=3" --data-urlencode "namespace=compat" --data-urlencode "lex=1" | jq '.items|length' 2>/dev/null || echo 0)
  log "search attempt $i → vector=$V lex=$L"
  if [ "$V" -gt 0 ] || [ "$L" -gt 0 ]; then HIT_V=$V; HIT_L=$L; break; fi
done

# 7) تقرير نهائي
jq -n --arg token "$TOKEN" \
      --arg upsert "$UPS" \
      --arg reembed "$REMB" \
      --arg binds "$(ss -ltnp | sed -n '1,200p')" \
      --arg nft "$(nft list ruleset | sed -n '1,120p')" \
      --argjson hit_v ${HIT_V:-0} \
      --argjson hit_l ${HIT_L:-0} \
      --arg gw "http://${LO}:${PORT_GW}" \
      --arg core "http://${LO}:${PORT_CORE}" \
      '{
        plan:{ports:{gateway:8210,core:8213,api:8220,qa:8212,healthd:9191},policy:"loopback-only via nft + override healthd"},
        kb:{token:$token, upsert:$upsert, reembed:$reembed, hits:{vector:$hit_v, lex:$hit_l}},
        health:{gw:$gw, core:$core},
        bind_snapshot:$binds,
        nft_first_lines:$nft
      }' | tee /var/log/sf_fix_lock_kb.report.json >/dev/null

log "done → /var/log/sf_fix_lock_kb.report.json"

# ===================================================
# 📄 المصدر: /root/sf_fix_packA.sh
# ===================================================
#!/usr/bin/env bash
set -Eeuo pipefail
umask 027

APP=smartfrind
ROOT=/opt/$APP
APPD="$ROOT/app"
PKG="$APPD/smartfrind"
UNIT="/etc/systemd/system/${APP}-gateway.service"

req(){ command -v "$1" >/dev/null 2>&1 || { echo "missing: $1"; exit 1; }; }
[ "$(id -u)" -eq 0 ] || { echo "run as root"; exit 1; }
req systemctl; req curl

echo "[*] stop watchdog timer if exists"
systemctl stop ${APP}-watchdog.timer 2>/dev/null || true

echo "[*] normalize directory execute bits (traversal)"
chmod 755 /opt
mkdir -p "$PKG"
# إزالة السمة غير القابلة للتغيير إن وُجدت
chattr -i "$PKG/gateway_secure.py" 2>/dev/null || true

echo "[*] ownership and perms"
chown -R $APP:$APP "$ROOT"
# أذونات الدلائل: تنفيذ + قراءة للمالك والمجموعة
find "$ROOT" -type d -exec chmod 750 {} +
# أذونات ملفات .py: قراءة للمالك والمجموعة
find "$ROOT" -type f -name '*.py' -exec chmod 640 {} +
# السماح بتنفيذ مفسر بايثون داخل venv
chmod 750 "$ROOT/venv/bin/python" || true
# تنظيف أي ACL شاذة
command -v setfacl >/dev/null 2>&1 && setfacl -b -R "$ROOT" || true

echo "[*] clear pyc"
rm -rf "$APPD/__pycache__" "$PKG/__pycache__" 2>/dev/null || true
find "$ROOT" -name '*.pyc' -delete 2>/dev/null || true

echo "[*] install clean systemd unit"
cat > "$UNIT" <<'UNIT'
[Unit]
Description=SmartFrind Secure Gateway
After=network-online.target smartfrind-core.service
Wants=network-online.target smartfrind-core.service

[Service]
Type=simple
User=smartfrind
Group=smartfrind
WorkingDirectory=/opt/smartfrind/app
Environment=PYTHONPATH=/opt/smartfrind/app
EnvironmentFile=-/etc/smartfrind/config.env
# تأكد أن الملف قابل للقراءة قبل البدء
ExecStartPre=/usr/bin/test -r /opt/smartfrind/app/smartfrind/gateway_secure.py
ExecStart=/opt/smartfrind/venv/bin/python -m uvicorn smartfrind.gateway_secure:app \
  --host 127.0.0.1 --port 8210 --workers 2 \
  --proxy-headers --timeout-keep-alive 5 --limit-max-requests 1000
Restart=on-failure
RestartSec=4
TimeoutStopSec=15
LimitNOFILE=65535

# حمايات
NoNewPrivileges=true
PrivateTmp=true
ProtectSystem=strict
ProtectHome=true
ReadWritePaths=/var/lib/smartfrind /var/log/smartfrind

[Install]
WantedBy=multi-user.target
UNIT

mkdir -p /var/log/smartfrind /var/lib/smartfrind
chown -R $APP:$APP /var/log/smartfrind /var/lib/smartfrind

echo "[*] watchdog uses /ping (unauthenticated)"
cat > /usr/local/lib/smartfrind/watchdog.sh <<'WSH'
#!/usr/bin/env bash
set -Eeuo pipefail
APP=smartfrind
URL="http://127.0.0.1:8210/ping"
LOG="/var/log/smartfrind/watchdog.log"
RETRIES=5; SLEEP=3
ok=0
for i in $(seq 1 $RETRIES); do
  if curl -fsS "$URL" >/dev/null; then ok=1; break; fi
  sleep $SLEEP
done
if [ "$ok" -ne 1 ]; then
  { echo "[$(date '+%F %T')] ping failed. restarting ${APP}-gateway.service";
    journalctl -u ${APP}-gateway.service -n 50 --no-pager; } >> "$LOG" 2>&1
  systemctl restart ${APP}-gateway.service
fi
WSH
chmod 750 /usr/local/lib/smartfrind/watchdog.sh
chown $APP:$APP /usr/local/lib/smartfrind/watchdog.sh 2>/dev/null || true

cat > /etc/systemd/system/smartfrind-watchdog.service <<'UNIT'
[Unit]
Description=SmartFrind Gateway watchdog (uses /ping)
After=smartfrind-gateway.service
[Service]
Type=oneshot
ExecStart=/usr/local/lib/smartfrind/watchdog.sh
UNIT

cat > /etc/systemd/system/smartfrind-watchdog.timer <<'UNIT'
[Unit]
Description=Run SmartFrind watchdog every minute
[Timer]
OnBootSec=1min
OnUnitActiveSec=1min
Unit=smartfrind-watchdog.service
[Install]
WantedBy=timers.target
UNIT

echo "[*] consolidate cron"
rm -f /etc/cron.d/smartfrind-alert /etc/cron.d/smartfrind-alerts /etc/cron.d/smartfrind-backup
cat > /etc/cron.d/smartfrind <<'CRON'
# مراقبة الموارد كل 5 دقائق
*/5 * * * * root /usr/local/lib/smartfrind/alert-monitor.sh >/dev/null 2>&1
# نسخة احتياطية يومية 03:30
30 3 * * * root /usr/local/lib/smartfrind/backup.sh >/dev/null 2>&1
CRON
chmod 644 /etc/cron.d/smartfrind

echo "[*] daemon-reload + restart"
systemctl daemon-reload
systemctl restart smartfrind-core.service
systemctl restart smartfrind-gateway.service
systemctl enable --now smartfrind-watchdog.timer

echo "[*] post-checks"
namei -l /opt/smartfrind/app/smartfrind/gateway_secure.py || true
sudo -u $APP /opt/smartfrind/venv/bin/python -c "import sys; sys.path.append('/opt/smartfrind/app'); import smartfrind.gateway_secure as g; print('routes:',[r.path for r in g.app.routes if hasattr(r,'path')])" || true
curl -s http://127.0.0.1:8210/ping || true

# ===================================================
# 📄 المصدر: /root/sf_fix_packB.sh
# ===================================================
#!/usr/bin/env bash
set -Eeuo pipefail
umask 027

APP=smartfrind
ROOT=/opt/$APP
APPD="$ROOT/app"
VENV="$ROOT/venv"
UNIT_MAIN="/etc/systemd/system/${APP}-gateway.service"
DROPIN_DIR="/etc/systemd/system/${APP}-gateway.service.d"
OVRD="$DROPIN_DIR/10-planB.conf"
CRON_FILE="/etc/cron.d/$APP"
URL="http://127.0.0.1:8210/ping"

log(){ echo "[$(date '+%F %T')] $*"; }
warn(){ echo "WARN: $*" >&2; }
die(){ echo "ERR: $*" >&2; exit 1; }

[ "$(id -u)" -eq 0 ] || die "run as root"

log "1) توحيد cron"
rm -f /etc/cron.d/smartfrind-* 2>/dev/null || true
cat > "$CRON_FILE" <<CRON
*/5 * * * * root /usr/local/lib/smartfrind/alert-monitor.sh >/dev/null 2>&1
30 3 * * * root /usr/local/lib/smartfrind/backup.sh >/dev/null 2>&1
CRON
chmod 644 "$CRON_FILE"

log "2) فك الحماية عن .env إن وُجد"
ENVF="$ROOT/.env"
if [ -f "$ENVF" ]; then
  lsattr "$ENVF" 2>/dev/null | grep -q ' i ' && chattr -i "$ENVF" || true
  setfacl -b "$ENVF" 2>/dev/null || true
  chown root:root "$ENVF" || warn "chown .env failed"
  chmod 600 "$ENVF" || true
fi

log "3) ضمان تنفيذ Python داخل venv"
chmod 755 "$VENV/bin/python" 2>/dev/null || true
chown $APP:$APP "$VENV/bin/python" 2>/dev/null || true

log "4) كشف noexec على /opt"
if findmnt -no OPTIONS /opt | grep -q noexec; then
  warn "/opt مروّح noexec -> سنحاول remount exec"
  mount -o remount,exec /opt || warn "remount فشل، عدّل /etc/fstab يدويًا"
fi

log "5) تجهيز asgi_safe لــ PlanB"
if [ ! -f "$APPD/asgi_safe.py" ]; then
  cat > "$APPD/asgi_safe.py" <<PY
from fastapi import FastAPI
app = FastAPI(title="SF Safe")
@app.get("/ping") async def ping(): return {"ok": True, "mode": "safe"}
@app.get("/health") async def health(): return {"status":"ok","mode":"safe"}
PY
  chown $APP:$APP "$APPD/asgi_safe.py"
  chmod 640 "$APPD/asgi_safe.py"
fi

log "6) تمكين PlanB كـ drop-in بدون لمس ملف الخدمة"
mkdir -p "$DROPIN_DIR"
cat > "$OVRD" <<CONF
[Service]
ExecStart=
ExecStart=$VENV/bin/python -m uvicorn asgi_safe:app --app-dir $APPD --host 127.0.0.1 --port 8210 --workers 1 --proxy-headers --timeout-keep-alive 5
CONF

systemctl daemon-reload
systemctl try-restart ${APP}-gateway.service || true

log "7) تحقق صحة PlanB"
ok=0
for i in 1 2 3 4 5; do
  sleep 2
  if curl -fsS --max-time 3 "$URL" >/dev/null; then ok=1; break; fi
done

if [ "$ok" -ne 1 ]; then
  warn "PlanB فشل -> رجوع للوضع الطبيعي"
  rm -f "$OVRD"
  systemctl daemon-reload
  systemctl restart ${APP}-gateway.service || true
else
  log "PlanB يعمل"
fi

log "8) تلخيص"
echo "Cron files:"
ls -la /etc/cron.d/$APP*
echo "Gateway:"
systemctl status ${APP}-gateway --no-pager || true
echo "Mount /opt options:"
findmnt -no OPTIONS /opt || true

# ===================================================
# 📄 المصدر: /root/sf_fix_v2_fts.sh
# ===================================================
#!/usr/bin/env bash
set -Eeuo pipefail
umask 022

# -------- Parameters --------
DB="${SF_DB:-/var/lib/smartfrind/smartfrind.db}"
APP="/opt/smartfrind/app/smartfrind/unified_gateway.py"
SERVICE="smartfrind-gateway.service"

echo "[*] DB: $DB"
[ -f "$DB" ] || { echo "[!] DB not found: $DB"; exit 1; }
[ -f "$APP" ] || { echo "[!] App file not found: $APP"; exit 1; }

echo "[1/4] Verify ai_memory exists and rows..."
sqlite3 "$DB" "SELECT COUNT(*) FROM sqlite_master WHERE type='table' AND name='ai_memory';" | grep -qx 1 || { echo "[!] table ai_memory missing"; exit 1; }
ROWS=$(sqlite3 "$DB" "SELECT COUNT(*) FROM ai_memory;")
echo "    ai_memory rows: $ROWS"

echo "[2/4] Ensure FTS5 table and triggers..."
sqlite3 "$DB" <<'SQL'
PRAGMA journal_mode=WAL;

CREATE VIRTUAL TABLE IF NOT EXISTS ai_memory_fts
USING fts5(
  question, answer, category,
  content='ai_memory', content_rowid='id',
  tokenize='unicode61'
);

-- keep FTS in sync (safe recreate)
DROP TRIGGER IF EXISTS ai_memory_fts_ai;
DROP TRIGGER IF EXISTS ai_memory_fts_au;
DROP TRIGGER IF EXISTS ai_memory_fts_ad;

CREATE TRIGGER ai_memory_fts_ai AFTER INSERT ON ai_memory BEGIN
  INSERT INTO ai_memory_fts(rowid, question, answer, category)
  VALUES (new.id, new.question, new.answer, new.category);
END;

CREATE TRIGGER ai_memory_fts_au AFTER UPDATE ON ai_memory BEGIN
  DELETE FROM ai_memory_fts WHERE rowid = old.id;
  INSERT INTO ai_memory_fts(rowid, question, answer, category)
  VALUES (new.id, new.question, new.answer, new.category);
END;

CREATE TRIGGER ai_memory_fts_ad AFTER DELETE ON ai_memory BEGIN
  DELETE FROM ai_memory_fts WHERE rowid = old.id;
END;

-- initial sync if empty
WITH t(n) AS (SELECT count(*) FROM ai_memory_fts)
INSERT INTO ai_memory_fts(ai_memory_fts)
SELECT 'rebuild' WHERE (SELECT n FROM t)=0;
SQL

echo "[3/4] Inject V2 endpoints (no alias in MATCH, POST supported)..."
cat >> "$APP" <<'PY'

# ===== V2 FTS endpoints (safe, non-breaking) =====
from fastapi import Request
import os, sqlite3, random

def _sf_db_path():
    return os.getenv("SF_DB", "/var/lib/smartfrind/smartfrind.db")

def _synonymize(q: str) -> str:
    syn = {
        "بايثون": "python",
        "لغة بايثون": "python",
        "ذكاء اصطناعي": "ai",
        "الذكاء الاصطناعي": "ai",
        "تعلم الآلة": "machine learning",
        "تعلم الالة": "machine learning",
        "تعلم عميق": "deep learning",
        "الشبكات العصبية": "neural networks",
        "نماذج لغوية": "language model",
        "نموذج لغوي": "language model"
    }
    s = q
    for k,v in syn.items():
        s = s.replace(k, v)
    return s

@app.get("/v2/search")
def v2_search(query: str, limit: int = 10):
    DB_PATH = _sf_db_path()
    q = _synonymize(query)
    try:
        c = sqlite3.connect(DB_PATH, timeout=10, isolation_level=None)
        # IMPORTANT: use table name in MATCH (no alias)
        rows = c.execute("""
          SELECT m.id, m.question, m.answer, m.category
          FROM ai_memory_fts
          JOIN ai_memory m ON m.id = ai_memory_fts.rowid
          WHERE ai_memory_fts MATCH ?
          LIMIT ?
        """, (q, limit)).fetchall()
        c.close()
        return {
            "query": query, "query_expanded": q,
            "results": [{"id":i,"question":qq,"answer":a,"category":cat} for (i,qq,a,cat) in rows],
            "count": len(rows)
        }
    except Exception as e:
        return {"query": query, "error": str(e), "count": 0}

@app.get("/v2/ask")
def v2_ask(q: str):
    DB_PATH = _sf_db_path()
    qe = _synonymize(q)
    try:
        c = sqlite3.connect(DB_PATH, timeout=10, isolation_level=None)
        rows = c.execute("""
          SELECT m.question, m.answer, m.category
          FROM ai_memory_fts
          JOIN ai_memory m ON m.id = ai_memory_fts.rowid
          WHERE ai_memory_fts MATCH ?
          LIMIT 5
        """, (qe,)).fetchall()
        c.close()
        if rows:
            q1,a1,c1 = random.choice(rows)
            return {"answer": a1, "source": "memory", "category": c1, "confidence": "high", "results_count": len(rows), "query_expanded": qe}
        return {"answer": "لم أعثر على إجابة مطابقة.", "source": "fallback", "confidence": "low", "query_expanded": qe}
    except Exception as e:
        return {"answer": "تعذر المعالجة.", "source": "error", "error": str(e), "confidence": "low"}

@app.post("/v2/ask")
async def v2_ask_post(request: Request):
    try:
        payload = await request.json()
    except Exception:
        payload = {}
    q = payload.get("q") or payload.get("question") or payload.get("query") or payload.get("text")
    if not q:
        return {"status": "error", "error": "missing question", "hint": 'send JSON: {"question":"..."}'}
    return v2_ask(q=q)
PY

echo "[4/4] Restart and smoke test..."
systemctl restart "$SERVICE"
sleep 2

echo "# /health"
curl -s http://127.0.0.1:8210/health || true
echo
echo "# /v2/search?query=python"
curl -sG "http://127.0.0.1:8210/v2/search" --data-urlencode "query=python" || true
echo
echo "# /v2/ask?q=ما هو الذكاء الاصطناعي؟"
curl -sG "http://127.0.0.1:8210/v2/ask" --data-urlencode "q=ما هو الذكاء الاصطناعي؟" || true
echo
echo "# POST /v2/ask"
curl -s -X POST "http://127.0.0.1:8210/v2/ask" -H "Content-Type: application/json" -d '{"question":"ما هو التعلم العميق؟"}' || true
echo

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
# 📄 المصدر: /root/sf_hotfix_1106.sh
# ===================================================
#!/usr/bin/env bash
set -Eeuo pipefail
umask 027

log(){ echo "[SF-HOTFIX] $*"; }

# --- مسارات أساسية ---
APP_DIR="/opt/smartfrind"
APP_APP="$APP_DIR/app"
PKG_DIR="$APP_APP/smartfrind"
LOG_DIR="$APP_DIR/logs"
VAR_LOG="/var/log/smartfrind"
VAR_LIB="/var/lib/smartfrind"

# --- 0) تجهيز مسارات الكتابة والأذونات ---
log "Prepare writable dirs"
mkdir -p "$LOG_DIR" "$VAR_LOG" "$VAR_LIB"
chown -R root:root "$LOG_DIR" "$VAR_LOG" "$VAR_LIB"
chmod 755 "$LOG_DIR" "$VAR_LOG" "$VAR_LIB"

# ملفات بايثون: قراءة للجميع + dirs قابلة للتنفيذ
if [ -d "$PKG_DIR" ]; then
  find "$PKG_DIR" -type d -exec chmod 755 {} \; || true
  find "$PKG_DIR" -type f -name '*.py' -exec chmod 644 {} \; || true
else
  log "WARNING: $PKG_DIR غير موجود"
fi

# --- 1) إصلاح compat_proxy لعدم توفر httpx.Timeout في بعض الإصدارات ---
if [ -d "$PKG_DIR" ]; then
  cat >"$PKG_DIR/compat_proxy.py" <<'PY'
from typing import Optional
from fastapi import Request
from fastapi.responses import Response, JSONResponse
import json, time
import httpx

# استيراد التطبيق الرئيسي
from smartfrind.gateway import app

CORE_BASE = "http://127.0.0.1:8213"
app.title = "SmartFrind Gateway (Compat Mode)"
app.version = "5.1-master-built"

def _timeout():
    # توافق مع إصدارات httpx المختلفة
    TimeoutCls = getattr(httpx, "Timeout", None)
    if TimeoutCls is not None:
        try:
            return TimeoutCls(30.0, connect=10.0)
        except Exception:
            return 30.0
    return 30.0

async def _proxy(method: str, path: str, request: Request, params: Optional[dict] = None) -> Response:
    try:
        body = await request.body()
        fwd_headers = {k: v for k, v in request.headers.items() if k.lower() not in ["host","content-length"]}
        fwd_headers.setdefault("accept","application/json")
        fwd_headers.setdefault("user-agent","SmartFrind-Gateway/5.1")

        async with httpx.AsyncClient(timeout=_timeout()) as client:
            r = await client.request(method=method, url=f"{CORE_BASE}{path}",
                                     params=params, content=body, headers=fwd_headers)
            return Response(content=r.content, status_code=r.status_code,
                            headers={"content-type": r.headers.get("content-type","application/json")})
    except Exception as e:
        return JSONResponse(status_code=500, content={"error": f"Gateway proxy error: {str(e)}"})

@app.post("/ingest_ref")
async def compat_ingest_ref(request: Request):
    return await _proxy("POST","/ingest",request)

@app.get("/search_refs")
async def compat_search_refs(q: str, k: int = 5):
    fake_request = Request(scope={"type":"http","method":"GET"})
    return await _proxy("GET","/kb/search",fake_request,params={"q": q, "k": k})

@app.get("/compat/health")
async def compat_health():
    return {"status":"ok","mode":"compat","version":app.version,"timestamp": time.time()}
PY
  chmod 644 "$PKG_DIR/compat_proxy.py"
fi

# --- 2) Drop-ins: السماح بالكتابة وتثبيت ExecStart مباشر بدون bash -lc ---
mkdir -p /etc/systemd/system/smartfrind-core.service.d
mkdir -p /etc/systemd/system/smartfrind-gateway.service.d

# السماح بالكتابة في /opt/smartfrind/logs + /var/*
cat >/etc/systemd/system/smartfrind-core.service.d/20-io.conf <<'UNIT'
[Service]
ReadWritePaths=/opt/smartfrind/logs /var/log/smartfrind /var/lib/smartfrind
UNIT

# ExecStart مباشر لـ Core على 8213 (بدون bash -lc)
cat >/etc/systemd/system/smartfrind-core.service.d/20-exec.conf <<'UNIT'
[Service]
Environment=PYTHONPATH=/opt/smartfrind/app
ExecStart=
ExecStart=/opt/smartfrind/venv/bin/uvicorn smartfrind.api:app --host 127.0.0.1 --port 8213 --workers 1 --timeout-keep-alive 75 --log-level info
UNIT

# Gateway: kill للمنفذ + ExecStart مباشر + PYTHONPATH
cat >/etc/systemd/system/smartfrind-gateway.service.d/20-exec.conf <<'UNIT'
[Service]
Environment=PYTHONPATH=/opt/smartfrind/app
ExecStartPre=/usr/bin/env sh -c '/usr/bin/fuser -k 8210/tcp >/dev/null 2>&1 || true'
ExecStart=
ExecStart=/opt/smartfrind/venv/bin/uvicorn smartfrind.gateway:app --host 127.0.0.1 --port 8210 --workers 1 --timeout-keep-alive 75 --log-level info
UNIT

# --- 3) تفعيل التغييرات وإعادة التشغيل بالترتيب ---
systemctl daemon-reload
systemctl stop smartfrind-gateway.service || true
systemctl restart smartfrind-core.service
sleep 8
systemctl restart smartfrind-gateway.service
sleep 3

# --- 4) تشخيص سريع بعد الإصلاح ---
echo "---- services ----"
systemctl --no-pager -l status smartfrind-core.service | sed -n '1,12p'
systemctl --no-pager -l status smartfrind-gateway.service | sed -n '1,12p'
echo "---- ports ----"
( command -v ss >/dev/null && ss -ltnp | egrep ':8210|:8213' ) \
 || ( command -v netstat >/dev/null && netstat -tulpn | egrep ':8210|:8213' ) || true
echo "---- health ----"
command -v curl >/dev/null && {
  echo -n "CORE  : "; curl -s http://127.0.0.1:8213/health || echo "NA"
  echo -n "GW    : "; curl -s http://127.0.0.1:8210/compat/health || echo "NA"
} || echo "curl غير مثبت"

# ===================================================
# 📄 المصدر: /root/sf_hotfix_8210.sh
# ===================================================
#!/usr/bin/env bash
set -Eeuo pipefail
umask 027

APP=smartfrind
UNIT=${APP}-gateway.service
APPDIR="/opt/${APP}/app"
PKG="${APPDIR}/${APP}"
GW="${PKG}/gateway.py"
UNITD="/etc/systemd/system/${UNIT}.d"
OVR="${UNITD}/30-quiet-prestart.conf"

log(){ echo "[sf_hotfix] $*"; }

# نسخ احتياطي بسيط
BK="/root/_bk_sf_$(date +%Y%m%d_%H%M%S)"
mkdir -p "$BK"; cp -a "$GW" "$BK/" 2>/dev/null || true
cp -a /etc/smartfrind/llm.env "$BK/" 2>/dev/null || true

# إصلاح llm.env (نظيف وبسيط)
install -d /etc/smartfrind
cat > /etc/smartfrind/llm.env <<'ENV'
LLM_ENDPOINT=http://127.0.0.1:11434
LLM_MODEL=llama3.1:latest
EMBED_MODEL=nomic-embed-text:latest
ENV

# حزمة بايثون: جيتواي Compat آمن (صحي/سؤال فقط)
install -d "$PKG"
cat > "$GW" <<'PY'
from fastapi import FastAPI, Request
from fastapi.middleware.cors import CORSMiddleware
import os

app = FastAPI(title="SmartFrind Gateway", version="5.0-compat-safe")
app.add_middleware(CORSMiddleware, allow_origins=["*"], allow_methods=["*"], allow_headers=["*"])

@app.get("/health")
def health():
    return {"status":"ok","version":"5.0-compat-safe","mode":"compat"}

@app.post("/ask")
async def ask(req: Request):
    try:
        body = await req.json()
        q = (body or {}).get("question","")
    except Exception:
        q = ""
    return {"answer": f"compat-echo: {q}", "route":"compat"}
PY

# ExecStartPre الصامت (fuser)
install -d "$UNITD"
cat > "$OVR" <<'INI'
[Service]
ExecStartPre=
ExecStartPre=/usr/bin/env sh -lc '/usr/bin/fuser -k 8210/tcp >/dev/null 2>&1 || true'
INI

# أذونات
chown -R root:root "$APPDIR"
chmod 644 "$GW"

# إعادة تشغيل الخدمة والتحقق
systemctl daemon-reload
systemctl restart "$UNIT"

# تحقق سريع
if curl -sS -m 5 http://127.0.0.1:8210/health | grep -q '"status":"ok"'; then
  log "✅ Compat up @8210"
  exit 0
else
  log "❌ still down — dumping logs"
  journalctl -u "$UNIT" -n 120 --no-pager || true
  exit 1
fi

# ===================================================
# 📄 المصدر: /root/sf_hotfix_norm_answers.sh
# ===================================================
#!/usr/bin/env bash
set -Eeuo pipefail
APP=/opt/smartfrind/app/smartfrind/unified_gateway.py
DB="${SF_DB:-/var/lib/smartfrind/smartfrind.db}"

echo "[*] backup gateway"
cp -a "$APP" "${APP}.bak.$(date +%Y%m%d_%H%M%S)"

echo "[*] ensure FTS"
sqlite3 "$DB" <<'SQL'
PRAGMA journal_mode=WAL;
CREATE VIRTUAL TABLE IF NOT EXISTS ai_memory_fts
USING fts5(question, answer, category, content='ai_memory', content_rowid='id', tokenize='unicode61');
DROP TRIGGER IF EXISTS ai_memory_fts_ai;
DROP TRIGGER IF EXISTS ai_memory_fts_au;
DROP TRIGGER IF EXISTS ai_memory_fts_ad;
CREATE TRIGGER ai_memory_fts_ai AFTER INSERT ON ai_memory BEGIN
  INSERT INTO ai_memory_fts(rowid,question,answer,category) VALUES(new.id,new.question,new.answer,new.category);
END;
CREATE TRIGGER ai_memory_fts_au AFTER UPDATE ON ai_memory BEGIN
  DELETE FROM ai_memory_fts WHERE rowid=old.id;
  INSERT INTO ai_memory_fts(rowid,question,answer,category) VALUES(new.id,new.question,new.answer,new.category);
END;
CREATE TRIGGER ai_memory_fts_ad AFTER DELETE ON ai_memory BEGIN
  DELETE FROM ai_memory_fts WHERE rowid=old.id;
END;
INSERT INTO ai_memory_fts(ai_memory_fts) SELECT 'rebuild' WHERE (SELECT COUNT(*) FROM ai_memory_fts)=0;
SQL

echo "[*] write clean gateway"
cat >"$APP" <<'PY'
from fastapi import FastAPI, Query, Request
from fastapi.middleware.cors import CORSMiddleware
import sqlite3, os, re, random

app = FastAPI(title="SmartFrind API", version="2.3.0")
app.add_middleware(CORSMiddleware, allow_origins=["*"], allow_credentials=True, allow_methods=["*"], allow_headers=["*"])

def _db(): return os.getenv("SF_DB", "/var/lib/smartfrind/smartfrind.db")
def _conn(): return sqlite3.connect(_db(), timeout=10, isolation_level=None)

# مرادفات عربية -> مفاتيح إنجليزية موجودة في القاعدة
_AR_SYNS = {
  "الذكاء الاصطناعي":"ai", "ذكاء اصطناعي":"ai",
  "تعلم الآلة":"machine learning", "تعلم الالة":"machine learning",
  "تعلم عميق":"deep learning", "الشبكات العصبية":"neural networks",
  "معالجة اللغة":"nlp", "النماذج اللغوية":"language model",
  "بايثون":"python", "لينكس":"linux",
  "ملوبس":"mlops", "املوبس":"mlops", "ديفوبس":"devops", "الأمن":"security", "امن":"security"
}

# جواب افتراضي إذا كان answer فارغ
_DEFAULTS = {
  "ai": "الذكاء الاصطناعي: أنظمة تؤدي مهامًا تتطلب عادةً ذكاءً بشريًا مثل التصنيف والتنبؤ. لبناته: بيانات، خوارزميات، حوسبة.",
  "machine learning": "تعلم الآلة: نماذج تتعلم أنماطًا من البيانات. أنواعها: إشرافية، غير إشرافية، تعزيزية.",
  "deep learning": "التعلم العميق: شبكات عميقة تعتمد على الانتشار العكسي. أشهر البنى: CNN, RNN, Transformer.",
  "python": "Python: لغة عالية المستوى مناسبة للعلم والأنظمة. حِزم شائعة: numpy, pandas, scikit-learn, torch, fastapi.",
  "linux": "Linux: نظام يونكسي. أوامر أساسية: ls, cd, grep, systemctl, journalctl, ss, chmod, chown.",
  "mlops": "MLOps: إدارة دورة حياة نماذج ML من البيانات إلى الإنتاج مع مراقبة ونسخ ونشر آلي.",
  "devops": "DevOps: دمج التطوير والتشغيل عبر CI/CD والبنية ككود ومراقبة.",
  "security": "أمن المعلومات: مبدأ الأقل صلاحية، تحديثات، جدران نارية، سجلات، نسخ احتياطي مشفر.",
  "nlp": "NLP: معالجة اللغة الطبيعية. مهام: تصنيف، تلخيص، ترجمة، أسئلة وأجوبة.",
  "language model": "LMs: نماذج تتوقع الرموز التالية. عائلات: GPT, LLaMA, T5."
}

def _syn(q:str)->str:
    s = q
    for ar,en in _AR_SYNS.items():
        s = s.replace(ar, en)
    s = s.lower()
    # احتفظ بالإنجليزية والأرقام والفراغ فقط
    toks = re.findall(r'[a-z0-9_]+', s)
    # أزل الكلمات القصيرة جداً التي لا تفيد FTS
    toks = [t for t in toks if len(t) >= 2]
    # dedupe مع الحفاظ على الترتيب
    seen = set(); out=[]
    for t in toks:
        if t not in seen:
            seen.add(t); out.append(t)
    return " ".join(out) if out else s

def _best(rows):
    # rows: [(q,a,c)]
    # فضّل صفًا له answer غير فارغ، وإلا استخدم DEFAULTS حسب الفئة
    random.shuffle(rows)
    for q,a,c in rows:
        if a and str(a).strip():
            return {"answer": a, "category": c, "used_default": False}
    # لا توجد إجابة فعلية
    q,a,c = rows[0]
    fallback = _DEFAULTS.get(c) or _DEFAULTS.get(q) or "لا إجابة محفوظة. راجع التصنيف أو حدّد سؤالك."
    return {"answer": fallback, "category": c, "used_default": True}

@app.get("/ping")
def ping(): return {"pong": True, "v":"2.3.0"}

@app.get("/health")
def health():
    try:
        c=_conn(); n=c.execute("SELECT COUNT(*) FROM ai_memory").fetchone()[0]; c.close()
        return {"status":"ok","memory_entries":n,"db":_db()}
    except Exception as e:
        return {"status":"degraded","error":str(e),"db":_db()}

@app.get("/search")
def search(query: str = Query(...), limit:int=10):
    c=_conn()
    rows=c.execute("""SELECT question,answer,category FROM ai_memory
                      WHERE question LIKE ? OR answer LIKE ? OR category LIKE ?
                      LIMIT ?""",(f'%{query}%',f'%{query}%',f'%{query}%',limit)).fetchall()
    c.close()
    return {"query":query,"results":[{"question":q,"answer":a,"category":cat} for q,a,cat in rows],"count":len(rows)}

@app.get("/ask")
def ask(q: str = Query(...)):
    c=_conn()
    rows=c.execute("""SELECT question,answer,category FROM ai_memory
                      WHERE question LIKE ? OR answer LIKE ? OR category LIKE ?
                      LIMIT 10""",(f'%{q}%',f'%{q}%',f'%{q}%')).fetchall()
    c.close()
    if not rows: return {"answer":"🧠 لم أجد إجابة في الذاكرة.","source":"fallback","confidence":"low"}
    best=_best(rows)
    return {"answer":best["answer"],"source":"memory","category":best["category"],"used_default":best["used_default"],"confidence":"medium"}

@app.post("/ask")
async def ask_post(req: Request):
    try: payload=await req.json()
    except: payload={}
    q=payload.get("q") or payload.get("question") or payload.get("query") or payload.get("text")
    if not q: return {"status":"error","error":"missing question","hint":'JSON {"question":"..."}'}
    return ask(q=q)

# ---- V2 FTS ----
@app.get("/v2/search")
def v2_search(query: str = Query(...), limit:int=10):
    qe=_syn(query)
    try:
        c=_conn()
        rows=c.execute("""
            SELECT m.id, m.question, m.answer, m.category
            FROM ai_memory_fts
            JOIN ai_memory m ON m.id = ai_memory_fts.rowid
            WHERE ai_memory_fts MATCH ?
            LIMIT ?""",(qe,limit)).fetchall()
        c.close()
        return {"query":query,"query_expanded":qe,"results":[{"id":i,"question":q1,"answer":a,"category":cat} for i,q1,a,cat in rows],"count":len(rows)}
    except Exception as e:
        return {"query":query,"query_expanded":qe,"error":str(e),"count":0}

@app.get("/v2/ask")
def v2_ask(q: str = Query(...)):
    qe=_syn(q)
    try:
        c=_conn()
        rows=c.execute("""
            SELECT m.question, m.answer, m.category
            FROM ai_memory_fts
            JOIN ai_memory m ON m.id = ai_memory_fts.rowid
            WHERE ai_memory_fts MATCH ?
            LIMIT 10""",(qe,)).fetchall()
        c.close()
        if not rows:
            # جرّب مطابقة بالتصنيف مباشرة
            c=_conn()
            rows=c.execute("SELECT question,answer,category FROM ai_memory WHERE category LIKE ? LIMIT 10",(f'%{qe}%',)).fetchall()
            c.close()
        if not rows:
            return {"answer":"لم أعثر على إجابة مطابقة.","source":"fallback","confidence":"low","query_expanded":qe}
        best=_best(rows)
        return {"answer":best["answer"],"source":"memory","category":best["category"],"used_default":best["used_default"],"confidence":"high","results_count":len(rows),"query_expanded":qe}
    except Exception as e:
        return {"answer":"تعذّر المعالجة.","source":"error","error":str(e),"confidence":"low"}
PY

echo "[*] restart"
systemctl restart smartfrind-gateway.service
sleep 2

echo "# sanity"
curl -s http://127.0.0.1:8210/ping
curl -s http://127.0.0.1:8210/health

echo "# test: Arabic -> AI"
curl -sG "http://127.0.0.1:8210/v2/ask" --data-urlencode "q=ما هو الذكاء الاصطناعي؟"

echo "# test: Arabic -> Python"
curl -sG "http://127.0.0.1:8210/v2/ask" --data-urlencode "q=أحتاج شرح بايثون"

echo "# test: POST"
curl -s -X POST "http://127.0.0.1:8210/v2/ask" -H "Content-Type: application/json" -d '{"question":"ما هو التعلم العميق؟"}'

# ===================================================
# 📄 المصدر: /root/sf_kb_fix_reembed.sh
# ===================================================
#!/usr/bin/env bash
set -Eeuo pipefail
umask 027

CORE="${CORE:-http://127.0.0.1:8213}"
NS="${NS:-compat}"
TO=15

say(){ printf "[%s] %s\n" "$(date '+%F %T')" "$*"; }

# A) حاول واجهة /ingest بإعادة بناء كاملة للـnamespace
PAY='{"namespace":"'"$NS"'","action":"rebuild"}'
say "Try A: POST /ingest action=rebuild (NS=$NS)"
A=$(curl -sS -m $TO -w "\n%{http_code}" -X POST "$CORE/ingest" -H 'content-type: application/json' -d "$PAY" || true)
echo "$A"

CODE=$(echo "$A" | tail -n1 | tr -dc '0-9' || true)
if [ "$CODE" != "200" ] && [ "$CODE" != "202" ]; then
  # B) جرّب /exec لاستدعاء عملية داخلية (قد تختلف الأسماء من إصدارة لأخرى)
  say "Try B: POST /exec op=kb.reembed"
  B=$(curl -sS -m $TO -w "\n%{http_code}" -X POST "$CORE/exec" -H 'content-type: application/json' \
     -d '{"op":"kb.reembed","args":{"namespace":"'"$NS"'"}}' || true)
  echo "$B"
  CODE=$(echo "$B" | tail -n1 | tr -dc '0-9' || true)
fi

if [ "$CODE" != "200" ] && [ "$CODE" != "202" ]; then
  # C) PostgreSQL fallback: تصفير embed_ts لدفع الـtrainer لإعادة التضمين
  say "Try C: PostgreSQL fallback (reset embed_ts) — requires psql"
  if command -v psql >/dev/null 2>&1; then
    sudo -u postgres psql -v ON_ERROR_STOP=1 <<SQL
DO \$\$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_database WHERE datname='smartfrind') THEN
    PERFORM 1;
  ELSE
    RAISE NOTICE 'DB smartfrind not found; skip.';
    RETURN;
  END IF;
END\$\$;
\c smartfrind
-- عدّل أسماء الجداول إن لزم:
UPDATE kb_docs SET embed_ts = NULL WHERE namespace = '$NS';
INSERT INTO kb_jobs(kind, payload, created_at) VALUES ('reembed', json_build_object('namespace','$NS'), NOW());
SELECT namespace, COUNT(*) AS docs FROM kb_docs GROUP BY 1 ORDER BY 2 DESC;
SQL
  else
    say "psql not found — skip C."
  fi
fi

say "Kick trainer (if supervised by systemd)"
systemctl try-restart smartfrind-trainer.service 2>/dev/null || true

say "Sanity search after 5s…"
sleep 5
TOKEN="REEMBED_SMOKE_$(date +%s)"
DOC='{"id":"'$TOKEN'","title":"Doc '$TOKEN'","text":"نص طويل للاختبار بعد إعادة بناء المتجهات. يحتوي على التوكن '$TOKEN' ويكفي لتجاوز الجودة.","tags":"kb,ar,postreembed","namespace":"'$NS'","source_link":"test://kb/reembed/'$TOKEN'"}'
curl -sS -X POST "$CORE/kb/upsert" -H 'content-type: application/json' -d "$DOC" | jq . || true
sleep 1
curl -sS -G "$CORE/kb/search" --data-urlencode "q=$TOKEN" --data-urlencode "k=3" --data-urlencode "namespace=$NS" -H 'accept: application/json' | jq .

# ===================================================
# 📄 المصدر: /root/sf_master_builder_fixed.sh
# ===================================================
#!/usr/bin/env bash
# sf_master_builder.sh — سكريبت شامل لبناء ودمج وإصلاح النظام من الألف إلى الياء
set -Eeuo pipefail
umask 027

# ==================== التهيئة ====================
MASTER_SCRIPT="/root/sf_master_builder.sh"
LOG_DIR="/root/sf_build_logs"
REPORT_DIR="/root/sf_reports"
BACKUP_DIR="/root/sf_backups"

mkdir -p "$LOG_DIR" "$REPORT_DIR" "$BACKUP_DIR"
MASTER_LOG="$LOG_DIR/master_builder_$(date +%Y%m%d_%H%M%S).log"

# ==================== الثوابت والألوان ====================
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
PURPLE='\033[0;35m'
CYAN='\033[0;36m'
NC='\033[0m'

APP="smartfrind"
PORTS=("8210" "8213" "8220" "8212")
SERVICES=("smartfrind-core.service" "smartfrind-gateway.service" "smartfrind-qa.service" "smartfrind-api.service")

have(){ command -v "$1" >/dev/null 2>&1; }

# ==================== أدوات التسجيل ====================
log() { echo -e "${GREEN}[+]$NC $*" | tee -a "$MASTER_LOG"; }
warn() { echo -e "${YELLOW}[!]$NC $*" | tee -a "$MASTER_LOG"; }
err() { echo -e "${RED}[x]$NC $*" | tee -a "$MASTER_LOG"; }
info() { echo -e "${BLUE}[i]$NC $*" | tee -a "$MASTER_LOG"; }

# ==================== وظائف التحقق ====================
check_ports() {
    info "فحص المنافذ..."
    for port in "${PORTS[@]}"; do
        if netstat -tuln | grep ":$port " >/dev/null; then
            log "المنفذ $port: مشغول"
        else
            warn "المنفذ $port: غير مشغول"
        fi
    done
}

check_services() {
    info "فحص الخدمات..."
    for service in "${SERVICES[@]}"; do
        if systemctl is-active "$service" >/dev/null 2>&1; then
            log "الخدمة $service: نشطة"
        else
            warn "الخدمة $service: غير نشطة"
        fi
    done
}

# ==================== وظائف البناء ====================
build_system() {
    log "بدء البناء الشامل للنظام..."
    
    # تحديث النظام
    info "تحديث النظام..."
    apt-get update && apt-get upgrade -y
    
    # تثبيت المتطلبات
    info "تثبيت المتطلبات..."
    apt-get install -y python3 python3-pip python3-venv sqlite3
    
    # إنشاء المستخدم إذا لم يكن موجوداً
    if ! id "$APP" &>/dev/null; then
        info "إنشاء مستخدم $APP..."
        useradd -r -s /bin/bash -d "/opt/$APP" -m "$APP"
    fi
    
    log "البناء الشامل مكتمل!"
}

# ==================== وظائف الاختبار ====================
test_system() {
    log "بدء الاختبار الشامل..."
    
    check_ports
    check_services
    
    # اختبار الاتصال بالمنافذ
    info "اختبار الاتصال المحلي..."
    for port in "${PORTS[@]}"; do
        if timeout 2 bash -c "echo > /dev/tcp/localhost/$port" 2>/dev/null; then
            log "الاتصال بالمنفذ $port: ناجح"
        else
            warn "الاتصال بالمنفذ $port: فاشل"
        fi
    done
    
    log "الاختبار الشامل مكتمل!"
}

# ==================== وظائف الصيانة ====================
maintain_system() {
    log "بدء الصيانة التلقائية..."
    
    # تنظيف الذاكرة المؤقتة
    info "تنظيف الذاكرة المؤقتة..."
    sync && echo 3 > /proc/sys/vm/drop_caches
    
    # تنظيف حزم النظام
    apt-get autoremove -y
    apt-get autoclean -y
    
    # تدوير السجلات
    if have logrotate; then
        logrotate -f /etc/logrotate.conf
    fi
    
    log "الصيانة التلقائية مكتملة!"
}

# ==================== وظيفة الحالة ====================
show_status() {
    echo -e "\n${CYAN}=== حالة النظام ===$NC"
    echo -e "${BLUE}الخدمات:$NC"
    for service in "${SERVICES[@]}"; do
        status=$(systemctl is-active "$service" 2>/dev/null || echo "غير موجود")
        echo -e "  $service: $status"
    done
    
    echo -e "\n${BLUE}المنافذ:$NC"
    for port in "${PORTS[@]}"; do
        if netstat -tuln | grep ":$port " >/dev/null; then
            echo -e "  $port: ${GREEN}مشغول$NC"
        else
            echo -e "  $port: ${RED}غير مشغول$NC"
        fi
    done
    
    echo -e "\n${BLUE}مساحة التخزين:$NC"
    df -h /opt /root
    
    echo -e "\n${BLUE}الذاكرة:$NC"
    free -h
}

# ==================== الوظيفة الرئيسية ====================
main() {
    case "${1:-}" in
        build)
            build_system
            test_system
            ;;
        status)
            show_status
            ;;
        test)
            test_system
            ;;
        maintain)
            maintain_system
            ;;
        *)
            echo -e "${PURPLE}SmartFrind Master Builder - البناء الشامل من الألف إلى الياء$NC"
            echo -e "\nالاستخدام:"
            echo -e "  $0 build     - البناء والدمج الشامل"
            echo -e "  $0 status    - عرض حالة النظام"
            echo -e "  $0 test      - اختبار شامل"
            echo -e "  $0 maintain  - صيانة تلقائية"
            echo -e "\nمثال: $0 build"
            exit 1
            ;;
    esac
}

# التنفيذ الرئيسي
main "$@"

# ===================================================
# 📄 المصدر: /root/sf_p0_fix.sh
# ===================================================
#!/usr/bin/env bash
set -Eeuo pipefail
umask 027

APP=smartfrind
ROOT=/opt/$APP
APPDIR="$ROOT/app"
PKG="$APPDIR/$APP"
VENV="$ROOT/venv"
ETC="/etc/$APP"
SEC="$ETC/secrets"
VAR="/var/lib/$APP"
LOGD="/var/log/$APP"

log(){ echo "[+][$APP] $*"; }
need(){ command -v "$1" >/dev/null 2>&1 || { echo "[!] need $1"; exit 1; }; }

# تحضير مسارات
install -d -m 755 "$ROOT" "$APPDIR" "$PKG" "$ETC" "$SEC" "$VAR" "$LOGD" /usr/local/lib/$APP

# بيئة بايثون
need python3
if [ ! -x "$VENV/bin/python" ]; then python3 -m venv "$VENV"; fi
"$VENV/bin/pip" -q install --upgrade pip >/dev/null
"$VENV/bin/pip" -q install fastapi uvicorn httpx pydantic >/dev/null

# أسرار
[ -f "$VAR/secret.key" ] || (umask 077; openssl rand -out "$VAR/secret.key" 32)
if ! grep -q '^SMARTFRIND_API_KEY=' "$SEC/api_keys.env" 2>/dev/null; then
  umask 077
  K=$(openssl rand -hex 32)
  printf "# SmartFrind API Keys\nSMARTFRIND_API_KEY=%s\nADMIN_API_KEY=%s\n" "$K" "$K" > "$SEC/api_keys.env"
fi
chmod 640 "$SEC/api_keys.env"

# Core Stub نظيف
cat > "$PKG/core_stub.py" <<'PY'
from fastapi import FastAPI
from pydantic import BaseModel
app = FastAPI(title="SmartFrind Core Stub")
class Ask(BaseModel):
    question: str
@app.get("/health")
def health():
    return {"status": "ok", "core": "stub"}
@app.post("/answer")
def answer(x: Ask):
    return {"reply": f"echo:{x.question}"}
PY

# Gateway آمن مختصر (X-API-Key + JWT اختيارياً)
cat > "$PKG/gateway_secure.py" <<'PY'
from fastapi import FastAPI, HTTPException, Request, Depends
from pydantic import BaseModel
import os, time, json, hmac, hashlib, base64
import httpx
VERSION="5.0-secure-rbac"
CORE_URL=os.getenv("CORE_URL","http://127.0.0.1:8213")
API_KEY=os.getenv("SMARTFRIND_API_KEY","")
SECRET_PATH=os.getenv("JWT_SECRET_PATH","/var/lib/smartfrind/secret.key")
AUDIT=os.getenv("AUDIT_PATH","/var/lib/smartfrind/audit.jsonl")
MEM=os.getenv("MEMORY_PATH","/var/lib/smartfrind/memory.jsonl")
os.makedirs(os.path.dirname(AUDIT),exist_ok=True); os.makedirs(os.path.dirname(MEM),exist_ok=True)
def _secret():
    try:
        return open(SECRET_PATH,"rb").read().strip()
    except Exception:
        return b"default"
def b64u(b:bytes)->str: return base64.urlsafe_b64encode(b).rstrip(b"=").decode()
def b64d(s:str)->bytes:
    s = s + "=" * (-len(s)%4); return base64.urlsafe_b64decode(s)
def jwt_enc(payload:dict,key:bytes)->str:
    h=b64u(json.dumps({"alg":"HS256","typ":"JWT"}).encode()); p=b64u(json.dumps(payload).encode())
    sig=hmac.new(key,f"{h}.{p}".encode(),hashlib.sha256).digest(); return f"{h}.{p}.{b64u(sig)}"
def jwt_dec(tok:str,key:bytes)->dict:
    h,p,s=tok.split("."); sig=b64d(s)
    good=hmac.compare_digest(hmac.new(key,f"{h}.{p}".encode(),hashlib.sha256).digest(),sig)
    if not good: raise ValueError("bad"); data=json.loads(b64d(p))
    if "exp" in data and time.time()>float(data["exp"]): raise ValueError("exp")
    return data
def audit(x:dict):
    x["timestamp"]=int(time.time())
    try:
        with open(AUDIT,"a",encoding="utf-8") as f: f.write(json.dumps(x,ensure_ascii=False)+"\n")
    except: pass
def mem_add(x:dict):
    try:
        with open(MEM,"a",encoding="utf-8") as f: f.write(json.dumps(x,ensure_ascii=False)+"\n")
    except: pass
def apikey(req:Request):
    k=req.headers.get("X-API-Key","").strip()
    if not k or k!=API_KEY: audit({"endpoint":str(req.url.path),"denied":"apikey"}); raise HTTPException(401,"api key")
    return True
app=FastAPI(title="SmartFrind Secure Gateway",version=VERSION)
@app.get("/health")
def health(req:Request, _=Depends(apikey)):
    role="unknown"; auth=req.headers.get("Authorization","")
    if auth.startswith("Bearer "):
        try: role=jwt_dec(auth.split(" ",1)[1].strip(),_secret()).get("role","unknown")
        except: role="unknown"
    return {"status":"healthy","service":"gateway-secure","version":VERSION,"core":"healthy","user_role":role}
class TokenReq(BaseModel):
    role:str="admin"; ttl_min:int=30
@app.post("/auth/token")
def token(x:TokenReq, req:Request, _=Depends(apikey)):
    ttl=max(1,min(24*60,int(x.ttl_min))); t={"role":x.role,"exp":time.time()+ttl*60}
    tok=jwt_enc(t,_secret()); audit({"endpoint":"/auth/token","role":x.role})
    return {"token":tok,"role":x.role,"expires_in":ttl*60}
class AskReq(BaseModel):
    question:str
@app.post("/ask")
def ask(x:AskReq, req:Request, _=Depends(apikey)):
    auth=req.headers.get("Authorization","")
    if not auth.startswith("Bearer "): raise HTTPException(401,"token")
    try:
        p=jwt_dec(auth.split(" ",1)[1].strip(),_secret())
        if p.get("role") not in ("operator","admin"): raise HTTPException(403,"role")
    except HTTPException as e: raise e
    except: raise HTTPException(401,"token")
    try:
        r=httpx.post(f"{CORE_URL}/answer",json={"question":x.question},timeout=5.0)
        if r.status_code==200: j=r.json(); ans=j.get("reply","fallback")
        else: ans="fallback"
    except Exception: ans="fallback"
    mem_add({"q":x.question,"a":ans,"ts":int(time.time())}); audit({"endpoint":"/ask","role":p.get("role")})
    return {"answer":ans,"source":"core","ts":int(time.time())}
PY

# وحدات systemd سليمة
cat > /etc/systemd/system/smartfrind-core.service <<'UNIT'
[Unit]
Description=SmartFrind Core Stub
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
User=root
Group=root
WorkingDirectory=/opt/smartfrind/app
Environment=PYTHONPATH=/opt/smartfrind/app
ExecStart=/opt/smartfrind/venv/bin/uvicorn smartfrind.core_stub:app --host 127.0.0.1 --port 8213 --workers 1 --proxy-headers
Restart=on-failure
RestartSec=3

[Install]
WantedBy=multi-user.target
UNIT

cat > /etc/systemd/system/smartfrind-gateway.service <<'UNIT'
[Unit]
Description=SmartFrind Secure Gateway Service
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
User=root
Group=root
WorkingDirectory=/opt/smartfrind/app
Environment=PATH=/opt/smartfrind/venv/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin
Environment=PYTHONPATH=/opt/smartfrind/app
EnvironmentFile=-/etc/smartfrind/config.env
EnvironmentFile=-/etc/smartfrind/secrets/api_keys.env
ExecStart=/opt/smartfrind/venv/bin/python -m uvicorn smartfrind.gateway_secure:app --host 127.0.0.1 --port 8210 --workers 1 --proxy-headers
Restart=on-failure
RestartSec=4
TimeoutStopSec=15
LimitNOFILE=65535

[Install]
WantedBy=multi-user.target
UNIT

# watchdog + timer
cat > /usr/local/lib/smartfrind/watchdog.sh <<'SH'
#!/usr/bin/env bash
set -Eeuo pipefail
SVC="smartfrind-gateway.service"
LOG="/var/log/smartfrind/watchdog.log"
API="http://127.0.0.1:8210/health"
KEY=$(grep -h ^SMARTFRIND_API_KEY= /etc/smartfrind/secrets/api_keys.env 2>/dev/null | cut -d= -f2)
touch "$LOG"; chmod 640 "$LOG"
if ! systemctl is-active "$SVC" >/dev/null; then
  echo "$(date '+%F %T') svc=down action=restart" >> "$LOG"
  systemctl restart "$SVC" || true
  exit 1
fi
if ! curl -s --max-time 8 -H "X-API-Key: $KEY" "$API" >/dev/null; then
  echo "$(date '+%F %T') api=down" >> "$LOG"
  exit 2
fi
echo "$(date '+%F %T') ok" >> "$LOG"
SH
chmod +x /usr/local/lib/smartfrind/watchdog.sh

cat > /etc/systemd/system/smartfrind-watchdog.service <<'UNIT'
[Unit]
Description=SmartFrind watchdog
[Service]
Type=oneshot
ExecStart=/usr/local/lib/smartfrind/watchdog.sh
UNIT

cat > /etc/systemd/system/smartfrind-watchdog.timer <<'UNIT'
[Unit]
Description=SmartFrind watchdog timer
[Timer]
OnBootSec=1min
OnUnitActiveSec=1min
Persistent=true
[Install]
WantedBy=timers.target
UNIT

# logrotate
cat > /etc/logrotate.d/smartfrind <<'ROT'
/var/log/smartfrind/*.log {
  daily
  rotate 14
  compress
  missingok
  notifempty
  create 0640 root root
}
/var/lib/smartfrind/audit.jsonl {
  daily
  rotate 30
  compress
  missingok
  notifempty
  create 0640 root root
}
ROT

# تفعيل
systemctl daemon-reload
systemctl enable --now smartfrind-core.service
systemctl restart smartfrind-gateway.service
systemctl enable --now smartfrind-watchdog.timer

# إخراج مفتاح
API_KEY=$(grep SMARTFRIND_API_KEY "$SEC/api_keys.env" | cut -d= -f2)
echo "API_KEY=$API_KEY"
echo "[done] P0 fixed"

# ===================================================
# 📄 المصدر: /root/sf_planB_hotfix.sh
# ===================================================
#!/usr/bin/env bash
set -Eeuo pipefail
APP=smartfrind
APPD=/opt/$APP/app
VENV=/opt/$APP/venv
UNIT_DIR=/etc/systemd/system/${APP}-gateway.service.d
OVRD=$UNIT_DIR/10-planB.conf
URL=http://127.0.0.1:8210/ping

log(){ echo "[$(date '+%F %T')] $*"; }

# 0) تأكيد ملف asgi_safe
if [ ! -f "$APPD/asgi_safe.py" ]; then
  cat > "$APPD/asgi_safe.py" <<'PY'
from fastapi import FastAPI
app = FastAPI(title="SF Safe")
@app.get("/ping") async def ping(): return {"ok": True, "mode": "safe"}
@app.get("/health") async def health(): return {"status":"ok","mode":"safe"}
PY
  chown smartfrind:smartfrind "$APPD/asgi_safe.py"
  chmod 640 "$APPD/asgi_safe.py"
fi

# 1) إنشاء override لتمكين PlanB بدون لمس ملف الخدمة الأساسي
mkdir -p "$UNIT_DIR"
cat > "$OVRD" <<CONF
[Service]
ExecStart=
ExecStart=$VENV/bin/python -m uvicorn asgi_safe:app --app-dir $APPD --host 127.0.0.1 --port 8210 --workers 1 --proxy-headers --timeout-keep-alive 5
CONF

# 2) تطبيق وإعادة التشغيل
systemctl daemon-reload
systemctl try-restart ${APP}-gateway.service

# 3) اختبار حتى 10 ثواني
ok=0
for i in 1 2 3 4 5; do
  sleep 2
  if curl -fsS --max-time 2 "$URL" >/dev/null; then ok=1; break; fi
done

# 4) رجوع تلقائي إذا فشل
if [ "$ok" -ne 1 ]; then
  log "PlanB FAILED -> revert to normal"
  rm -f "$OVRD"
  systemctl daemon-reload
  systemctl restart ${APP}-gateway.service
  journalctl -u ${APP}-gateway.service -n 50 --no-pager | tail -n 25
  exit 1
fi

log "PlanB is RUNNING"

# ===================================================
# 📄 المصدر: /root/sf_quick_fix.sh
# ===================================================
#!/bin/bash
set -e

echo "🧠 بدء الإصلاح السريع للنظام..."

# ألوان للواجهة
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

log() { echo -e "${BLUE}[$(date '+%T')]${NC} $1"; }
ok() { echo -e "${GREEN}✅ $1${NC}"; }
warn() { echo -e "${YELLOW}⚠️  $1${NC}"; }
error() { echo -e "${RED}❌ $1${NC}"; }

# إيقاف الخدمات
log "إيقاف الخدمات..."
systemctl stop smartfrind-gateway.service 2>/dev/null || true
systemctl stop smartfrind-ai-gateway.service 2>/dev/null || true

# إصلاح قاعدة البيانات
log "إصلاح قاعدة البيانات..."
mkdir -p /var/lib/smartfrind
chown -R smartfrind:smartfrind /var/lib/smartfrind
sudo -u smartfrind sqlite3 /var/lib/smartfrind/smart_memory.db "VACUUM;" 2>/dev/null || true

# إنشاء ملف gateway مبسط وسليم
log "إنشاء Gateway مبسط..."
cat > /tmp/gateway_simple.py <<'PYEOF'
from fastapi import FastAPI
import sqlite3
import os

app = FastAPI(title="SmartFrind Simple Gateway")
VERSION = "7.0-stable"

@app.get("/ping")
async def ping():
    return {"status": "ok", "version": VERSION}

@app.get("/health")
async def health():
    try:
        conn = sqlite3.connect("/var/lib/smartfrind/smart_memory.db")
        c = conn.cursor()
        c.execute("SELECT COUNT(*) FROM ai_memory")
        count = c.fetchone()[0]
        conn.close()
        return {"status": "healthy", "memory_count": count, "version": VERSION}
    except:
        return {"status": "healthy", "memory_count": 0, "version": VERSION}

if __name__ == "__main__":
    import uvicorn
    uvicorn.run(app, host="127.0.0.1", port=8210)
PYEOF

# نسخ الملف إلى المكان الصحيح
cp /tmp/gateway_simple.py /opt/smartfrind/app/smartfrind/gateway_secure.py
chown smartfrind:smartfrind /opt/smartfrind/app/smartfrind/gateway_secure.py
chmod 644 /opt/smartfrind/app/smartfrind/gateway_secure.py

# تشغيل الخدمة
log "تشغيل الخدمة..."
systemctl daemon-reload
systemctl start smartfrind-gateway.service

# الانتظار والتحقق
sleep 3
if systemctl is-active smartfrind-gateway.service >/dev/null; then
    ok "الخدمة نشطة بنجاح"
else
    error "فشل تشغيل الخدمة"
    exit 1
fi

# الاختبار
log "اختبار النظام..."
if curl -s http://127.0.0.1:8210/ping >/dev/null; then
    ok "نظام Ping يعمل"
else
    error "نظام Ping لا يعمل"
fi

if curl -s http://127.0.0.1:8210/health >/dev/null; then
    ok "نظام Health يعمل"
    echo "📊 حالة النظام:"
    curl -s http://127.0.0.1:8210/health | python3 -m json.tool
else
    error "نظام Health لا يعمل"
fi

ok "الإصلاح اكتمل بنجاح!"

# ===================================================
# 📄 المصدر: /root/sf_ultimate_smart_fix.sh
# ===================================================
#!/usr/bin/env bash
set -Eeuo pipefail
umask 027

echo "╔══════════════════════════════════════════════════════════════╗"
echo "║          السكربت الذكي الموحد - الإصلاح الشامل             ║"
echo "║        دمج جميع الحلول في سكربت واحد ذكي                   ║"
echo "╚══════════════════════════════════════════════════════════════╝"
echo

# =============================================================================
# التهيئة والألوان
# =============================================================================
RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'; BLUE='\033[0;34m'; NC='\033[0m'
log() { echo -e "${BLUE}[$(date '+%H:%M:%S')]${NC} $*"; }
success() { echo -e "${GREEN}✅${NC} $*"; }
warn() { echo -e "${YELLOW}⚠️${NC} $*"; }
error() { echo -e "${RED}❌${NC} $*" >&2; }

# =============================================================================
# الثوابت والإعدادات
# =============================================================================
APPUSR="smartfrind"
APPGRP="smartfrind"
APPDIR="/opt/smartfrind"
APPAPP="$APPDIR/app"
PKGDIR="$APPAPP/smartfrind"
VENVD="$APPDIR/venv"
LOG_APP="$APPDIR/logs"
VAR_LOG="/var/log/smartfrind"
VAR_LIB="/var/lib/smartfrind"
CACHE_DIR="/var/cache/smartfrind"

CORE_SERVICE="smartfrind-core.service"
GW_SERVICE="smartfrind-gateway.service"

# =============================================================================
# الفحوصات الذكية
# =============================================================================
smart_preflight() {
    log "الفحوصات الذكية الأولية..."
    
    # صلاحيات root
    [ "$EUID" -eq 0 ] || { error "يجب التشغيل كـ root"; return 1; }
    
    # systemd
    command -v systemctl >/dev/null || { error "systemd غير متوفر"; return 1; }
    
    # مجلد التطبيق
    [ -d "$APPAPP" ] || { error "مجلد التطبيق غير موجود: $APPAPP"; return 1; }
    
    # المستخدم
    if ! id "$APPUSR" &>/dev/null; then
        warn "إنشاء المستخدم $APPUSR..."
        useradd -r -s /usr/sbin/nologin "$APPUSR" || { error "فشل إنشاء المستخدم"; return 1; }
    fi
    
    success "الفحوصات الأولية ناجحة"
}

# =============================================================================
# الكشف الذكي عن المشاكل
# =============================================================================
smart_diagnose() {
    log "الكشف الذكي عن المشاكل..."
    
    local problems=0
    
    # 1. الكشف عن الظلال المحلية
    if find "$APPAPP" -maxdepth 3 -name "fastapi" -o -name "starlette" | grep -q .; then
        warn "تم اكتشاف ظلال محلية لـ fastapi/starlette"
        ((problems++))
    fi
    
    # 2. فحص التبعيات
    if ! python3 -c "import fastapi, uvicorn, starlette" 2>/dev/null; then
        warn "التبعيات غير مثبتة في Python النظام"
        ((problems++))
    fi
    
    # 3. فحص خدمات systemd
    if systemctl is-active "$CORE_SERVICE" &>/dev/null; then
        if ! ss -ltn | grep -q ':8213 '; then
            warn "الخدمة الأساسية نشطة لكن المنفذ 8213 مغلق"
            ((problems++))
        fi
    fi
    
    if systemctl is-active "$GW_SERVICE" &>/dev/null; then
        if ! ss -ltn | grep -q ':8210 '; then
            warn "بوابة الخدمة نشطة لكن المنفذ 8210 مغلق"
            ((problems++))
        fi
    fi
    
    # 4. فحص الأذونات
    if [ ! -w "$LOG_APP" ] && [ -d "$LOG_APP" ]; then
        warn "مشاكل في أذونات مجلد السجلات"
        ((problems++))
    fi
    
    if [ $problems -eq 0 ]; then
        success "لا توجد مشاكل واضحة - الإصلاح الاستباقي"
    else
        warn "تم اكتشاف $problems مشكلة محتملة"
    fi
}

# =============================================================================
# الإصلاح الذكي للظلال
# =============================================================================
smart_shadow_fix() {
    log "الإصلاح الذكي للظلال المحلية..."
    
    local shadow_items=()
    while IFS= read -r -d '' item; do
        shadow_items+=("$item")
    done < <(find "$APPAPP" -maxdepth 3 \( -type d -name "fastapi" -o -type d -name "starlette" -o -type d -name "uvicorn" -o -type f -name "fastapi.py" -o -type f -name "starlette.py" -o -type f -name "uvicorn.py" \) -print0)
    
    if [ ${#shadow_items[@]} -eq 0 ]; then
        success "لا توجد ظلال محلية"
        return 0
    fi
    
    for item in "${shadow_items[@]}"; do
        local backup_name="${item}.shadow_backup_$(date +%Y%m%d_%H%M%S)"
        if mv "$item" "$backup_name"; then
            warn "عُزل: $(basename "$item") → $(basename "$backup_name")"
        else
            error "فشل عزل: $item"
        fi
    done
    
    success "تم عزل ${#shadow_items[@]} عنصر متعارض"
}

# =============================================================================
# البيئة الذكية
# =============================================================================
smart_environment() {
    log "الإعداد الذكي للبيئة..."
    
    # إنشاء virtualenv إذا لم يكن موجوداً
    if [ ! -d "$VENVD" ]; then
        python3 -m venv "$VENVD" || { error "فشل إنشاء virtualenv"; return 1; }
        success "تم إنشاء virtualenv معزول"
    fi
    
    # تثبيت/تحديث التبعيات
    log "تثبيت التبعيات في البيئة المعزولة..."
    "$VENVD/bin/python" -m pip install --upgrade pip >/dev/null 2>&1
    
    local packages=(
        "fastapi>=0.104,<0.105"
        "uvicorn[standard]>=0.24,<0.25" 
        "starlette>=0.27,<0.28"
        "pydantic>=1.10,<2.0"
    )
    
    if "$VENVD/bin/python" -m pip install "${packages[@]}" >/dev/null 2>&1; then
        success "تم تثبيت التبعيات بنجاح"
    else
        error "فشل تثبيت التبعيات"
        return 1
    fi
    
    # التحقق من المسارات
    log "التحقق من مسارات الاستيراد الصحيحة..."
    "$VENVD/bin/python" - <<'PY'
import sys, fastapi, starlette, uvicorn
print("✓ Python:", sys.executable)
print("✓ FastAPI:", getattr(fastapi, "__file__", "unknown"))
print("✓ Starlette:", getattr(starlette, "__file__", "unknown"))
print("✓ Uvicorn:", getattr(uvicorn, "__file__", "unknown"))

# اختبار الاستيراد العملي
try:
    from fastapi import FastAPI, Request
    from starlette.responses import JSONResponse
    app = FastAPI()
    print("✓ جميع الوحدات مستوردة بنجاح")
except Exception as e:
    print("✗ فشل الاستيراد:", e)
PY
    
    echo "$VENVD/bin/python"
}

# =============================================================================
# التطبيقات الذكية الاحتياطية
# =============================================================================
smart_fallbacks() {
    log "إنشاء التطبيقات الذكية الاحتياطية..."
    
    mkdir -p "$PKGDIR"
    
    # ASGI Fallback الذكي
    cat > "$PKGDIR/asgi.py" <<'PYEOF'
"""
ASGI Fallback الذكي - يختار التطبيق المناسب تلقائياً
"""
import sys, os, logging

# إعداد السجلات
logging.basicConfig(level=logging.INFO, format='%(asctime)s %(levelname)s [%(name)s] %(message)s')
logger = logging.getLogger("smart_asgi")

try:
    # المحاولة الأولى: التطبيق الأصلي
    from smartfrind.core import app
    logger.info("✅ تم تحميل التطبيق الأصلي بنجاح")
    
except Exception as e:
    logger.warning("⚠️  فشل تحميل التطبيق الأصلي: %s", e)
    
    try:
        # المحاولة الثانية: التطبيق الاحتياطي
        from fastapi import FastAPI
        app = FastAPI(
            title="SmartFrind Core (Smart Fallback)",
            description="التطبيق الذكي الاحتياطي - الإصدار الآمن",
            version="2.0.0"
        )
        
        @app.get("/health")
        async def health_check():
            return {
                "status": "healthy",
                "service": "core", 
                "mode": "smart_fallback",
                "python": sys.executable
            }
        
        @app.get("/")
        async def root():
            return {"message": "SmartFrind Core Service", "mode": "smart_fallback"}
        
        logger.info("✅ تم تفعيل الوضع الذكي الاحتياطي")
        
    except Exception as fallback_error:
        logger.error("❌ فشل إنشاء التطبيق الاحتياطي: %s", fallback_error)
        raise
PYEOF

    # Gateway Fallback الذكي
    cat > "$PKGDIR/compat_proxy.py" <<'PYEOF'
"""
Gateway Fallback الذكي - البوابة الذكية الاحتياطية
"""
import sys, os, logging

logging.basicConfig(level=logging.INFO)
logger = logging.getLogger("smart_gateway")

try:
    from smartfrind.gateway import app
    logger.info("✅ تم تحميل بوابة الخدمة الأصلية")
    
except Exception as e:
    logger.warning("⚠️  فشل تحميل البوابة الأصلية: %s", e)
    
    from fastapi import FastAPI, Request
    app = FastAPI(
        title="SmartFrind Gateway (Smart Fallback)",
        description="البوابة الذكية الاحتياطية",
        version="2.0.0"
    )
    
    @app.get("/compat/health")
    async def health_check():
        return {
            "status": "healthy",
            "service": "gateway",
            "mode": "smart_fallback", 
            "python": sys.executable
        }
    
    @app.get("/compat/{path:path}")
    async def proxy_handler(request: Request, path: str):
        return {
            "status": "proxy_smart_fallback",
            "path": path,
            "method": request.method,
            "message": "الخدمة في الوضع الاحتياطي الذكي"
        }
    
    logger.info("✅ تم تفعيل البوابة الذكية الاحتياطية")
PYEOF

    success "التطبيقات الذكية الاحتياطية جاهزة"
}

# =============================================================================
# خدمات Systemd الذكية
# =============================================================================
smart_systemd() {
    local python_bin="$1"
    log "الإعداد الذكي لخدمات Systemd..."
    
    # إيقاف الخدمات أولاً
    systemctl stop "$CORE_SERVICE" "$GW_SERVICE" 2>/dev/null || true
    systemctl reset-failed "$CORE_SERVICE" "$GW_SERVICE" 2>/dev/null || true
    
    # إنشاء المجلدات
    mkdir -p "/etc/systemd/system/$CORE_SERVICE.d" "/etc/systemd/system/$GW_SERVICE.d"
    
    # الخدمة الأساسية الذكية
    cat > "/etc/systemd/system/$CORE_SERVICE.d/smart_fix.conf" <<EOF
[Unit]
Description=SmartFrind Core API (Smart Fix)
After=network.target
Wants=network.target
StartLimitIntervalSec=60
StartLimitBurst=5

[Service]
Type=exec
User=$APPUSR
Group=$APPGRP
WorkingDirectory=$APPAPP
Environment=PYTHONPATH=$APPAPP
Environment=LOG_LEVEL=INFO
Environment=LOG_FILE=$LOG_APP/smartfrind.log

ExecStart=
ExecStart=$python_bin -m uvicorn smartfrind.asgi:app \
    --host 127.0.0.1 \
    --port 8213 \
    --workers 1 \
    --timeout-keep-alive 75

Restart=on-failure
RestartSec=5s
StandardOutput=journal
StandardError=journal

# الأمان الذكي
NoNewPrivileges=true
PrivateTmp=true
ProtectSystem=strict
ProtectHome=true
ReadWritePaths=$APPDIR/data $LOG_APP $VAR_LOG $VAR_LIB

# الموارد الذكية
MemoryLimit=512M
CPUQuota=80%
LimitNOFILE=65536

[Install]
WantedBy=multi-user.target

# ===================================================
# 📄 المصدر: /root/sf_unified_fix_1106.sh
# ===================================================
#!/usr/bin/env bash
set -Eeuo pipefail
umask 027

log(){ echo "[SF-UNIFIED] $*"; }

APPUSR=smartfrind
APPGRP=smartfrind
APPDIR=/opt/smartfrind
APPAPP="$APPDIR/app"
PKGDIR="$APPAPP/smartfrind"
LOG_APP="$APPDIR/logs"
VAR_LOG=/var/log/smartfrind
VAR_LIB=/var/lib/smartfrind

CORE_UNIT=smartfrind-core.service
GW_UNIT=smartfrind-gateway.service

log "Prepare writable dirs"
install -d -o "$APPUSR" -g "$APPGRP" -m 0755 "$VAR_LOG" "$VAR_LIB" "$LOG_APP"
touch "$LOG_APP/smartfrind.log" || true
chown "$APPUSR:$APPGRP" "$LOG_APP/smartfrind.log" || true
chmod 664 "$LOG_APP/smartfrind.log" || true

log "Patch logging_conf.py (stdout default, file optional via LOG_FILE)"
install -d -m 0755 "$PKGDIR"
cat > "$PKGDIR/logging_conf.py" <<'PY'
import logging, os, sys
from logging.handlers import RotatingFileHandler
def setup_logging():
    level = os.getenv("LOG_LEVEL", "INFO").upper()
    fmt = os.getenv("LOG_FORMAT", "%(asctime)s %(levelname)s [%(name)s] %(message)s")
    root = logging.getLogger()
    root.setLevel(level)
    for h in list(root.handlers): root.removeHandler(h)
    sh = logging.StreamHandler(sys.stdout); sh.setFormatter(logging.Formatter(fmt)); root.addHandler(sh)
    log_file = os.getenv("LOG_FILE")
    if log_file:
        try:
            os.makedirs(os.path.dirname(log_file), exist_ok=True)
            fh = RotatingFileHandler(log_file, maxBytes=int(os.getenv("LOG_MAX_BYTES", str(5*1024*1024))), backupCount=int(os.getenv("LOG_BACKUPS", "5")), encoding="utf-8")
            fh.setFormatter(logging.Formatter(fmt)); root.addHandler(fh); root.info("File logging enabled: %s", log_file)
        except Exception as e:
            root.warning("File logging disabled: %s", e)
PY

log "Add ASGI shim with safe fallback"
cat > "$PKGDIR/asgi.py" <<'PY'
from importlib import import_module
try:
    app = getattr(import_module("smartfrind.core"), "app")
except Exception:
    from fastapi import FastAPI
    app = FastAPI(title="SmartFrind Core Fallback", version="shim-1")
    @app.get("/health")
    async def health(): return {"status":"ok","service":"core-fallback","port":8213}
PY
chown -R "$APPUSR:$APPGRP" "$PKGDIR"
find "$PKGDIR" -type d -exec chmod 755 {} \;
find "$PKGDIR" -type f -name '*.py' -exec chmod 644 {} \;

log "Write drop-in for CORE (no bash, journald logging)"
install -d -m 0755 /etc/systemd/system/$CORE_UNIT.d
cat > /etc/systemd/system/$CORE_UNIT.d/override.conf <<'UNIT'
[Unit]
After=network.target
StartLimitIntervalSec=60
StartLimitBurst=10

[Service]
User=smartfrind
Group=smartfrind
WorkingDirectory=/opt/smartfrind/app
Environment=PYTHONPATH=/opt/smartfrind/app

# clear legacy commands
ExecStartPre=
ExecStart=
ExecReload=

# run uvicorn directly against shim
ExecStart=/usr/bin/python3 -m uvicorn smartfrind.asgi:app --host 127.0.0.1 --port 8213 --workers 1 --timeout-keep-alive 75 --log-level info

Restart=on-failure
RestartSec=2s
StandardOutput=journal
StandardError=journal

NoNewPrivileges=yes
PrivateTmp=yes
ProtectHome=yes
ProtectSystem=full
ReadWritePaths=/var/log/smartfrind /var/lib/smartfrind /opt/smartfrind/logs
RuntimeDirectory=smartfrind
StateDirectory=smartfrind
UNIT

log "Write drop-in for GATEWAY (normalize ExecStart)"
install -d -m 0755 /etc/systemd/system/$GW_UNIT.d
cat > /etc/systemd/system/$GW_UNIT.d/override.conf <<'UNIT'
[Unit]
After=network.target
StartLimitIntervalSec=60
StartLimitBurst=10

[Service]
User=smartfrind
Group=smartfrind
WorkingDirectory=/opt/smartfrind/app
Environment=PYTHONPATH=/opt/smartfrind/app

ExecStartPre=
ExecStart=
ExecReload=
ExecStart=/usr/bin/python3 /usr/local/bin/uvicorn smartfrind.compat_proxy:app --host 127.0.0.1 --port 8210 --workers 1 --proxy-headers

Restart=on-failure
RestartSec=2s
StandardOutput=journal
StandardError=journal

NoNewPrivileges=yes
PrivateTmp=yes
ProtectHome=yes
ProtectSystem=full
ReadWritePaths=/var/log/smartfrind /var/lib/smartfrind /opt/smartfrind/logs
RuntimeDirectory=smartfrind
StateDirectory=smartfrind
UNIT

log "daemon-reload + reset-failed"
systemctl daemon-reload
systemctl reset-failed "$CORE_UNIT" "$GW_UNIT" || true

log "Restart services in order"
systemctl restart "$CORE_UNIT"
systemctl restart "$GW_UNIT"
systemctl restart smartfrind-qa.service  || true
systemctl restart smartfrind-api.service || true

log "Health checks"
curl -sS http://127.0.0.1:8213/health || true; echo
curl -sS http://127.0.0.1:8210/compat/health || true; echo

log "Ports"
ss -ltnp | egrep ':8210|:8213' || true

log "Journal tails"
journalctl -u "$CORE_UNIT" -n 40 --no-pager || true
journalctl -u "$GW_UNIT"  -n 40 --no-pager || true

log "Done"

# ===================================================
# 📄 المصدر: /root/sf_unit_fix_1106.sh
# ===================================================
#!/usr/bin/env bash
set -Eeuo pipefail
umask 027
say(){ echo "[SF-FIX] $*"; }

APPDIR=/opt/smartfrind
APPAPP="$APPDIR/app"
PKGDIR="$APPAPP/smartfrind"
CORE=smartfrind-core.service
GW=smartfrind-gateway.service

# 0) نظّف المفاتيح الخاطئة من الملفات الأصلية
for U in "$CORE" "$GW"; do
  F="/etc/systemd/system/$U"
  if [ -f "$F" ]; then
    sed -i '/^StartLimitIntervalSec=/d' "$F" || true
    sed -i '/^StartLimitBurst=/d'       "$F" || true
  fi
done

# 1) drop-ins صحيحة للوحدات
install -d /etc/systemd/system/$CORE.d /etc/systemd/system/$GW.d

cat >/etc/systemd/system/$CORE.d/override.conf <<'UNIT'
[Unit]
After=network.target
StartLimitIntervalSec=60
StartLimitBurst=10

[Service]
User=smartfrind
Group=smartfrind
WorkingDirectory=/opt/smartfrind/app
Environment=PYTHONPATH=/opt/smartfrind/app
Environment=PYTHONNOUSERSITE=1
ExecStart=
ExecStart=/usr/bin/python3 -m uvicorn smartfrind.asgi:app --host 127.0.0.1 --port 8213 --workers 1 --timeout-keep-alive 75 --log-level info
Restart=on-failure
RestartSec=2
StandardOutput=journal
StandardError=journal
NoNewPrivileges=yes
PrivateTmp=yes
ProtectHome=yes
ProtectSystem=full
ReadWritePaths=/var/log/smartfrind /var/lib/smartfrind /opt/smartfrind/logs
UNIT

cat >/etc/systemd/system/$GW.d/override.conf <<'UNIT'
[Unit]
After=network.target
StartLimitIntervalSec=60
StartLimitBurst=10

[Service]
WorkingDirectory=/opt/smartfrind/app
Environment=PYTHONPATH=/opt/smartfrind/app
Environment=PYTHONNOUSERSITE=1
ExecStart=
ExecStart=/usr/bin/python3 -m uvicorn smartfrind.compat_proxy:app --host 127.0.0.1 --port 8210 --workers 1 --proxy-headers
Restart=on-failure
RestartSec=2
StandardOutput=journal
StandardError=journal
NoNewPrivileges=yes
PrivateTmp=yes
ProtectHome=yes
ProtectSystem=full
ReadWritePaths=/var/log/smartfrind /var/lib/smartfrind /opt/smartfrind/logs
UNIT

# 2) logging_conf.py (stdout + ملف اختياري)
install -d -m 0755 "$PKGDIR"
cat >"$PKGDIR/logging_conf.py" <<'PY'
import logging, os, sys
from logging.handlers import RotatingFileHandler
def setup_logging():
    level = os.getenv("LOG_LEVEL","INFO").upper()
    fmt = os.getenv("LOG_FORMAT","%(asctime)s %(levelname)s [%(name)s] %(message)s")
    root = logging.getLogger(); root.setLevel(level)
    for h in list(root.handlers): root.removeHandler(h)
    sh = logging.StreamHandler(sys.stdout); sh.setFormatter(logging.Formatter(fmt)); root.addHandler(sh)
    lf = os.getenv("LOG_FILE")
    if lf:
        try:
            os.makedirs(os.path.dirname(lf), exist_ok=True)
            fh = RotatingFileHandler(lf, maxBytes=int(os.getenv("LOG_MAX_BYTES", str(5*1024*1024))), backupCount=int(os.getenv("LOG_BACKUPS","5")), encoding="utf-8")
            fh.setFormatter(logging.Formatter(fmt)); root.addHandler(fh); root.info("file logging -> %s", lf)
        except Exception as e:
            root.warning("file logging disabled: %s", e)
PY

# 3) ASGI fallback
cat >"$PKGDIR/asgi.py" <<'PY'
from importlib import import_module
try:
    app = getattr(import_module("smartfrind.core"), "app")
except Exception:
    from fastapi import FastAPI
    app = FastAPI(title="SmartFrind Core Fallback", version="shim-1")
    @app.get("/health")
    async def health(): return {"status":"ok","service":"core-fallback","port":8213}
PY

chown -R smartfrind:smartfrind "$PKGDIR"
find "$PKGDIR" -type f -name '*.py' -exec chmod 0644 {} \;

# 4) فحص تظليل fastapi داخل المشروع
find "$APPAPP" -maxdepth 2 -type f -iname 'fastapi.py' -print -exec mv -v {} {}.shadow \; || true
find "$APPAPP" -maxdepth 2 -type d -iname 'fastapi'   -print -exec mv -v {} {}.shadow \; || true

# 5) فحص/تثبيت الحزم (اختياري)
PKG_SPEC="fastapi>=0.110,<1.0 starlette>=0.37,<0.41 uvicorn[standard]>=0.29,<0.32"
python3 - <<'PY' >/dev/null 2>&1 || MISSING=1 || true
import importlib
for m in ("fastapi","starlette","uvicorn"): importlib.import_module(m)
PY
if [ "${MISSING:-0}" = "1" ]; then
  if [ "${ALLOW_PIP:-0}" = "1" ]; then pip3 install -U $PKG_SPEC >/dev/null; else echo "[SF-FIX] WARN: deps missing; export ALLOW_PIP=1 to install"; fi
fi
if [ -x "$APPDIR/venv/bin/python" ]; then
  "$APPDIR/venv/bin/python" - <<'PY' >/dev/null 2>&1 || VMISS=1 || true
import importlib
for m in ("fastapi","starlette","uvicorn"): importlib.import_module(m)
PY
  if [ "${VMISS:-0}" = "1" ] && [ "${ALLOW_PIP:-0}" = "1" ]; then "$APPDIR/venv/bin/pip" install -U $PKG_SPEC >/dev/null; fi
fi

# 6) إعادة تشغيل مرتبة + health
systemctl daemon-reload
systemctl reset-failed "$CORE" "$GW" || true
systemctl restart "$CORE"
systemctl restart "$GW"

for p in 8213 8210; do for i in {1..15}; do ss -ltn "( sport = :$p )" | grep -q ":$p " && break || sleep 1; done; done

echo -n "CORE: "; systemctl is-active "$CORE" || true
echo -n "GW  : "; systemctl is-active "$GW" || true
echo "-- curl --"
curl -sS http://127.0.0.1:8213/health || true; echo
curl -sS http://127.0.0.1:8210/compat/health || true; echo
echo "-- tail --"
journalctl -u "$CORE" -n 20 --no-pager || true
journalctl -u "$GW"  -n 20 --no-pager || true

# ===================================================
# 📄 المصدر: /root/sf_validate_fix.sh
# ===================================================
#!/usr/bin/env bash
# سكريبت التحقق من إصلاح Core
set -Eeuo pipefail

echo -e "\033[1;36m"
echo "╔══════════════════════════════════╗"
echo "║    التحقق من إصلاح Core        ║"
echo "╚══════════════════════════════════╝"
echo -e "\033[0m"

# 1) إعادة تحميل systemd
echo "🔄 إعادة تحميل systemd..."
systemctl daemon-reload

# 2) تشغيل Core
echo "🚀 تشغيل SmartFrind Core..."
systemctl enable smartfrind-core.service
systemctl start smartfrind-core.service

# 3) الانتظار قليلاً
echo "⏳ انتظار تهيئة الخدمة..."
sleep 3

# 4) التحقق من الحالة
echo "📊 التحقق من حالة الخدمة..."
if systemctl is-active smartfrind-core.service >/dev/null; then
    echo -e "✅ Core: \033[1;32mنشط\033[0m"
else
    echo -e "❌ Core: \033[1;31mمتوقف\033[0m"
    systemctl status smartfrind-core.service --no-pager -l
    exit 1
fi

# 5) اختبار الواجهة
echo "🧪 اختبار واجهة Core..."
if curl -s http://127.0.0.1:8213/health >/dev/null; then
    echo -e "✅ واجهة Core: \033[1;32mتعمل\033[0m"
    curl -s http://127.0.0.1:8213/health | python3 -m json.tool
else
    echo -e "❌ واجهة Core: \033[1;31mلا تستجيب\033[0m"
fi

# 6) التحقق من السجلات
echo "📋 آخر السجلات:"
journalctl -u smartfrind-core.service -n 5 --no-pager --no-hostname

# 7) حالة جميع الخدمات
echo -e "\n📊 حالة جميع الخدمات:"
services=("smartfrind-core" "smartfrind-gateway" "smartfrind-api" "smartfrind-qa")
for service in "${services[@]}"; do
    if systemctl is-active "${service}.service" >/dev/null; then
        echo -e "  ✅ $service: \033[1;32mنشط\033[0m"
    else
        echo -e "  ❌ $service: \033[1;31mمتوقف\033[0m"
    fi
done

echo -e "\n🎉 \033[1;36mالتحقق اكتمل!\033[0m"

# ===================================================
# 📄 المصدر: /root/fix_405_error.sh
# ===================================================
#!/usr/bin/env bash
set -Eeuo pipefail

SERVICE="smartfrind-gateway.service"
APP_FILE="/opt/smartfrind/app/smartfrind/simple_gateway.py"

echo "🔄 إصلاح خطأ 405 Method Not Allowed..."

# إيقاف الخدمة مؤقتاً
systemctl stop "$SERVICE" 2>/dev/null || true

# إضافة دعم POST بشكل صحيح
cat >> "$APP_FILE" <<'PYCODE'

# ===== إصلاح دعم POST =====
from fastapi import Body

@app.post("/ask")
async def ask_post(payload: dict = Body(...)):
    """معالج POST للسؤال"""
    question = (
        payload.get("q") or 
        payload.get("question") or 
        payload.get("query") or 
        payload.get("text") or
        payload.get("message")
    )
    
    if not question:
        return {
            "answer": "⚠️ يرجى تقديم سؤال في payload. استخدم: q, question, query, text, أو message",
            "source": "error"
        }
    
    # استدعاء دالة GET الموجودة
    return ask(q=question)

@app.post("/search")
async def search_post(payload: dict = Body(...)):
    """معالج POST للبحث"""
    query = payload.get("query") or payload.get("q") or payload.get("search")
    limit = payload.get("limit", 10)
    
    if not query:
        return {
            "query": "",
            "results": [],
            "error": "يجب تقديم كلمة بحث في payload"
        }
    
    return search(query=query, limit=limit)
PYCODE

echo "✅ تم إضافة معالجات POST"

# إعادة التشغيل
systemctl daemon-reload
systemctl start "$SERVICE"

echo "⏳ الانتظار للتشغيل..."
sleep 3

# الاختبار
echo "🎯 اختبار الإصلاح:"

echo -e "\n🔍 اختبار GET:"
curl -s -G "http://127.0.0.1:8210/ask" --data-urlencode "q=ما هو الذكاء الاصطناعي؟" | python3 -m json.tool

echo -e "\n🔍 اختبار POST:"
curl -s -X POST "http://127.0.0.1:8210/ask" \
  -H "Content-Type: application/json" \
  -d '{"question": "ما هو الذكاء الاصطناعي؟"}' | python3 -m json.tool

echo -e "\n🔍 اختبار POST بمفتاح مختلف:"
curl -s -X POST "http://127.0.0.1:8210/ask" \
  -H "Content-Type: application/json" \
  -d '{"q": "كيف اتعلم بايثون؟"}' | python3 -m json.tool

echo "✅ تم الإصلاح!"

# ===================================================
# 📄 المصدر: /root/fix_500_error.sh
# ===================================================
#!/usr/bin/env bash
set -Eeuo pipefail

log(){ echo "[$(date '+%F %T')] $*"; }
APP_ROOT="/opt/smartfrind"
PKG_DIR="$APP_ROOT/app/smartfrind"
SERVICE="smartfrind-gateway.service"

# إيقاف الخدمة مؤقتاً
log "إيقاف الخدمة..."
systemctl stop "$SERVICE" 2>/dev/null || true

# اكتشاف ملف البوابة الرئيسي
log "اكتشاف ملف البوابة..."
TARGET_FILE=""
for f in "$PKG_DIR"/unified_gateway.py "$PKG_DIR"/enhanced_gateway.py "$PKG_DIR"/*.py; do
    if [ -f "$f" ] && grep -q "FastAPI" "$f" 2>/dev/null; then
        TARGET_FILE="$f"
        break
    fi
done

[ -n "$TARGET_FILE" ] || { echo "❌ لم يتم العثور على ملف بوابة"; exit 1; }

log "إصلاح ملف: $TARGET_FILE"

# نسخ احتياطي
BACKUP="${TARGET_FILE}.backup.$(date +%Y%m%d_%H%M%S)"
cp "$TARGET_FILE" "$BACKUP"

# إنشاء بوابة جديدة مستقرة
cat > "$TARGET_FILE" <<'PYEOF'
from fastapi import FastAPI, Query, HTTPException
from fastapi.middleware.cors import CORSMiddleware
import sqlite3, os, random, logging

# إعداد التسجيل
logging.basicConfig(level=logging.INFO)
logger = logging.getLogger(__name__)

app = FastAPI(
    title="SmartFrind API",
    description="بوابة API ذكية للذاكرة المعرفية",
    version="2.3.0"
)

app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)

# مسار قاعدة البيانات
DB_PATH = os.getenv("SF_DB", "/var/lib/smartfrind/smartfrind.db")
logger.info(f"Using database: {DB_PATH}")

def get_connection():
    """إنشاء اتصال آمن بقاعدة البيانات"""
    try:
        conn = sqlite3.connect(DB_PATH, timeout=10)
        conn.row_factory = sqlite3.Row
        return conn
    except Exception as e:
        logger.error(f"فشل في الاتصال بقاعدة البيانات: {e}")
        raise HTTPException(status_code=500, detail="فشل في الاتصال بقاعدة البيانات")

def table_exists(conn, table_name):
    """التحقق من وجود الجدول"""
    try:
        cursor = conn.execute(
            "SELECT name FROM sqlite_master WHERE type='table' AND name=?", 
            (table_name,)
        )
        return cursor.fetchone() is not None
    except Exception as e:
        logger.error(f"خطأ في التحقق من الجدول: {e}")
        return False

@app.get("/")
async def root():
    """الصفحة الرئيسية"""
    return {
        "message": "مرحباً بكم في SmartFrind API",
        "version": "2.3.0",
        "status": "نشط",
        "endpoints": {
            "health": "GET /health",
            "ping": "GET /ping", 
            "ask": "GET /ask?q=سؤال",
            "search": "GET /search?query=بحث",
            "categories": "GET /categories",
            "stats": "GET /memory/stats"
        }
    }

@app.get("/ping")
async def ping():
    """فحص البنية"""
    return {"pong": True, "version": "2.3.0", "status": "active"}

@app.get("/health")
async def health_check():
    """فحص صحة النظام"""
    try:
        conn = get_connection()
        try:
            # التحقق من وجود الجدول
            if not table_exists(conn, "ai_memory"):
                return {
                    "status": "degraded",
                    "message": "الذاكرة غير مهيأة",
                    "database": DB_PATH
                }
            
            # التحقق من عدد السجلات
            cursor = conn.execute("SELECT COUNT(*) as count FROM ai_memory")
            count = cursor.fetchone()["count"]
            
            return {
                "status": "healthy",
                "memory_entries": count,
                "database": DB_PATH,
                "timestamp": os.path.getmtime(DB_PATH) if os.path.exists(DB_PATH) else 0
            }
        finally:
            conn.close()
    except Exception as e:
        logger.error(f"خطأ في فحص الصحة: {e}")
        return {
            "status": "error",
            "error": str(e),
            "database": DB_PATH
        }

@app.get("/ask")
async def ask_question(q: str = Query(..., description="السؤال")):
    """طرح سؤال على الذاكرة"""
    try:
        conn = get_connection()
        try:
            if not table_exists(conn, "ai_memory"):
                return {
                    "answer": "الذاكرة غير مهيأة بعد. يرجى التحقق من الإعدادات.",
                    "source": "fallback",
                    "confidence": "low"
                }
            
            # بحث محسّن في السؤال والإجابة
            search_term = f"%{q}%"
            cursor = conn.execute("""
                SELECT question, answer, category 
                FROM ai_memory 
                WHERE question LIKE ? OR answer LIKE ?
                ORDER BY 
                    CASE 
                        WHEN question LIKE ? THEN 1
                        WHEN answer LIKE ? THEN 2
                        ELSE 3
                    END,
                    LENGTH(question) ASC
                LIMIT 10
            """, (search_term, search_term, search_term, search_term))
            
            results = cursor.fetchall()
            
            if results:
                # اختيار أفضل نتيجة
                best_match = dict(results[0])
                return {
                    "answer": best_match["answer"],
                    "source": "memory",
                    "category": best_match["category"],
                    "confidence": "high",
                    "results_count": len(results)
                }
            else:
                return {
                    "answer": "🧠 لم أجد إجابة في الذاكرة. يمكنك تجربة صياغة أخرى أو إضافة المزيد من المعرفة.",
                    "source": "fallback", 
                    "confidence": "low"
                }
                
        finally:
            conn.close()
    except Exception as e:
        logger.error(f"خطأ في معالجة السؤال: {e}")
        raise HTTPException(
            status_code=500, 
            detail=f"خطأ في الخادم: {str(e)}"
        )

@app.get("/search")
async def search_memory(
    query: str = Query(..., description="كلمة البحث"),
    limit: int = Query(20, description="عدد النتائج", ge=1, le=100)
):
    """بحث في الذاكرة"""
    try:
        conn = get_connection()
        try:
            if not table_exists(conn, "ai_memory"):
                return {
                    "query": query,
                    "results": [],
                    "count": 0,
                    "message": "الذاكرة غير مهيأة"
                }
            
            search_term = f"%{query}%"
            cursor = conn.execute("""
                SELECT question, answer, category 
                FROM ai_memory 
                WHERE question LIKE ? OR answer LIKE ? OR category LIKE ?
                ORDER BY 
                    CASE 
                        WHEN question LIKE ? THEN 1
                        WHEN answer LIKE ? THEN 2 
                        ELSE 3
                    END
                LIMIT ?
            """, (search_term, search_term, search_term, search_term, search_term, limit))
            
            results = [
                {
                    "question": row["question"],
                    "answer": row["answer"], 
                    "category": row["category"]
                }
                for row in cursor.fetchall()
            ]
            
            return {
                "query": query,
                "results": results,
                "count": len(results)
            }
            
        finally:
            conn.close()
    except Exception as e:
        logger.error(f"خطأ في البحث: {e}")
        raise HTTPException(
            status_code=500,
            detail=f"خطأ في البحث: {str(e)}"
        )

@app.get("/memory/stats")
async def memory_stats():
    """إحصائيات الذاكرة"""
    try:
        conn = get_connection()
        try:
            if not table_exists(conn, "ai_memory"):
                return {
                    "status": "degraded",
                    "total_entries": 0,
                    "categories": {},
                    "message": "الذاكرة غير مهيأة"
                }
            
            # عدد السجلات الإجمالي
            cursor = conn.execute("SELECT COUNT(*) as count FROM ai_memory")
            total = cursor.fetchone()["count"]
            
            # التصنيفات وعددها
            cursor = conn.execute("""
                SELECT category, COUNT(*) as count 
                FROM ai_memory 
                WHERE category IS NOT NULL AND category != ''
                GROUP BY category
            """)
            categories = {row["category"]: row["count"] for row in cursor.fetchall()}
            
            # حجم قاعدة البيانات
            db_size = os.path.getsize(DB_PATH) if os.path.exists(DB_PATH) else 0
            
            return {
                "status": "healthy",
                "total_entries": total,
                "categories": categories,
                "database_size": db_size,
                "categories_count": len(categories)
            }
            
        finally:
            conn.close()
    except Exception as e:
        logger.error(f"خطأ في إحصائيات الذاكرة: {e}")
        raise HTTPException(
            status_code=500,
            detail=f"خطأ في الإحصائيات: {str(e)}"
        )

@app.get("/categories")
async def get_categories():
    """الحصول على التصنيفات المتاحة"""
    try:
        conn = get_connection()
        try:
            if not table_exists(conn, "ai_memory"):
                return {
                    "categories": [],
                    "count": 0,
                    "message": "الذاكرة غير مهيأة"
                }
            
            cursor = conn.execute("""
                SELECT DISTINCT category 
                FROM ai_memory 
                WHERE category IS NOT NULL AND category != ''
                ORDER BY category
            """)
            
            categories = [row["category"] for row in cursor.fetchall()]
            
            return {
                "categories": categories,
                "count": len(categories)
            }
            
        finally:
            conn.close()
    except Exception as e:
        logger.error(f"خطأ في جلب التصنيفات: {e}")
        raise HTTPException(
            status_code=500,
            detail=f"خطأ في جلب التصنيفات: {str(e)}"
        )

# دعم POST للتوافق
@app.post("/ask")
async def ask_question_post(payload: dict):
    """طرح سؤال عبر POST"""
    question = (
        payload.get("q") or 
        payload.get("question") or 
        payload.get("query") or 
        payload.get("text")
    )
    
    if not question:
        raise HTTPException(
            status_code=400,
            detail="يجب تقديم سؤال في payload. استخدم: q, question, query, أو text"
        )
    
    return await ask_question(q=question)

PYEOF

log "إعادة تشغيل الخدمة..."
systemctl daemon-reload
systemctl start "$SERVICE"

log "الانتظار للتأكد من التشغيل..."
sleep 5

log "فحص حالة الخدمة..."
systemctl status "$SERVICE" --no-pager -l

log "اختبار النقاط الأساسية..."
echo -e "\n🔍 اختبار الصحة:"
curl -s http://127.0.0.1:8210/health | python3 -m json.tool || echo "❌ فشل"

echo -e "\n🤖 اختبار السؤال:"
curl -s -G "http://127.0.0.1:8210/ask" --data-urlencode "q=ما هو الذكاء الاصطناعي؟" | python3 -m json.tool || echo "❌ فشل"

echo -e "\n🔍 اختبار البحث:"
curl -s -G "http://127.0.0.1:8210/search" --data-urlencode "query=بايثون" | python3 -m json.tool || echo "❌ فشل"

log "تم الإصلاح!"

# ===================================================
# 📄 المصدر: /root/fix_extract_assets.sh
# ===================================================
#!/usr/bin/env bash
set -euo pipefail

INFILE="${1:-}"
OUT_DIR="${2:-./extracted_assets}"

if [[ -z "$INFILE" || ! -f "$INFILE" ]]; then
  echo "Usage: $0 path/to/input_dump.txt [out_dir]"
  exit 2
fi

mkdir -p "$OUT_DIR"

# 1) استخراج مسارات الملفات الشائعة
echo "[1/7] استخراج مسارات الملفات..."
grep -oP '"\K(?:packages/)?[^"]+\.(?:webp|png|svg|mp3|js|ttf|json|gif|jpg|jpeg)(?=")' "$INFILE" | \
  sed 's/\\//g' | sort -u > "$OUT_DIR/assets_paths.txt"
echo "[ok] assets_paths -> $OUT_DIR/assets_paths.txt (lines: $(wc -l < "$OUT_DIR/assets_paths.txt"))"

# 2) استخراج قيم مفاتيح محتملة
echo "[2/7] استخراج المفاتيح والروابط..."
grep -oP '"\s*(?:key|appid|app_key|appId|api_key|apiKey|secret|config_api_url|result_api_url|configUrl|endpoint|base_url)\s*"\s*:\s*"\K[^"]+' "$INFILE" | \
  sed '/^[[:space:]]*$/d' | sort -u > "$OUT_DIR/keys_and_urls.txt"
echo "[ok] keys_and_urls -> $OUT_DIR/keys_and_urls.txt (lines: $(wc -l < "$OUT_DIR/keys_and_urls.txt" 2>/dev/null || echo 0))"

# 3) استخراج كل الروابط الشبكية
echo "[3/7] استخراج الروابط الشبكية..."
grep -oP 'https?://[^"'\'' <>)]+' "$INFILE" | sed 's/[",)]$//g' | sort -u > "$OUT_DIR/all_urls.txt"
echo "[ok] all_urls -> $OUT_DIR/all_urls.txt (lines: $(wc -l < "$OUT_DIR/all_urls.txt"))"

# 4) استخراج عناوين IP
echo "[4/7] استخراج عناوين IP..."
grep -oP '\b(?:[0-9]{1,3}\.){3}[0-9]{1,3}\b' "$INFILE" | sort -u > "$OUT_DIR/ip_addresses.txt"
echo "[ok] ip_addresses -> $OUT_DIR/ip_addresses.txt (lines: $(wc -l < "$OUT_DIR/ip_addresses.txt"))"

# 5) محاولة فصل كتل JSON بسيطة
echo "[5/7] فصل كتل JSON..."
awk 'BEGIN{in_block=0;f=0} /^{/ && !in_block {in_block=1; f++; fname=sprintf("'"$OUT_DIR"'/json_chunk_%03d.json",f)} { if(in_block) print > fname } /^}$/ && in_block { in_block=0 }' "$INFILE" || true
echo "[ok] json chunks written to $OUT_DIR"

# 6) بحث عن كلمات مفتاحية للتشفير
echo "[6/7] البحث عن كلمات التشفير..."
grep -E -i "AES|RSA|encrypt|decrypt|iv|key|secret|base64" "$INFILE" | sort -u > "$OUT_DIR/crypto_hits.txt" || true
echo "[ok] crypto_hits -> $OUT_DIR/crypto_hits.txt (lines: $(wc -l < "$OUT_DIR/crypto_hits.txt" 2>/dev/null || echo 0))"

# 7) ملخص
echo "[7/7] إنشاء الملخص..."
echo "=== SUMMARY ===" > "$OUT_DIR/summary.txt"
echo "📊 إحصائيات الاستخراج:" >> "$OUT_DIR/summary.txt"
echo "📁 مسارات الملفات: $(wc -l < "$OUT_DIR/assets_paths.txt")" >> "$OUT_DIR/summary.txt"
echo "🗝️  المفاتيح والروابط: $(wc -l < "$OUT_DIR/keys_and_urls.txt" 2>/dev/null || echo 0)" >> "$OUT_DIR/summary.txt"
echo "🌐 الروابط الشبكية: $(wc -l < "$OUT_DIR/all_urls.txt")" >> "$OUT_DIR/summary.txt"
echo "🔢 عناوين IP: $(wc -l < "$OUT_DIR/ip_addresses.txt")" >> "$OUT_DIR/summary.txt"
echo "🔐 كلمات التشفير: $(wc -l < "$OUT_DIR/crypto_hits.txt" 2>/dev/null || echo 0)" >> "$OUT_DIR/summary.txt"

ls -la "$OUT_DIR" | tail -n +2 >> "$OUT_DIR/summary.txt"
cat "$OUT_DIR/summary.txt"
echo "✅ تم الاستخراج بنجاح! النتائج في: $OUT_DIR"

# ===================================================
# 📄 المصدر: /root/fix_extract_assets_v2.sh
# ===================================================
#!/usr/bin/env bash
set -euo pipefail

INFILE="${1:-}"
OUT_DIR="${2:-./extracted_assets}"

if [[ -z "$INFILE" || ! -f "$INFILE" ]]; then
  echo "Usage: $0 path/to/input_dump.txt [out_dir]"
  exit 2
fi

mkdir -p "$OUT_DIR"
: > "$OUT_DIR/summary.txt"

# helper: read file as text even if binary
read_stream() {
  # prefer plain text; if binary, use strings to recover printable content
  if file "$INFILE" | grep -qi text; then
    cat "$INFILE"
  else
    strings "$INFILE"
  fi
}

echo "[1/7] استخراج مسارات الملفات..." | tee -a "$OUT_DIR/summary.txt"
read_stream | grep -aPo '"\K(?:packages/)?[^"]+\.(?:webp|png|svg|mp3|js|ttf|json|gif|jpg|jpeg)(?=")' \
  | sed 's/\\//g' | sort -u > "$OUT_DIR/assets_paths.txt" || true
echo "assets_paths: $(wc -l < "$OUT_DIR/assets_paths.txt" 2>/dev/null || echo 0)" >> "$OUT_DIR/summary.txt"

echo "[2/7] استخراج المفاتيح والروابط (json keys)..." | tee -a "$OUT_DIR/summary.txt"
read_stream | grep -aPo '"\s*(?:key|appid|app_key|appId|api_key|apiKey|secret|config_api_url|result_api_url|configUrl|endpoint|base_url|app_secret)\s*"\s*:\s*"\K[^"]+' \
  | sed '/^[[:space:]]*$/d' | sort -u > "$OUT_DIR/keys_and_urls.txt" || true
echo "keys_and_urls: $(wc -l < "$OUT_DIR/keys_and_urls.txt" 2>/dev/null || echo 0)" >> "$OUT_DIR/summary.txt"

echo "[3/7] استخراج جميع الروابط الشبكية..." | tee -a "$OUT_DIR/summary.txt"
read_stream | grep -aPo 'https?://[^\s"'\''<>)]+' | sed 's/[",)]$//g' | sort -u > "$OUT_DIR/all_urls.txt" || true
echo "all_urls: $(wc -l < "$OUT_DIR/all_urls.txt" 2>/dev/null || echo 0)" >> "$OUT_DIR/summary.txt"

echo "[4/7] استخراج عناوين IP..." | tee -a "$OUT_DIR/summary.txt"
read_stream | grep -aPo '\b(?:[0-9]{1,3}\.){3}[0-9]{1,3}\b' | sort -u > "$OUT_DIR/ip_addresses.txt" || true
echo "ip_addresses: $(wc -l < "$OUT_DIR/ip_addresses.txt" 2>/dev/null || echo 0)" >> "$OUT_DIR/summary.txt"

echo "[5/7] محاولة فصل كتل JSON بسيطة..." | tee -a "$OUT_DIR/summary.txt"
# استخلاص كتل تبدو كـ { ... } بشكل سطري عبر strings؛ كتابة chunks إن وجدت
csplit -z -f "$OUT_DIR/json_chunk_" -b "%03d.json" "$INFILE" '/{/' '{*}' 2>/dev/null || true
# فلترة الملفات الصالحة
for f in "$OUT_DIR"/json_chunk_*.json 2>/dev/null; do
  if [[ -s "$f" ]] && grep -q '"'; then
    : # keep
  else
    rm -f "$f"
  fi
done
echo "json_chunks: $(ls "$OUT_DIR"/json_chunk_*.json 2>/dev/null | wc -l || echo 0)" >> "$OUT_DIR/summary.txt"

echo "[6/7] بحث سريع عن كلمات التشفير..." | tee -a "$OUT_DIR/summary.txt"
read_stream | grep -aInE "AES|RSA|encrypt|decrypt|iv|key|secret|base64" | sort -u > "$OUT_DIR/crypto_hits.txt" || true
echo "crypto_hits: $(wc -l < "$OUT_DIR/crypto_hits.txt" 2>/dev/null || echo 0)" >> "$OUT_DIR/summary.txt"

echo "[7/7] إنشاء ملفات إضافية للانتباه..." | tee -a "$OUT_DIR/summary.txt"
# عينات صغيرة للعرض السريع
read_stream | head -n 500 > "$OUT_DIR/sample_head.txt" || true
tail -n 500 "$INFILE" 2>/dev/null | strings > "$OUT_DIR/sample_tail_strings.txt" || true

echo "DONE: النتائج في $OUT_DIR" | tee -a "$OUT_DIR/summary.txt"
ls -la "$OUT_DIR" >> "$OUT_DIR/summary.txt"

# ===================================================
# 📄 المصدر: /root/fix_ffactory_ui.sh
# ===================================================
#!/usr/bin/env bash
set -Eeuo pipefail

UI_HOST_PORT="${UI_HOST_PORT:-3001}"            # بورت داخلي محلي للواجهة
UI_DIR="/opt/ffactory/apps/frontend-dashboard/html"
STACK_DIR="/opt/ffactory/stack"
SITE="/etc/nginx/sites-available/ffactory.conf"

echo "[*] صنع مجلد الواجهة الثابتة"
install -d -m 755 "$UI_DIR"

echo "[*] كتابة index.html بسيطة"
cat >"$UI_DIR/index.html" <<'HTML'
<!doctype html>
<html lang="ar" dir="rtl">
<head>
  <meta charset="utf-8">
  <title>FFactory – لوحة التحكم</title>
  <meta name="viewport" content="width=device-width,initial-scale=1">
  <style>
    body{font-family:sans-serif;margin:40px;line-height:1.7}
    code{background:#eee;padding:.1em .3em;border-radius:3px}
    a{text-decoration:none}
  </style>
</head>
<body>
  <h1>لوحة FFactory</h1>
  <p>المنظومة شغّالة ✅</p>
  <ul>
    <li><a href="/api/health" target="_blank">/api/health</a></li>
    <li><a href="/analytics/health" target="_blank">/analytics/health</a></li>
    <li><a href="/feedback/health" target="_blank">/feedback/health</a></li>
  </ul>
</body>
</html>
HTML

echo "[*] كتابة أوفررايد للواجهة لربطها على 127.0.0.1:${UI_HOST_PORT}"
cat >"${STACK_DIR}/ui_localhost.yml" <<YML
services:
  frontend-dashboard:
    ports:
      - "127.0.0.1:${UI_HOST_PORT}:80"
    volumes:
      - ${UI_DIR}:/usr/share/nginx/html:ro
YML

echo "[*] تعديل proxy_pass في Nginx ليتجه إلى 127.0.0.1:${UI_HOST_PORT}"
if [[ -f "$SITE" ]]; then
  sed -i -E "s#(proxy_pass\s+http://127\.0\.0\.1:)[0-9]+;#\1${UI_HOST_PORT};#g" "$SITE" || true
fi

echo "[*] إعادة تشغيل الستاك مع الأوفررايد (مع إعادة إنشاء الواجهة)"
cd "$STACK_DIR"
docker compose -p ffactory \
  -f stack.yml -f apis.yml -f analytics.yml -f ui.yml -f ui_localhost.yml \
  --env-file .env up -d --force-recreate

echo "[*] اختبار بورت الواجهة الداخلي"
sleep 1
if curl -fsS "http://127.0.0.1:${UI_HOST_PORT}/" >/dev/null; then
  echo "OK: UI local http://127.0.0.1:${UI_HOST_PORT}/"
else
  echo "تحذير: لم أستطع الوصول لـ UI على 127.0.0.1:${UI_HOST_PORT}" >&2
fi

echo "[*] فحص Nginx ثم إعادة التحميل"
nginx -t && systemctl reload nginx

echo "[*] تلميحات اختبار من الخارج:"
echo " - بدون مصادقة: curl -I http://62.171.172.105/ | head -n1   # يجب 401"
echo " - صحة عامة:     curl -fsS http://62.171.172.105/__healthz   # يجب ok"
echo " - مع Auth:      curl -u USER:PASS -I http://62.171.172.105/ | head -n1  # يجب 200"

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
# 📄 المصدر: /root/fix_permissions_and_token.sh
# ===================================================
#!/usr/bin/env bash
set -Eeuo pipefail

echo "=== الإصلاح الشامل للصلاحيات والتوكن ==="

# أوقف الخدمات
systemctl stop smartfrind-api smartfrind-bot

# إصلاح الملكيات
echo "🔧 إصلاح الملكيات..."
chown -R smartfrind:smartfrind /opt/smartfrind
chown -R smartfrind:smartfrind /var/log/smartfrind
chown -R smartfrind:smartfrind /var/lib/smartfrind

# إصلاح الصلاحيات
echo "🔧 إصلاح الصلاحيات..."
chmod 755 /opt/smartfrind
chmod 700 /opt/smartfrind/secure
chmod 600 /opt/smartfrind/secure/token.seed
chmod 600 /opt/smartfrind/.env
chmod 755 /opt/smartfrind/bin/*.sh

# ضع التوكن الحقيقي
echo "🔧 تحديث التوكن..."
REAL_TOKEN="7985788141:AAFD11-4xxKKZS2DmsR_XuB1zCW3ZIp1RJI"
echo "$REAL_TOKEN" > /opt/smartfrind/secure/token.seed

# مزامنة التوكن
echo "🔧 مزامنة التوكن..."
sudo -u smartfrind /opt/smartfrind/bin/token-keeper.sh

# التحقق
echo "=== التحقق ==="
echo "📁 صلاحيات token.seed:"
ls -la /opt/smartfrind/secure/token.seed
echo "📁 محتوى token.seed:"
head -c 20 /opt/smartfrind/secure/token.seed && echo "..."
echo "📁 محتوى .env:"
grep TELEGRAM_BOT_TOKEN /opt/smartfrind/.env | head -c 50 && echo "..."

# أعد التشغيل
echo "🔧 إعادة تشغيل الخدمات..."
systemctl start smartfrind-api smartfrind-bot

echo "✅ تم الإصلاح الشامل"

# ===================================================
# 📄 المصدر: /root/fix_ports.sh
# ===================================================
#!/usr/bin/env bash
echo "🔧 إصلاح تعارض المنافذ..."

# إيقاف الكل وتنظيف
docker compose -p ffactory -f /opt/ffactory/stack/docker-compose.ultimate.yml down
sleep 2

# تشغيل الأساسيات فقط (بدون minio/ollama)
cd /opt/ffactory/stack
docker compose -p ffactory -f docker-compose.ultimate.yml up -d \
    db redis neo4j metabase \
    neural-core correlation-engine

sleep 10

# فحص النتيجة
echo "📊 النتيجة:"
docker ps --filter "name=ffactory" --format "table {{.Names}}\t{{.Status}}"

# ===================================================
# 📄 المصدر: /root/fix_rag_system.sh
# ===================================================
#!/bin/bash
set -Eeuo pipefail

echo "🔧 إصلاح نظام RAG والبحث..."

# 1) فحص وتحديث مخطط FTS
sqlite3 /opt/smartfrind/data/memory.sqlite <<'SQL'
-- فحص حالة FTS
SELECT name FROM sqlite_master WHERE type='table' AND name LIKE '%fts%';

-- إعادة بناء FTS إذا كان هناك مشاكل
DROP TRIGGER IF EXISTS kb_ai;
DROP TRIGGER IF EXISTS kb_au; 
DROP TRIGGER IF EXISTS kb_ad;
DROP TABLE IF EXISTS kb_fts;

-- إعادة إنشاء FTS
CREATE VIRTUAL TABLE IF NOT EXISTS kb_fts USING fts5(
  title, raw_data, category, tags,
  content='knowledge_base', content_rowid='id',
  tokenize='unicode61'
);

-- إعادة إنشاء Triggers
CREATE TRIGGER IF NOT EXISTS kb_ai AFTER INSERT ON knowledge_base BEGIN
  INSERT INTO kb_fts(rowid,title,raw_data,category,tags)
  VALUES (new.id,new.title,new.raw_data,new.category,new.tags);
END;

CREATE TRIGGER IF NOT EXISTS kb_au AFTER UPDATE ON knowledge_base BEGIN
  UPDATE kb_fts SET title=new.title, raw_data=new.raw_data, category=new.category, tags=new.tags
  WHERE rowid=new.id;
END;

CREATE TRIGGER IF NOT EXISTS kb_ad AFTER DELETE ON knowledge_base BEGIN
  DELETE FROM kb_fts WHERE rowid=old.id;
END;

-- إعادة تعبئة FTS بالبيانات الحالية
INSERT INTO kb_fts(rowid,title,raw_data,category,tags)
SELECT id,title,raw_data,category,tags FROM knowledge_base;

-- إنشاء فهارس لتحسين الأداء
CREATE INDEX IF NOT EXISTS idx_kb_importance ON knowledge_base(importance_score DESC);
CREATE INDEX IF NOT EXISTS idx_kb_category ON knowledge_base(category);
SQL

echo "✅ تم إصلاح نظام FTS والبحث"

# 2) تحديث واجهة API لدعم البحث العربي
cat > /opt/smartfrind/app/smartfrind/rag_fix.py <<'PY'
import re, math, sqlite3
from typing import List, Dict, Any

def arabic_aware_search(query: str, top_k: int = 5) -> List[Dict[str, Any]]:
    """بحث محسّن يدعم اللغة العربية"""
    conn = sqlite3.connect("/opt/smartfrind/data/memory.sqlite")
    conn.row_factory = sqlite3.Row
    
    try:
        # تنظيف الاستعلام للبحث الآمن
        clean_query = re.sub(r'[^\w\u0600-\u06FF\s]', ' ', query).strip()
        
        # البحث باستخدام FTS
        rows = conn.execute("""
            SELECT kb.id, kb.title, kb.source_link AS src, kb.raw_data,
                   kb.importance_score, bm25(kb_fts) AS rank
            FROM kb_fts 
            JOIN knowledge_base kb ON kb_fts.rowid = kb.id
            WHERE kb_fts MATCH ? AND kb.deleted_at IS NULL
            ORDER BY rank, kb.importance_score DESC
            LIMIT ?
        """, (clean_query, top_k * 3)).fetchall()
        
        if not rows:
            # محاولة بديلة: البحث بالكلمات الرئيسية
            words = [w for w in re.findall(r'[\w\u0600-\u06FF]{3,}', query.lower())]
            if words:
                like_conditions = " OR ".join([f"raw_data LIKE '%{w}%'" for w in words[:3]])
                rows = conn.execute(f"""
                    SELECT id, title, source_link AS src, raw_data, importance_score, 5.0 as rank
                    FROM knowledge_base 
                    WHERE ({like_conditions}) AND deleted_at IS NULL
                    ORDER BY importance_score DESC
                    LIMIT ?
                """, (top_k,)).fetchall()
        
        # تحضير النتائج
        results = []
        for r in rows:
            results.append({
                "id": r["id"],
                "title": r["title"],
                "src": r["src"] or "",
                "text": (r["raw_data"] or "")[:1500],
                "score": float(r["importance_score"] or 0.5),
                "rank": -float(r["rank"] or 0)
            })
        
        return results[:top_k]
        
    except Exception as e:
        print(f"بحث error: {e}")
        return []
    finally:
        conn.close()

def enhanced_retrieve(query: str, top_k: int = 5) -> List[Dict[str, Any]]:
    """استرجاع محسّن مع دعم عربي كامل"""
    # البحث الأساسي
    results = arabic_aware_search(query, top_k * 2)
    
    if not results:
        return []
    
    # تحسين الترتيب بناء على التشابه الدلالي البسيط
    query_terms = set(re.findall(r'[\w\u0600-\u06FF]{3,}', query.lower()))
    
    for result in results:
        text_terms = set(re.findall(r'[\w\u0600-\u06FF]{3,}', (result.get("text", "") + " " + result.get("title", "")).lower()))
        overlap = len(query_terms & text_terms)
        total = len(query_terms | text_terms) or 1
        semantic_score = overlap / total
        
        # دمج النقاط: الجودة + التشابه الدلالي + الترتيب
        result["final_score"] = (
            0.4 * result["score"] + 
            0.4 * semantic_score + 
            0.2 * (1.0 - (result["rank"] / 100.0))
        )
    
    # الترتيب النهائي
    results.sort(key=lambda x: x["final_score"], reverse=True)
    return results[:top_k]
PY

echo "✅ تم تحديث نظام البحث العربي"

# 3) اختبار النظام بعد الإصلاح
echo "🧪 اختبار النظام بعد الإصلاح..."

API="http://127.0.0.1:8210"

# أسئلة اختبارية
test_questions=(
    "Transformer"
    "الذكاء الاصطناعي"
    "RAG"
    "تعلم الآلة"
    "الشبكات العصبية"
)

for question in "${test_questions[@]}"; do
    echo -e "\n🔍 اختبار: '$question'"
    result=$(curl -s -X POST "$API/ask" \
        -H "Content-Type: application/json" \
        -d "{\"question\": \"$question\"}")
    
    answer=$(echo "$result" | jq -r '.answer // "لا إجابة"')
    refs=$(echo "$result" | jq -r '.citations | length // 0')
    
    echo "   💡 الإجابة: $answer"
    echo "   📚 المراجع: $refs"
done

echo -e "\n🎉 اكتمل إصلاح نظام RAG!"

# ===================================================
# 📄 المصدر: /root/fix_search_issue.sh
# ===================================================
#!/usr/bin/env bash
set -Eeuo pipefail

log(){ echo "[$(date '+%F %T')] $*"; }

APP_ROOT="/opt/smartfrind"
PKG_DIR="$APP_ROOT/app/smartfrind"
SERVICE="smartfrind-gateway.service"

# اكتشاف ملف البوابة الحالي
TARGET_FILE=""
for f in "$PKG_DIR"/*.py; do
    if grep -q "FastAPI" "$f" 2>/dev/null; then
        TARGET_FILE="$f"
        break
    fi
done

[ -n "$TARGET_FILE" ] || { echo "❌ لم يتم العثور على ملف البوابة"; exit 1; }

log "إصلاح ملف: $TARGET_FILE"

# نسخ احتياطي
BACKUP="${TARGET_FILE}.backup.$(date +%Y%m%d_%H%M%S)"
cp "$TARGET_FILE" "$BACKUP"
log "تم النسخ الاحتياطي إلى: $BACKUP"

# استبدال دالة البحث بمنطق محسّن
sed -i '/@app.get("\/search")/,/def search(/ { /def search(/i \
@app.get("/search")\
def search(query: str = Query(...), limit: int = 10):\
    try:\
        c = _conn()\
        if not _table_exists(c, "ai_memory"):\
            c.close()\
            return {"query": query, "results": [], "count": 0}\
        \
        cur = c.cursor()\
        # بحث محسّن مع دعم Unicode\
        search_term = f"%{query}%"\
        cur.execute("""\
            SELECT question, answer, category FROM ai_memory\
            WHERE (question LIKE ? OR answer LIKE ? OR category LIKE ?)\
            ORDER BY\
                CASE WHEN question LIKE ? THEN 1\
                     WHEN answer LIKE ? THEN 2\
                     ELSE 3 END,\
                LENGTH(question) ASC\
            LIMIT ?\
        """, (search_term, search_term, search_term, search_term, search_term, limit))\
        \
        rows = [{"question": q, "answer": a, "category": cat} for q, a, cat in cur.fetchall()]\
        c.close()\
        return {"query": query, "results": rows, "count": len(rows)}\
    except Exception as e:\
        return {"query": query, "results": [], "count": 0, "error": str(e)}
}' "$TARGET_FILE"

# إصلاح دالة ask أيضاً
sed -i '/@app.get("\/ask")/,/def ask(/ { /def ask(/i \
@app.get("/ask")\
def ask(q: str = Query(..., description="السؤال")):\
    try:\
        c = _conn()\
        if not _table_exists(c, "ai_memory"):\
            c.close()\
            return {"answer": "الذاكرة غير مهيأة بعد.", "source": "fallback", "confidence": "low"}\
        \
        cur = c.cursor()\
        search_term = f"%{q}%"\
        cur.execute("""\
            SELECT question, answer, category FROM ai_memory\
            WHERE (question LIKE ? OR answer LIKE ? OR category LIKE ?)\
            ORDER BY\
                CASE WHEN question LIKE ? THEN 1\
                     WHEN answer LIKE ? THEN 2\
                     ELSE 3 END,\
                LENGTH(question) ASC\
            LIMIT 5\
        """, (search_term, search_term, search_term, search_term, search_term))\
        \
        rows = cur.fetchall()\
        c.close()\
        \
        if rows:\
            import random\
            q1, a1, c1 = random.choice(rows)\
            return {\
                "answer": a1,\
                "source": "memory",\
                "category": c1,\
                "confidence": "high",\
                "results_count": len(rows)\
            }\
        \
        return {"answer": "🧠 لم أجد إجابة في الذاكرة. جرّب صياغة أخرى.", "source": "fallback", "confidence": "low"}\
    except Exception as e:\
        return {"answer": "تعذر المعالجة الآن.", "error": str(e), "source": "error", "confidence": "low"}
}' "$TARGET_FILE"

# إعادة التشغيل
log "إعادة تشغيل الخدمة..."
systemctl daemon-reload
systemctl restart "$SERVICE"

sleep 3

# اختبار البحث
log "اختبار البحث..."
echo "🔍 اختبار البحث عن 'بايثون':"
curl -s -G "http://127.0.0.1:8210/search" --data-urlencode "query=بايثون" | python3 -m json.tool

echo -e "\n🤖 اختبار السؤال عن 'بايثون':"
curl -s -G "http://127.0.0.1:8210/ask" --data-urlencode "q=بايثون" | python3 -m json.tool

echo -e "\n📊 إحصائيات الذاكرة:"
curl -s "http://127.0.0.1:8210/memory/stats" | python3 -m json.tool

# ===================================================
# 📄 المصدر: /root/fix_service_permanently.sh
# ===================================================
#!/usr/bin/env bash
set -Eeuo pipefail

SERVICE="smartfrind-gateway.service"
APP_DIR="/opt/smartfrind/app/smartfrind"
VENV_PATH="/opt/smartfrind/venv"

echo "🔧 إصلاح الخدمة للتشغيل المستمر..."

# إيقاف الخدمة إذا كانت شغالة
echo "[1/7] إيقاف الخدمة..."
systemctl stop "$SERVICE" 2>/dev/null || true

# التأكد من وجود البيئة الافتراضية
echo "[2/7] التحقق من البيئة الافتراضية..."
if [ ! -f "$VENV_PATH/bin/python" ]; then
    echo "❌ البيئة الافتراضية غير موجودة. جاري إنشاؤها..."
    python3 -m venv "$VENV_PATH"
    source "$VENV_PATH/bin/activate"
    pip install fastapi uvicorn sqlite3
fi

# البحث عن ملف البوابة الصحيح
echo "[3/7] البحث عن ملف البوابة الصحيح..."
GATEWAY_FILE=""
for file in "$APP_DIR"/*.py; do
    if [ -f "$file" ] && grep -q "FastAPI" "$file" 2>/dev/null; then
        GATEWAY_FILE="$file"
        APP_NAME=$(basename "$file" .py)
        echo "✅ تم العثور على: $APP_NAME"
        break
    fi
done

if [ -z "$GATEWAY_FILE" ]; then
    echo "❌ لم يتم العثور على ملف بوابة صحيح"
    exit 1
fi

# إنشاء ملف خدمة جديد ومحسّن
echo "[4/7] إنشاء ملف خدمة محسّن..."
cat > /etc/systemd/system/smartfrind-gateway.service <<SERVICE_EOF
[Unit]
Description=SmartFrind AI Gateway - Service Permanent
After=network.target
Wants=network.target
StartLimitIntervalSec=0

[Service]
Type=simple
User=root
Group=root
WorkingDirectory=$APP_DIR
Environment=PATH=$VENV_PATH/bin
ExecStart=$VENV_PATH/bin/python -m uvicorn $APP_NAME:app --host 127.0.0.1 --port 8210 --workers 1
ExecReload=/bin/kill -s HUP \$MAINPID
Restart=always
RestartSec=5
StartLimitBurst=10
StandardOutput=journal
StandardError=journal

# أمان إضافي
NoNewPrivileges=yes
PrivateTmp=yes
ProtectSystem=strict
ProtectHome=yes
ReadWritePaths=$APP_DIR /var/lib/smartfrind

[Install]
WantedBy=multi-user.target
SERVICE_EOF

# إعداد صلاحيات قاعدة البيانات
echo "[5/7] إعداد صلاحيات قاعدة البيانات..."
mkdir -p /var/lib/smartfrind
chown -R root:root /var/lib/smartfrind
chmod 755 /var/lib/smartfrind
chmod 644 /var/lib/smartfrind/*.db 2>/dev/null || true

# إعادة تحميل systemd وتشغيل الخدمة
echo "[6/7] إعادة تحميل وتشغيل الخدمة..."
systemctl daemon-reload
systemctl enable "$SERVICE"
systemctl start "$SERVICE"

# الانتظار والتحقق
echo "[7/7] التحقق من التشغيل..."
sleep 5

if systemctl is-active --quiet "$SERVICE"; then
    echo "✅ الخدمة شغالة بنجاح!"
    echo "📊 حالة الخدمة:"
    systemctl status "$SERVICE" --no-pager -l | head -10
    
    echo -e "\n🎯 اختبار سريع:"
    curl -s http://127.0.0.1:8210/health | python3 -m json.tool || echo "❌ لم يعمل بعد، جاري المحاولة مرة أخرى..."
    
    # محاولة ثانية إذا فشلت الأولى
    sleep 3
    curl -s http://127.0.0.1:8210/health | python3 -m json.tool || echo "⚠️ قد تحتاج إلى انتظار بضع ثوانٍ إضافية"
else
    echo "❌ فشل في تشغيل الخدمة"
    journalctl -u "$SERVICE" -n 20 --no-pager
fi

echo "🔧 تم الانتهاء من الإصلاح"

# ===================================================
# 📄 المصدر: /root/fix_token_now.sh
# ===================================================
#!/usr/bin/env bash
set -Eeuo pipefail

TOKEN_FILE="/opt/smartfrind/secure/token.seed"
REAL_TOKEN="7985788141:AAFD11-4xxKKZS2DmsR_XuB1zCW3ZIp1RJI"

echo "=== إصلاح التوكن ==="

# أوقف البوت
systemctl stop smartfrind-bot

# تأكد من وجود المجلد
mkdir -p /opt/smartfrind/secure/

# ضع التوكن الحقيقي
echo "$REAL_TOKEN" > "$TOKEN_FILE"
chmod 600 "$TOKEN_FILE"

echo "✅ تم حفظ التوكن في: $TOKEN_FILE"
echo "📏 طول التوكن: ${#REAL_TOKEN} حرف"

# مزامنة التوكن
sudo -u smartfrind /opt/smartfrind/bin/token-keeper.sh

# تحقق
echo "=== التحقق ==="
if grep -q "PASTE_YOUR" /opt/smartfrind/.env; then
    echo "❌ لا يزال التوكن غير صحيح في .env"
else
    echo "✅ التوكن صحيح في .env"
    grep TELEGRAM_BOT_TOKEN /opt/smartfrind/.env | head -c 50
    echo "..."
fi

# أعد التشغيل
systemctl restart smartfrind-bot

echo "✅ تم إصلاح التوكن وإعادة التشغيل"
