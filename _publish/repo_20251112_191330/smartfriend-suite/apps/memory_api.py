from fastapi import FastAPI, HTTPException
from pydantic import BaseModel
from .advanced_memory import memory

app = FastAPI(title="Memory API", version="2.1")

class MemoryItem(BaseModel):
    key: str
    value: dict

class ConversationItem(BaseModel):
    user_id: str
    message: str
    response: str

@app.get("/health")
def health():
    try:
        memory.set("health_check", {"status": "ok", "timestamp": "now"})
        memory.get("health_check")
        return {"status": "healthy", "type": "advanced_memory", "database": "sqlite", "version": "2.1"}
    except Exception as e:
        return {"status": "unhealthy", "error": str(e)}

@app.post("/memory")
async def set_memory(item: MemoryItem):
    try:
        memory.set(item.key, item.value)
        return {"status": "success", "key": item.key}
    except Exception as e:
        raise HTTPException(status_code=500, detail=str(e))

@app.get("/memory/{key}")
async def get_memory(key: str):
    try:
        value = memory.get(key)
        if value is None:
            raise HTTPException(status_code=404, detail="Key not found")
        return {"key": key, "value": value}
    except HTTPException:
        raise
    except Exception as e:
        raise HTTPException(status_code=500, detail=str(e))

@app.post("/conversation")
async def log_conversation(item: ConversationItem):
    try:
        memory.log_conversation(item.user_id, item.message, item.response)
        return {"status": "logged"}
    except Exception as e:
        raise HTTPException(status_code=500, detail=str(e))

@app.get("/conversations/{user_id}")
async def get_conversations(user_id: str):
    try:
        return {"user_id": user_id, "conversations": "Feature coming soon"}
    except Exception as e:
        raise HTTPException(status_code=500, detail=str(e))

@app.get("/stats")
async def get_stats():
    try:
        return memory.get_stats()
    except Exception as e:
        return {"error": str(e)}
