# -*- coding: utf-8 -*-
import os, time, shutil, requests
from .core import now_ts, connect, log

BOT= os.getenv("TELEGRAM_BOT_TOKEN","")
CID= os.getenv("TELEGRAM_CHAT_ID","")
THRESH_GB = float(os.getenv("SF_CLEANUP_THRESHOLD_GB","2.0"))

def tgsend(msg:str):
    if not (BOT and CID): return
    url=f"https://api.telegram.org/bot{BOT}/sendMessage"
    try:
        requests.post(url,json={"chat_id":CID,"text":msg},timeout=5)
    except Exception as e:
        log.error(f"Telegram send error: {e}")

def main():
    log.info("Monitor loop start")
    while True:
        # مساحة القرص
        total, used, free = shutil.disk_usage("/")
        free_gb = free/(1024**3)
        if free_gb < THRESH_GB:
            tgsend(f"⚠️ SmartFrind: مساحة منخفضة {free_gb:.2f} GB • {now_ts()}")
        # حجم القاعدة
        dbp = os.getenv("SF_DB","/opt/smartfrind/data/smartfrind.db")
        if os.path.exists(dbp):
            size_mb = os.path.getsize(dbp)/(1024*1024)
            if size_mb > 500:
                tgsend(f"⚠️ SmartFrind: حجم القاعدة {size_mb:.1f} MB • {now_ts()}")
        time.sleep(60)

if __name__ == "__main__":
    main()
