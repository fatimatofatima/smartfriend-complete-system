import os, json, sqlite3, requests
DB=os.environ.get("SMARTFRIND_DB","/opt/smartfrind/data/memory.sqlite")
SEARX_URL=os.environ.get("SEARX_URL","http://127.0.0.1:8080")
OLLAMA_URL=os.environ.get("OLLAMA_URL","http://127.0.0.1:11434")
def _c(): return sqlite3.connect(DB, check_same_thread=False)
def status():
    res={}
    try:
        r=requests.get(SEARX_URL+"/search",params={"q":"ping","format":"json"},timeout=5)
        res["searxng"]="healthy" if r.ok else "degraded"
    except Exception:
        res["searxng"]="down"
    try:
        r=requests.get(OLLAMA_URL+"/api/tags",timeout=3)
        res["ollama"]="healthy" if r.ok else "degraded"
    except Exception:
        res["ollama"]="down"
    return res
def update_envmap(meta=None):
    s=status()
    with _c() as c:
        for name,st in s.items():
            c.execute("INSERT INTO env_map(kind,name,status,meta_json,updated_at) VALUES('service',?,?,?,datetime('now'))",
                      (name,st,json.dumps(meta or {})))
        c.commit()
    return s
