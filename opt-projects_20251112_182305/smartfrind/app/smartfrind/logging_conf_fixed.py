"""
إصلاح نظام السجلات - التحويل إلى stdout
"""
import logging
import sys
import os

def setup_logging():
    """إعداد سجلات مبسط - stdout فقط"""
    log_level = os.getenv('LOG_LEVEL', 'INFO').upper()
    
    # التهيئة الأساسية
    logging.basicConfig(
        level=getattr(logging, log_level),
        format='%(asctime)s - %(name)s - %(levelname)s - %(message)s',
        handlers=[logging.StreamHandler(sys.stdout)]
    )
    
    # إذا طلب المستخدم سجل ملفي، نضيفه
    log_file = os.getenv('LOG_FILE')
    if log_file:
        try:
            # نضمن أن المجلد موجود
            os.makedirs(os.path.dirname(log_file), exist_ok=True)
            file_handler = logging.FileHandler(log_file, encoding='utf-8')
            file_handler.setFormatter(
                logging.Formatter('%(asctime)s - %(name)s - %(levelname)s - %(message)s')
            )
            logging.getLogger().addHandler(file_handler)
            logging.info(f"تم تفعيل السجل الملفي: {log_file}")
        except Exception as e:
            logging.error(f"فشل في إنشاء السجل الملفي: {e}")

# تفعيل الإعدادات
setup_logging()
