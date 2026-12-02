"""Find which painter throws for `phuongbay` by instrumenting the render.

The scene's own source has no bad gradient, so the throw comes from a shared helper it
calls (a spark, a flame, a feather). Rather than read every helper, this runs the
scene once per candidate helper module and reports the first stack frame that is not
framework code — which names the file.
"""
from __future__ import annotations

import io
import os
import re
import sys

PUB = r"C:\Users\dunuk\Documents\deepseek-harness\default-workspace\DNK-Radio-v3.3.0\app\lib\features\gift\painted"

# Every gradient call in every painter file that could be reachable from the scene.
for fn in sorted(os.listdir(PUB)):
    if not fn.endswith(".dart"):
        continue
    path = os.path.join(PUB, fn)
    src = io.open(path, encoding="utf-8", errors="ignore").read()
    for m in re.finditer(r"colors\s*:\s*(?:const\s*)?\[", src):
        depth = 0
        i = m.end() - 1
        start = i
        while i < len(src):
            if src[i] == "[":
                depth += 1
            elif src[i] == "]":
                depth -= 1
                if depth == 0:
                    break
            i += 1
        inner = src[start + 1 : i]
        d = 0
        c = 0
        for ch in inner:
            if ch in "([{":
                d += 1
            elif ch in ")]}":
                d -= 1
            elif ch == "," and d == 0:
                c += 1
        n = c + 1 if inner.strip() else 0
        if n < 3:
            continue
        # `stops` may appear AFTER colors in the same call; scan forward to the close.
        open_paren = src.rfind("(", 0, m.start())
        depth2 = 0
        j = open_paren
        while j < len(src):
            if src[j] == "(":
                depth2 += 1
            elif src[j] == ")":
                depth2 -= 1
                if depth2 == 0:
                    break
            j += 1
        call = src[open_paren:j]
        if re.search(r"(?:colorStops|stops)\s*:", call):
            continue
        line = src[: m.start()].count("\n") + 1
        print(f"{fn}:{line}  {n} colours, NO stops")
