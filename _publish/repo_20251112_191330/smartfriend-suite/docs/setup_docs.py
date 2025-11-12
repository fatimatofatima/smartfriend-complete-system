import json
from pathlib import Path

def generate_openapi_spec():
    spec = {
        "openapi": "3.0.0",
        "info": {
            "title": "SmartFriend Unified API",
            "version": "3.0",
            "description": "AI-Powered Unified Intelligence System"
        },
        "servers": [{"url": "http://127.0.0.1:8220", "description": "Development"}],
        "paths": {
            "/health": {
                "get": {
                    "summary": "Health Check",
                    "responses": {
                        "200": {
                            "description": "System health status",
                            "content": {
                                "application/json": {
                                    "schema": {"type": "object"}
                                }
                            }
                        }
                    }
                }
            },
            "/ask": {
                "post": {
                    "summary": "Ask Question",
                    "requestBody": {
                        "content": {
                            "application/json": {
                                "schema": {
                                    "type": "object",
                                    "properties": {
                                        "question": {"type": "string"},
                                        "user_id": {"type": "string"}
                                    }
                                }
                            }
                        }
                    },
                    "responses": {
                        "200": {
                            "description": "AI response",
                            "content": {
                                "application/json": {
                                    "schema": {"type": "object"}
                                }
                            }
                        }
                    }
                }
            }
        }
    }
    
    Path("/opt/smartfriend-suite/docs/openapi.json").write_text(json.dumps(spec, indent=2))
    print("✅ OpenAPI documentation generated")

if __name__ == "__main__":
    generate_openapi_spec()
