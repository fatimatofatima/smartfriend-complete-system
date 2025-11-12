#!/bin/bash
cd /opt/smartfrind/app
source /opt/smartfrind/venv/bin/activate
exec python -m uvicorn smartfrind.unified_gateway:app --host 127.0.0.1 --port 8210
