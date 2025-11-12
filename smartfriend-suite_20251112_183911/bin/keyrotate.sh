#!/usr/bin/env bash
set -Eeuo pipefail

STORE="/opt/smartfriend-suite/ENV/secrets.env"
BACKUP="$STORE.$(date +%F_%H%M).bak"

# عمل نسخة احتياطية
[ -f "$STORE" ] && cp "$STORE" "$BACKUP"

# توليد مفاتيح جديدة
rand(){ head -c 32 /dev/urandom | base64 | tr -d '=+/' | head -c 48; }
NEW_JWT=$(rand)
NEW_ENC=$(rand)

# كتابة المفاتيح الجديدة
cat > "$STORE" << EOF
JWT_SECRET=$NEW_JWT
ENCRYPTION_KEY=$NEW_ENC
EOF

chmod 640 "$STORE"

# إعادة تحميل الخدمات
systemctl reload sf-unified.service ffactory.service 2>/dev/null || true

echo "✅ تم تدوير المفاتيح في $(date)"
