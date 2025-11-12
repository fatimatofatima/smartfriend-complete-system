import time, hashlib
from typing import Dict, Any, List
from .db import connect
def _h(s:str)->str: return hashlib.sha1(s.encode("utf-8")).hexdigest()
def add_memory(user_id:str, mem_type:str, content:str, importance:float=0.5)->Dict[str,Any]:
    con=connect()
    try:
        ch=_h(f"{user_id}|{mem_type}|{content.strip()[:120]}")
        con.execute("""INSERT OR IGNORE INTO memories(user_id,mem_type,content,importance,created_at,content_hash)
                       VALUES(?,?,?,?,?,?)""",(user_id,mem_type,content.strip(),importance,int(time.time()),ch))
        con.commit(); return {"ok":True}
    finally: con.close()
def find_memories(user_id:str, q:str="", limit:int=20)->List[Dict[str,Any]]:
    con=connect()
    try:
        if q:
            rows=con.execute("""SELECT id,user_id,mem_type,content,importance,created_at FROM memories
                                WHERE user_id=? AND content LIKE ?
                                ORDER BY created_at DESC LIMIT ?""",(user_id, f"%{q}%", limit)).fetchall()
        else:
            rows=con.execute("""SELECT id,user_id,mem_type,content,importance,created_at FROM memories
                                WHERE user_id=? ORDER BY created_at DESC LIMIT ?""",(user_id,limit)).fetchall()
        return [dict(r) for r in rows]
    finally: con.close()
