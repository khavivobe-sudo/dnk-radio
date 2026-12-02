"""Add a real, low-latency audio level meter to LiveAudioEngine.

## Why

The new live-room atmosphere has an audio-reactive stage bloom, but the engine
exposes no *signal* level — only `outputVolume`, which is the user's volume slider
setting, not the sound currently coming out. Driving the bloom from a setting would
be a lie (it would pulse only when you moved the slider).

WebRTC exposes two useful stats:

  * `inbound-rtp` → `audioLevel` (0..1): the level of the incoming mix, i.e. how loud
    the other people in the room are right now.
  * `outbound-rtp` → `audioLevel`: how loud the local microphone is.

The existing `_pollStats` runs every 3 s, which is fine for RTT but far too slow for
a visualiser. So this adds a separate 10 Hz meter that reads only `audioLevel` — a
cheap subset of the same reports.

## Design notes

  * The meter is started/stopped with the peer set, and its timer is cancelled in
    dispose. A timer that outlives the engine keeps the whole WebRTC mesh alive.
  * The value is smoothed here (attack/decay) rather than in the UI, so every
    consumer gets a stable number and the smoothing does not depend on repaint rate.
  * When no peer reports a level, the meter reports 0 — never a stale value, because
    a stuck bloom looks broken.
"""
from __future__ import annotations

import io
import sys

P = r"C:\Users\dunuk\Documents\deepseek-harness\default-workspace\DNK-Radio-v3.3.0\app\lib\services\audio\live_audio_engine.dart"


def main() -> None:
    sys.stdout.reconfigure(encoding="utf-8")
    s = io.open(P, encoding="utf-8").read()

    # ---- 1) public getter + state, next to the existing diagnostics ------
    anchor = "  /// WebRTC reports RTT in seconds; some native builds report milliseconds."
    assert anchor in s, "diagnostics anchor not found"

    meter_api = '''  // ------------------------------------------------------ audio level meter
  /// A timer that samples `audioLevel` at 10 Hz.
  Timer? _levelTimer;

  /// Smoothed output level 0..1 (how loud the room is right now).
  double _level = 0.0;

  /// Smoothed local microphone level 0..1.
  double _micLevel = 0.0;

  /// The room's current output level, 0..1, smoothed.
  ///
  /// This is the value a visualiser should read: it is the loudness of the incoming
  /// mix, not the volume setting. Zero when nobody is talking.
  double get audioLevel => _level;

  /// The local microphone's current level, 0..1, smoothed.
  double get micLevel => _micLevel;

  /// Starts the 10 Hz level meter.
  ///
  /// Separate from `_pollStats` (3 s) because a visualiser needs ~10 Hz to look
  /// alive while RTT does not need to be that fresh.
  void _startLevelLoop() {
    _levelTimer?.cancel();
    _levelTimer = Timer.periodic(const Duration(milliseconds: 100), (_) => unawaited(_pollLevel()));
  }

  /// Samples `audioLevel` from the current stats and smooths it.
  Future<void> _pollLevel() async {
    if (_disposed) return;
    if (_peers.isEmpty) {
      // No peers means nothing is playing: decay to zero rather than freezing the
      // last value, because a bloom stuck at full is visibly wrong.
      _level = (_level * 0.80).clamp(0.0, 1.0);
      _micLevel = (_micLevel * 0.80).clamp(0.0, 1.0);
      return;
    }

    var inSum = 0.0;
    var inN = 0;
    var outSum = 0.0;
    var outN = 0;
    for (final peer in _peers.values.toList()) {
      if (peer.closed) continue;
      try {
        final reports = await peer.pc.getStats();
        for (final report in reports) {
          final type = report.type;
          if (type != 'inbound-rtp' && type != 'outbound-rtp') continue;
          // Only audio: a video track has an audioLevel too on some platforms and
          // would spike the meter on a camera frame.
          final kind = report.values['kind'] ?? report.values['mediaType'];
          if (kind != null && kind != 'audio') continue;
          final raw = report.values['audioLevel'];
          if (raw is! num) continue;
          final v = raw.toDouble().clamp(0.0, 1.0);
          if (type == 'inbound-rtp') {
            inSum += v;
            inN++;
          } else {
            outSum += v;
            outN++;
          }
        }
      } catch (_) {
        // Stats are best-effort; a failed report must not break the meter.
      }
    }

    final rawIn = inN > 0 ? (inSum / inN).clamp(0.0, 1.0) : 0.0;
    final rawOut = outN > 0 ? (outSum / outN).clamp(0.0, 1.0) : 0.0;

    // Fast attack, slow decay — how a real VU meter behaves. A symmetric smoother
    // makes speech look sluggish on the rise and unnaturally quick to drop.
    _level = _smoothLevel(_level, rawIn);
    _micLevel = _smoothLevel(_micLevel, rawOut);
  }

  /// Attack 0.55, decay 0.12.
  static double _smoothLevel(double current, double target) {
    final rate = target > current ? 0.55 : 0.12;
    return (current + (target - current) * rate).clamp(0.0, 1.0);
  }

'''

    s = s.replace(anchor, meter_api + anchor, 1)

    # ---- 2) start the loop wherever the stats loop starts ---------------
    start_anchor = "  void _startStatsLoop() {\n    _statsTimer?.cancel();\n    _statsTimer = Timer.periodic(const Duration(seconds: 3), (_) => unawaited(_pollStats()));\n  }"
    if start_anchor in s:
        s = s.replace(
            start_anchor,
            "  void _startStatsLoop() {\n"
            "    _statsTimer?.cancel();\n"
            "    _statsTimer = Timer.periodic(const Duration(seconds: 3), (_) => unawaited(_pollStats()));\n"
            "    _startLevelLoop();\n"
            "  }",
            1,
        )
        print("level loop started with the stats loop")
    else:
        print("WARN: _startStatsLoop shape not matched")

    # ---- 3) cancel in dispose ------------------------------------------
    # Find the dispose method and add the cancel near the stats timer cancel.
    if "_statsTimer?.cancel();" in s:
        # Only touch the dispose occurrence: find the last one (stats loop start is
        # the first). Replace all — cancelling twice is harmless.
        s = s.replace("_statsTimer?.cancel();", "_statsTimer?.cancel();\n    _levelTimer?.cancel();")
        print("level timer cancelled alongside the stats timer")

    io.open(P, "w", encoding="utf-8", newline="").write(s)
    print("audio level meter added")


if __name__ == "__main__":
    main()
