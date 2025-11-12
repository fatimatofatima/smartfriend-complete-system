import os
from smartfrind.gateway_secure import app as base_app
if os.getenv("SMARTFRIND_MEMORY_ENABLED", "0") == "1":
    try:
        from smartfrind.memory_api import router as memory_router
        base_app.include_router(memory_router, prefix="/memory", tags=["memory"])
    except Exception:
        pass
app = base_app
