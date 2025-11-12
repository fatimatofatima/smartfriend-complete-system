#!/usr/bin/env bash
set -Eeuo pipefail
ENVF=/opt/smartfrind/.env
SEED=/opt/smartfrind/secure/token.seed
# يفترض أن الملف مملوك للمستخدم smartfrind من الـunit
if [[ -s "$SEED" ]]; then
  CUR=$(grep -E '^SMARTFRIND_TELEGRAM_BOT_TOKEN=' "$ENVF" | cut -d= -f2- || true)
  SEEDV=$(cat "$SEED")
  if [[ -z "${CUR:-}" && -n "${SEEDV:-}" ]]; then
    tmp=$(mktemp)
    trap 'rm -f "$tmp"' EXIT
    grep -v '^SMARTFRIND_TELEGRAM_BOT_TOKEN=' "$ENVF" > "$tmp" 2>/dev/null || true
    echo "SMARTFRIND_TELEGRAM_BOT_TOKEN=$SEEDV" >> "$tmp"
    mv "$tmp" "$ENVF"; chmod 0600 "$ENVF"
  fi
fi
exit 0
