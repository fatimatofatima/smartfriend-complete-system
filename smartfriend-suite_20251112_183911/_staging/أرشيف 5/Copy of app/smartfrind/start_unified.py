# سكريبت التشغيل الموحد - يا ابن الزنا
#!/usr/bin/env python3
import uvicorn
from api_unified import app
from config_unified import UnifiedConfig as config

if __name__ == "__main__":
    print("🚀 بدء تشغيل النظام الذكي الموحد - يا ابن العرص")
    print(f"📡 الخدمة تعمل على: {config.API_HOST}:{config.API_PORT}")
    
    uvicorn.run(
        app,
        host=config.API_HOST,
        port=config.API_PORT,
        workers=2,
        log_level="info"
    )
