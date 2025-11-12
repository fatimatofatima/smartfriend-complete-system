_store = {}
def put(k,v): _store[k]=v
def get(k): return _store.get(k)
def keys(): return list(_store.keys())
