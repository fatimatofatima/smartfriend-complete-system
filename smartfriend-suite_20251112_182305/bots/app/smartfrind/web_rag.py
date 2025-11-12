import requests
from typing import Dict
try:
    from bs4 import BeautifulSoup
    BS4_OK=True
except Exception:
    BS4_OK=False
from .db import connect
def fetch_page_plain(url:str)->Dict[str,str]:
    con=connect()
    try:
        row=con.execute("SELECT title,content FROM web_cache WHERE url=?",(url,)).fetchone()
        if row: return {"title":row["title"] or url[:80], "content":row["content"] or ""}
    except: pass
    try:
        r=requests.get(url, timeout=15, headers={"User-Agent":"Mozilla/5.0"})
        if r.status_code!=200: return {"title":"","content":""}
        soup=BeautifulSoup(r.text,"html.parser") if BS4_OK else None
        title=(soup.title.text.strip() if (soup and soup.title) else url[:80])
        text="\n".join([p.get_text(' ', strip=True) for p in soup.find_all("p")][:20]) if soup else r.text[:5000]
        try:
            con.execute("INSERT OR REPLACE INTO web_cache(url,title,content) VALUES(?,?,?)",(url,title,text)); con.commit()
        except: pass
        return {"title":title,"content":text}
    except Exception:
        return {"title":"","content":""}
    finally:
        con.close()
