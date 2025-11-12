#!/usr/bin/env python3
import os, sys, hashlib, csv, time
from datetime import datetime
from concurrent.futures import ProcessPoolExecutor, as_completed

SRC = os.environ.get("SRC_DIRS", "/opt/ffactory;/opt/smartfrind").split(";")
OUT = os.environ.get("INDEX_OUT", "/opt/smartfriend-suite/scripts/index.csv")
WORKERS = int(os.environ.get("WORKERS", "6"))

def list_files(root_dirs):
    """إرجاع جميع ملفات .py و .sh من المجلدات المحددة"""
    files = []
    for root_dir in root_dirs:
        if not os.path.isdir(root_dir):
            print(f"[WARN] Directory not found: {root_dir}")
            continue
        for base, _, filenames in os.walk(root_dir):
            for f in filenames:
                if f.endswith((".py", ".sh")):
                    full_path = os.path.join(base, f)
                    files.append(full_path)
    return files

def stat_one(path):
    """معالجة ملف واحد - حساب الهاش والمعلومات"""
    try:
        with open(path, "rb") as f:
            content = f.read()
        h = hashlib.sha256(content).hexdigest()
        st = os.stat(path)
        mt = datetime.fromtimestamp(st.st_mtime).isoformat(sep=" ")
        return (path, h, st.st_size, mt)
    except Exception as e:
        return (path, f"ERROR:{e}", 0, "")

def main():
    start_time = time.time()
    print(f"[INDEX] Scanning {len(SRC)} directories with {WORKERS} workers...")
    
    # جمع جميع الملفات
    paths = list_files(SRC)
    print(f"[INDEX] Found {len(paths)} files total")
    
    seen = set()
    rows = []
    
    # معالجة متوازية
    with ProcessPoolExecutor(max_workers=WORKERS) as ex:
        futures = {ex.submit(stat_one, p): p for p in paths}
        
        for i, future in enumerate(as_completed(futures)):
            try:
                path, h, sz, mt = future.result()
                if h in seen or h.startswith("ERROR:"):
                    continue
                seen.add(h)
                
                # خريطة وجهة تقريبية
                dst = path
                for src_dir in SRC:
                    dir_name = os.path.basename(src_dir.rstrip('/'))
                    if path.startswith(src_dir):
                        dst = path.replace(src_dir, f"/opt/smartfriend-suite/apps/{dir_name}")
                        break
                
                rows.append((path, dst, h, sz, mt, "ok"))
                
                if (i + 1) % 100 == 0:
                    print(f"[INDEX] Processed {i+1}/{len(paths)} files...")
                    
            except Exception as e:
                print(f"[INDEX] Error processing file: {e}")
                continue
    
    # كتابة النتائج
    os.makedirs(os.path.dirname(OUT), exist_ok=True)
    with open(OUT, "w", newline="", encoding="utf-8") as f:
        writer = csv.writer(f)
        writer.writerow(["source_path", "dest_path", "sha256", "size_bytes", "mtime_iso", "notes"])
        writer.writerows(rows)
    
    elapsed = time.time() - start_time
    print(f"[INDEX] COMPLETE: files={len(rows)} duplicates_removed={len(paths)-len(rows)} time={elapsed:.1f}s written={OUT}")

if __name__ == "__main__":
    main()
