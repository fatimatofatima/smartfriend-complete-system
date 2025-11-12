from typing import Dict, Any
from .db import connect
from .ivs import sha1, recency_half_life_days, estimate_authority, nearest_jaccard, consistency_dummy, demand_from_interactions, ivs
def accept_record(text:str, source_link:str)->bool:
    return len((text or "").strip()) >= 200 and bool(source_link)
def insert_knowledge(title:str, text:str, category:str, tags:str, source_link:str)->Dict[str,Any]:
    con=connect()
    try:
        if not accept_record(text, source_link): return {"ok":False,"reason":"REJECTED_INPUT_QUALITY"}
        cs=sha1((title or "")+(text[:200] or "")+(category or ""))
        R=recency_half_life_days(0.0); A=estimate_authority(source_link); N=1.0-nearest_jaccard(text)
        C=consistency_dummy(text); D=demand_from_interactions(text)
        score=ivs(A,R,N,C,D)
        if score<0.62: return {"ok":False,"reason":"REJECTED_LOW_IVS","ivs":round(score,3)}
        con.execute("""INSERT OR IGNORE INTO knowledge_base
          (title, raw_data, category, analysis_summary, confidence_score, importance_score, source_link, tags, page_title, checksum)
          VALUES (?,?,?,?,?,?,?,?,?,?)""",(title, text, category, None, 0.7, score, source_link, tags, title, cs))
        con.commit(); return {"ok":True,"ivs":round(score,3)}
    finally: con.close()
