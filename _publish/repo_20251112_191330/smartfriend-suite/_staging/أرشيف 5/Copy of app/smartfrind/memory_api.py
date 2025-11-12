from fastapi import APIRouter, HTTPException
from pydantic import BaseModel
from . import memory_store as store

router = APIRouter()
class Item(BaseModel):
    key: str
    value: str

@router.post("/put")
def put_item(item: Item):
    store.put(item.key, item.value)
    return {"ok": True}

@router.get("/get")
def get_item(key: str):
    r = store.get(key)
    if r is None:
        raise HTTPException(status_code=404, detail="not found")
    return r

@router.get("/keys")
def list_keys():
    return {"keys": store.keys()}
