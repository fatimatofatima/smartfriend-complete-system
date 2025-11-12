import os, re, sys, pathlib
APP_DIR = os.environ.get("APP_DIR", "/opt/smartfrind/app/smartfrind")
p = os.path.join(APP_DIR, "api.py")
if not os.path.isfile(p):
    print(f"skip: {p} not found"); sys.exit(0)
src = pathlib.Path(p).read_text(encoding="utf-8")
# لو /v2 موجودة بالفعل نتوقف
if re.search(r'include_router\([^)]*aware_router[^)]*\s*,\s*prefix\s*=\s*["\']/v2', src):
    print("skip: v2 routes already present"); sys.exit(0)

# إدراج الاستيراد إن لم يوجد
if "aware_routes" not in src:
    import_block = (
        "\ntry:\n"
        "    from .aware_routes import router as aware_router\n"
        "except Exception as _e:\n"
        "    aware_router = None  # fallback\n"
    )
    m = re.search(r"^(from\s+\S+\s+import\s+\S+|import\s+\S+).*$", src, re.M)
    src = (src[:m.end()] + import_block + src[m.end():]) if m else (import_block + src)

# إدراج include بعد سطر app = FastAPI(...)
app_pat = re.compile(r"^\s*app\s*=\s*FastAPI\s*\(.*?\)\s*$", re.M)
m = app_pat.search(src) or re.search(r"^\s*app\s*=\s*[\w\.]+\s*\(.*?\)\s*$", src, re.M)
include_snippet = (
    '\n# === aware v2 routes ===\n'
    'if "aware_router" in globals() and aware_router:\n'
    '    try:\n'
    '        app.include_router(aware_router, prefix="/v2")\n'
    '    except Exception:\n'
    '        pass\n'
)
src = (src[:m.end()] + include_snippet + src[m.end():]) if m else (src + include_snippet)
pathlib.Path(p).write_text(src, encoding="utf-8")
print("patched")
