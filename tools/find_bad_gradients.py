"""Find gradient literals with 3+ colours but no matching `stops`.

Flutter throws `ArgumentError: "colors" must have length 2 if "colorStops" is
omitted` at paint time, so the failure only appears when that exact frame is
rendered — which is why it survived until a test happened to sample t=0.08.

The check walks the widget source, finds every `LinearGradient` / `RadialGradient` /
`SweepGradient` constructor, and reports the ones whose `colors:` list has more than
two entries with no `stops:`/`colorStops:` in the same call.

Run: python tools/find_bad_gradients.py
"""
from __future__ import annotations

import io
import os
import re
import sys

ROOTS = [
    r"C:\Users\dunuk\Documents\deepseek-harness\default-workspace\DNK-Radio-v3.3.0\app\lib",
]

GRADIENT_RE = re.compile(r"(LinearGradient|RadialGradient|SweepGradient)\s*\(", re.S)


def balanced_body(src: str, open_paren: int) -> str:
    """Return the text inside the parentheses starting at [open_paren]."""
    depth = 0
    i = open_paren
    while i < len(src):
        ch = src[i]
        if ch == "(":
            depth += 1
        elif ch == ")":
            depth -= 1
            if depth == 0:
                return src[open_paren + 1 : i]
        i += 1
    return src[open_paren + 1 :]


def count_colors(body: str) -> tuple[int, bool]:
    """Count entries in the first `colors: [...]` list; report whether stops exist."""
    m = re.search(r"colors\s*:\s*(?:const\s*)?\[", body)
    if not m:
        return 0, True
    start = m.end() - 1
    depth = 0
    i = start
    while i < len(body):
        if body[i] == "[":
            depth += 1
        elif body[i] == "]":
            depth -= 1
            if depth == 0:
                inner = body[start + 1 : i]
                break
        i += 1
    else:
        return 0, True

    # Count top-level commas + 1, ignoring nested brackets/parens.
    depth = 0
    commas = 0
    for ch in inner:
        if ch in "([{":
            depth += 1
        elif ch in ")]}":
            depth -= 1
        elif ch == "," and depth == 0:
            commas += 1
    n = commas + 1 if inner.strip() else 0

    has_stops = bool(re.search(r"(?:colorStops|stops)\s*:", body))
    return n, has_stops


def main() -> None:
    sys.stdout.reconfigure(encoding="utf-8")
    problems: list[tuple[str, int, str, int]] = []

    for root in ROOTS:
        for dirpath, _dirnames, filenames in os.walk(root):
            for fn in filenames:
                if not fn.endswith(".dart"):
                    continue
                path = os.path.join(dirpath, fn)
                src = io.open(path, encoding="utf-8", errors="ignore").read()
                for m in GRADIENT_RE.finditer(src):
                    open_paren = m.end() - 1
                    body = balanced_body(src, open_paren)
                    n, has_stops = count_colors(body)
                    if n > 2 and not has_stops:
                        line = src[: m.start()].count("\n") + 1
                        problems.append((os.path.relpath(path, root), line, m.group(1), n))

    if not problems:
        print("no gradient is missing stops")
        return

    print(f"{len(problems)} gradient(s) with 3+ colours and no stops:\n")
    for rel, line, kind, n in problems:
        print(f"  {rel}:{line}  {kind}  ({n} colours)")
    sys.exit(1)


if __name__ == "__main__":
    main()
