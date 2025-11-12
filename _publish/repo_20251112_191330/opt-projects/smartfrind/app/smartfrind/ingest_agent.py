# -*- coding: utf-8 -*-
import os,re,io,sys,hashlib,time,sqlite3,subprocess,urllib.request,glob,shutil,json
from typing import List,Tuple

DB=os.getenv("SMARTFRIND_DB","/var/lib/smartfrind/smart_memory.db")
STATE_DB=os.getenv("SF_STATE_DB","/var/lib/smartfrind/ingest_state.db")
RAW_ARCHIVE=os.getenv("SF_RAW_ARCHIVE","/var/lib/smartfrind/_raw_archive")
SRC_DIR=os.getenv("SF_SRC_DIR","/var/lib/smartfrind/sources")
LINKS_FILE=os.getenv("SF_LINKS_FILE","/opt/smartfrind/links.txt")
RETENTION_MIN=int(os.getenv("SF_RETENTION_MIN","5"))
MIN_IMPORTANCE=int(os.getenv("SF_MIN_IMPORTANCE","2"))
BATCH_LIMIT=int(os.getenv("SF_BATCH_LIMIT","60"))

TEXT_EXT={".txt",".md",".rtf",".ipynb",".sql",".c",".cc",".cpp",".cxx",".py",".js",".ts",".java",".cs",".php",".rb",".go",".rs"}
PDF_EXT={".pdf"}

def _sha1(b:bytes)->str: return hashlib.sha1(b).hexdigest()
def _slug(u:str)->str:
  s=re.sub(r"[^A-Za-z0-9._-]+","-",u.strip())[:150]
  return s.strip("-") or ("u"+str(abs(hash(u))))

def _ensure(): 
  os.makedirs(RAW_ARCHIVE,exist_ok=True); os.makedirs(SRC_DIR,exist_ok=True)
  os.makedirs(os.path.dirname(STATE_DB),exist_ok=True)

def _connect_state():
  con=sqlite3.connect(STATE_DB); c=con.cursor()
  c.execute("CREATE TABLE IF NOT EXISTS ingested(path TEXT PRIMARY KEY, sha1 TEXT, mtime INTEGER)")
  c.execute("CREATE TABLE IF NOT EXISTS fetched(url TEXT PRIMARY KEY, sha1 TEXT, ts INTEGER)")
  con.commit(); return con

def _read(path:str)->Tuple[str,str]:
  ext=os.path.splitext(path)[1].lower()
  if ext==".ipynb":
    try:
      import json as _j; nb=_j.load(open(path,"r",encoding="utf-8",errors="ignore"))
      parts=[]
      for cell in nb.get("cells",[]):
        if cell.get("cell_type")=="markdown": parts.append("\n".join(cell.get("source",[])))
        elif cell.get("cell_type")=="code": parts.append("```code\n"+"".join(cell.get("source",[]))+"\n```")
      return ("\n".join(parts),"ipynb")
    except: return ("","")
  if ext in PDF_EXT:
    try:
      out=subprocess.run(["pdftotext","-layout",path,"-"],capture_output=True,check=True)
      return (out.stdout.decode("utf-8","ignore"),"pdf")
    except: return ("","")
  try:
    return (open(path,"r",encoding="utf-8",errors="ignore").read(), ext.lstrip(".") or "txt")
  except: return ("","")

def _strip_html(s:str)->str:
  s=re.sub(r"(?is)<script.*?>.*?</script>"," ",s)
  s=re.sub(r"(?is)<style.*?>.*?</style>"," ",s)
  s=re.sub(r"(?s)<[^>]+>"," ",s)
  s=re.sub(r"\s+"," ",s).strip()
  return s

def _fetch_url(url:str)->str:
  req=urllib.request.Request(url,headers={"User-Agent":"Mozilla/5.0"})
  with urllib.request.urlopen(req,timeout=15) as r:
    b=r.read()
  text=b.decode("utf-8","ignore")
  ctype=r.headers.get("Content-Type","").lower()
  if "html" in ctype: text=_strip_html(text)
  fn=os.path.join(SRC_DIR,"links",_slug(url)+".txt")
  os.makedirs(os.path.dirname(fn),exist_ok=True)
  open(fn,"w",encoding="utf-8",errors="ignore").write(text)
  return fn

def _git_clone_or_pull(url:str)->str:
  base=os.path.join(SRC_DIR,"repos",_slug(url))
  if os.path.isdir(base) and os.path.isdir(os.path.join(base,".git")):
    subprocess.run(["git","-C",base,"pull","--ff-only"],stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL,check=False)
  else:
    os.makedirs(os.path.dirname(base),exist_ok=True)
    subprocess.run(["git","clone","--depth","1",url,base],stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL,check=False)
  return base

def harvest():
  _ensure(); scon=_connect_state(); sc=scon.cursor()
  n=0
  if os.path.isfile(LINKS_FILE):
    for raw in open(LINKS_FILE,"r",encoding="utf-8",errors="ignore"):
      u=(raw or "").strip()
      if not u or u.startswith("#"): continue
      try:
        if u.endswith(".git") or u.startswith("git@"):
          _git_clone_or_pull(u); n+=1
        else:
          _fetch_url(u); n+=1
      except: pass
  print(json.dumps({"harvested":n}))

def _lang(text:str)->str:
  if re.search(r'[\u0600-\u06FF]', text): return "ar"
  if re.search(r'[A-Za-z]{3,}', text): return "en"
  return "unk"

def _chunks(t:str, max_chars=2000)->List[str]:
  t=re.sub(r"\s+"," ",(t or "").strip())
  if len(t)<=max_chars: return [t] if t else []
  out=[]; 
  while t:
    out.append(t[:max_chars]); t=t[max_chars:]
    if len(out)>=50: break
  return out

def _category(ext:str,text:str)->str:
  code_map={".py":"python",".js":"javascript",".ts":"typescript",".java":"java",".cs":"csharp",".php":"php",".rb":"ruby",".go":"go",".rs":"rust",".cpp":"cpp",".cc":"cpp",".cxx":"cpp",".c":"c",".sql":"sql"}
  if ext in code_map: return f"code:{code_map[ext]}"
  return f"doc:{_lang(text)}"

def ingest():
  _ensure()
  scon=sqlite3.connect(STATE_DB); sc=scon.cursor()
  sc.execute("CREATE TABLE IF NOT EXISTS ingested(path TEXT PRIMARY KEY, sha1 TEXT, mtime INTEGER)")
  scon.commit()
  paths=[]
  for root,_,files in os.walk(SRC_DIR):
    for f in files:
      p=os.path.join(root,f)
      ext=os.path.splitext(p)[1].lower()
      if ext in TEXT_EXT or ext in PDF_EXT: paths.append(p)
  cnt=0
  from .memory_aware import memory
  for p in sorted(paths):
    try:
      st=os.stat(p); data=open(p,"rb").read(); sha=_sha1(data)
      if sc.execute("SELECT 1 FROM ingested WHERE path=? AND sha1=?", (p,sha)).fetchone(): continue
      text,ext=_read(p)
      if not text or len(re.sub(r'\s+','',text))<50:
        sc.execute("INSERT OR REPLACE INTO ingested VALUES(?,?,?)",(p,sha,int(st.st_mtime))); scon.commit()
        _archive_and_delete(p); continue
      cat=_category(ext if ext.startswith(".") else f".{ext}", text)
      for ch in _chunks(text,2000):
        memory.learn(user_input=ch, ai_response="", category=cat, importance=max(MIN_IMPORTANCE,2))
      sc.execute("INSERT OR REPLACE INTO ingested VALUES(?,?,?)",(p,sha,int(st.st_mtime))); scon.commit()
      _archive_and_delete(p); cnt+=1
      if cnt>=BATCH_LIMIT: break
    except: pass
  print(json.dumps({"ingested":cnt,"limit":BATCH_LIMIT}))
  scon.close()

def _archive_and_delete(p:str):
  day=time.strftime("%Y%m%d"); rel=os.path.basename(p)
  dst=os.path.join(RAW_ARCHIVE,day,rel); os.makedirs(os.path.dirname(dst),exist_ok=True)
  try: shutil.move(p,dst)
  except: 
    try: shutil.copy2(p,dst); os.unlink(p)
    except: pass

def clean_raw():
  now=time.time(); ttl=RETENTION_MIN*60; removed=0
  for root,_,files in os.walk(RAW_ARCHIVE):
    for f in files:
      p=os.path.join(root,f)
      try:
        if now-os.path.getmtime(p)>ttl: os.unlink(p); removed+=1
      except: pass
  print(json.dumps({"removed":removed,"older_min":RETENTION_MIN}))

if __name__=="__main__":
  mode=sys.argv[1] if len(sys.argv)>1 else "harvest"
  if mode=="harvest": harvest()
  elif mode=="ingest": ingest()
  elif mode=="clean": clean_raw()
  else: print("modes: harvest|ingest|clean")
