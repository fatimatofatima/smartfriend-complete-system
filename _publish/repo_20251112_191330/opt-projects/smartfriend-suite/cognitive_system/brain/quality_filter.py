#!/usr/bin/env python3
# -*- coding: utf-8 -*-
from __future__ import annotations
from dataclasses import dataclass
from typing import List, Optional, Iterable, Tuple
import time, difflib, math, hashlib
from PIL import Image
import imagehash

@dataclass
class Item:
    id: str
    text: Optional[str] = None
    conf: float = 0.0
    ts: Optional[float] = None
    trust: float = 0.5
    meta: dict = None

    def __post_init__(self):
        if self.meta is None:
            self.meta = {}

def _freshness(ts: Optional[float]) -> float:
    if not ts: return 0.5
    days = max((time.time() - ts) / 86400.0, 0.0)
    return 1.0 / (1.0 + math.log1p(days))

def quality_score(item: Item) -> float:
    return 0.6*item.conf + 0.2*_freshness(item.ts) + 0.2*item.trust

def accept(item: Item, thr: float = 0.70) -> bool:
    return quality_score(item) >= thr

def text_sim(a: str, b: str) -> float:
    return difflib.SequenceMatcher(None, a or "", b or "").ratio()

def dedup_text(items: List[Item], sim_thr: float = 0.9) -> List[Item]:
    kept: List[Item] = []
    for it in items:
        if not any((it.text and k.text and text_sim(it.text, k.text) >= sim_thr) for k in kept):
            kept.append(it)
    return kept

def img_phash(path: str) -> str:
    try:
        return str(imagehash.phash(Image.open(path)))
    except Exception:
        return ""

def dedup_images(paths: List[str], ham_thr: int = 4) -> List[str]:
    hashes: List[Tuple[str, imagehash.ImageHash]] = []
    out: List[str] = []
    for p in paths:
        try:
            h = imagehash.phash(Image.open(p))
            if all((h - hh) > ham_thr for _, hh in hashes):
                hashes.append((p, h))
                out.append(p)
        except Exception:
            continue
    return out

def mmr_diverse(items: List[Item], k: int = 5, lambda_div: float = 0.7) -> List[Item]:
    if not items:
        return []
    
    cand = sorted(items, key=quality_score, reverse=True)
    sel: List[Item] = []
    
    while cand and len(sel) < k:
        best, best_val = None, -1.0
        for c in cand:
            rel = quality_score(c)
            div = 0.0 if not sel else max(text_sim(c.text or "", s.text or "") for s in sel)
            val = lambda_div*rel - (1-lambda_div)*div
            if val > best_val:
                best, best_val = c, val
        if best:
            sel.append(best)
            cand = [x for x in cand if x is not best]
    
    return sel

if __name__ == "__main__":
    # اختبار النظام
    test_items = [
        Item(id="1", text="مرحبا بالعالم", conf=0.8, ts=time.time(), trust=0.9),
        Item(id="2", text="مرحبا بالعالم", conf=0.7, ts=time.time(), trust=0.8),
        Item(id="3", text="كيف حالك اليوم", conf=0.9, ts=time.time(), trust=0.7),
    ]
    
    print("🔍 اختبار نظام الفلترة:")
    for item in test_items:
        score = quality_score(item)
        accepted = accept(item)
        print(f"📊 العنصر {item.id}: جودة {score:.3f} - مقبول: {accepted}")
    
    unique = dedup_text(test_items)
    print(f"📝 بعد إزالة التكرار: {len(unique)} عنصر")
    
    diverse = mmr_diverse(test_items, k=2)
    print(f"🎯 التنويع: {len(diverse)} عنصر متنوع")
