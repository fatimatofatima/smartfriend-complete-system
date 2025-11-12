import ast, operator as op
from typing import Tuple, Dict

# نوايا وأمان مبسط
def analyze_intent(text:str)->Dict[str,str]:
    t = text.strip().lower()
    if t.startswith("calc:"): return {"intent":"code_execution","risk":"low"}
    if t.startswith("exec:") or "import os" in t or "subprocess" in t:
        return {"intent":"code_execution","risk":"high"}
    if t.startswith("ingest:"): return {"intent":"data_ingestion","risk":"low"}
    return {"intent":"query","risk":"low"}

def check_authorization(user_id:str, intent:str, risk:str)->Tuple[bool,str]:
    if intent=="code_execution" and risk=="high":
        return False, "رفض تنفيذ أوامر خطرة"
    return True, "مسموح"

# تنفيذ آمن للغاية: عمليات حسابية فقط بعد 'calc:'
# يدعم + - * / ** () و الأعداد
_ops = {ast.Add: op.add, ast.Sub: op.sub, ast.Mult: op.mul, ast.Div: op.truediv, ast.Pow: op.pow, ast.USub: op.neg}
def _eval(node):
    if isinstance(node, ast.Num): return node.n
    if isinstance(node, ast.BinOp): return _ops[type(node.op)](_eval(node.left), _eval(node.right))
    if isinstance(node, ast.UnaryOp): return _ops[type(node.op)](_eval(node.operand))
    raise ValueError("رمز غير مسموح")

def exec_code_isolated(command:str)->Dict[str,object]:
    if not command.lower().startswith("calc:"):
        return {"ok": False, "reason": "استخدم الصيغة الآمنة: calc: 2*(3+5)"}
    expr = command.split(":",1)[1].strip()
    try:
        node = ast.parse(expr, mode='eval').body
        val = _eval(node)
        return {"ok": True, "result": val}
    except Exception as e:
        return {"ok": False, "reason": str(e)}
