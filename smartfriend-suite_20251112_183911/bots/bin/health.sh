#!/usr/bin/env bash
set -Eeuo pipefail
API="http://127.0.0.1:8210/health"
echo "[i] فحص API: $API"
if command -v curl >/dev/null; then
  if curl -sS --max-time 3 "$API" | grep -q '"ok":true'; then
    echo "[✓] API سليم"
  else
    echo "[!] API استجابة غير متوقعة"
  fi
else
  echo "[!] curl غير متاح"
fi
echo "[i] فحص قاعدة البيانات (إن وُجدت)…"
"/opt/smartfrind/venv/bin/python" "/opt/smartfrind/bin/migrate_db.py" >/dev/null && echo "[✓] DB جاهزة (أو تم تهيئتها)"
