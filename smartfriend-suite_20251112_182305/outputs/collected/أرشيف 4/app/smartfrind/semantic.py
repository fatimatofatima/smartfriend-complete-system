import re, math, json, hashlib
from typing import List, Dict, Any

_AR_STOP = set(["في","على","من","إلى","عن","ما","ماذا","لماذا","كيف","هذا","هذه","ذلك","ثم","او","أو","و","يا","هو","هي","هم","أنا","انت","انتِ","مع","كان","كانت"])
_EN_STOP = set(["the","a","an","and","or","to","of","for","in","on","at","is","are","am","be","as","by","with","it","this","that","these","those","you","i"])

def _tokens(text:str)->List[str]:
    t = re.sub(r"[^\w@:/.-]+"," ",text.lower()).strip()
    toks = [x for x in t.split() if x not in _AR_STOP and x not in _EN_STOP and len(x)>1]
    return toks

def _hashing_vec(toks:List[str], dim:int=256)->List[float]:
    vec = [0.0]*dim
    for tok in toks:
        h = int.from_bytes(hashlib.sha1(tok.encode("utf-8")).digest()[:4], "big")
        i = h % dim
        vec[i] += 1.0
    # L2 normalize
    norm = math.sqrt(sum(v*v for v in vec)) or 1.0
    return [v/norm for v in vec]

def embed_text(text:str, dim:int=256)->List[float]:
    return _hashing_vec(_tokens(text), dim=dim)

def cosine(a:List[float], b:List[float])->float:
    s = sum(x*y for x,y in zip(a,b))
    # vectors already normalized, so s is cosine
    return float(s)

def dumps(vec:List[float])->str:
    return json.dumps([round(v,6) for v in vec])

def loads(s:str)->List[float]:
    return list(map(float, json.loads(s)))
