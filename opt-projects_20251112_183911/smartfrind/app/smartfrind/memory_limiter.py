import sqlite3
import os
from datetime import datetime

class MemoryLimiter:
    def __init__(self, db_path: str = "/var/lib/smartfrind/smart_memory.db", max_records: int = 10000):
        self.db_path = db_path
        self.max_records = max_records
    
    def check_and_clean(self):
        """التحقق من الحد الأقصى وتنظيف السجلات الزائدة"""
        conn = sqlite3.connect(self.db_path)
        c = conn.cursor()
        
        # عد السجلات الحالية
        c.execute("SELECT COUNT(*) FROM ai_memory")
        current_count = c.fetchone()[0]
        
        if current_count > self.max_records:
            # احسب عدد السجلات الزائدة
            excess = current_count - self.max_records
            
            # احذف أقدم السجلات
            c.execute("DELETE FROM ai_memory WHERE id IN (SELECT id FROM ai_memory ORDER BY created_at ASC LIMIT ?)", (excess,))
            deleted_count = c.rowcount
            
            conn.commit()
            conn.close()
            
            # سجل الحدث
            self._log_cleanup(deleted_count, current_count)
            return {"cleaned": deleted_count, "reason": "exceeded_max_records"}
        
        conn.close()
        return {"cleaned": 0, "reason": "within_limits"}
    
    def _log_cleanup(self, deleted_count: int, original_count: int):
        """تسجيل عملية التنظيف"""
        log_msg = f"{datetime.now()}: تم حذف {deleted_count} سجل. كان الإجمالي {original_count}، الحد الأقصى {self.max_records}"
        with open("/var/log/smartfrind_cleanup.log", "a") as f:
            f.write(log_msg + "\n")

# استخدام الفورى
limiter = MemoryLimiter(max_records=5000)  # حد أقصى 5000 سجل
