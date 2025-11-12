from typing import List, Dict, Any
from sqlalchemy import text
from .db import engine
def hybrid_search(query: str, top: int = 8) -> List[Dict[str,Any]]:
    with engine.connect() as conn:
        try:
            rows = conn.execute(text("""
                SELECT id, title, raw_data, category, tags, source_link
                  FROM knowledge_base
                 WHERE raw_data LIKE :q OR title LIKE :q OR tags LIKE :q
              ORDER BY id DESC LIMIT :lim
            """), {"q": f"%{query}%", "lim": top}).mappings().all()
            return [{"id": r["id"], "title": r["title"] or "KB", "text": r["raw_data"], "category": r["category"], "tags": r["tags"], "link": r["source_link"]} for r in rows]
        except Exception:
            return []
def synth_answer(query: str, ctx: List[Dict[str,Any]]) -> Dict[str,Any]:
    if not ctx:
        return {"answer":"عذراً، لا توجد معرفة كافية حالياً."}
    parts = []
    for i, it in enumerate(ctx[:3], 1):
        txt = (it.get("text") or "")[:200]
        parts.append(f"{i}. {txt}")
    return {"answer":"بناءً على ما وُجد:\n\n" + "\n".join(parts), "evidence": parts}
