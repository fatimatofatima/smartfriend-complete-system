from collections import deque
class ShortMemory:
    def __init__(self, maxlen:int=8):
        self.buf = {}
        self.maxlen = maxlen
    def add(self, uid:str, role:str, text:str):
        dq = self.buf.setdefault(uid, deque(maxlen=self.maxlen))
        dq.append((role,text))
    def recent(self, uid:str):
        return list(self.buf.get(uid, []))
