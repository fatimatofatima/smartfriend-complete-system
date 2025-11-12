#!/usr/bin/env python3
# -*- coding: utf-8 -*-

"""
Smart Friend - Health Check
يفحص حالة النظام والذاكرة وقاعدة البيانات
"""

import os
import sqlite3
import json
from datetime import datetime

# لو اسمك مختلف غيّره هنا
DB_NAMES = [
    "smart_friend_v2.db",
    "smart_friend_semantic.db",
    "smart_friend_memory.db",
]

MAX_DB_SIZE_GB = 25
CLEANUP_THRESHOLD_GB = 20

def find_existing_db():
    for name in DB_NAMES:
        if os.path.exists(name):
            return name
    return None

def get_db_size(db_path):
    size_bytes = os.path.getsize(db_path)
    size_mb = size_bytes / (1024 * 1024)
    size_gb = size_bytes / (1024 ** 3)
    return size_bytes, round(size_mb, 2), round(size_gb, 3)

def fetch_one(conn, q, params=()):
    cur = conn.cursor()
    try:
        cur.execute(q, params)
        row = cur.fetchone()
        return row[0] if row else 0
    except sqlite3.Error:
        return 0

def table_exists(conn, name):
    cur = conn.cursor()
    cur.execute("SELECT name FROM sqlite_master WHERE type='table' AND name=?;", (name,))
    return cur.fetchone() is not None

def get_last_interactions(conn, limit=10):
    if not table_exists(conn, "recent_interactions"):
        return []
    cur = conn.cursor()
    cur.execute("""
        SELECT user_id, user_input, ai_response, intent_type, timestamp
        FROM recent_interactions
        ORDER BY timestamp DESC
        LIMIT ?;
    """, (limit,))
    rows = cur.fetchall()
    interactions = []
    for r in rows:
        interactions.append({
            "user_id": r[0],
            "input": r[1],
            "response": r[2],
            "intent": r[3],
            "time": r[4],
        })
    return interactions

def get_top_personal(conn, limit=5):
    if not table_exists(conn, "user_long_term_memory"):
        return []
    cur = conn.cursor()
    cur.execute("""
        SELECT user_id, summary, category, importance, personal_level, created_at
        FROM user_long_term_memory
        WHERE is_active = 1
        ORDER BY importance DESC, personal_level DESC, created_at DESC
        LIMIT ?;
    """, (limit,))
    rows = cur.fetchall()
    out = []
    for r in rows:
        out.append({
            "user_id": r[0],
            "summary": r[1],
            "category": r[2],
            "importance": r[3],
            "personal_level": r[4],
            "created_at": r[5],
        })
    return out

def get_old_low_importance(conn, days=30, limit=10):
    """نشوف لو فيه بيانات قديمة وقليلة الأهمية → إشارة إن التنظيف هيشتغل"""
    if not table_exists(conn, "knowledge_base"):
        return []
    cur = conn.cursor()
    cur.execute(f"""
        SELECT id, category, importance_score, date_learned
        FROM knowledge_base
        WHERE importance_score < 0.35
          AND date_learned < datetime('now', '-{days} day')
        ORDER BY date_learned ASC
        LIMIT ?;
    """, (limit,))
    rows = cur.fetchall()
    out = []
    for r in rows:
        out.append({
            "id": r[0],
            "category": r[1],
            "importance": r[2],
            "date_learned": r[3],
        })
    return out

def main():
    db = find_existing_db()
    if not db:
        print("❌ لم يتم العثور على أي قاعدة بيانات من الأسماء المعروفة.")
        print("➡️ شغّل سكربت smart_friend_v2.py مرة أولى عشان ينشئها.")
        return

    print(f"🗂️  جاري فحص: {db}")
    size_bytes, size_mb, size_gb = get_db_size(db)
    print(f"📦 حجم القاعدة: {size_mb} MB ({size_gb} GB)")

    conn = sqlite3.connect(db)

    # هل الجداول الأساسية موجودة؟
    tables_status = {
        "knowledge_base": table_exists(conn, "knowledge_base"),
        "user_long_term_memory": table_exists(conn, "user_long_term_memory"),
        "recent_interactions": table_exists(conn, "recent_interactions"),
        "usage_stats": table_exists(conn, "usage_stats"),
    }

    total_knowledge = fetch_one(conn, "SELECT COUNT(*) FROM knowledge_base") if tables_status["knowledge_base"] else 0
    total_personal = fetch_one(conn, "SELECT COUNT(*) FROM user_long_term_memory") if tables_status["user_long_term_memory"] else 0
    total_recent = fetch_one(conn, "SELECT COUNT(*) FROM recent_interactions") if tables_status["recent_interactions"] else 0

    # معرفة حسب الفئة
    knowledge_per_cat = {}
    if tables_status["knowledge_base"]:
        cur = conn.cursor()
        cur.execute("""
            SELECT category, COUNT(*)
            FROM knowledge_base
            GROUP BY category
            ORDER BY COUNT(*) DESC;
        """)
        for cat, cnt in cur.fetchall():
            knowledge_per_cat[cat] = cnt

    # تفاعلات أخيرة
    last_interactions = get_last_interactions(conn, limit=10)

    # ذكريات شخصية قوية
    top_personal = get_top_personal(conn, limit=5)

    # بيانات قديمة وضعيفة → مؤشر تنظيف
    stale_low = get_old_low_importance(conn, days=30, limit=10)

    conn.close()

    # نحكم على حالة القاعدة
    if size_gb >= MAX_DB_SIZE_GB:
        db_status = "FULL"
    elif size_gb >= CLEANUP_THRESHOLD_GB:
        db_status = "NEAR_LIMIT"
    else:
        db_status = "OK"

    report = {
        "checked_at": datetime.utcnow().isoformat() + "Z",
        "db_path": db,
        "db_size_mb": size_mb,
        "db_size_gb": size_gb,
        "db_status": db_status,
        "tables": tables_status,
        "counts": {
            "knowledge_base": total_knowledge,
            "user_long_term_memory": total_personal,
            "recent_interactions": total_recent,
        },
        "knowledge_by_category": knowledge_per_cat,
        "last_interactions": last_interactions,
        "top_personal_memories": top_personal,
        "stale_low_importance_entries": stale_low,
        "cleanup_rules": {
            "max_db_size_gb": MAX_DB_SIZE_GB,
            "cleanup_threshold_gb": CLEANUP_THRESHOLD_GB,
            "note": "لو القاعدة عدّت CLEANUP_THRESHOLD_GB شغّل دالة التنظيف في السكربت الرئيسي.",
        },
    }

    print("\n===== تقرير فحص النظام =====")
    print(json.dumps(report, ensure_ascii=False, indent=2))

    # تنبيه صغير
    if stale_low:
        print("\n⚠️ ملاحظة:")
        print("فيه بيانات قديمة وضعيفة الأهمية، التنظيف التلقائي في السكربت الرئيسي هيشيلها.")
    if not last_interactions:
        print("\nℹ️ ملاحظة:")
        print("مافيش تفاعلات حديثة. جرّب تبعتلُه رسائل عشان نتأكد إن التخزين اللحظي شغال.")

if __name__ == "__main__":
    main()
