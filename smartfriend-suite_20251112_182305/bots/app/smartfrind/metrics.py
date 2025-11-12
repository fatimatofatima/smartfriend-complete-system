import sqlite3, os
DB=os.environ.get("SMARTFRIND_DB","/opt/smartfrind/data/memory.sqlite")
def record(k,v):
    try:
        with sqlite3.connect(DB, check_same_thread=False) as c:
            c.execute("INSERT INTO metrics(k,v) VALUES(?,?)",(k,float(v))); c.commit()
    except Exception:
        pass
