#!/usr/bin/env bash
set -Eeuo pipefail
APP=smartfrind
SRC=/opt/$APP
DEST=$SRC/backups
TS=$(date +%Y%m%d_%H%M%S)
OUT="$DEST/${APP}_bundle_${TS}.tar"
PACK_DATA="${PACK_DATA:-yes}"
COMPR="${COMPR:-auto}" # auto|zst|gz|none

mkdir -p "$DEST"
EXC=( --exclude="$SRC/venv" --exclude="$SRC/secure" --exclude="$SRC/.env"
      --exclude="$SRC/backups" --exclude="$SRC/logs" --exclude="$SRC/**/__pycache__"
      --exclude="*.pyc" --exclude="*.pyo" --exclude="*.swp" )
[[ "$PACK_DATA" == "no" ]] && EXC+=( --exclude="$SRC/data" )

echo "[*] Packing → $OUT (PACK_DATA=$PACK_DATA)"
tar -cf "$OUT" "${EXC[@]}" -C /opt "$(basename "$SRC")"

case "$COMPR" in
  auto) command -v zstd >/dev/null && COMPR=zst || COMPR=gz ;;
esac
if [[ "$COMPR" == "zst" ]]; then zstd -19 --rm "$OUT"; OUT="${OUT}.zst";
elif [[ "$COMPR" == "gz" ]]; then gzip -9 "$OUT"; OUT="${OUT}.gz";
fi

sha256sum "$OUT" > "${OUT}.sha256"
tar -tvf "${OUT%.zst}" 2>/dev/null | head -n 50 || true
echo "[OK] Archive: $OUT"
