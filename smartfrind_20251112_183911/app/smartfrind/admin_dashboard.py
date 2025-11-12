#!/usr/bin/env python3
# -*- coding: utf-8 -*-
from fastapi import FastAPI, Request
from fastapi.responses import HTMLResponse
from fastapi.staticfiles import StaticFiles
from fastapi.templating import Jinja2Templates
import sqlite3
import json
from datetime import datetime, timedelta

app = FastAPI(title="SmartFrind Admin Dashboard")

# تكوين القوالب
templates = Jinja2Templates(directory="/opt/smartfrind/app/templates")

@app.get("/admin", response_class=HTMLResponse)
async def admin_dashboard(request: Request):
    """لوحة تحكم الإدارة"""
    return templates.TemplateResponse("admin_dashboard.html", {"request": request})

@app.get("/admin/stats")
async def admin_stats():
    """إحصائيات الإدارة"""
    conn = sqlite3.connect("/var/lib/smartfrind/smart_memory.db")
    c = conn.cursor()
    
    # إحصائيات أساسية
    c.execute("SELECT COUNT(*) FROM advanced_memory")
    total_memories = c.fetchone()[0]
    
    c.execute("SELECT COUNT(DISTINCT user_id) FROM advanced_memory")
    unique_users = c.fetchone()[0]
    
    # النشاط اليومي
    c.execute('''
        SELECT DATE(created_at), COUNT(*) 
        FROM advanced_memory 
        WHERE created_at > datetime('now', '-7 days') 
        GROUP BY DATE(created_at)
    ''')
    daily_activity = [{"date": row[0], "count": row[1]} for row in c.fetchall()]
    
    # توزيع الفئات
    c.execute('''
        SELECT category, COUNT(*) 
        FROM advanced_memory 
        GROUP BY category 
        ORDER BY COUNT(*) DESC
    ''')
    category_distribution = [{"category": row[0], "count": row[1]} for row in c.fetchall()]
    
    conn.close()
    
    return {
        "total_memories": total_memories,
        "unique_users": unique_users,
        "daily_activity": daily_activity,
        "category_distribution": category_distribution,
        "system_health": "excellent",
        "last_updated": datetime.now().isoformat()
    }

@app.get("/admin/memories")
async def admin_memories(limit: int = 50, offset: int = 0):
    """عرض الذكريات للإدارة"""
    conn = sqlite3.connect("/var/lib/smartfrind/smart_memory.db")
    c = conn.cursor()
    
    c.execute('''
        SELECT id, user_id, user_input, ai_response, category, created_at, access_count
        FROM advanced_memory 
        ORDER BY created_at DESC 
        LIMIT ? OFFSET ?
    ''', (limit, offset))
    
    memories = []
    for row in c.fetchall():
        memories.append({
            "id": row[0],
            "user_id": row[1],
            "input": row[2],
            "response": row[3],
            "category": row[4],
            "created_at": row[5],
            "access_count": row[6]
        })
    
    conn.close()
    
    return {
        "memories": memories,
        "pagination": {
            "limit": limit,
            "offset": offset,
            "total": len(memories)
        }
    }
