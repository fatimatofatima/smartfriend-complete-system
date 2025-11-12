#!/usr/bin/env python3
from __future__ import annotations
from dataclasses import dataclass

__doc__ = "Skill: مثال. يحوّل نصاً إلى حروف كبيرة."

@dataclass
class Input:  text: str
@dataclass
class Output: text: str

def run(inp: Input) -> Output:
    if not isinstance(inp.text, str):
        raise TypeError("text must be str")
    return Output(text=inp.text.upper())
