from fastapi import FastAPI
app = FastAPI(title="Health Gate")
@app.get("/health")
def health(): return {"status": "healthy", "service": "health_gate"}
