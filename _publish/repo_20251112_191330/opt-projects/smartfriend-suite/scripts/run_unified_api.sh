#!/usr/bin/env bash
set -Eeuo pipefail

ROOT="/opt/smartfriend-suite"
API_DIR="$ROOT/apps/smartfriend-api"
LOG_DIR="/var/log/smartfriend"
CONFIG="$ROOT/ops/unified_config.yaml"

cd "$API_DIR"
source "$ROOT/.venv/bin/activate" 2>/dev/null || true

echo "🚀 Starting SmartFriend Unified API on 127.0.0.1:8210"
echo "📊 Available endpoints:"
echo "   GET  /health          - Health check"
echo "   POST /ask             - Ask question with memory"
echo "   GET  /memory          - List memories"
echo "   POST /memory          - Add memory"
echo "   POST /search          - Hybrid search"
echo "   POST /ingest          - Ingest new content"
echo "   GET  /stats           - System statistics"

python3 - <<'PY'
import subprocess
import sys
import os

os.chdir("/opt/smartfriend-suite/apps/smartfriend-api")
try:
    subprocess.run([
        sys.executable, "main.py"
    ], check=True)
except KeyboardInterrupt:
    print("\n🛑 Server stopped")
except Exception as e:
    print(f"❌ Error: {e}")
    sys.exit(1)
PY
