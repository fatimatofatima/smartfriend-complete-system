import os, re, sqlite3, hashlib, json, math
from bs4 import BeautifulSoup
from pdfminer.high_level import extract_text
import requests, chardet

DB="/var/lib/smartfrind/smart_memory.db"
SRC_LIST="/opt/smartfrind/datasets/sources.txt"

AR_RE = re.compile(r'[\u0600-\u06FF]')
STOP = set("في من على إلى عن أن إن كان كانت يكون تكون هذا هذه ذلك كما وقد او أو ثم التي الذي الذين التي ما لا نعم مع لدى عند بين حيث إلا فقط وغير وغيرها اكثر أقل جدا أيضًا ايضا ليست بدون حتى خلال داخل خارج نحو فوق تحت ضد لدى عبر بعد قبل بسبب حول كيف لماذا متى أين هنا هناك".split())

def ensure_schema():
    con=sqlite3.connect(DB, timeout=10); c=con.cursor()
    c.execute("""CREATE TABLE IF NOT EXISTS ai_memory(
        id INTEGER PRIMARY KEY,
        source TEXT, section TEXT, question TEXT, answer TEXT, category TEXT,
        quality REAL DEFAULT 0.75)""")
    c.execute("""CREATE VIRTUAL TABLE IF NOT EXISTS ai_memory_fts
                 USING fts5(question, answer, content='ai_memory', content_rowid='id')""")
    con.commit(); con.close()

def norm_ar(s: str) -> str:
    s = re.sub(r'\s+', ' ', s).strip()
    s = s.replace("أ","ا").replace("إ","ا").replace("آ","ا").replace("ى","ي").replace("ة","ه")
    return s

def quality_score(text: str) -> float:
    n=len(text)
    if n<80 or n>4000: return 0.4
    ar = 1.0 if AR_RE.search(text) else 0.8
    uniq = len(set(text.split())) / max(1,len(text.split()))
    uniq = min(0.9, max(0.3, uniq))
    penal = 0.0
    for w in ["حقوق","كوكي","تسجيل الدخول","اشترك","تابعنا"]:
        if w in text: penal += 0.1
    return round(min(0.95, 0.55*ar + 0.45*uniq - penal), 3)

def chunk(text, size=900):
    words=text.split(); out=[]; buf=[]
    for w in words:
        buf.append(w)
        if sum(len(x)+1 for x in buf)>=size:
            out.append(' '.join(buf)); buf=[]
    if buf: out.append(' '.join(buf))
    return out

def extract_from_file(path):
    ext=os.path.splitext(path)[1].lower()
    if ext in (".txt",".md"):
        raw=open(path,'rb').read(); enc=chardet.detect(raw)['encoding'] or 'utf-8'
        return raw.decode(enc,errors='ignore')
    if ext==".pdf":
        try: return extract_text(path)
        except Exception: return ""
    return ""

def extract_from_url(url):
    try:
        r=requests.get(url,timeout=20); r.raise_for_status()
        soup=BeautifulSoup(r.text,'lxml')
        for t in soup(['script','style','nav','footer','header','form']): t.extract()
        title=(soup.title.text if soup.title else "").strip()
        body=' '.join(x.get_text(" ", strip=True) for x in soup.find_all(['p','li','h1','h2','h3']))
        return title+"\n"+body
    except Exception:
        return ""

def save_rows(rows):
    con=sqlite3.connect(DB, timeout=10); c=con.cursor()
    for r in rows:
        c.execute("""INSERT INTO ai_memory(source,section,question,answer,category,quality)
                     VALUES(?,?,?,?,?,?)""",
                  (r['source'], r['section'], r['question'], r['answer'], r['category'], r['quality']))
        rid=c.lastrowid
        c.execute("INSERT INTO ai_memory_fts(rowid, question, answer) VALUES(?,?,?)",
                  (rid, r['question'], r['answer']))
    con.commit(); con.close()

def keywords(text, k=6):
    toks=[t for t in re.findall(r'[^\W\d_]+', text.lower()) if t not in STOP and len(t)>2]
    freq={}
    for t in toks: freq[t]=freq.get(t,0)+1
    return ' '.join([w for w,_ in sorted(freq.items(), key=lambda x:-x[1])[:k]])

def ingest():
    ensure_schema()
    if not os.path.exists(SRC_LIST):
        open(SRC_LIST,'w').write("# ضع مسارات ملفات أو روابط سطرًا لكل مصدر\n")
        return {"added":0,"sources":0,"msg":"sources.txt created"}
    rows=[]
    with open(SRC_LIST,'r',encoding='utf-8') as f:
        sources=[l.strip() for l in f if l.strip() and not l.strip().startswith("#")]
    for src in sources:
        text=""
        if src.startswith("http"): text=extract_from_url(src)
        elif os.path.exists(src):  text=extract_from_file(src)
        if not text: continue
        text=norm_ar(text)
        parts=chunk(text,900)
        for i,p in enumerate(parts):
            q = "معلومات: " + keywords(p,6)
            qual = quality_score(p)
            if qual < 0.6: continue
            rows.append({"source":src, "section":f"chunk-{i+1}", "question":q,
                         "answer":p, "category":"ingested", "quality":qual})
    save_rows(rows)
    return {"added":len(rows), "sources":len(sources)}

if __name__=="__main__":
    print(json.dumps(ingest(), ensure_ascii=False))
