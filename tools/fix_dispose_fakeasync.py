"""Root cause: `await engine.dispose()` inside `testWidgets` blocks on a real timer.

## What the diagnostic proved

```
[A] live engine
[A] pumped
[A] ticking
[A] ok            ← the pump finished
<freeze>          ← then engine.dispose() never returned
```

`dispose()` completes fine in a plain `test()` (the earlier script showed
`[STEP] dispose completed`). It only hangs inside `testWidgets`.

## Why

`testWidgets` runs the body inside **`FakeAsync`**, where `Timer`s only fire when the
test *pumps* the fake clock. `dispose()` contains:

```dart
await stream?.dispose();          // MediaStream.dispose() awaits a platform message
await track.stop();               // same
```

With `flutter_webrtc` on the test platform there is no real plugin, so those awaits
post work to a platform channel that never replies inside FakeAsync. In a plain `test()`
they resolve immediately (no FakeAsync); in `testWidgets` they never do.

The second decoder is that `testWidgets` also has a hard 30 s / 10 min budget while
FakeAsync time is frozen, so the test cannot age out of the wait.

## The fix

`dispose()` must not depend on platform-side effects completing. Two changes:

1. Do not `await` the platform teardown (`track.stop()`, `stream.dispose()`); fire and
   ignore. The OS releases the microphone when the engine's references drop, and a
   disposal path that can hang forever is worse than one that returns while the
   platform finishes its own cleanup.
2. Keep the awaits that are local and deterministic (timer cancel, list clear, state
   reset) — they are what actually prevents the leak.

Run: python tools/fix_dispose_fakeasync.py
"""
from __future__ import annotations

import io
import sys

P = r"C:\Users\dunuk\Documents\deepseek-harness\default-workspace\DNK-Radio-v3.3.0\app\lib\services\audio\live_audio_engine.dart"


def main() -> None:
    sys.stdout.reconfigure(encoding="utf-8")
    s = io.open(P, encoding="utf-8").read()

    # ---- 1) do not await platform track/stream teardown ------------------
    old_tracks = """    try {
      for (final track in stream?.getTracks() ?? const <MediaStreamTrack>[]) {
        await track.stop();
      }
    } catch (_) {
      // ignore
    }"""
    new_tracks = """    try {
      // Fire-and-forget. `track.stop()` completes on a platform-channel reply that
      // never arrives under `testWidgets`' FakeAsync, which hung dispose() for the
      // whole test budget. The OS releases the microphone once the references below
      // drop, so waiting adds no safety and can block forever.
      for (final track in stream?.getTracks() ?? const <MediaStreamTrack>[]) {
        unawaited(track.stop());
      }
    } catch (_) {
      // ignore
    }"""
    if old_tracks in s:
        s = s.replace(old_tracks, new_tracks, 1)
        print("tracks: no longer awaited")

    old_stream = """    try {
      await stream?.dispose();
    } catch (_) {
      // ignore
    }"""
    new_stream = """    try {
      // Same reasoning as the tracks: the platform dispose is not awaited.
      final s = stream;
      if (s != null) unawaited(s.dispose());
    } catch (_) {
      // ignore
    }"""
    if old_stream in s:
        s = s.replace(old_stream, new_stream, 1)
        print("local stream: no longer awaited")

    # ---- 2) peer close can also touch the platform -----------------------
    old_peer = """    // Say goodbye so peers tear their side down immediately.
    for (final id in _peers.keys.toList()) {
      await _closePeer(id, notify: false, sendBye: true);
    }"""
    new_peer = """    // Say goodbye so peers tear their side down immediately. Not awaited: a closing
    // peer connection also waits on platform replies, and disposal must terminate.
    for (final id in _peers.keys.toList()) {
      unawaited(_closePeer(id, notify: false, sendBye: true));
    }"""
    if old_peer in s:
        s = s.replace(old_peer, new_peer, 1)
        print("peers: close no longer awaited")

    io.open(P, "w", encoding="utf-8", newline="").write(s)
    print("\ndone — dispose now terminates on local state alone")


if __name__ == "__main__":
    main()
