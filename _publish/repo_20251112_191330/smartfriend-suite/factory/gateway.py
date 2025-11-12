from fastapi import FastAPI, Request
from .advanced_analyzer import behavior_analyzer, forensic_analyzer

app = FastAPI(title="Factory Gateway", version="2.0")

@app.get("/health")
def health():
    return {
        "status": "ok", 
        "factory": "advanced",
        "analyzers": ["behavioral", "forensic"],
        "version": "2.0"
    }

@app.post("/behavior/analyze")
async def analyze_behavior(request: Request):
    data = await request.json()
    text = data.get("text", "")
    user_id = data.get("user_id")
    
    result = behavior_analyzer.analyze_behavior(text, user_id)
    return result

@app.post("/forensics/case")
async def analyze_forensic(request: Request):
    data = await request.json()
    result = forensic_analyzer.analyze_forensic(data)
    return result

@app.get("/analyzers")
def list_analyzers():
    return {
        "available_analyzers": [
            {
                "name": "behavioral_analyzer",
                "description": "Analyzes text behavior and patterns",
                "endpoint": "/behavior/analyze"
            },
            {
                "name": "forensic_analyzer", 
                "description": "Forensic analysis and risk assessment",
                "endpoint": "/forensics/case"
            }
        ]
    }
