import os, hashlib
from .memory import add_memory
PROMOTE_MIN_HITS = float(os.getenv("RULE_PROMOTE_MIN_HITS","3"))
PROMOTE_MIN_CONF = float(os.getenv("RULE_PROMOTE_MIN_CONF","0.7"))
def promote_rule(uid:str, text:str, hits:int, conf:float):
    if hits >= PROMOTE_MIN_HITS and conf >= PROMOTE_MIN_CONF:
        key = hashlib.sha1(text.encode("utf-8")).hexdigest()[:10]
        add_memory(uid, "rule", f"[R-{key}] {text}", 2)
