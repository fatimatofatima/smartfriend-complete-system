# -*- coding: utf-8 -*-
import os, re, sys, sqlite3, time, html, urllib.request
from html.parser import HTMLParser

DB=os.getenv("SMARTFRIND_DB","/var/lib/smartfrind/smart_memory.db")
LINKS=os.getenv("SF_LINKS_FILE","/opt/smartfrind/links.txt")
MINI=int(os.getenv("SF_MIN_IMPORTANCE","2"))
CHUNK=800

STOP_PAT=re.compile(r"(license|copyright|all rights reserved|distributed under|gnu|apache|bsd|mit)", re.I)

LANG_RULES=[
  (re.compile(r"\bpython|docs\.python\.org|\.py\b", re.I),    "lang:python"),
  (re.compile(r"\bjavascript|mdn|nodejs|\.js\b", re.I),       "lang:javascript"),
  (re.compile(r"\btypescript|tsconfig|\.ts\b", re.I),         "lang:typescript"),
  (re.compile(r"\bc#|csharp|\.cs\b|dotnet|microsoft\.com",re.I),"lang:csharp"),
  (re.compile(r"\brust|rust-lang\.org|\.rs\b", re.I),         "lang:rust"),
  (re.compile(r"\bgo\.dev|golang|package\s+main\b", re.I),    "lang:go"),
  (re.compile(r"\bjava(?!script)|dev\.java|\.java\b", re.I),  "lang:java"),
  (re.compile(r"\bphp|php\.net|\.php\b", re.I),               "lang:php"),
  (re.compile(r"\bscala|\.scala\b", re.I),                    "lang:scala"),
  (re.compile(r"\bgit|git-scm\.com", re.I),                   "tool:git"),
]

def guess_tag(url:str, text:str)->str:
  for rx,tag in LANG_RULES:
    if rx.search(url) or rx.search(text):
      return tag
  return "lang:mixed"

class Stripper(HTMLParser):
  def __init__(self): super().__init__(); self._txt=[]
  def handle_data(self, d): 
    d = d.strip()
    if d: self._txt.append(d)
  def get(self): return "\n".join(self._txt)

def fetch(url, timeout=25):
  with urllib.request.urlopen(url, timeout=timeout) as r:
    raw=r.read()
    enc=r.headers.get_content_charset() or "utf-8"
    try: s=raw.decode(enc, errors="ignore")
    except: s=raw.decode("utf-8","ignore")
    return s

def html2text(s):
  if "<" not in s or ">" not in s: 
    return s
  s=re.sub(r"(?is)<(script|style).*?</\1>"," ",s)
  p=Stripper(); p.feed(s); t=p.get()
  t=html.unescape(t)
  return t

def clean_lines(t):
  lines=[]
  for ln in t.splitlines():
    ln=ln.strip()
    if not ln: continue
    if STOP_PAT.search(ln): 
      continue
    # شيل سطور طويلة جدًا أو ضوضاء
    if len(ln)>1000: continue
    lines.append(ln)
  return "\n".join(lines)

def chunker(t, n=CHUNK):
  t=re.sub(r"\s+"," ",t).strip()
  out=[]; cur=""
  for w in t.split(" "):
    if len(cur)+1+len(w) > n:
      if cur: out.append(cur.strip()); cur=""
    cur += (" " if cur else "") + w
  if cur: out.append(cur.strip())
  return out

def _conn():
  con=sqlite3.connect(DB); con.execute("PRAGMA journal_mode=WAL;"); return con

def save_knowledge(url, text, tag):
  con=_conn(); cur=con.cursor()
  ui=f"مصدر تعلم: {url}"
  cat=f"code-docs|{tag}"
  for ch in chunker(text):
    cur.execute("INSERT INTO ai_memory(user_input, ai_response, category, importance) VALUES(?,?,?,?)",
                (ui, ch, cat, MINI))
  con.commit(); con.close()

def run():
  if not os.path.isfile(LINKS):
    print("no links file:", LINKS); sys.exit(0)
  with open(LINKS, "r", encoding="utf-8", errors="ignore") as f:
    urls=[u.strip() for u in f if u.strip() and not u.strip().startswith("#")]
  inserted=0
  for u in urls:
    try:
      raw=fetch(u)
      txt=clean_lines(html2text(raw))
      tag=guess_tag(u, txt)
      if not txt or len(txt)<80: 
        continue
      save_knowledge(u, txt, tag)
      inserted+=1
    except Exception as e:
      print("skip", u, str(e))
  print("sources_ingested", inserted)

if __name__=="__main__": run()
