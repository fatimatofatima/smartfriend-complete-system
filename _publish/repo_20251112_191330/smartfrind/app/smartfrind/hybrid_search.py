# -*- coding: utf-8 -*-
import re
from typing import List, Dict
class HybridSearch:
    def __init__(self):
        self.ar_map={"الذكاء الاصطناعي":["AI","artificial intelligence"],"تعلم الآلة":["ML","machine learning"],"المعالجة الطبيعية للغة":["NLP","natural language processing"]}
    def expand_query(self,q:str)->List[str]:
        terms=set()
        ql=q.lower()
        for ar,ens in self.ar_map.items():
            if ar in ql: terms.update(ens)
        terms.update(re.findall(r"[A-Za-z]{2,}", q))
        return [q,*sorted(terms)]
