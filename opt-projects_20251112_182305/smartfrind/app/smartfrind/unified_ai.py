from smart_memory import SmartMemory
from fastapi import FastAPI

app = FastAPI(title="النموذج الذكي الموحد")
memory = SmartMemory()

@app.get("/ping")
async def ping():
    return {"status": "active", "memory": "enabled"}

@app.post("/learn")
async def learn(content: str, category: str = "general"):
    memory.store_memory(content, category)
    return {"learned": True, "content": content[:100]}

@app.get("/recall")
async def recall(query: str):
    memories = memory.recall_memory(query)
    return {"query": query, "memories": memories}

@app.get("/health")
async def health():
    return {
        "status": "healthy", 
        "model": "smart_memory_v1",
        "endpoints": ["/ping", "/learn", "/recall", "/health"]
    }
