#!/usr/bin/env python3
import sqlite3, os, json, sys
from smartfrind.core import connect, upsert_semantic

con = connect()
cur = con.cursor()

# memory
for (mid, content) in cur.execute("SELECT id, content FROM user_long_term_memory"):
    upsert_semantic(con, "memory", mid, content)

# kb
for (kid, content) in cur.execute("SELECT id, content FROM knowledge_base"):
    upsert_semantic(con, "kb", kid, content)

print("Semantic migration completed.")
