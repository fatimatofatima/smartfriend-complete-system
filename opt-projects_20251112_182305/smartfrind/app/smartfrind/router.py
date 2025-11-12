import re
from typing import List, Dict, Any
from .db import connect
def _tok(s:str)->List[str]:
    return [t for t in re.findall(r"[A-Za-z0-9_أ-ي]+", (s or "").lower()) if len(t)>=2]
def commands(q:str="")->List[Dict[str,Any]]:
    con=connect()
    try:
        if q:
            qlike="%"+"%".join(_tok(q))+"%"
            rows=con.execute("""SELECT id,name,description,intent FROM bot_commands
                                WHERE name LIKE ? OR description LIKE ? ORDER BY name""",(qlike,qlike)).fetchall()
        else:
            rows=con.execute("""SELECT id,name,description,intent FROM bot_commands ORDER BY name""").fetchall()
        return [dict(r) for r in rows]
    finally: con.close()
def endpoints(q:str="")->List[Dict[str,Any]]:
    con=connect()
    try:
        if q:
            qlike="%"+"%".join(_tok(q))+"%"
            rows=con.execute("""SELECT id,method,path,summary,auth FROM api_catalog
                                WHERE path LIKE ? OR summary LIKE ? ORDER BY path""",(qlike,qlike)).fetchall()
        else:
            rows=con.execute("""SELECT id,method,path,summary,auth FROM api_catalog ORDER BY path""").fetchall()
        return [dict(r) for r in rows]
    finally: con.close()
def resolve(text:str)->Dict[str,Any]:
    toks=_tok(text)
    con=connect()
    try:
        cand_cmd=con.execute("""SELECT id,name,description,intent FROM bot_commands""").fetchall()
        cand_api=con.execute("""SELECT id,method,path,summary FROM api_catalog""").fetchall()
    finally: con.close()
    def score_words(words:List[str], text:str)->int:
        tl=text.lower(); return sum(1 for w in words if w in tl)
    best_cmd=max(([ (score_words(toks, f"{r['name']} {r['description']}"), dict(r)) for r in cand_cmd ] or [(0,{})]), key=lambda x:x[0])
    best_api=max(([ (score_words(toks, f"{r['method']} {r['path']} {r['summary']}"), dict(r)) for r in cand_api ] or [(0,{})]), key=lambda x:x[0])
    return {
        "matched_command": best_cmd[1] if best_cmd[0]>0 else None,
        "matched_endpoint": best_api[1] if best_api[0]>0 else None,
        "score_cmd": best_cmd[0],
        "score_api": best_api[0]
    }
