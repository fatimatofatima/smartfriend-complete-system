#!/usr/bin/env bash
set -Eeuo pipefail
ROOT=/opt/smartfrind
APPD="$ROOT/app"
export SF_DB_PATH="${SF_DB_PATH:-/var/lib/smartfrind/smartfrind.db}"
HOST="${SF_CORE_HOST:-127.0.0.1}"
PORT="${SF_CORE_PORT:-8213}"
exec "$ROOT/venv/bin/uvicorn" api.main:app --host "$HOST" --port "$PORT" --workers 2 --proxy-headers
