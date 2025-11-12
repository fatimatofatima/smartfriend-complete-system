#!/usr/bin/env bash
set -Eeuo pipefail
DB="${MEMORY_DB:-/opt/smartfrind/data/memory.sqlite}"
OUT="/opt/smartfrind/backups/memory.$(date +%Y%m%d_%H%M%S).sqlite.bak"
install -d -m 0750 /opt/smartfrind/backups
cp -a "$DB" "$OUT" && echo "[OK] backup -> $OUT" || echo "[ERR] backup failed"
