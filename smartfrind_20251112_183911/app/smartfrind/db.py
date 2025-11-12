import os, sqlite3, time, json
from .config import DB
def connect():
    con = sqlite3.connect(DB, check_same_thread=False)
    con.row_factory = sqlite3.Row
    return con
def scalar(q, args=()):
    con=connect()
    try:
        r=con.execute(q, args).fetchone()
        return (list(r)[0] if r else None)
    finally: con.close()
def size_mb():
    try: return os.path.getsize(DB)/(1024*1024)
    except: return 0.0
def incr_metric(name:str):
    con=connect()
    try:
        con.execute("""INSERT INTO system_metrics(metric_name,metric_value) VALUES(?,1)
                       ON CONFLICT(metric_name) DO UPDATE SET metric_value=metric_value+1, last_updated=CURRENT_TIMESTAMP""",(name,))
        con.commit()
    finally: con.close()
