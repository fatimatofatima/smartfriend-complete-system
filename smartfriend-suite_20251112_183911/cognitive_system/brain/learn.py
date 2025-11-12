#!/usr/bin/env python3
# -*- coding: utf-8 -*-
import sqlite3, time, json, uuid
from pathlib import Path
from quality_filter import Item, quality_score, accept, dedup_text, mmr_diverse

HOME = "/opt/smartfriend-suite/cognitive_system"
DB = f"{HOME}/memory/smartfriend_memory.db"

def ensure_schema():
    con = sqlite3.connect(DB)
    cur = con.cursor()
    cur.execute("""CREATE TABLE IF NOT EXISTS learning_queue(
        id TEXT PRIMARY KEY, kind TEXT, payload TEXT, conf REAL, ts REAL, trust REAL, q REAL, promoted INTEGER DEFAULT 0
    )""")
    cur.execute("""CREATE TABLE IF NOT EXISTS promoted_items(
        id TEXT PRIMARY KEY, kind TEXT, payload TEXT, q REAL, ts REAL
    )""")
    con.commit()
    con.close()

def add_to_queue(kind: str, payload: dict, conf: float, trust: float = 0.5):
    """إضافة عنصر جديد إلى طابور التعلم"""
    con = sqlite3.connect(DB)
    cur = con.cursor()
    item_id = str(uuid.uuid4())
    
    cur.execute(
        "INSERT INTO learning_queue (id, kind, payload, conf, ts, trust) VALUES (?, ?, ?, ?, ?, ?)",
        (item_id, kind, json.dumps(payload), conf, time.time(), trust)
    )
    con.commit()
    con.close()
    return item_id

def promote():
    """ترقية العناصر عالية الجودة"""
    con = sqlite3.connect(DB)
    cur = con.cursor()
    
    # جلب العناصر غير المروجة
    rows = list(cur.execute("SELECT id, kind, payload, conf, ts, trust FROM learning_queue WHERE promoted=0"))
    items = [
        Item(
            id=r[0], 
            text=(json.loads(r[2]).get("text") if r[2] else None),
            conf=r[3] or 0.0, 
            ts=r[4] or time.time(), 
            trust=r[5] or 0.5, 
            meta={"kind": r[1], "raw": r[2]}
        ) for r in rows
    ]
    
    # حساب الجودة وتحديثها
    for it in items:
        q = quality_score(it)
        cur.execute("UPDATE learning_queue SET q=? WHERE id=?", (q, it.id))
    con.commit()

    # فلترة + إزالة تكرار + تنويع
    accepted = [it for it in items if accept(it, 0.75)]
    uniq = dedup_text(accepted, 0.90)
    top = mmr_diverse(uniq, k=20, lambda_div=0.7)

    # ترقية العناصر المختارة
    promoted_count = 0
    for it in top:
        try:
            cur.execute(
                "INSERT OR IGNORE INTO promoted_items(id, kind, payload, q, ts) VALUES(?, ?, ?, ?, ?)",
                (it.id, it.meta["kind"], it.meta["raw"], quality_score(it), it.ts)
            )
            cur.execute("UPDATE learning_queue SET promoted=1 WHERE id=?", (it.id,))
            promoted_count += 1
        except Exception as e:
            print(f"⚠️ خطأ في ترقية العنصر {it.id}: {e}")
    
    con.commit()
    con.close()
    
    print(f"✅ تم ترقية {promoted_count} عنصر من أصل {len(items)}")
    return promoted_count

def get_stats():
    """إحصائيات النظام"""
    con = sqlite3.connect(DB)
    cur = con.cursor()
    
    queue_count = cur.execute("SELECT COUNT(*) FROM learning_queue").fetchone()[0]
    promoted_count = cur.execute("SELECT COUNT(*) FROM promoted_items").fetchone()[0]
    pending_count = cur.execute("SELECT COUNT(*) FROM learning_queue WHERE promoted=0").fetchone()[0]
    
    con.close()
    
    return {
        "queue_total": queue_count,
        "promoted_total": promoted_count,
        "pending_promotion": pending_count
    }

if __name__ == "__main__":
    Path(f"{HOME}/logs").mkdir(parents=True, exist_ok=True)
    ensure_schema()
    
    stats_before = get_stats()
    print(f"📊 قبل المعالجة: {stats_before}")
    
    promoted = promote()
    
    stats_after = get_stats()
    print(f"📊 بعد المعالجة: {stats_after}")
    print(f"🚀 تم ترقية {promoted} عنصر")
