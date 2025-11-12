#!/bin/bash

ROOT="/opt/smartfriend-suite"
PY="$ROOT/venv/bin/python3"
LOG_FILE="/var/log/smartfriend/monitor.log"

log() {
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] $1" >> "$LOG_FILE"
}

check_api() {
    if curl -fs http://127.0.0.1:8210/health >/dev/null 2>&1; then
        return 0
    else
        return 1
    fi
}

restart_api() {
    log "إعادة تشغيل API..."
    systemctl restart smartfriend-api
}

# المراقبة الرئيسية
log "بدء مراقبة النظام..."

if ! check_api; then
    log "❌ API غير مستجيب - إعادة التشغيل"
    restart_api
    sleep 5
    
    if check_api; then
        log "✅ API عاد للعمل"
    else
        log "❌ فشل إعادة تشغيل API"
    fi
else
    log "✅ API يعمل بشكل طبيعي"
fi

# تنظيف السجلات القديمة
find /var/log/smartfriend -name "*.log" -mtime +7 -exec rm -f {} \;
