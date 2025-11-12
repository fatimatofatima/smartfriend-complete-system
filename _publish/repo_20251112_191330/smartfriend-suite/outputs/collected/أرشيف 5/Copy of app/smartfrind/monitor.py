import time
import psutil
import json
from datetime import datetime
from typing import Dict, Any

class SystemMonitor:
    def __init__(self):
        self.start_time = time.time()
        self.metrics = {
            'system_metrics': {
                'start_time': self.start_time,
                'uptime': 0,
                'memory_usage': [],
                'cpu_usage': [],
                'disk_usage': [],
                'network_io': []
            },
            'service_metrics': {
                'api_requests': 0,
                'llm_requests': 0,
                'memory_operations': 0,
                'errors': 0
            },
            'performance_metrics': {
                'avg_response_time': 0,
                'requests_per_minute': 0,
                'error_rate': 0
            }
        }
    
    def record_system_metrics(self):
        """تسجيل مقاييس النظام"""
        current_time = time.time()
        
        # مقاييس النظام
        memory = psutil.virtual_memory()
        cpu = psutil.cpu_percent(interval=1)
        disk = psutil.disk_usage('/')
        network = psutil.net_io_counters()
        
        self.metrics['system_metrics']['uptime'] = current_time - self.start_time
        self.metrics['system_metrics']['memory_usage'].append({
            'timestamp': current_time,
            'percent': memory.percent,
            'used_gb': round(memory.used / (1024**3), 2)
        })
        self.metrics['system_metrics']['cpu_usage'].append({
            'timestamp': current_time,
            'percent': cpu
        })
        self.metrics['system_metrics']['disk_usage'].append({
            'timestamp': current_time,
            'percent': disk.percent,
            'used_gb': round(disk.used / (1024**3), 2)
        })
        self.metrics['system_metrics']['network_io'].append({
            'timestamp': current_time,
            'bytes_sent': network.bytes_sent,
            'bytes_recv': network.bytes_recv
        })
        
        # الاحتفاظ بآخر 100 قراءة فقط
        for key in ['memory_usage', 'cpu_usage', 'disk_usage', 'network_io']:
            if len(self.metrics['system_metrics'][key]) > 100:
                self.metrics['system_metrics'][key] = self.metrics['system_metrics'][key][-100:]
    
    def record_api_request(self, endpoint: str, processing_time: float, success: bool = True):
        """تسجيل طلب API"""
        self.metrics['service_metrics']['api_requests'] += 1
        if not success:
            self.metrics['service_metrics']['errors'] += 1
    
    def record_llm_request(self, provider: str, processing_time: float, success: bool = True):
        """تسجيل طلب LLM"""
        self.metrics['service_metrics']['llm_requests'] += 1
        if not success:
            self.metrics['service_metrics']['errors'] += 1
    
    def record_memory_operation(self, operation: str, success: bool = True):
        """تسجيل عملية ذاكرة"""
        self.metrics['service_metrics']['memory_operations'] += 1
        if not success:
            self.metrics['service_metrics']['errors'] += 1
    
    def get_health_report(self) -> Dict[str, Any]:
        """تقرير صحة النظام"""
        self.record_system_metrics()
        
        # حساب مقاييس الأداء
        total_requests = self.metrics['service_metrics']['api_requests'] + self.metrics['service_metrics']['llm_requests']
        error_rate = (self.metrics['service_metrics']['errors'] / max(1, total_requests)) * 100
        
        uptime_hours = (time.time() - self.start_time) / 3600
        
        return {
            'status': 'healthy' if error_rate < 5 else 'degraded',
            'uptime_hours': round(uptime_hours, 2),
            'total_requests': total_requests,
            'error_rate_percent': round(error_rate, 2),
            'system_metrics': {
                'memory_usage_percent': self.metrics['system_metrics']['memory_usage'][-1]['percent'] if self.metrics['system_metrics']['memory_usage'] else 0,
                'cpu_usage_percent': self.metrics['system_metrics']['cpu_usage'][-1]['percent'] if self.metrics['system_metrics']['cpu_usage'] else 0,
                'disk_usage_percent': self.metrics['system_metrics']['disk_usage'][-1]['percent'] if self.metrics['system_metrics']['disk_usage'] else 0
            },
            'timestamp': datetime.now().isoformat()
        }
    
    def get_detailed_metrics(self) -> Dict[str, Any]:
        """مقاييس مفصلة للتطوير"""
        return self.metrics
    
    def reset_metrics(self):
        """إعادة تعيين المقاييس"""
        self.metrics['service_metrics'] = {
            'api_requests': 0,
            'llm_requests': 0,
            'memory_operations': 0,
            'errors': 0
        }

# النسخة العالمية
system_monitor = SystemMonitor()
