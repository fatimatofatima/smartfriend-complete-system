#!/usr/bin/env python3
import sqlite3, json, time, os
DB=os.getenv("SF_DB","/opt/smartfriend-suite/mem/smartfriend.db")

def put_memory(kind:str, content:str, imp:float=0.5):
    con=sqlite3.connect(DB); c=con.cursor()
    c.execute("INSERT INTO memories(kind,content,importance) VALUES (?,?,?)",(kind,content,imp))
    con.commit(); con.close()

def list_mem(limit:int=100):
    con=sqlite3.connect(DB); c=con.cursor()
    c.execute("SELECT id,kind,content,importance,ts FROM memories ORDER BY ts DESC LIMIT ?",(limit,))
    rows=[{"id":r[0],"kind":r[1],"content":r[2],"importance":r[3],"ts":int(r[4])} for r in c.fetchall()]
    con.close(); return rows

def kv_set(k:str, v:str):
    con=sqlite3.connect(DB); c=con.cursor()
    c.execute("INSERT INTO kv(k,v,ts) VALUES(?,?,strftime('%s','now')) ON CONFLICT(k) DO UPDATE SET v=excluded.v, ts=excluded.ts",(k,v))
    con.commit(); con.close()

def kv_get(k:str):
    con=sqlite3.connect(DB); c=con.cursor()
    c.execute("SELECT v FROM kv WHERE k=?",(k,)); row=c.fetchone(); con.close()
    return None if row is None else row[0]
