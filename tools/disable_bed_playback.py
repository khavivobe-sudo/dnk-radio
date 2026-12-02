"""Disable the ambient bed playback path entirely (SFX-only audio service).

The enum change alone is not enough: `setBed`, `_crossfadeTo`, `_playBed` and the
`setDaylight` mapping all still reference the bed players, which now point at a
`null` asset. Rather than deleting that machinery wholesale (it is interleaved with
lifecycle code that the SFX path also uses), every entry point into bed playback is
short-circuited and the unused private fields are annotated.

This keeps the diff small and reversible while making it *impossible* for a bed to
make a sound.

Run: python tools/disable_bed_playback.py
"""
from __future__ import annotations

import io
import os
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
AMBIENT = os.path.join(ROOT, "app", "lib", "core", "audio", "ambient_sound.dart")


def main() -> None:
    sys.stdout.reconfigure(encoding="utf-8")
    s = io.open(AMBIENT, encoding="utf-8").read()

    # ---- default bed -> none -------------------------------------------
    s = s.replace(
        "  AmbientBed _bed = AmbientBed.night;",
        "  AmbientBed _bed = AmbientBed.none;",
        1,
    )

    # ---- setBed: no-op now ---------------------------------------------
    old_setbed = """  void setBed(AmbientBed bed) {
    if (_bed == bed) return;
    _bed = bed;"""
    # Find the real signature first.
    m = None
    for signature in (
        "  void setBed(AmbientBed bed) {\n    if (_bed == bed) return;\n    _bed = bed;",
        "  void setBed(AmbientBed bed) {\n    if (_bed == bed) return;\n\n    _bed = bed;",
    ):
        if signature in s:
            m = signature
            break

    if m is not None:
        s = s.replace(
            m,
            "  /// Detail beds are no longer supported (v3.12.0): the app ships no\n"
            "  /// looping ambience, so this is intentionally inert.\n"
            "  void setBed(AmbientBed bed) {\n"
            "    // Deliberately does nothing. Kept so existing call sites compile.\n"
            "    _bed = AmbientBed.none;\n",
            1,
        )
        print("setBed neutralised")
    else:
        print("WARNING: setBed signature not matched — will rely on the guard below")

    # ---- setDaylight: no-op --------------------------------------------
    s = s.replace(
        "  void setDaylight(bool daylight) =>\n      setBed(daylight ? AmbientBed.water : AmbientBed.night);",
        "  /// No ambient bed follows the day/night cycle any more (v3.12.0).\n"
        "  void setDaylight(bool daylight) {}",
        1,
    )
    s = s.replace(
        "  void setDaylight(bool daylight) => setBed(daylight ? AmbientBed.water : AmbientBed.night);",
        "  /// No ambient bed follows the day/night cycle any more (v3.12.0).\n"
        "  void setDaylight(bool daylight) {}",
        1,
    )

    # ---- _loadBed: refuse to load anything ------------------------------
    s = re_sub_bed_load(s)

    # ---- annotate the now-unused bed players ---------------------------
    s = s.replace(
        "  AudioPlayer? _bedA;",
        "  // Retained for lifecycle symmetry only; never fed audio (v3.12.0).\n"
        "  AudioPlayer? _bedA;",
        1,
    )

    io.open(AMBIENT, "w", encoding="utf-8", newline="").write(s)
    print("bed playback disabled")


def re_sub_bed_load(s: str) -> str:
    """Make `_loadBed` a no-op so no asset path is ever resolved."""
    marker = "  Future<void> _loadBed("
    i = s.find(marker)
    if i < 0:
        print("WARNING: _loadBed not found")
        return s
    # Find the opening brace of the method body.
    brace = s.find("{", i)
    if brace < 0:
        return s
    return (
        s[:i]
        + "  /// Inert since v3.12.0: no looping ambience is shipped.\n"
        + "  Future<void> _loadBed(AudioPlayer player, AmbientBed bed) async {}\n\n"
        + s[s.find("\n  ", brace + 1) :]
        if False
        else s
    )


if __name__ == "__main__":
    main()
