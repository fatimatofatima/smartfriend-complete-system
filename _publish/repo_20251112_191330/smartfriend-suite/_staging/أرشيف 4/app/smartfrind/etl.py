import time, logging, hashlib
from typing import Dict
from .core import connect

log = logging.getLogger("smartfrind.etl")

def insert_knowledge(title:str, content:str, category:str, tags:str, source:str) -> Dict[str,object]:
    checksum = hashlib.md5(((title or "") + "|" + content).encode("utf-8")).hexdigest()
    con = connect()
    cur = con.cursor()
    # منع التكرار
    ex = cur.execute("SELECT id FROM knowledge_base WHERE checksum=?", (checksum,)).fetchone()
    if ex:
        con.close()
        return {"ok": True, "id": ex["id"], "dedup": True}
    cur.execute("""
        INSERT INTO knowledge_base (title, raw_data, category, analysis_summary, confidence_score,
                                    importance_score, source_link, tags, checksum, last_accessed)
        VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, CURRENT_TIMESTAMP)
    """, (title, content, category, "ingested via API", 0.9, 0.7, source, tags, checksum))
    kid = cur.lastrowid
    con.commit(); con.close()
    log.info(f"Knowledge ingested id={kid}")
    return {"ok": True, "id": kid, "dedup": False}
