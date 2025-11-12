#!/usr/bin/env python3
import sys
from common_bot_base import read_secret, build_app, wire

TOKEN = read_secret("smartfactory.token")
if not TOKEN:
    print("missing /etc/ai-secrets/smartfactory.token", file=sys.stderr)
    sys.exit(1)

app = build_app(TOKEN)
wire(app)

if __name__ == "__main__":
    app.run_polling(allowed_updates=[])

# إضافة تأخير في بداية main() لتجنب التعارض
import time
def main():
    time.sleep(15)  # تأخير 15 ثانية قبل البدء
    # باقي الكود...
