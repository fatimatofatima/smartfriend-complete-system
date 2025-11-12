import os, time
from datetime import datetime, timezone
class Awareness:
    def __init__(self):
        self.started_at = time.time()
        self.last_beat = None
    def heartbeat(self):
        self.last_beat = datetime.now(timezone.utc).isoformat()
        # لود/ذاكرة بشكل خفيف
        load1 = 0.0
        try:
            with open("/proc/loadavg") as f: load1 = float(f.read().split()[0])
        except Exception: pass
        mem = {}
        try:
            with open("/proc/meminfo") as f:
                data = dict(line.split(":")[0:2] for line in f)
                mem = {k:int(v.strip().split()[0]) for k,v in data.items() if k in ("MemTotal","MemAvailable")}
        except Exception: pass
        return {"status":"awake","ts":self.last_beat,"uptime_sec":int(time.time()-self.started_at),"load1":load1,"mem":mem}
