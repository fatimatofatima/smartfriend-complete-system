#!/usr/bin/env python3
"""
System Monitor - نظام مراقبة الأداء والصحة
"""
import sqlite3
import psutil
import time
from datetime import datetime, timedelta
from typing import Dict, List
import json

class SystemMonitor:
    def __init__(self, db_path: str):
        self.db_path = db_path
        self._init_monitoring_db()
    
    def _init_monitoring_db(self):
        """تهيئة قاعدة بيانات المراقبة"""
        conn = sqlite3.connect(self.db_path)
        conn.executescript('''
            CREATE TABLE IF NOT EXISTS system_metrics(
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                timestamp TEXT NOT NULL,
                cpu_percent REAL,
                memory_percent REAL,
                disk_usage REAL,
                active_connections INTEGER,
                query_count INTEGER DEFAULT 0,
                response_time REAL
            );
            
            CREATE TABLE IF NOT EXISTS api_metrics(
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                timestamp TEXT NOT NULL,
                endpoint TEXT,
                method TEXT,
                status_code INTEGER,
                response_time REAL,
                user_agent TEXT
            );
            
            CREATE TABLE IF NOT EXISTS error_logs(
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                timestamp TEXT NOT NULL,
                module TEXT,
                error_message TEXT,
                stack_trace TEXT,
                severity TEXT
            );
        ''')
        conn.commit()
        conn.close()
    
    def collect_system_metrics(self):
        """جمع مقاييس النظام"""
        metrics = {
            'timestamp': datetime.now().isoformat(),
            'cpu_percent': psutil.cpu_percent(interval=1),
            'memory_percent': psutil.virtual_memory().percent,
            'disk_usage': psutil.disk_usage('/').percent,
            'active_connections': self._get_db_connections(),
            'query_count': self._get_query_count(),
            'response_time': self._get_avg_response_time()
        }
        
        self._save_metrics(metrics)
        return metrics
    
    def log_api_request(self, endpoint: str, method: str, status_code: int, 
                       response_time: float, user_agent: str = ""):
        """تسجيل طلبات API"""
        conn = sqlite3.connect(self.db_path)
        try:
            conn.execute('''
                INSERT INTO api_metrics 
                (timestamp, endpoint, method, status_code, response_time, user_agent)
                VALUES (?, ?, ?, ?, ?, ?)
            ''', (
                datetime.now().isoformat(),
                endpoint,
                method,
                status_code,
                response_time,
                user_agent
            ))
            conn.commit()
        finally:
            conn.close()
    
    def log_error(self, module: str, error_message: str, 
                 stack_trace: str = "", severity: str = "ERROR"):
        """تسجيل الأخطاء"""
        conn = sqlite3.connect(self.db_path)
        try:
            conn.execute('''
                INSERT INTO error_logs 
                (timestamp, module, error_message, stack_trace, severity)
                VALUES (?, ?, ?, ?, ?)
            ''', (
                datetime.now().isoformat(),
                module,
                error_message,
                stack_trace,
                severity
            ))
            conn.commit()
        finally:
            conn.close()
    
    def _get_db_connections(self) -> int:
        """الحصول على عدد الاتصالات النشطة"""
        try:
            conn = sqlite3.connect(self.db_path)
            result = conn.execute('PRAGMA database_list').fetchall()
            return len(result)
        except:
            return 0
        finally:
            if 'conn' in locals():
                conn.close()
    
    def _get_query_count(self) -> int:
        """الحصول على عدد الاستعلامات (محاكاة)"""
        return 0  # يمكن تطوير هذا ليتتبع الاستعلامات الفعلية
    
    def _get_avg_response_time(self) -> float:
        """الحصول على متوسط وقت الاستجابة"""
        conn = sqlite3.connect(self.db_path)
        try:
            result = conn.execute('''
                SELECT AVG(response_time) FROM api_metrics 
                WHERE timestamp > ?
            ''', ((datetime.now() - timedelta(hours=1)).isoformat(),)).fetchone()
            return result[0] or 0.0
        finally:
            conn.close()
    
    def _save_metrics(self, metrics: Dict):
        """حفظ المقاييس"""
        conn = sqlite3.connect(self.db_path)
        try:
            conn.execute('''
                INSERT INTO system_metrics 
                (timestamp, cpu_percent, memory_percent, disk_usage, 
                 active_connections, query_count, response_time)
                VALUES (?, ?, ?, ?, ?, ?, ?)
            ''', (
                metrics['timestamp'],
                metrics['cpu_percent'],
                metrics['memory_percent'],
                metrics['disk_usage'],
                metrics['active_connections'],
                metrics['query_count'],
                metrics['response_time']
            ))
            conn.commit()
        finally:
            conn.close()
    
    def get_system_health(self) -> Dict:
        """الحصول على صحة النظام"""
        metrics = self.collect_system_metrics()
        
        health_status = {
            'status': 'healthy',
            'timestamp': metrics['timestamp'],
            'metrics': metrics,
            'alerts': []
        }
        
        # فحص العتبات
        if metrics['cpu_percent'] > 80:
            health_status['alerts'].append('استخدام CPU مرتفع')
            health_status['status'] = 'warning'
        
        if metrics['memory_percent'] > 85:
            health_status['alerts'].append('استخدام الذاكرة مرتفع')
            health_status['status'] = 'warning'
        
        if metrics['disk_usage'] > 90:
            health_status['alerts'].append('مساحة التخزين منخفضة')
            health_status['status'] = 'critical'
        
        if metrics['response_time'] > 5.0:
            health_status['alerts'].append('وقت استجابة مرتفع')
            health_status['status'] = 'warning'
        
        return health_status
    
    def get_performance_report(self, hours: int = 24) -> Dict:
        """تقرير أداء مفصل"""
        conn = sqlite3.connect(self.db_path)
        conn.row_factory = sqlite3.Row
        
        try:
            since = (datetime.now() - timedelta(hours=hours)).isoformat()
            
            # مقاييس النظام
            system_metrics = conn.execute('''
                SELECT 
                    AVG(cpu_percent) as avg_cpu,
                    AVG(memory_percent) as avg_memory,
                    AVG(disk_usage) as avg_disk,
                    AVG(response_time) as avg_response_time,
                    COUNT(*) as data_points
                FROM system_metrics 
                WHERE timestamp > ?
            ''', (since,)).fetchone()
            
            # مقاييس API
            api_metrics = conn.execute('''
                SELECT 
                    endpoint,
                    method,
                    COUNT(*) as request_count,
                    AVG(response_time) as avg_response_time,
                    SUM(CASE WHEN status_code >= 400 THEN 1 ELSE 0 END) as error_count
                FROM api_metrics 
                WHERE timestamp > ?
                GROUP BY endpoint, method
                ORDER BY request_count DESC
            ''', (since,)).fetchall()
            
            # الأخطاء
            recent_errors = conn.execute('''
                SELECT module, error_message, severity, timestamp
                FROM error_logs 
                WHERE timestamp > ?
                ORDER BY timestamp DESC
                LIMIT 10
            ''', (since,)).fetchall()
            
            return {
                'period_hours': hours,
                'system_performance': dict(system_metrics),
                'api_performance': [dict(row) for row in api_metrics],
                'recent_errors': [dict(row) for row in recent_errors],
                'report_generated': datetime.now().isoformat()
            }
            
        finally:
            conn.close()

if __name__ == "__main__":
    monitor = SystemMonitor("/opt/smartfriend-suite/data/smartfriend_unified.db")
    
    health = monitor.get_system_health()
    print("🧠 صحة النظام:")
    print(json.dumps(health, indent=2, ensure_ascii=False))
    
    report = monitor.get_performance_report(1)
    print(f"\n📊 تقرير الأداء (آخر ساعة):")
    print(f"   - متوسط CPU: {report['system_performance']['avg_cpu']:.1f}%")
    print(f"   - متوسط الذاكرة: {report['system_performance']['avg_memory']:.1f}%")
    print(f"   - وقت الاستجابة: {report['system_performance']['avg_response_time']:.2f}ثانية")
