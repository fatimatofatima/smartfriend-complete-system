#!/usr/bin/env python3
import time, json, sqlite3
from pathlib import Path
from datetime import datetime
import psutil

class SelfMonitor:
    def __init__(self, home="/opt/smartfriend-suite/cognitive_system"):
        self.home = home
        self.stats_file = f"{self.home}/logs/self_stats.json"
        Path(f"{self.home}/logs").mkdir(parents=True, exist_ok=True)

    def count_memory_entries(self):
        try:
            con = sqlite3.connect(f"{self.home}/memory/smartfriend_memory.db")
            cur = con.cursor(); cur.execute("SELECT COUNT(*) FROM memories")
            n = cur.fetchone()[0]; con.close()
            return n
        except Exception:
            return 0

    def collect_stats(self):
        return {
            "timestamp": datetime.now().isoformat(),
            "memory_usage": psutil.virtual_memory().percent,
            "cpu_usage": psutil.cpu_percent(interval=0.5),
            "disk_usage": psutil.disk_usage('/').percent,
            "ai_system": {
                "memory_entries": self.count_memory_entries(),
                "active_services": 3,  # Hybrid + 2 bots
                "total_databases": len(list(Path("/opt").glob("**/*.db")))
            }
        }

    def save_stats(self, stats):
        with open(self.stats_file, "w", encoding="utf-8") as f:
            json.dump(stats, f, ensure_ascii=False, indent=2)

    def loop(self, interval=300):
        while True:
            stats = self.collect_stats()
            self.save_stats(stats)
            print(f"📊 مراقبة: {stats['memory_usage']}% ذاكرة, {stats['ai_system']['memory_entries']} ذكريات")
            time.sleep(interval)

if __name__ == "__main__":
    SelfMonitor().loop()
