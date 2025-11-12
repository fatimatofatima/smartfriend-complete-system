from fastapi import FastAPI, Query
from typing import List

app = FastAPI(title="SmartFriend Filter API", version="1.0")

@app.get("/filter")
def filter_results(q: str = "", must: List[str] = Query(default=[]), exclude: List[str] = Query(default=[])):
    # TODO: ربطه بنتائج البحث الهجين لتصفية القوائم
    return {"query": q, "must": must, "exclude": exclude, "results": []}
