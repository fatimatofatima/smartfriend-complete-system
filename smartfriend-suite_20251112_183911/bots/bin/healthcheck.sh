#!/usr/bin/env bash
set -Eeuo pipefail
HOST="${APP_HOST:-127.0.0.1}"
PORT="${APP_PORT:-8000}"
tries=30
ok=false
while ((tries-- > 0)); do
  if curl -fsS "http://${HOST}:${PORT}/health" >/dev/null 2>&1; then
    ok=true; break
  fi
  if curl -fsS "http://${HOST}:${PORT}/openapi.json" | grep -q '"/memory/write"'; then
    ok=true; break
  fi
  sleep 1
done
$ok || { echo "[HEALTH] الخدمة لم تتجهز"; exit 1; }
echo "healthy"
