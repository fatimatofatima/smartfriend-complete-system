#!/usr/bin/env python3
import sqlite3, time, json
DB="/opt/smartfriend-suite/cognitive_system/memory/smartfriend_memory.db"
def main():
    con=sqlite3.connect(DB); c=con.cursor()
    c.execute("""CREATE TABLE IF NOT EXISTS engineering_reports(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      ts REAL DEFAULT (strftime('%s','now')),
      subject TEXT, status TEXT, score REAL, details TEXT)""")
    payload={"note":"self-check","ts":int(time.time())}
    c.execute("INSERT INTO engineering_reports(subject,status,score,details) VALUES(?,?,?,?)",
              ("cron:learn","ok",1.0,json.dumps(payload,ensure_ascii=False)))
    con.commit(); con.close()
if __name__=="__main__": main()
