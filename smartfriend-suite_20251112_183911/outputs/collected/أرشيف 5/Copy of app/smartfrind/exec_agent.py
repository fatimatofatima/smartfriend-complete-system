from .db import connect
AUTHORIZED_USERS = {"root_user_001","admin_user_002"}
def analyze_command(user_id:str, command:str):
    cl=command.lower()
    if any(w in cl for w in ["نفذ","شغّل","execute","كود"]):
        return {"intent":"CODE_EXECUTION","risk":"HIGH","decision":"يتطلب تفويضًا","requires_authorization":True,"reasoning":"تنفيذ كود مخاطرة عالية"}
    if any(w in cl for w in ["تنظيف","مسح","clean"]):
        return {"intent":"SYSTEM_CLEANUP","risk":"MEDIUM","decision":"مسموح مع تأكيد","requires_authorization":False,"reasoning":"عملية متوسطة المخاطرة"}
    if any(w in cl for w in ["إحصائيات","تقرير","stats"]):
        return {"intent":"SYSTEM_REPORT","risk":"LOW","decision":"مسموح","requires_authorization":False,"reasoning":"استعلام تقارير"}
    return {"intent":"GENERAL_QUERY","risk":"LOW","decision":"عادي","requires_authorization":False,"reasoning":"طلب عام"}
def check_authorization(user_id:str, action_type:str, risk_level:str):
    if risk_level in ("LOW","MEDIUM"): authorized=True; reason="مخاطرة مقبولة"
    elif risk_level=="HIGH" and user_id in AUTHORIZED_USERS: authorized=True; reason="مستخدم مفوض"
    elif risk_level=="CRITICAL" and user_id=="root_user_001": authorized=True; reason="المالك فقط"
    else: authorized=False; reason="غير مفوض"
    con=connect()
    try:
        con.execute("""INSERT INTO authorization_log(user_id,action_type,authorized,reason) VALUES(?,?,?,?)""",(user_id,action_type,int(authorized),reason))
        con.commit()
    finally: con.close()
    return {"authorized":authorized,"reason":reason,"required_approval":risk_level in ("HIGH","CRITICAL")}
def exec_decide(user_id:str, command:str):
    analysis=analyze_command(user_id, command)
    auth=check_authorization(user_id, analysis["intent"], analysis["risk"])
    if not auth["authorized"]:
        final={"action":"REJECTED","reasoning":"❌ "+auth["reason"],"next_steps":["اطلب موافقة مسؤول"]}
    elif analysis["requires_authorization"] and auth["required_approval"]:
        final={"action":"AWAITING_APPROVAL","reasoning":"⚠️ يتطلب موافقة إضافية","next_steps":["تأكيد المالك"]}
    else:
        final={"action":"APPROVED","reasoning":"✅ "+analysis["reasoning"],"next_steps":["بدء التنفيذ"]}
    con=connect()
    try:
        con.execute("""INSERT INTO executive_decisions(user_id,command,intent_classified,risk_assessment,decision_taken,reasoning)
                       VALUES(?,?,?,?,?,?)""",(user_id,command,analysis["intent"],analysis["risk"],final["action"],final["reasoning"]))
        con.commit()
    finally: con.close()
    return {"analysis":analysis,"authorization":auth,"decision":final}
