#!/usr/bin/env python3
import os, json, socket, sqlite3, time, psutil, subprocess, re
from pathlib import Path

HOME = "/opt/smartfriend-suite/cognitive_system"
DB = f"{HOME}/memory/smartfriend_memory.db"

def open_tcp_ports():
    try:
        out = subprocess.check_output(["ss", "-tln"], text=True)
        return sorted({int(m.group(1)) for m in re.finditer(r":(\d+)\s", out)})
    except Exception:
        return []

def providers():
    def _has(m):
        try: 
            __import__(m)
            return "available"
        except Exception: 
            return "missing"
    
    return {
        "cv2": _has("cv2"),
        "pytesseract": _has("pytesseract"), 
        "ultralytics": _has("ultralytics"),
        "fastapi": _has("fastapi"),
        "psutil": _has("psutil")
    }

def memory_counts():
    try:
        con = sqlite3.connect(DB)
        c = con.cursor()
        c.execute("SELECT COUNT(*) FROM memories")
        n = c.fetchone()[0]
        con.close()
        return int(n)
    except Exception:
        return 0

def scan_environment():
    return {
        "host": socket.gethostname(),
        "cpu_percent": psutil.cpu_percent(interval=0.2),
        "ram_percent": psutil.virtual_memory().percent,
        "open_ports": open_tcp_ports(),
        "providers": providers(),
        "mem_entries": memory_counts(),
        "ts": int(time.time())
    }

if __name__ == "__main__":
    env = scan_environment()
    print(json.dumps(env, ensure_ascii=False, indent=2))
