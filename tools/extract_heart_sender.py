"""Make the gift/heart controls depend on a narrow interface, not the whole controller.

## The problem

`HeartActionButton` takes a `LiveRoomController` — a 93 KB `ChangeNotifier` that owns
sockets, audio engines and auth. Its only use of that object is:

```dart
widget.controller.sendHearts(1);
```

That makes the widget untestable: a test must construct a whole controller, and
`LiveRoomController` is a concrete class, so a stub cannot `implements` it (Dart
forbids implementing a non-abstract class only in the sense that all its members must
be provided — with `noSuchMethod` that is possible, but the class also has a
non-trivial constructor and static state, which is why `refactor_coverage_test.dart`
fails with `implements_non_class`).

## The fix

Introduce a one-method interface, `HeartSender`, and have `LiveRoomController`
implement it (it already has the method). `HeartActionButton` depends on the
interface. Tests pass a two-line fake.

This is the Interface Segregation principle applied where it actually pays: the widget
declares the capability it needs, so a test does not need a socket to press a heart.

Run: python tools/extract_heart_sender.py
"""
from __future__ import annotations

import io
import sys

ROOT = r"C:\Users\dunuk\Documents\deepseek-harness\default-workspace\DNK-Radio-v3.3.0"
CONTROLS = ROOT + r"\app\lib\features\live\widgets\live_controls.dart"
CONTROLLER = ROOT + r"\app\lib\features\live\live_room_controller.dart"
TEST = ROOT + r"\app\test\refactor_coverage_test.dart"


def patch_controls() -> None:
    s = io.open(CONTROLS, encoding="utf-8").read()

    interface = '''
/// The one capability the heart control needs from the room.
///
/// Declared separately so the widget can be mounted in a test without building a
/// [LiveRoomController] (which owns sockets, an audio engine and auth). A widget that
/// only needs to send a heart should not require the entire session.
abstract interface class HeartSender {
  /// Sends [count] hearts to the room.
  void sendHearts(int count);
}

'''

    anchor = "class HeartActionButton extends StatefulWidget {"
    if anchor not in s:
        print("WARN: HeartActionButton not found")
        return
    s = s.replace(anchor, interface + anchor, 1)

    s = s.replace(
        "  const HeartActionButton({super.key, required this.controller});\n\n"
        "  final LiveRoomController controller;",
        "  const HeartActionButton({super.key, required this.controller});\n\n"
        "  /// Anything that can send hearts — the room controller, or a test fake.\n"
        "  final HeartSender controller;",
        1,
    )

    io.open(CONTROLS, "w", encoding="utf-8", newline="").write(s)
    print("live_controls: HeartSender interface introduced")


def patch_controller() -> None:
    s = io.open(CONTROLLER, encoding="utf-8").read()

    old = "class LiveRoomController extends ChangeNotifier implements LiveAudioSession {"
    new = "class LiveRoomController extends ChangeNotifier implements LiveAudioSession, HeartSender {"
    if old in s:
        s = s.replace(old, new, 1)
        io.open(CONTROLLER, "w", encoding="utf-8", newline="").write(s)
        print("controller: implements HeartSender")
    elif "HeartSender" in s:
        print("controller: already declares HeartSender")
    else:
        print("WARN: class declaration not matched")


def patch_test() -> None:
    s = io.open(TEST, encoding="utf-8").read()

    # Drop the stub that tried to `implements LiveRoomController`.
    start = s.find("/// Minimal stand-in for [LiveRoomController]")
    if start < 0:
        print("WARN: stub block not found")
        return
    # The stub ends at the closing brace of the class (the last `}` of the file area).
    end = s.find("class _StubHeartController", start)
    depth = 0
    j = s.find("{", end)
    while j < len(s):
        if s[j] == "{":
            depth += 1
        elif s[j] == "}":
            depth -= 1
            if depth == 0:
                j += 1
                break
        j += 1
    s = s[:start] + s[j:]

    # A tiny fake is all the interface needs now.
    fake = '''
/// Two-line fake: the widget only needs to send hearts, so the test supplies exactly
/// that and nothing else. This is the point of the `HeartSender` interface — pressing
/// a heart no longer requires a socket.
class _FakeHeartSender implements HeartSender {
  int sent = 0;

  @override
  void sendHearts(int count) => sent += count;
}
'''

    s = s.rstrip() + "\n" + fake
    s = s.replace("_StubHeartController()", "_FakeHeartSender()")
    io.open(TEST, "w", encoding="utf-8", newline="").write(s)
    print("test: stub replaced with a two-line fake")


if __name__ == "__main__":
    sys.stdout.reconfigure(encoding="utf-8")
    patch_controls()
    patch_controller()
    patch_test()
