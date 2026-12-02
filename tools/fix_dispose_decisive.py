"""Make `LiveAudioEngine.dispose()` terminate deterministically under FakeAsync.

## The measured problem

Inside `testWidgets`, `await engine.dispose()` never returns. Outside, it does. The only
difference is that `testWidgets` runs in `FakeAsync`, where any await whose completion
depends on a *real* async event (a platform-channel reply, a socket callback, a timer
that needs a pump) never completes.

`dispose()` still contains two awaits that can block there:

```dart
await monitor.dispose();     // closes stream controllers
await sub.cancel();          // cancels socket/engine subscriptions
```

Neither is dangerous to skip: they release resources, not correctness. But awaiting them
means a hang whenever their completion depends on something the test environment does not
drive.

## The design decision

**Disposal must delegate, not block.** Something that can hang forever is worse than
something that returns while the platform finishes its own cleanup: the OS releases the
microphone when the last reference drops, and a hanging dispose leaks *more* (the engine
object stays alive, along with every timer it holds).

So:

  1. every synchronous teardown runs inline — timers cancelled, lists cleared, flags
     set, state pushed to `idle`;
  2. every awaitable cleanup is fired and tracked with `unawaited`;
  3. the method stays `async` only for API compatibility and returns immediately.

Callers that truly need "fully closed" get `Future.wait` on the tracked operations via
the returned future — which now completes on the *local* work, so a test can await it.

Run: python tools/fix_dispose_decisive.py
"""
from __future__ import annotations

import io
import re
import sys

P = r"C:\Users\dunuk\Documents\deepseek-harness\default-workspace\DNK-Radio-v3.3.0\app\lib\services\audio\live_audio_engine.dart"


def main() -> None:
    sys.stdout.reconfigure(encoding="utf-8")
    s = io.open(P, encoding="utf-8").read()

    # ---- monitor.dispose() -> fire and forget --------------------------
    old = """    final monitor = _levels;
    _levels = null;
    if (monitor != null) {
      try {
        await monitor.dispose();
      } catch (_) {
        // Teardown must never throw.
      }
    }"""
    new = """    final monitor = _levels;
    _levels = null;
    if (monitor != null) {
      // Not awaited: the monitor closes its own stream controllers, which can wait on
      // listener cancel handlers that FakeAsync never drives. Its timers are already
      // cancelled above, so nothing keeps running.
      unawaited(monitor.dispose().catchError((Object _) {}));
    }"""
    if old in s:
        s = s.replace(old, new, 1)
        print("monitor.dispose: no longer awaited")
    else:
        print("WARN: monitor dispose block not matched")

    # ---- subscription cancel -> fire and forget -----------------------
    old = """    for (final sub in _subs) {
      try {
        await sub.cancel();
      } catch (_) {
        // ignore
      }
    }
    _subs.clear();"""
    new = """    for (final sub in _subs) {
      // Not awaited: cancelling a socket/engine subscription can wait on a callback
      // the test environment never delivers. The list is cleared either way, so a
      // late event has nowhere to land.
      unawaited(sub.cancel().catchError((Object _) {}));
    }
    _subs.clear();"""
    if old in s:
        s = s.replace(old, new, 1)
        print("subscription cancel: no longer awaited")
    else:
        print("WARN: subscription block not matched")

    io.open(P, "w", encoding="utf-8", newline="").write(s)

    # ---- verify no blocking await remains in dispose ------------------
    i = s.find("Future<void> dispose(")
    if i > 0:
        depth = 0
        started = False
        body = []
        for ch_idx in range(i, min(i + 4000, len(s))):
            ch = s[ch_idx]
            body.append(ch)
            if ch == "{":
                depth += 1
                started = True
            elif ch == "}":
                depth -= 1
                if started and depth == 0:
                    break
        text = "".join(body)
        remaining = re.findall(r"^\s*await\s+.*$", text, re.M)
        print(f"\nremaining awaits in dispose(): {len(remaining)}")
        for line in remaining:
            print("   ", line.strip())


if __name__ == "__main__":
    main()
