#!/usr/bin/env bash
set -Eeuo pipefail
umask 027

OUT_DIR="/opt/portsboard"
HTML="$OUT_DIR/report.html"
TS="$(date '+%Y-%m-%d %H:%M:%S %z')"

# اجلب Listeners
mapfile -t rows < <(ss -H -ltnp 2>/dev/null || true)

# خريطة: PID -> unit
declare -A PID2UNIT
declare -A PID2CMD

resolve_unit(){
  local pid="$1" u=""
  if [[ -r "/proc/$pid/cgroup" ]]; then
    u="$(awk -F/ '/system\.slice/ {print $NF}' "/proc/$pid/cgroup" | head -n1)"
  fi
  [[ -n "$u" ]] && echo "$u" || echo "-"
}

resolve_cmd(){
  local pid="$1" c=""
  if [[ -r "/proc/$pid/cmdline" ]]; then
    c="$(tr '\0' ' ' < "/proc/$pid/cmdline" | sed 's/[[:space:]]\+$//')"
  fi
  [[ -n "$c" ]] && echo "$c" || echo "-"
}

# نموذج سجل: addr:port | scope | port | pids...
declare -A PORT_KEYS
declare -A PORT_SCOPE
declare -A PORT_ROWS

is_private_ip(){
  local ip="$1"
  [[ "$ip" == 127.* ]] && return 0
  [[ "$ip" == 10.* ]] && return 0
  [[ "$ip" == 192.168.* ]] && return 0
  [[ "$ip" == 172.* ]] && return 0
  return 1
}

for ln in "${rows[@]}"; do
  # أمثلة ln:
  # LISTEN 0 2048 127.0.0.1:8000 0.0.0.0:* users:(("python",pid=14866,fd=3),("python",pid=14864,fd=3))
  # LISTEN 0 4096 0.0.0.0:22     0.0.0.0:* users:(("sshd",pid=889,fd=3))
  addrport="$(awk '{print $4}' <<<"$ln")"
  port="${addrport##*:}"
  ip="${addrport%:*}"

  scope="public"
  if [[ "$ip" == "0.0.0.0" ]]; then
    scope="public"
  elif is_private_ip "$ip"; then
    scope="private"
  else
    scope="external"
  fi

  # استخرج جميع الـ PIDs
  pids=($(grep -o 'pid=[0-9]\+' <<<"$ln" | cut -d= -f2 | sort -u))
  [[ ${#pids[@]} -eq 0 ]] && pids=("-")

  key="$port"
  PORT_SCOPE["$key"]="$scope"
  PORT_KEYS["$key"]=1

  # ابنِ صف لكل PID
  for p in "${pids[@]}"; do
    unit="-"; cmd="-"
    if [[ "$p" != "-" ]]; then
      if [[ -z "${PID2UNIT[$p]:-}" ]]; then PID2UNIT[$p]="$(resolve_unit "$p")"; fi
      if [[ -z "${PID2CMD[$p]:-}"  ]]; then PID2CMD[$p]="$(resolve_cmd "$p")"; fi
      unit="${PID2UNIT[$p]}"
      cmd="${PID2CMD[$p]}"
    fi
    PORT_ROWS["$key"]+=$'\n'"$ip|$port|$scope|$p|$unit|$cmd"
  done
done

# احسب التعارضات
declare -A PORT_PIDCOUNT
for key in "${!PORT_ROWS[@]}"; do
  uniq_pids=$(awk -F'|' 'NF>0{print $4}' <<<"${PORT_ROWS[$key]}" | sort -u | grep -E '^[0-9]+$' || true)
  cnt=$(wc -l <<<"$uniq_pids" | tr -d '[:space:]')
  PORT_PIDCOUNT["$key"]="${cnt:-0}"
done

# CSS بسيط
read -r -d '' CSS <<'CSS'
body{font-family:system-ui,Segoe UI,Arial,sans-serif;background:#0b0e13;color:#e5e7eb;margin:16px;}
h1{margin:0 0 6px 0;font-size:20px}
small{color:#9ca3af}
table{width:100%;border-collapse:separate;border-spacing:0;margin-top:10px}
th,td{padding:10px 12px;font-size:13px;border-bottom:1px solid #1f2937;vertical-align:top}
th{text-align:left;color:#9ca3af;background:#0f1420;position:sticky;top:0}
tr:hover{background:#111827}
.badge{display:inline-block;padding:2px 8px;border-radius:999px;font-size:12px}
.badge.pub{background:#7c2d12;color:#fde68a}
.badge.prv{background:#064e3b;color:#a7f3d0}
.badge.ext{background:#1e3a8a;color:#bfdbfe}
.badge.conf{background:#7f1d1d;color:#fecaca}
.code{font-family:ui-monospace,Consolas,monospace}
.footer{margin-top:14px;color:#9ca3af}
CSS

# اكتب HTML
{
  echo "<!doctype html><html><head><meta charset='utf-8'><title>PortsBoard</title><style>$CSS</style></head><body>"
  echo "<h1>PortsBoard <small class='code'>($TS)</small></h1>"
  echo "<table><thead><tr>"
  echo "<th>Port</th><th>Scope</th><th>Bind</th><th>PID</th><th>Unit</th><th>Command</th><th>Notes</th>"
  echo "</tr></thead><tbody>"

  for key in $(printf "%s\n" "${!PORT_KEYS[@]}" | sort -n); do
    scope="${PORT_SCOPE[$key]}"
    rows="${PORT_ROWS[$key]}"
    [[ -z "$rows" ]] && continue
    badge="pub"; [[ "$scope" == "private" ]] && badge="prv"; [[ "$scope" == "external" ]] && badge="ext"
    conf="${PORT_PIDCOUNT[$key]:-0}"
    note=""
    [[ "$conf" -gt 1 ]] && note+="<span class='badge conf'>Conflict: $conf PIDs</span> "
    [[ "$scope" == "public" ]] && note+="<span class='badge pub'>Public</span> "
    [[ "$scope" == "private" ]] && note+="<span class='badge prv'>Private</span> "
    [[ "$scope" == "external" ]] && note+="<span class='badge ext'>External</span> "

    # اطبع جميع صفوف هذا المنفذ
    while IFS='|' read -r ip port scope pid unit cmd; do
      [[ -z "$ip" ]] && continue
      echo "<tr>"
      echo "<td class='code'>$port</td>"
      echo "<td>$scope</td>"
      echo "<td class='code'>$ip</td>"
      echo "<td class='code'>$pid</td>"
      echo "<td class='code'>$unit</td>"
      echo "<td class='code'>$(printf '%s' "$cmd" | sed 's/[&<>]/ /g')</td>"
      echo "<td>$note</td>"
      echo "</tr>"
      note="" # لا نكرّر الملحوظة لكل سطر
    done <<<"$rows"
  done

  echo "</tbody></table>"
  echo "<div class='footer'>Hints: اجعل خدمات قواعد البيانات/الذاكرة على 127.0.0.1، ضع واجهات الويب العامة خلف Nginx، وانقل الخدمات الداخلية إلى منافذ غير 8000 لتجنب التعارض.</div>"
  echo "</body></html>"
} > "$HTML"

echo "[INFO] تقرير: $HTML"
