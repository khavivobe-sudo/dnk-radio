"""Fix the disposal hang: `await streamController.close()` blocks on live listeners.

## The bug

`AudioLevelMonitor.dispose()` and the engine's `dispose()` both do:

```dart
await _levelsCtrl.close();
await _speakingCtrl.close();
await _stateCtrl.close();
```

`StreamController.close()` returns a Future that completes **only after every
listener's cancel handler has run**. A broadcast controller with an active listener
keeps that Future pending forever. So in a widget test where the overlay is mounted
(and therefore subscribed), `await engine.dispose()` never completes — the test hangs
for the full 10-minute timeout with no exception and no stack trace.

That is the worst failure shape: no error, no clue, and it burns CI time. It also
leaks in production, because the dispose never finishes.

## The fix

Closing a controller must be fire-and-forget, with the reference dropped so a late
event cannot reach it:

```dart
unawaited(ctrl.close());
```

The controller is closed either way; awaiting the completion adds nothing. Callers that
genuinely need "all listeners gone" must cancel their own subscriptions first — which
they do, because disposal is the caller's job.

Run: python tools/fix_dispose_hang.py
"""
from __future__ import annotations

import io
import os
import re
import sys

# Every file that awaits a controller close during disposal.
TARGETS = [
    r"C:\Users\dunuk\Documents\deepseek-harness\default-workspace\DNK-Radio-v3.3.0\app\lib\services\audio\audio_level_monitor.dart",
    r"C:\Users\dunuk\Documents\deepseek-harness\default-workspace\DNK-Radio-v3.3.0\app\lib\services\audio\live_audio_engine.dart",
]

# `await x.close()` where x is a StreamController.
PATTERN = re.compile(r"(?P<indent>\s*)await (?P<ctrl>_?\w*Ctrl)\.close\(\);")
GUARDED = re.compile(r"(?P<indent>\s*)if \(!(?P<ctrl>_?\w*Ctrl)\.isClosed\) await (?P=ctrl)\.close\(\);")


def main() -> None:
    sys.stdout.reconfigure(encoding="utf-8")
    total = 0

    for path in TARGETS:
        if not os.path.exists(path):
            print("missing:", path)
            continue
        s = io.open(path, encoding="utf-8").read()
        orig = s

        def repl(m: re.Match[str]) -> str:
            indent = m.group("indent")
            ctrl = m.group("ctrl")
            return (
                f"{indent}// Fire-and-forget: awaiting close() blocks until every listener's\n"
                f"{indent}// cancel handler runs, which never happens for an active broadcast\n"
                f"{indent}// subscriber — that hung engine.dispose() forever.\n"
                f"{indent}unawaited({ctrl}.close());"
            )

        s = PATTERN.sub(repl, s)
        s = GUARDED.sub(repl, s)

        if s != orig:
            io.open(path, "w", encoding="utf-8", newline="").write(s)
            n = len(PATTERN.findall(orig)) + len(GUARDED.findall(orig))
            total += n
            print(f"{os.path.basename(path)}: {n} controller close(s) made non-blocking")

    if total == 0:
        print("no blocking closes found")
    else:
        print(f"\n{total} fixed. Ensure `dart:async` (for unawaited) is imported in each file.")
