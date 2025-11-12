#!/usr/bin/env python3
import os, time, hashlib, subprocess
ENVF=os.environ.get("ENVF","/opt/smartfrind/.env")
UNIT="smartfrind-api.service"
def h(path):
    try:
        with open(path,'rb') as f: return hashlib.sha1(f.read()).hexdigest()
    except: return ""
def main():
    last=h(ENVF)
    while True:
        time.sleep(30)
        curr=h(ENVF)
        if curr and curr!=last:
            subprocess.call(["/usr/bin/systemctl","restart",UNIT])
            last=curr
if __name__=="__main__":
    main()
