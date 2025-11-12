import time, numpy as np
class EphemeralVS:
    def __init__(self, ttl_sec:int=3600): self.ttl=ttl_sec; self._items=[]
    def reset(self): self._items.clear()
    def add(self, doc_id:str, text:str, vec): self._items.append((time.time(),doc_id,text,vec))
    def _gc(self):
        now=time.time(); self._items=[it for it in self._items if now-it[0]<=self.ttl]
    @staticmethod
    def _cos(a,b):
        da=np.linalg.norm(a); db=np.linalg.norm(b)
        if da==0 or db==0: return 0.0
        return float(np.dot(a,b)/(da*db))
    def topk(self, qvec, k:int=5):
        self._gc(); scored=[(self._cos(q, v), d, t) for _,d,t,v in self._items for q in [qvec]]
        scored.sort(reverse=True, key=lambda x: x[0]); return scored[:k]
