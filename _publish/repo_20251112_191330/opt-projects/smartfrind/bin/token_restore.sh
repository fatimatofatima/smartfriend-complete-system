#!/bin/bash
SECD="/opt/smartfrind/secure"
ENVF="/opt/smartfrind/.env"

# التحقق من البصمة قبل الاسترجاع
if [[ -f "$SECD/token.sha256" && -f "$SECD/token.backup" ]]; then
    if sha256sum -c "$SECD/token.sha256" >/dev/null 2>&1; then
        /opt/smartfrind/bin/token_set.sh "$(cat "$SECD/token.backup")"
        echo "[OK] Token restored from backup"
    else
        echo "[ERR] Backup checksum mismatch!"
        exit 1
    fi
else
    echo "[ERR] No backup found"
    exit 1
fi
