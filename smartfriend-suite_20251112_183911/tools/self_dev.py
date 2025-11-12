#!/usr/bin/env python3
import os, json, subprocess, sqlite3, time, shutil
from typing import Optional

DB = "/opt/smartfriend-suite/cognitive_system/memory/smartfriend_memory.db"
STAGING = "/opt/smartfriend-suite/staging_skills"
PROD = "/opt/smartfriend-suite/skills"
VENV_BIN = "/opt/smartfriend-suite/venv/bin"

def run(cmd: list[str], cwd: Optional[str] = None):
    p = subprocess.Popen(cmd, cwd=cwd, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
    out, err = p.communicate()
    return p.returncode, out.strip(), err.strip()

def evaluate_skill(skill_path: str):
    results = {}
    
    # فحص Ruff من الـ venv
    rc, out, err = run([f"{VENV_BIN}/ruff", "check", skill_path])
    results["ruff"] = {"passed": rc == 0, "output": out or err}
    
    # فحص MyPy من الـ venv
    rc, out, err = run([f"{VENV_BIN}/mypy", skill_path])
    results["mypy"] = {"passed": rc == 0, "output": out or err}
    
    # فحص التوثيق
    with open(skill_path, 'r') as f:
        content = f.read()
        results["docs"] = "__doc__" in content or '"""' in content
    
    # حساب النتيجة
    score = sum([
        0.4 if results["ruff"]["passed"] else 0,
        0.4 if results["mypy"]["passed"] else 0, 
        0.2 if results["docs"] else 0
    ])
    
    return score >= 0.8, results, score

def main():
    os.makedirs(PROD, exist_ok=True)
    
    promoted = 0
    total = 0
    
    for skill_file in os.listdir(STAGING):
        if not skill_file.endswith('.py'):
            continue
            
        skill_path = os.path.join(STAGING, skill_file)
        passed, results, score = evaluate_skill(skill_path)
        total += 1
        
        if passed:
            shutil.copy2(skill_path, os.path.join(PROD, skill_file))
            promoted += 1
            print(f"✓ تم ترقية {skill_file} (نتيجة: {score:.2f})")
        else:
            print(f"✗ تم رفض {skill_file} (نتيجة: {score:.2f})")
            if results["ruff"]["output"]:
                print(f"  Ruff: {results['ruff']['output'][:100]}...")
            if results["mypy"]["output"]:
                print(f"  MyPy: {results['mypy']['output'][:100]}...")
    
    # تسجيل التقرير
    con = sqlite3.connect(DB)
    cur = con.cursor()
    cur.execute(
        "INSERT INTO engineering_reports(ts, subject, status, score, details) VALUES(?,?,?,?,?)",
        (time.time(), "Self Development Cycle", "completed", promoted, json.dumps({"promoted": promoted, "total": total}))
    )
    con.commit()
    con.close()
    
    print(f"النتيجة: {promoted}/{total} مهارات تمت ترقيتها")

if __name__ == "__main__":
    main()
