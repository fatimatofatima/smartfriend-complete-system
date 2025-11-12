#!/usr/bin/env bash
set -Eeuo pipefail
PORT="${APP_PORT:-8000}"
ok_fingerprint(){
  local p="${1}"
  # نحاول معرفة إن كانت عملية uvicorn ل smartfrind.api
  if [[ -r "/proc/$p/cmdline" ]]; then
    tr '\0' ' ' <"/proc/$p/cmdline" | grep -qE 'uvicorn .*smartfrind\.api:app|python -m uvicorn .*smartfrind\.api:app' && return 0
  fi
  return 1
}
stop_unit_by_pid(){
  local p="${1}"
  local unit
  unit=$(awk -F/ '/name=systemd:/{for(i=1;i<=NF;i++)if($i~/.service$/){print $i;exit}}' "/proc/$p/cgroup" 2>/dev/null || true)
  [[ -n "${unit:-}" && "$unit" != "smartfrind-api.service" ]] && {
    systemctl stop "$unit" || true
    systemctl disable "$unit" || true
    systemctl mask "$unit" || true
    echo "[GUARD] أوقفنا $unit لأنه يحتل المنفذ $PORT"
  }
}
# افحص من يحتل 8000
while read -r line; do
  pid=$(sed -nE 's/.*pid=([0-9]+).*/\1/p' <<<"$line" | head -n1)
  [[ -z "${pid:-}" ]] && continue
  if ok_fingerprint "$pid"; then
    echo "[GUARD] العملية PID=$pid تخص smartfrind.api — لا إجراء."
  else
    stop_unit_by_pid "$pid" || true
    if ss -ltnp | grep -q ":$PORT "; then
      # قتل مباشر عند الفشل في ربطه بوحدة
      kill -TERM "$pid" 2>/dev/null || true
      sleep 1
      ss -ltnp | grep -q ":$PORT " && kill -KILL "$pid" 2>/dev/null || true
      echo "[GUARD] قتلنا PID=$pid الذي يحتل $PORT"
    fi
  fi
done < <(ss -ltnp 2>/dev/null | awk -v P=":$PORT " '$0~P{print $0}')
