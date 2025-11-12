#!/usr/bin/env bash
set -Eeuo pipefail
umask 027

ROOT="/opt/portsboard"
PORT="${PORT:-8888}"
HOST="127.0.0.1"
PIDF="$ROOT/portsboard.pid"
SRV="$ROOT/pb_server.py"

log(){ echo -e "\e[36m[portsboard]\e[0m $*"; }
err(){ echo -e "\e[31m[ERR]\e[0m $*" >&2; }

install -d -m 0750 "$ROOT"

# --- اكتب/حدّث سيرفر بايثون (بدون تبعيات خارجية) ---
cat > "$SRV" <<'PY'
#!/usr/bin/env python3
import http.server, socketserver, json, subprocess, re, os, time, html
from urllib.parse import urlparse
HOST="127.0.0.1"
PORT=int(os.environ.get("PORT", "8888"))
ROOT="/opt/portsboard"
REPORT= os.path.join(ROOT, "report.html")

def run(cmd):
    return subprocess.run(cmd, shell=True, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True).stdout

def parse_listeners():
    # ss -H -ltnp : بدون هيدر، TCP LISTEN مع البرامج
    out = run("ss -H -ltnp || ss -ltnp | tail -n +2")
    rows=[]
    for ln in out.splitlines():
        # مثال: LISTEN 0 2048 127.0.0.1:8000  0.0.0.0:* users:(("python",pid=14866,fd=3),("python",pid=14864,fd=3))
        m = re.search(r'(\S+):(\d+)\s+\S+\s+users:\(\(([^)]+)\)\)', ln)
        if not m: 
            # fallback للعنوان
            m2 = re.search(r'\s(\S+):(\d+)\s', ln)
            addr,port = (m2.group(1), m2.group(2)) if m2 else ("?", "?")
            procs = re.findall(r'"([^"]+)",pid=(\d+)', ln)
        else:
            addr,port,users = m.group(1), m.group(2), m.group(3)
            procs = re.findall(r'"([^"]+)",pid=(\d+)', users)
        if not procs: 
            procs=[("?", "0")]
        for prog,pid in procs:
            unit = pid2unit(pid)
            rows.append({"addr":addr, "port":int(port), "prog":prog, "pid":int(pid), "unit":unit})
    return rows

def pid2unit(pid):
    try:
        with open(f"/proc/{pid}/cgroup","r") as f:
            for line in f:
                # ابحث عن .../system.slice/NAME.service
                m=re.search(r'/system\.slice/([^/]+\.service)', line)
                if m: return m.group(1)
        # لو ما وجدنا، جرّب اسم العملية
        with open(f"/proc/{pid}/comm","r") as f: 
            return f.read().strip()
    except Exception:
        return "unknown"

def build_snapshot():
    ls = parse_listeners()
    # تجميع حسب المنفذ
    by_port={}
    for r in ls:
        by_port.setdefault(r["port"], []).append(r)
    # تعارض = أكثر من PID/برنامج على نفس المنفذ (نادر لكنه مؤشر فوضى)
    conflicts=[p for p,v in by_port.items() if len({(x["pid"],x["prog"]) for x in v})>1]
    return {"ts": time.time(), "listeners": ls, "conflicts": sorted(conflicts)}

def render_html(snap):
    head = """<!doctype html><html lang="ar"><head><meta charset="utf-8">
<meta http-equiv="refresh" content="5">
<title>PortsBoard</title>
<style>
body{font-family:system-ui,Segoe UI,Arial;direction:rtl;margin:24px}
h1{margin:0 0 8px}
small{color:#666}
table{width:100%;border-collapse:collapse;margin-top:12px}
th,td{border:1px solid #ddd;padding:8px;text-align:center}
th{background:#f6f6f6}
.bad{background:#fff3f3}
.good{background:#f5fff5}
code{background:#f2f2f2;padding:2px 4px;border-radius:4px}
mark{background:#ffef9f}
footer{margin-top:24px;color:#777}
</style></head><body>"""
    hdr = f"<h1>لوحة المنافذ</h1><small>آخر تحديث: {time.strftime('%Y-%m-%d %H:%M:%S')}</small>"
    conf = ""
    if snap["conflicts"]:
        conf = f"<p class='bad'><b>تعارض منافذ:</b> {', '.join(map(str,snap['conflicts']))}</p>"
    else:
        conf = "<p class='good'>لا توجد تعارضات ظاهرة حالياً.</p>"

    rows=""
    for r in sorted(snap["listeners"], key=lambda x:(x["port"], x["addr"])):
        badge=""
        if r["port"] in (8000, 8210, 8888): badge="<mark>مهم</mark>"
        rows += f"<tr><td>{r['addr']}</td><td><b>{r['port']}</b> {badge}</td><td><code>{html.escape(r['prog'])}</code></td><td>{r['pid']}</td><td>{html.escape(r['unit'])}</td></tr>"

    tbl = f"""<table>
      <thead><tr><th>العنوان</th><th>المنفذ</th><th>البرنامج</th><th>PID</th><th>الوحدة (systemd)</th></tr></thead>
      <tbody>{rows or '<tr><td colspan=5>لا يوجد LISTEN حالي.</td></tr>'}</tbody>
    </table>"""

    tips = """<p><b>ملاحظات سريعة:</b>
      <br>• اترك <code>FFactory</code> على <b>8000</b>.
      <br>• شغّل <code>SmartFrind</code> داخليًا على <b>8210</b> لتفادي التضارب.
      <br>• هذا التقرير يولَّد تلقائيًا ويُحفظ أيضاً كملف <code>report.html</code>.
    </p>"""

    foot = "<footer>PortsBoard · محليًا على 127.0.0.1:8888 · بدون تبعيات خارجية</footer></body></html>"
    return head + hdr + conf + tbl + tips + foot

class Handler(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        p = urlparse(self.path).path
        if p in ("/", "/index.html"):
            snap = build_snapshot()
            html_doc = render_html(snap)
            # احفظ نسخة ثابتة
            try:
                with open(REPORT, "w", encoding="utf-8") as f:
                    f.write(html_doc)
            except Exception: pass
            self.respond(200, html_doc, "text/html; charset=utf-8")
        elif p in ("/api/snapshot","/json"):
            snap = build_snapshot()
            self.respond(200, json.dumps(snap, ensure_ascii=False), "application/json; charset=utf-8")
        elif p == "/report.html":
            if os.path.exists(REPORT):
                with open(REPORT, "r", encoding="utf-8") as f:
                    self.respond(200, f.read(), "text/html; charset=utf-8")
            else:
                self.respond(404, "report.html غير موجود بعد.", "text/plain; charset=utf-8")
        else:
            self.respond(404, "Not Found", "text/plain; charset=utf-8")

    def log_message(self, fmt, *args):
        # صامت
        return

    def respond(self, code, body, ctype):
        body_bytes = body.encode("utf-8")
        self.send_response(code)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(body_bytes)))
        self.end_headers()
        self.wfile.write(body_bytes)

if __name__ == "__main__":
    # خيار لقطة ثابتة فقط
    import sys
    if "--snapshot" in sys.argv:
        snap = build_snapshot()
        html_doc = render_html(snap)
        os.makedirs(ROOT, exist_ok=True)
        with open(REPORT, "w", encoding="utf-8") as f:
            f.write(html_doc)
        print("snapshot written:", REPORT)
        sys.exit(0)
    with socketserver.TCPServer((HOST, PORT), Handler) as httpd:
        httpd.allow_reuse_address = True
        httpd.serve_forever()
PY
chmod 0750 "$SRV"

start(){
  if [[ -f "$PIDF" ]] && kill -0 "$(cat "$PIDF")" 2>/dev/null; then
    log "قيد التشغيل على http://$HOST:$PORT/ (PID=$(cat "$PIDF"))"
    exit 0
  fi
  log "كتابة تقرير snapshot أولي…"
  python3 "$SRV" --snapshot >/dev/null 2>&1 || true
  log "تشغيل السيرفر على $HOST:$PORT"
  nohup env PORT="$PORT" python3 "$SRV" >/dev/null 2>&1 &
  echo $! > "$PIDF"
  sleep 0.3
  log "جاهز: http://$HOST:$PORT/"
}

stop(){
  if [[ -f "$PIDF" ]]; then
    pid=$(cat "$PIDF" || true)
    if [[ -n "${pid:-}" ]] && kill -0 "$pid" 2>/dev/null; then
      kill "$pid" || true
      sleep 0.2
    fi
    rm -f "$PIDF"
    log "تم الإيقاف."
  else
    log "غير شغال."
  fi
}

status(){
  if [[ -f "$PIDF" ]] && kill -0 "$(cat "$PIDF")" 2>/dev/null; then
    log "UP  → http://$HOST:$PORT/ (PID=$(cat "$PIDF"))"
  else
    log "DOWN"
  fi
}

case "${1:-start}" in
  start)  start ;;
  stop)   stop ;;
  status) status ;;
  snapshot) python3 "$SRV" --snapshot ;;
  *) err "استخدام: $0 {start|stop|status|snapshot}"; exit 2 ;;
esac
