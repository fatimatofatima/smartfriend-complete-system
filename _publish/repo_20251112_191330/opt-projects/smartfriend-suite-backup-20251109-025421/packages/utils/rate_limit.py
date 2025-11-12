#!/usr/bin/env python3
import time
from typing import Callable
class TokenBucket:
    def __init__(self, capacity=60, refill_per_sec=1.0):
        self.capacity=capacity; self.tokens=capacity; self.refill=refill_per_sec; self.last=time.time()
    def allow(self)->bool:
        now=time.time(); dt=now-self.last; self.last=now
        self.tokens=min(self.capacity, self.tokens+dt*self.refill)
        if self.tokens>=1: self.tokens-=1; return True
        return False

class RateLimiterMiddleware:
    def __init__(self, app, capacity=60, window_sec=60):
        self.app=app; self.capacity=capacity; self.refill=capacity/float(window_sec); self.buckets={}
    async def __call__(self, scope, receive, send):
        if scope["type"]!="http": return await self.app(scope, receive, send)
        client = (scope.get("client") or ("",0))[0]
        b = self.buckets.get(client)
        if b is None:
            b = self.buckets[client]=TokenBucket(self.capacity, self.refill)
        if not b.allow():
            async def resp(send):
                await send({"type":"http.response.start","status":429,"headers":[(b"content-type",b"application/json")]})
                await send({"type":"http.response.body","body":b'{"detail":"Too Many Requests"}'})
            return await resp(send)
        return await self.app(scope, receive, send)
