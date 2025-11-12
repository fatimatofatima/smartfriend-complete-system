#!/usr/bin/env bash
set -Eeuo pipefail
# أوقف أي نسخة قديمة تشغّل smartfrind.bot قبل البدء
PIDS="$(pgrep -f 'smartfrind\.bot' || true)"
if [ -n "$PIDS" ]; then
  echo "Found running bot PIDs: $PIDS — sending TERM…"
  kill -TERM $PIDS 2>/dev/null || true
  sleep 1
fi
exit 0
