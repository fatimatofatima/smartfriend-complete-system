from .memory import memory_system
from .llm import LLM
def build_context(user_id: str, query: str|None=None, k: int=30)->dict:
    mems=memory_system.get_user_memories(user_id, limit=k)
    raw="\n".join(mems)
    if len(mems)>15:
        sys="لخّص سياق المستخدم بنقاط عربية قصيرة مفيدة دون حشو."
        usr=f"هذه مذكرات المستخدم:\n{raw}\n— انتهى —\nقدّم ملخصاً عملياً."
        gen=LLM().generate(sys, usr, max_tokens=400)
        return {"raw":raw,"summary":gen.get("text",""),"used_provider":gen.get("provider")}
    return {"raw":raw,"summary":raw,"used_provider":"pass"}
