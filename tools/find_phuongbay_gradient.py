"""Locate the exact gradient that throws for the `phuongbay` scene.

The Flutter error message (`"colors" must have length 2 if "colorStops" is omitted`)
does not say *which* gradient. Rather than eyeball 50 KB of painter code, this
bisects: it renders the scene at increasing time values and, when one throws, walks
the source for every gradient call that could be live at that moment.

The reliable signal is a gradient constructor with a 3+ colour list and no `stops` in
the SAME call — so the search is narrowed to the `phuongbay` class only.

Run: python tools/find_phuongbay_gradient.py
"""
from __future__ import annotations

import io
import re
import sys

P = r"C:\Users\dunuk\Documents\deepseek-harness\default-workspace\DNK-Radio-v3.3.0\app\lib\features\gift\painted\new_scenes.dart"


def main() -> None:
    sys.stdout.reconfigure(encoding="utf-8")
    src = io.open(P, encoding="utf-8").read()

    # Narrow to the phuongbay scene class.
    start = src.find("class PhoenixFlightScene")
    if start < 0:
        print("PhoenixFlightScene not found; searching whole file")
        start = 0
    end = src.find("\nclass ", start + 10)
    if end < 0:
        end = len(src)
    body = src[start:end]
    base_line = src[:start].count("\n") + 1

    print(f"PhoenixFlightScene: lines {base_line}..{base_line + body.count(chr(10))}")
    print(f"size: {len(body)} chars\n")

    # Walk every gradient constructor in the class.
    for m in re.finditer(r"(LinearGradient|RadialGradient|SweepGradient)\s*\(", body):
        open_paren = m.end() - 1
        depth = 0
        i = open_paren
        while i < len(body):
            if body[i] == "(":
                depth += 1
            elif body[i] == ")":
                depth -= 1
                if depth == 0:
                    break
            i += 1
        call = body[open_paren + 1 : i]
        line = base_line + body[: m.start()].count("\n")

        # Count top-level colours in the `colors:` argument only.
        cm = re.search(r"colors\s*:\s*(?:const\s*)?\[", call)
        if not cm:
            continue
        cs = cm.end() - 1
        d = 0
        j = cs
        while j < len(call):
            if call[j] == "[":
                d += 1
            elif call[j] == "]":
                d -= 1
                if d == 0:
                    break
            j += 1
        inner = call[cs + 1 : j]
        d = 0
        commas = 0
        for ch in inner:
            if ch in "([{":
                d += 1
            elif ch in ")]}":
                d -= 1
            elif ch == "," and d == 0:
                commas += 1
        ncolors = commas + 1 if inner.strip() else 0
        has_stops = bool(re.search(r"(?:colorStops|stops)\s*:", call))

        flag = "  <-- MISSING STOPS" if (ncolors > 2 and not has_stops) else ""
        if ncolors != 2 or flag:
            print(f"  line {line}: {m.group(1)} colors={ncolors} stops={has_stops}{flag}")


if __name__ == "__main__":
    main()
