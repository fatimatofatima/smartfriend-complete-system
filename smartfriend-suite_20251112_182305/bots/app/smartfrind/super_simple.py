from fastapi import FastAPI
import sqlite3
import time

app = FastAPI()

@app.get("/")
def home():
    return {"message": "✅ SmartFrind يعمل!", "status": "active"}

@app.get("/ping")
def ping():
    return {"pong": time.time()}

@app.get("/health")
def health():
    return {"status": "healthy", "service": "super_simple"}

@app.get("/ask")
def ask(q: str):
    return {
        "question": q,
        "answer": "🧠 أنا SmartFrind! النظام يعمل ولكن الذاكرة تحت التطوير.",
        "status": "basic_mode"
    }

if __name__ == "__main__":
    import uvicorn
    uvicorn.run(app, host="127.0.0.1", port=8210)
