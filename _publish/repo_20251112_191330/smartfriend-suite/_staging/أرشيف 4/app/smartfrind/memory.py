import os, sqlite3, time, hashlib
from typing import List, Optional

DB_PATH = os.getenv("MEMORY_DB", "/opt/smartfrind/data/memory.sqlite")
os.makedirs(os.path.dirname(DB_PATH), exist_ok=True)

def _conn():
    return sqlite3.connect(DB_PATH)

def _col_exists(c, name:str)->bool:
    cur = c.execute("PRAGMA table_info(user_memories);")
    return any(row[1] == name for row in cur.fetchall())

def init_memory():
    with _conn() as c:
        # الجدول الأساسي (لو مش موجود)
        c.execute("""
        CREATE TABLE IF NOT EXISTS user_memories(
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            user_id TEXT NOT NULL,
            memory_type TEXT NOT NULL,
            content TEXT NOT NULL,
            timestamp INTEGER NOT NULL,
            importance INTEGER DEFAULT 1
        )""")
        # تأكد من الأعمدة التي يتوقعها النظام المتقدم
        if not _col_exists(c, "access_count"):
            c.execute("ALTER TABLE user_memories ADD COLUMN access_count INTEGER DEFAULT 0;")
        if not _col_exists(c, "last_accessed"):
            c.execute("ALTER TABLE user_memories ADD COLUMN last_accessed INTEGER DEFAULT 0;")
        if not _col_exists(c, "tags"):
            c.execute("ALTER TABLE user_memories ADD COLUMN tags TEXT;")
        if not _col_exists(c, "embedding_hash"):
            c.execute("ALTER TABLE user_memories ADD COLUMN embedding_hash TEXT;")

        # الفهارس (بدون افتراضات خطِرة)
        c.execute("CREATE INDEX IF NOT EXISTS idx_user_memories_composite ON user_memories(user_id, memory_type, timestamp);")
        c.execute("CREATE INDEX IF NOT EXISTS idx_memory_importance ON user_memories(importance, last_accessed);")
        c.execute("CREATE INDEX IF NOT EXISTS idx_memory_access ON user_memories(access_count);")
        c.commit()

def add_memory(user_id: str, memory_type: str, content: str, importance: int = 1) -> bool:
    try:
        now = int(time.time())
        h = hashlib.md5(content.encode()).hexdigest()[:16]
        with _conn() as c:
            c.execute(
                "INSERT INTO user_memories(user_id,memory_type,content,timestamp,importance,access_count,last_accessed,tags,embedding_hash) VALUES(?,?,?,?,?,?,?,?,?)",
                (user_id, memory_type, content, now, importance, 0, now, "", h)
            )
            c.commit()
        return True
    except Exception as e:
        print(f"❌ add_memory: {e}")
        return False

def get_user_memories(user_id: str, memory_type: Optional[str] = None, limit: int = 20) -> List[str]:
    try:
        with _conn() as c:
            if memory_type:
                cur = c.execute(
                    "SELECT content FROM user_memories WHERE user_id=? AND memory_type=? ORDER BY importance DESC, timestamp DESC LIMIT ?",
                    (user_id, memory_type, limit)
                )
            else:
                cur = c.execute(
                    "SELECT content FROM user_memories WHERE user_id=? ORDER BY importance DESC, timestamp DESC LIMIT ?",
                    (user_id, limit)
                )
            rows = [r[0] for r in cur.fetchall()]
            # حدّث آخر وصول لرفع جودة السياق
            c.execute("UPDATE user_memories SET access_count = access_count + 1, last_accessed = ? WHERE user_id = ?",
                      (int(time.time()), user_id))
            c.commit()
            return rows
    except Exception as e:
        print(f"❌ get_user_memories: {e}")
        return []

def get_user_context(user_id: str) -> str:
    notes = get_user_memories(user_id, "note", 10)
    chat  = get_user_memories(user_id, "chat", 5)
    parts = []
    if notes:
        parts.append("📝 ملاحظات المستخدم:")
        parts.extend([f"- {n}" for n in notes[:10]])
    if chat:
        parts.append("💬 محادثة سابقة:")
        parts.extend(chat[-3:])
    return "\n".join(parts) if parts else "لا توجد معلومات سابقة."

# تهيئة عند الاستيراد
init_memory()
