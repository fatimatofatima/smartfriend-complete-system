#!/usr/bin/env bash
set -Eeuo pipefail

# =========================
# SmartFrind Unified Setup
# =========================
APP_NAME="smartfrind"
APP_DIR="/opt/${APP_NAME}"
APP_BIN="${APP_DIR}/bin"
APP_APP="${APP_DIR}/app"
APP_VENV="${APP_DIR}/venv"
APP_LOG="/var/log/${APP_NAME}"
APP_DATA="/var/lib/${APP_NAME}"
DB_PATH="${APP_DATA}/${APP_NAME}.db"
BK_DIR="${APP_DIR}/backups"
ENV_FILE="/etc/${APP_NAME}.env"
JOURNALD_D="/etc/systemd/journald.conf.d"
JOURNALD_CFG="${JOURNALD_D}/${APP_NAME}.conf"
API_UNIT="/etc/systemd/system/${APP_NAME}-api.service"
BOT_UNIT="/etc/systemd/system/${APP_NAME}-bot.service"
CTL="${APP_BIN}/${APP_NAME}ctl"
READY="${APP_LOG}/readiness.json"
REPORT="${APP_LOG}/install_report.log"
TIMESTAMP="$(date +%Y%m%d_%H%M%S)"

# ---------- utils ----------
log(){ echo "[+] [${APP_NAME}] $*"; echo "[+] $*" >> "$REPORT"; }
warn(){ echo "[!] $*" | tee -a "$REPORT" >&2; }
die(){ echo "[x] $*" | tee -a "$REPORT" >&2; exit 1; }

require_root(){ [[ $EUID -eq 0 ]] || die "شغّل كروت (sudo)"; }

json_kv(){ # key value -> prints JSON fragment "key":"value"
  printf %s:%s "$1" "$(echo -n "$2" | sed s//\/g)"
}

# ---------- preflight ----------
preflight(){
  : > "$REPORT" || mkdir -p "$(dirname "$REPORT")"
  log "(Preflight) بدء فحص الجاهزية"
  . /etc/os-release || true
  OS_SUM="${NAME:-unknown} ${VERSION_ID:-?}"
  PY_VER="$(command -v python3 >/dev/null 2>&1 && python3 -V | awk {print
