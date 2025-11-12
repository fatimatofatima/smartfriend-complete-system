from fastapi import APIRouter
from .db import engine
router = APIRouter()
@router.get("/health")
def health():
    try:
        with engine.connect() as conn:
            conn.execute("SELECT 1")
        return {"ok": True, "db": True}
    except Exception:
        return {"ok": False, "db": False}
