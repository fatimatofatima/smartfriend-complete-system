#!/usr/bin/env bash
set -Eeuo pipefail
ROOT="/opt/smartfrind"
LOGF="/var/log/smartfrind/cma_sync.log"
SRC_DB="${SRC_DB:-$ROOT/data/memory.sqlite}"
DST_DB="${DST_DB:-$ROOT/cma/cma.sqlite}"

mkdir -p "$(dirname "$LOGF")"
echo "[`date +%F' '%T`] sync start..." >> "$LOGF"
"$ROOT/venv/bin/python" "$ROOT/cma/sync/cma_sync.py" --src "$SRC_DB" --dst "$DST_DB" --since-days "${SINCE_DAYS:-30}" --limit "${SYNC_LIMIT:-5000}" >> "$LOGF" 2>&1 || true
