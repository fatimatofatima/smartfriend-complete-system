# الإعدادات الموحدة - يا ابن الزنا
import os
import torch
from dotenv import load_dotenv

load_dotenv()

class UnifiedConfig:
    # الإعدادات الأساسية
    DB_PATH = "/opt/smartfrind/data/smart_system.db"
    MODEL_NAME = "bert-base-multilingual-cased"
    EMBEDDING_DIM = 128
    DEVICE = "cuda" if torch.cuda.is_available() else "cpu"
    
    # إعدادات API
    API_HOST = "127.0.0.1"
    API_PORT = 8210
    SECRET_KEY = os.getenv("SMARTFRIND_SECRET_KEY", "fallback-secret-key")
    
    # الذاكرة
    SHORT_TERM_LIMIT = 10
    MEMORY_CLEANUP_DAYS = 30
    
    # فئات الذكاء
    CATEGORIES = {
        "problems": "المشاكل والأخطاء",
        "learning": "التعلم والقواعد", 
        "tools": "الأدوات والموارد",
        "memories": "الذكريات والدروس",
        "goals": "الأهداف والمهام"
    }
