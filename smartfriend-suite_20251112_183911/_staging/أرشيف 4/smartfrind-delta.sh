#!/usr/bin/env bash
set -Eeuo pipefail
APP_USER="smartfrind"; APP_HOME="/opt/smartfrind"; APP_DIR="$APP_HOME/app"
VENV="$APP_HOME/venv"; LOG_DIR="$APP_HOME/logs"; ENV_FILE="$APP_HOME/.env"
JOURNALD_D="/etc/systemd/journald.conf.d"; STAMP=$(date +%Y%m%d_%H%M%S)

log(){ echo "[+] $*"; } warn(){ echo "[!] $*" >&2; }

# (1) أمان .env
if [[ -f "$ENV_FILE" ]]; then
  chown "$APP_USER":"$APP_USER" "$ENV_FILE"
  chmod 0600 "$ENV_FILE"
  log "أمّنت .env إلى 0600"
fi
chmod 0750 "$APP_HOME" 2>/dev/null || true

# (2) Watcher مُحسّن (يعتمد /status)
cat > /etc/systemd/system/smartfrind-watch.service <<UNIT
[Unit]
Description=smartfrind watcher (REST /status)
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
User=root
ExecStart=/bin/bash -lc 
