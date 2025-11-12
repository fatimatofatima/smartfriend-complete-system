#!/usr/bin/env python3
import sys
sys.path.append('/opt/smartfriend-suite/cognitive_system')
from consciousness.self_awareness import SmartFriendConsciousness

class ConsciousBot:
    def __init__(self):
        self.consciousness = SmartFriendConsciousness()
    
    def get_system_status(self):
        return self.consciousness.scan_environment()
    
    def reflect_on_interaction(self, user_message):
        # حفظ التفاعل في الذاكرة
        conn = sqlite3.connect(self.consciousness.memory_db)
        cursor = conn.cursor()
        cursor.execute(
            "INSERT INTO memories (memory_type, content, importance) VALUES (?, ?, ?)",
            ("user_interaction", user_message, 1)
        )
        conn.commit()
        conn.close()
        return "✅ تم حفظ التفاعل في الذاكرة"
