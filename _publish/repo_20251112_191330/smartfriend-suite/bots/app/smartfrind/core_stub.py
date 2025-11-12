from fastapi import FastAPI
from pydantic import BaseModel

app = FastAPI(title="SmartFrind Core Stub")

class Ask(BaseModel):
    question: str

@app.get("/health")
def h():
    return {"status":"ok","core":"stub"}

@app.post("/answer")
def a(x: Ask):
    return {"reply": f"echo:{x.question}"}
