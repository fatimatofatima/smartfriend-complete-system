import re
BLOCK=[r'\bimport\s+os\b',r'\bimport\s+subprocess\b',r'__import__',r'\beval\s*\(',r'\bexec\s*\(']
def ultra_safe_execute(txt:str):
    for p in BLOCK:
        if re.search(p, txt): return {"success":False,"output":"blocked"}
    try:
        env={'__builtins__':{},'math':__import__('math')}
        lines=[]
        env['print']=lambda *a: lines.append(" ".join(map(str,a)))
        exec(txt, env)
        return {"success":True,"output":"\n".join(lines)}
    except Exception as e:
        return {"success":False,"output":f"error: {e}"}
