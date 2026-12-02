import io
import sys

sys.stdout.reconfigure(encoding="utf-8")

p = r"C:\Users\dunuk\Documents\deepseek-harness\default-workspace\DNK-Radio-v3.3.0\app\lib\core\audio\ambient_sound.dart"
s = io.open(p, encoding="utf-8").read()
orig = s

# ===========================================================================
# Remove the looping ambience entirely; keep the SFX path untouched.
#
# The bed machinery (two cross-fading players, setBed, setDaylight, _crossfadeTo,
# _playBed, _resumeBeds) is interleaved with lifecycle code the SFX path uses, so
# it is neutralised at each ENTRY point rather than deleted. Nothing can reach an
# audio asset for a bed any more, and the diff stays reviewable.
# ===========================================================================

# 1) default + state
s = s.replace("  AmbientBed _bed = AmbientBed.night;", "  AmbientBed _bed = AmbientBed.none;")

# 2) setBed -> inert
s = s.replace(
    """  /// Switches the space bed (cross-faded).
  void setBed(AmbientBed bed) {
    if (_bed == bed) return;
    _bed = bed;
    if (_started && !_muted && !_backgrounded && _playingBed != bed) {
      unawaited(_crossfadeTo(bed));
    }
  }

  /// `true` while the house is in daylight → water; otherwise crickets.
  void setDaylight(bool daylight) =>
      setBed(daylight ? AmbientBed.water : AmbientBed.night);""",
    """  /// Switch the ambient bed.
  ///
  /// v3.12.0 — INERT. The app no longer ships a looping ambience bed: the client
  /// reported the night bed (`amb_night.wav`, wind + distant crickets) as an
  /// irritating frog noise that played under every screen, including the live
  /// room. All audio now comes from the room itself plus the one-shot UI SFX.
  ///
  /// Kept (rather than deleted) so existing call sites still compile; it always
  /// resolves to "no bed".
  void setBed(AmbientBed bed) {
    _bed = AmbientBed.none;
  }

  /// Previously mapped day/night onto the water/cricket beds. Now a no-op.
  void setDaylight(bool daylight) {
    // No ambient bed follows the day/night cycle any more (v3.12.0).
  }""",
)

# 3) wake(): stop starting the beds
s = s.replace(
    """    _started = true;
    unawaited(_startBeds());
    unawaited(precacheSfx());""",
    """    _started = true;
    // No ambient bed to start (v3.12.0): waking only unlocks + caches the SFX.
    unawaited(precacheSfx());""",
)

# 4) setMuted: no beds to stop/resume
s = s.replace(
    """    if (muted) {
      _stopBeds();
      unawaited(_stopAllSfx());
    } else {
      _resumeBeds();
    }""",
    """    if (muted) {
      unawaited(_stopAllSfx());
    }""",
)

# 5) Guard the internal bed functions so nothing can slip through. Each becomes a
#    no-op if it still exists; if a later refactor renames them the guard simply
#    does not apply, which is safe because the entry points above are inert.
for name in ("_startBeds", "_stopBeds", "_resumeBeds"):
    marker = f"  Future<void> {name}("
    if marker in s:
        i = s.find(marker)
        # Insert an early return right after the opening brace of the body.
        brace = s.find("{", i)
        newline = s.find("\n", brace)
        s = s[:newline] + f"\n    // v3.12.0: no ambient bed — intentionally inert.\n    return;" + s[newline:]

# 6) _playBed guard
marker = "  Future<void> _playBed("
if marker in s:
    i = s.find(marker)
    brace = s.find("{", i)
    newline = s.find("\n", brace)
    s = s[:newline] + "\n    // v3.12.0: no ambient bed — intentionally inert.\n    return;" + s[newline:]

# 7) _crossfadeTo guard
marker = "  Future<void> _crossfadeTo("
if marker in s:
    i = s.find(marker)
    brace = s.find("{", i)
    newline = s.find("\n", brace)
    s = s[:newline] + "\n    // v3.12.0: no ambient bed — intentionally inert.\n    return;" + s[newline:]

assert s != orig, "no changes applied"
io.open(p, "w", encoding="utf-8", newline="").write(s)
print("ambient bed neutralised at every entry point")
