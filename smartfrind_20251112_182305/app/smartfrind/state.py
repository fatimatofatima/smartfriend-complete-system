import json, sqlite3, os
DB=os.environ.get("SMARTFRIND_DB","/opt/smartfrind/data/memory.sqlite")
def _c(): return sqlite3.connect(DB, check_same_thread=False)
def get_state():
    with _c() as c:
        r=c.execute("SELECT persona_json,capabilities_json,version,last_reflection_at FROM state WHERE id=1").fetchone()
        if not r: return {}
        pj,cj,ver,last=r
        return {"persona":json.loads(pj) if pj else {},
                "capabilities":json.loads(cj) if cj else {},
                "version":ver or "v4",
                "last_reflection_at":last}
def set_state(persona=None,capabilities=None,version=None,last_reflection_at=None):
    s=get_state()
    if persona is not None: s["persona"]=persona
    if capabilities is not None: s["capabilities"]=capabilities
    if version is not None: s["version"]=version
    if last_reflection_at is not None: s["last_reflection_at"]=last_reflection_at
    with _c() as c:
        c.execute("UPDATE state SET persona_json=?,capabilities_json=?,version=?,last_reflection_at=? WHERE id=1",
                  (json.dumps(s["persona"]),json.dumps(s["capabilities"]),s["version"],s["last_reflection_at"]))
        c.commit()
    return s
