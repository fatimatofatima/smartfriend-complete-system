#!/usr/bin/env python3
import requests
import json

class HybridAPIBridge:
    def __init__(self, base_url="http://127.0.0.1:8383"):
        self.base_url = base_url
    
    def think(self, message):
        """استخدام Hybrid API للتفكير"""
        try:
            response = requests.post(
                f"{self.base_url}/think",
                json={"message": message},
                timeout=30
            )
            return response.json()
        except Exception as e:
            return {"error": str(e)}
    
    def get_health(self):
        """فحص صحة النظام"""
        try:
            response = requests.get(f"{self.base_url}/health", timeout=10)
            return response.json()
        except:
            return {"status": "unavailable"}

# مهارة للبوتات للاستفادة من الذاكرة الجديدة
class MemoryEnhancedBot:
    def __init__(self):
        self.api_bridge = HybridAPIBridge()
        self.memory_file = "/opt/smartfriend-suite/cognitive_system/memory/smartfriend_memory.db"
    
    def process_message(self, user_id, message):
        # حفظ في الذاكرة الجديدة
        self.save_to_memory(user_id, message)
        # استخدام Hybrid API للرد
        return self.api_bridge.think(message)
    
    def save_to_memory(self, user_id, message):
        import sqlite3
        conn = sqlite3.connect(self.memory_file)
        cursor = conn.cursor()
        cursor.execute(
            "INSERT INTO memories (memory_type, content, importance) VALUES (?, ?, ?)",
            ("user_interaction", f"user_{user_id}: {message}", 1)
        )
        conn.commit()
        conn.close()
