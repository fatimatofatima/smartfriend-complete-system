import re, math, sqlite3
from typing import List, Dict, Any
from .db import connect
def _fts_try(query:str, limit:int)->List[Dict[str,Any]]:
    con=connect()
    try:
        rows = con.execute("""
        SELECT kb.id, kb.title, kb.source_link AS src, kb.raw_data,
               bm25(kb_fts) AS rnk
        FROM kb_fts JOIN knowledge_base kb ON kb_fts.rowid=kb.id
        WHERE kb.deleted_at IS NULL AND kb_fts MATCH ?
        ORDER BY rnk LIMIT ?""", (query, limit)).fetchall()
        return [{"id":r["id"],"title":r["title"],"src":r["src"] or "","text":r["raw_data"],"bm25":-float(r["rnk"])} for r in rows]
    except sqlite3.OperationalError:
        rows=con.execute("""
        SELECT kb.id, kb.title, kb.source_link AS src, kb.raw_data
        FROM kb_fts JOIN knowledge_base kb ON kb_fts.rowid=kb.id
        WHERE kb.deleted_at IS NULL AND kb_fts MATCH ?
        ORDER BY kb.id DESC LIMIT ?""",(query,limit)).fetchall()
        return [{"id":r["id"],"title":r["title"],"src":r["src"] or "","text":r["raw_data"],"bm25":8.0} for r in rows]
    finally: con.close()
def cosine_mock(q:str, texts:List[str])->List[float]:
    qset=set(re.findall(r"\w+", q.lower())); out=[]
    for t in texts:
        tset=set(re.findall(r"\w+", t.lower()))
        inter=len(qset & tset); denom=math.sqrt((len(qset) or 1)*(len(tset) or 1))
        out.append(inter/denom)
    return out
def retrieve(query:str, top_k:int=5)->List[Dict[str,Any]]:
    cands=_fts_try(query, 24)
    cos=cosine_mock(query, [c["text"] for c in cands])
    for c,s in zip(cands, cos): c["cos"]=s
    for c in cands: c["score"]=0.6*c["bm25"] + 0.4*c["cos"]
    acc=[]; seen={}
    for c in sorted(cands, key=lambda x:x["score"], reverse=True):
        if (c["cos"]<0.22 and c["bm25"]<8): continue
        if seen.get(c["src"],0)/max(1,len(acc)+1) > 0.6: continue
        acc.append(c); seen[c["src"]]=seen.get(c["src"],0)+1
        if len(acc)>=top_k: break
    return acc
