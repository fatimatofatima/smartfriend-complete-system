#!/bin/bash
set -e

ROOT="/opt/smartfriend-suite"
BACKUP_DIR="$ROOT/backups"
DB_PATH="$ROOT/data/smartfriend_unified.db"
TIMESTAMP=$(date +%Y%m%d_%H%M%S)
BACKUP_FILE="$BACKUP_DIR/backup_$TIMESTAMP.db"

mkdir -p "$BACKUP_DIR"

echo "📦 إنشاء نسخة احتياطية: $BACKUP_FILE"

# نسخ قاعدة البيانات
sqlite3 "$DB_PATH" ".backup '$BACKUP_FILE'"

# ضغط النسخة
gzip "$BACKUP_FILE"

# الاحتفاظ بـ 10 نسخ فقط
ls -t "$BACKUP_DIR"/*.db.gz | tail -n +11 | xargs -r rm

echo "✅ النسخة الاحتياطية جاهزة: ${BACKUP_FILE}.gz"
