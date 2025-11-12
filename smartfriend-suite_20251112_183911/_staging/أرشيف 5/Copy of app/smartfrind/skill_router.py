import os, yaml, time, subprocess, shlex
POLICY_FILE = os.getenv("POLICY_FILE","/opt/smartfrind/policy.yaml")
class SkillRouter:
    def __init__(self):
        self.default={"allowed_tools":["echo","time_now","ping_localhost"]}
        try:
            with open(POLICY_FILE,"r",encoding="utf-8") as f: self.policy=yaml.safe_load(f)
        except: self.policy=self.default
    def allowed(self, tool:str)->bool:
        return tool in (self.policy.get("allowed_tools") or [])
    def run(self, tool:str, args:dict)->dict:
        if not self.allowed(tool): return {"ok":False,"error":"tool_not_allowed"}
        if tool=="echo": return {"ok":True,"stdout":str(args.get("text","")).strip()}
        if tool=="time_now": return {"ok":True,"ts":time.time()}
        if tool=="ping_localhost":
            count=max(1,min(int(args.get("count",1)),5))
            cmd=f"ping -c {count} 127.0.0.1"
            try:
                out=subprocess.check_output(shlex.split(cmd),stderr=subprocess.STDOUT,timeout=5).decode("utf-8","ignore")
                return {"ok":True,"stdout":out}
            except Exception as e:
                return {"ok":False,"error":str(e)}
        return {"ok":False,"error":"tool_not_implemented"}
router=SkillRouter()
