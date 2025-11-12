#!/usr/bin/env bash
set -Eeuo pipefail
exec uvicorn app.api:app --host 0.0.0.0 --port 8000
