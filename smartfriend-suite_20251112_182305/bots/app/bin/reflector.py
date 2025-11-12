#!/usr/bin/env python3
import time
from datetime import datetime
from smartfrind.db import connect
def main():
    con=connect()
    try:
        kb = con.execute("SELECT COUNT(*) c FROM knowledge_base WHERE deleted_at IS NULL").fetchone()["c"]
        it = con.execute("SELECT COUNT(*) c FROM interactions WHERE timestamp > datetime('now','-1 day')").fetchone()["c"]
        text=f"KB items: {kb}, Interactions 24h: {it}, Snapshot at {datetime.now().isoformat(timespec='seconds')}"
        con.execute("INSERT OR REPLACE INTO summaries(id,user_id,scope,text,coverage,created_at) VALUES(1,'system','daily',?, 'last24h', CURRENT_TIMESTAMP)", (text,))
        con.execute("UPDATE state SET last_reflection_at=CURRENT_TIMESTAMP WHERE id=1")
        con.commit()
    finally:
        con.close()
if __name__=="__main__":
    main()
