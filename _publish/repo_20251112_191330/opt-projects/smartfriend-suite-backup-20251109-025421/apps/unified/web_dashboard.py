#!/usr/bin/env python3
"""
🌐 Web Dashboard for Hybrid System
لوحة تحكم ويب للنظام الهجين
"""

from flask import Flask, render_template, jsonify
import sqlite3
import json

app = Flask(__name__)

@app.route('/')
def dashboard():
    """لوحة التحكم الرئيسية"""
    return """
    <html>
        <head><title>SmartFriend Hybrid AI</title></head>
        <body>
            <h1>🧠 SmartFriend Hybrid AI Dashboard</h1>
            <div id="stats">
                <h2>📊 System Statistics</h2>
                <p>Loading...</p>
            </div>
            <script>
                fetch('/api/stats')
                    .then(r => r.json())
                    .then(data => {
                        document.getElementById('stats').innerHTML = `
                            <h2>📊 System Statistics</h2>
                            <p>Bronze Pages: ${data.existing_assets.total_pages}</p>
                            <p>Silver Documents: ${data.existing_assets.quality_content}</p>
                            <p>Knowledge Base: ${data.existing_assets.knowledge_base}</p>
                        `;
                    });
            </script>
        </body>
    </html>
    """

@app.route('/api/stats')
def api_stats():
    """API للإحصائيات"""
    conn = sqlite3.connect("/opt/smartfriend-suite/data/smartfriend_unified.db")
    stats = {
        "bronze_pages": conn.execute("SELECT COUNT(*) FROM bronze_pages").fetchone()[0],
        "silver_docs": conn.execute("SELECT COUNT(*) FROM silver_docs").fetchone()[0],
    }
    conn.close()
    
    return jsonify({
        "existing_assets": {
            "total_pages": stats["bronze_pages"],
            "quality_content": stats["silver_docs"],
            "knowledge_base": "active"
        }
    })

if __name__ == '__main__':
    app.run(host='0.0.0.0', port=8484, debug=True)
