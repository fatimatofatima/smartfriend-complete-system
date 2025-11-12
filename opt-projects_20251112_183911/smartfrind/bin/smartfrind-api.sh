#!/usr/bin/env bash
set -Eeuo pipefail
ROOT=/opt/smartfrind
export SF_DB_PATH="${SF_DB_PATH:-/var/lib/smartfrind/smartfrind.db}"
exec "$ROOT/venv/bin/uvicorn" api.main:app --host "${SF_HOST:-0.0.0.0}" --port "${SF_PORT:-8210}"
