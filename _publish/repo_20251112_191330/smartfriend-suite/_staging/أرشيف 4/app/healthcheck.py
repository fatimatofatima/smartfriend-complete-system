#!/usr/bin/env python3
import json
from smartfrind.core import init_db, connect, system_monitor
init_db()
con=connect()
tables=["knowledge_base","interactions","users"]
stats={t: con.execute(f"SELECT COUNT(*) FROM {t}").fetchone()[0] for t in tables}
con.close()
print(json.dumps({"status":"healthy","tables":stats,"system":system_monitor.health()}, ensure_ascii=False, indent=2))
