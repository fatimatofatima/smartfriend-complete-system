import csv, os
from typing import List, Dict, Any
from .db import connect
def ensure_import_tables(con):
    con.executescript("""
    CREATE TABLE IF NOT EXISTS bot_commands(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      name TEXT UNIQUE, description TEXT, intent TEXT, created_at DATETIME DEFAULT CURRENT_TIMESTAMP
    );
    CREATE TABLE IF NOT EXISTS api_catalog(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      method TEXT, path TEXT, summary TEXT, auth TEXT,
      created_at DATETIME DEFAULT CURRENT_TIMESTAMP,
      UNIQUE(method,path)
    );""")
def import_csvs(paths:List[str])->Dict[str,Any]:
    con=connect()
    try:
        ensure_import_tables(con)
        add_cmd=add_api=0
        for p in paths:
            if not os.path.isfile(p): continue
            with open(p, newline='', encoding='utf-8', errors='ignore') as f:
                reader=csv.DictReader(f); hdr=[(h or "").strip().lower() for h in (reader.fieldnames or [])]
                if not hdr: continue
                if ("name" in hdr and "description" in hdr) or "command" in hdr:
                    for row in reader:
                        name=row.get("name") or row.get("command") or ""; desc=row.get("description") or row.get("desc") or ""; intent=row.get("intent") or ""
                        if name:
                            con.execute("INSERT OR IGNORE INTO bot_commands(name,description,intent) VALUES(?,?,?)",(name.strip(),desc.strip(),intent.strip()))
                            add_cmd += 1
                elif "method" in hdr and ("path" in hdr or "endpoint" in hdr):
                    for row in reader:
                        m=(row.get("method") or "GET").upper().strip()
                        path=(row.get("path") or row.get("endpoint") or "").strip()
                        summary=(row.get("summary") or row.get("title") or "").strip()
                        auth=(row.get("auth") or row.get("security") or "").strip()
                        if path:
                            con.execute("INSERT OR IGNORE INTO api_catalog(method,path,summary,auth) VALUES(?,?,?,?)",(m,path,summary,auth))
                            add_api += 1
        con.commit(); return {"ok":True,"bot_commands_added":add_cmd,"api_endpoints_added":add_api}
    finally: con.close()
