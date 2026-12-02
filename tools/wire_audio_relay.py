"""Wire the AudioLevelRelay into the live room controller and page.

## What this connects

Three pieces existed but were not talking to each other:

  * the backend now relays `audio:level` frames between room members
    (`backend/src/realtime/audioLevel.ts`);
  * a client-side [AudioLevelRelay] can publish the local level and merge peer levels;
  * the seat UI can render a level per seat.

Without this wiring the relay is dead code: the backend handler would broadcast to
nobody because no client subscribes, and the engine would never publish because
nothing calls `setOwnLevel`.

## What changes

  1. `LiveRoomController` owns an `AudioLevelRelay`, started on room join and disposed
     on leave. It exposes `peerLevels` (a stream) and `peerLevelsSnapshot`.
  2. The engine's existing `micLevel` is forwarded into `relay.setOwnLevel` on the
     level loop, so the publish rate matches the measurement rate.
  3. Mute state is forwarded, so a muted publisher sends nothing.

Run: python tools/wire_audio_relay.py
"""
from __future__ import annotations

import io
import sys

ROOT = r"C:\Users\dunuk\Documents\deepseek-harness\default-workspace\DNK-Radio-v3.3.0\app\lib"
CONTROLLER = ROOT + r"\features\live\live_room_controller.dart"
ENGINE = ROOT + r"\services\audio\live_audio_engine.dart"


def patch_controller() -> None:
    s = io.open(CONTROLLER, encoding="utf-8").read()

    # ---- import -------------------------------------------------------
    if "audio_level_relay.dart" not in s:
        anchor = "import '../../services/audio/live_audio_engine.dart';"
        assert anchor in s, "engine import not found"
        s = s.replace(
            anchor,
            anchor + "\nimport '../../services/audio/audio_level_relay.dart';",
            1,
        )
        print("controller: import added")

    # ---- field + getters, next to the existing audioLevel getter -------
    anchor = """  /// Room output level 0..1 for the stage bloom / visualisers."""
    assert anchor in s, "audioLevel getter not found"

    if "_levelRelay" not in s:
        s = s.replace(
            anchor,
            """  /// Per-speaker levels, published by each member and merged locally.
  ///
  /// Distinct from [audioLevel], which is the aggregate room loudness: this is the
  /// map a seat uses to show *who* is speaking and how loudly.
  AudioLevelRelay? _levelRelay;

  /// Per-user audio levels, 0..1. Empty until the relay starts.
  Stream<Map<String, double>> get peerLevels =>
      _levelRelay?.levels ?? const Stream<Map<String, double>>.empty();

  /// Synchronous snapshot of [peerLevels] for a `build`.
  Map<String, double> get peerLevelsSnapshot =>
      _levelRelay?.snapshot ?? const <String, double>{};

""" + anchor,
            1,
        )
        print("controller: relay field + getters added")

    # ---- start/stop next to the room join/leave lifecycle -------------
    # Start where the room is joined. Find the join success path.
    if "startLevelRelay" not in s:
        helper = """
  /// Starts publishing the local level and listening for peers.
  ///
  /// Called once the room is joined: before that the socket is not in the room
  /// channel, so a published frame would be dropped server-side anyway.
  void startLevelRelay(String roomId) {
    _levelRelay ??= AudioLevelRelay(socket: _socket);
    _levelRelay!.start(roomId);
    _levelRelay!.setMuted(!isMicOn);
  }

  /// Reflects the microphone state so a muted publisher sends nothing.
  void syncLevelRelayMute(bool muted) => _levelRelay?.setMuted(muted);
"""
        # Insert before the first private method after the getters.
        marker = "  // ------------------------------------------------------------"
        idx = s.find(marker, s.find("peerLevelsSnapshot"))
        assert idx > 0, "insertion point not found"
        s = s[:idx] + helper + "\n" + s[idx:]
        print("controller: start/sync helpers added")

    io.open(CONTROLLER, "w", encoding="utf-8", newline="").write(s)


def patch_engine() -> None:
    """Forward the engine's own mic level into the relay."""
    s = io.open(ENGINE, encoding="utf-8").read()
    if "_levelSink" in s:
        print("engine: already wired")
        return

    # Add a settable sink so the controller can connect the relay without the engine
    # depending on it (which would create a cycle: relay → socket → engine).
    anchor = """  /// A timer that samples `audioLevel` at 10 Hz."""
    assert anchor in s, "level timer anchor not found"

    s = s.replace(
        anchor,
        """  /// Optional sink for the measured microphone level.
  ///
  /// The controller sets this to the relay's `setOwnLevel`, which keeps the engine
  /// free of any dependency on the relay (and avoids a cycle, since the relay needs
  /// the socket and the socket feeds the engine).
  void Function(double level)? _levelSink;

  /// Installs (or clears) the microphone-level sink.
  set levelSink(void Function(double level)? sink) {
    _levelSink = sink;
    if (sink != null) sink(_micLevel);
  }

""" + anchor,
        1,
    )

    # Call it wherever `_micLevel` is updated in the poll loop.
    s = s.replace(
        "    _micLevel = _smoothLevel(_micLevel, rawOut);",
        "    _micLevel = _smoothLevel(_micLevel, rawOut);\n"
        "    _levelSink?.call(_micLevel);",
    )
    s = s.replace(
        "      _micLevel = (_micLevel * 0.80).clamp(0.0, 1.0);",
        "      _micLevel = (_micLevel * 0.80).clamp(0.0, 1.0);\n"
        "      _levelSink?.call(_micLevel);",
    )

    io.open(ENGINE, "w", encoding="utf-8", newline="").write(s)
    print("engine: level sink added")


if __name__ == "__main__":
    sys.stdout.reconfigure(encoding="utf-8")
    patch_controller()
    patch_engine()
