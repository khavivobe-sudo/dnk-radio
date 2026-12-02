"""Diagnose why `LiveAudioEngine.dispose()` never completes in a widget test.

The symptom: a test that does `await engine.dispose()` then pumps hangs for the full
10-minute test timeout, with no exception. That means a `Completer` or a socket close
is awaited that will never settle — a hang, not a throw.

This script reads the engine's dispose path and reports every await whose completion
depends on a connection that may never have been established.
"""
from __future__ import annotations

import io
import re
import sys

P = r"C:\Users\dunuk\Documents\deepseek-harness\default-workspace\DNK-Radio-v3.3.0\app\lib\services\audio\live_audio_engine.dart"


def main() -> None:
    sys.stdout.reconfigure(encoding="utf-8")
    s = io.open(P, encoding="utf-8").read()
    lines = s.split("\n")

    print("=== dispose() implementation ===")
    i = next((n for n, l in enumerate(lines) if re.search(r"Future<void> dispose\(", l)), -1)
    if i < 0:
        print("dispose() not found")
        return
    depth = 0
    started = False
    for n in range(i, min(i + 90, len(lines))):
        line = lines[n]
        print(f"{n + 1:5d} {line}")
        depth += line.count("{") - line.count("}")
        if "{" in line:
            started = True
        if started and depth <= 0:
            break

    print("\n=== awaits inside dispose that could block ===")
    for n in range(i, min(i + 90, len(lines))):
        if re.search(r"\bawait\b", lines[n]):
            print(f"  {n + 1:5d}: {lines[n].strip()}")

    print("\n=== Completers in the file (a completer nobody completes hangs) ===")
    for n, l in enumerate(lines):
        if "Completer<" in l:
            print(f"  {n + 1:5d}: {l.strip()}")


if __name__ == "__main__":
    main()
