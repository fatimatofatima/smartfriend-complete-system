import os, time, logging
from .memory import memory_system, add_memory
from .llm import LLM
LOG=logging.getLogger("trainer"); logging.basicConfig(level=logging.INFO)
INTERVAL=int(os.getenv("TRAINER_INTERVAL_SECONDS","60"))
def summarize_recent(uid:str,k:int=100)->None:
    mems=memory_system.get_user_memories(uid, limit=k)
    if len(mems)<10: return
    text="\n".join(mems)
    sys="لخّص العناصر التالية بنقاط عملية موجزة بالعربية دون حشو."
    gen=LLM().generate(sys,text,max_tokens=400)
    summ=(gen.get("text") or "").strip()
    if summ:
        add_memory(uid,"summary",summ,importance=2)
        LOG.info("summary added (%d chars)", len(summ))
def main():
    uid=os.getenv("TG_DEFAULT_USER_ID","angel")
    LOG.info("trainer started user=%s interval=%ss", uid, INTERVAL)
    while True:
        try: summarize_recent(uid,100)
        except Exception as e: LOG.exception("trainer error: %s",e)
        time.sleep(INTERVAL)
if __name__=="__main__": main()
