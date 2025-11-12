# -*- coding: utf-8 -*-
from fastapi import FastAPI
from pydantic import BaseModel
import sqlite3, re, math, time

DB="/opt/smartfrind/data/memory.sqlite"
app = FastAPI(title="SmartFrind QA Sidecar", version="1.0")

AR_MAP = {
  "الذكاء الاصطناعي": ["artificial intelligence","AI"],
  "تعلم الآلة": ["machine learning","ML"], "التعلم الآلي":["machine learning","ML"],
  "المعالجة الطبيعية للغة": ["natural language processing","NLP"],
  "النماذج اللغوية الكبيرة": ["large language models","LLM","LLMs"],
  "المحوّل": ["transformer","transformers"],
  "الاسترجاع المعزز بالتوليد": ["retrieval augmented generation","RAG"],
  "خاضع للإشراف": ["supervised learning"], "غير خاضع": ["unsupervised learning"],
  "تضمينات": ["embeddings","vector"], "استرجاع":["retrieval","bm25","fts","vector search"]
}

def expand_query(q:str)->str:
  terms=set()
  ql=q.lower()
  for ar,ens in AR_MAP.items():
    if ar in ql: terms.update(ens)
  for t in re.findall(r"[A-Za-z]{2,}", q): terms.add(t)
  parts=[q] + list(terms)
  safe=[p.replace('"',' ').strip() for p in parts if p.strip()]
  return " OR ".join(safe[:12]) or q

def rows(sql, params=()):
  con=sqlite3.connect(DB); con.row_factory=sqlite3.Row
  try: return con.execute(sql, params).fetchall()
  finally: con.close()

def ft_search(q, k=24):
  sql = """SELECT kb.id, kb.title, kb.source_link AS src, kb.raw_data, bm25(kb_fts) AS r
           FROM kb_fts JOIN knowledge_base kb ON kb_fts.rowid=kb.id
           WHERE kb.deleted_at IS NULL AND kb_fts MATCH ?
           ORDER BY r LIMIT ?;"""
  return rows(sql, (q,k))

def cos(q, t):
  qset=set(re.findall(r"\w+", q.lower()))
  tset=set(re.findall(r"\w+", t.lower()))
  inter=len(qset & tset); den=math.sqrt(max(len(qset),1)*max(len(tset),1))
  return inter/den if den else 0.0

def hybrid(q):
  cand = ft_search(expand_query(q), k=32)
  pool=[]
  for r in cand:
    c=cos(q, r["raw_data"][:2000])
    s=0.6*(-float(r["r"])) + 0.4*c
    pool.append({"id":r["id"],"title":r["title"],"src":r["src"] or "",
                 "text":r["raw_data"],"bm25":-float(r["r"]),"cos":c,"score":s})
  if not pool:
    latest = rows("SELECT id,title,source_link AS src, raw_data FROM knowledge_base WHERE deleted_at IS NULL ORDER BY id DESC LIMIT 50;")
    for r in latest:
      c=cos(q,r["raw_data"][:1500]); pool.append({"id":r["id"],"title":r["title"],"src":r["src"] or "","text":r["raw_data"],"bm25":0.0,"cos":c,"score":c})
  pool.sort(key=lambda x:x["score"], reverse=True)
  out=[]; seen={}
  for cnd in pool:
    if cnd["cos"]<0.18 and cnd["bm25"]<6: continue
    if seen.get(cnd["src"],0)>=2: continue
    out.append(cnd); seen[cnd["src"]]=seen.get(cnd["src"],0)+1
    if len(out)>=5: break
  return out

def summarize(q, ctx):
  if not ctx: return "لا تتوفر معلومة موثوقة.", []
  keys = [w for w in re.findall(r"[A-Za-z]{3,}", q)]
  def pick(txt):
    import re as _re
    sents = _re.split(r"(?<=[.!?])\s+", txt)[:8]
    pick=[s for s in sents if any(k.lower() in s.lower() for k in keys)]
    return " ".join((pick or sents)[:2])[:400]
  bullets = [f"- {pick(c['text'])}" for c in ctx[:3]]
  ans = "ملخص سريع:\n" + "\n".join(bullets)
  cites=[{"title":c["title"],"src":c["src"]} for c in ctx]
  return ans, cites

class Ask(BaseModel):
  question: str

@app.get("/health")
def health():
  kb=rows("SELECT COUNT(*) c FROM knowledge_base;")[0]["c"]
  return {"status":"ok","kb_items":kb,"sidecar":"qa-1.0"}

@app.post("/qa/ask")
def qa(inp: Ask):
  t0=time.time()
  ctx=hybrid(inp.question)
  ans,cites=summarize(inp.question, ctx)
  return {"answer":ans,"citations":cites,"latency_ms":int((time.time()-t0)*1000)}
