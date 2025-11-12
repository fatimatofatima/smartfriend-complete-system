#!/bin/bash

# الانتظار حتى يكون النظام جاهزاً
sleep 5

# تشغيل الخدمة
cd /opt/smartfrind/app
/opt/smartfrind/venv/bin/python -m uvicorn smartfrind.unified_gateway:app \
    --host 127.0.0.1 \
    --port 8210 \
    --log-level info
