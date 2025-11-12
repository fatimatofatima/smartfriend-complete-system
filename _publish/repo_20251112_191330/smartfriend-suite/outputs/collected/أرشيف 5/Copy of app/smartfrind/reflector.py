import sqlite3, os, datetime as dt
from .state import set_state
DB=os.environ.get("SMARTFRIND_DB","/opt/smartfrind/data/memory.sqlite")
def reflect(user_id="angel"):
    with sqlite3.connect(DB, check_same_thread=False) as c:
        cur=c.execute("SELECT text FROM rules WHERE user_id=? ORDER BY created_at DESC LIMIT 50",(user_id,))
        rules=[r[0] for r in cur.fetchall()]
        if rules:
            text="؛ ".join(rules[:10])
            c.execute("INSERT INTO summaries(user_id,scope,text,coverage) VALUES(?,?,?,?)",(user_id,"daily-reflection",text,"rules"))
            c.commit()
    set_state(last_reflection_at=dt.datetime.utcnow().isoformat()+"Z")
    return {"ok":True}
