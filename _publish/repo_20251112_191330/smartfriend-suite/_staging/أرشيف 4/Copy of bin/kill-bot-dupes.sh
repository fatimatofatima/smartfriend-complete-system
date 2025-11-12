#!/usr/bin/env bash
set -Eeuo pipefail
pids="$(pgrep -f 'smartfrind\.bot' || true)"
[ -n "$pids" ] && kill -TERM $pids 2>/dev/null || true
exit 0
