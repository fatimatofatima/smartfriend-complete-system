#!/usr/bin/env bash
set -Eeuo pipefail
APP=smartfrind
HOST="${APP_HOST:-127.0.0.1}"
PORT="${APP_PORT:-8210}"
BOT="${TG_BOT_TOKEN:-}"
CHAT="${TG_CHAT_ID:-}"
ALERT(){ [[ -n "$BOT" && -n "$CHAT" ]] && curl -s "https://api.telegram.org/bot${BOT}/sendMessage" -d "chat_id=${CHAT}" -d "text=$(printf '%s' "$1")" >/dev/null || true; }
fail=0
while true; do
  if curl -fsS "http://${HOST}:${PORT}/health" >/dev/null; then
    fail=0
  else
    ((fail++))||true
    systemctl restart smartfrind-api.service || true
    [[ $fail -ge 3 ]] && ALERT "❗SmartFrind API لا يستجيب على ${HOST}:${PORT} — تمت عدة محاولات إعادة تشغيل."
  fi
  used=$(df -h / | awk 'NR==2{gsub("%","",$5); print $5+0}')
  if [[ "$used" -ge 90 ]]; then ALERT "⚠️ المساحة ممتلئة ${used}% على /"; fi
  sleep 20
done
