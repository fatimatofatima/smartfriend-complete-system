import subprocess, resource, time, sys
def _preexec(max_mem_mb:int):
    def inner():
        resource.setrlimit(resource.RLIMIT_AS, (max_mem_mb*1024*1024, max_mem_mb*1024*1024))
        resource.setrlimit(resource.RLIMIT_NOFILE, (64,64))
    return inner
def run_code(code:str, timeout:float=10.0, max_mem_mb:int=256):
    start = time.time()
    try:
        p = subprocess.Popen(
            [sys.executable, "-I", "-"],
            stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
            text=True, preexec_fn=_preexec(max_mem_mb)
        )
        out, err = p.communicate(code, timeout=timeout)
        rc = p.returncode
    except subprocess.TimeoutExpired:
        p.kill(); out, err, rc = "", "TimeoutExpired", 124
    except Exception as e:
        out, err, rc = "", str(e), 1
    dur = time.time() - start
    return {"stdout": out, "stderr": err, "returncode": rc, "duration": round(dur,3)}
