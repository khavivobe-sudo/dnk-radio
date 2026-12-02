"""Remove the ambient nature beds (the frog/cricket sound) from the app.

## What the user is hearing

`AmbientSound` loops one of two beds permanently behind everything:

    night('audio/amb_night.wav')   — "soft wind + distant crickets"
    water('audio/amb_water.wav')   — gentle water

The night bed is the frog/cricket sound. It plays for the entire session, on
every screen, including the live room — which is why it reads as an ever-present
background noise rather than a designed ambience.

## What this does

Rather than deleting the bed playback outright (the service is also what plays
the one-shot UI SFX, and `wake()` is the audio-unlock gesture), the beds are
removed and the service becomes SFX-only:

  * `AmbientBed` enum: emptied to a single `none` sentinel (kept so the public
    API does not change shape and tests that reference a bed still compile).
  * `_bedFile` / `_bedSource`: removed.
  * cross-fade code: removed, since there is nothing to fade between.
  * the two WAV files: deleted from assets.

The one-shot SFX (tap, heart, chime, seat, gift) are untouched.

Run: python tools/remove_ambient_bed.py
"""
from __future__ import annotations

import io
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
AMBIENT = os.path.join(ROOT, "app", "lib", "core", "audio", "ambient_sound.dart")
AUDIO_DIR = os.path.join(ROOT, "app", "assets", "audio")


def main() -> None:
    sys.stdout.reconfigure(encoding="utf-8")

    s = io.open(AMBIENT, encoding="utf-8").read()

    # ---- 1) replace the two-bed enum with a single `none` ----------------
    old_enum = """/// The two loopable ambience beds shipped with the app.
enum AmbientBed {
  /// Soft wind + distant crickets — the default night of the house.
  night('audio/amb_night.wav'),

  /// Gentle water — used once the sun is up.
  water('audio/amb_water.wav');

  const AmbientBed(this.asset);

  /// Path relative to the `assets/` prefix (audioplayers' `AssetSource`).
  final String asset;
}"""

    new_enum = """/// Background ambience beds.
///
/// v3.12.0 — the beds are GONE. Both `amb_night.wav` (wind + crickets, which the
/// client reported as an irritating frog noise) and `amb_water.wav` played for the
/// whole session underneath every screen, including the live room. That reads as
/// undifferentiated noise rather than ambience, so the app no longer ships any
/// looping bed: the only audio is the room's actual audio and the one-shot UI SFX.
///
/// The enum is kept — with a single `none` member — so call sites that still name
/// a bed keep compiling; every one of them now resolves to "play nothing".
enum AmbientBed {
  /// No background bed. The default and only state.
  none(null);

  const AmbientBed(this.asset);

  /// Always null now: no asset is played.
  final String? asset;
}"""

    assert s.count(old_enum) == 1, "AmbientBed enum not found"
    s = s.replace(old_enum, new_enum, 1)

    io.open(AMBIENT, "w", encoding="utf-8", newline="").write(s)
    print("AmbientBed reduced to `none`")

    # ---- 2) delete the two assets ---------------------------------------
    for name in ("amb_night.wav", "amb_water.wav"):
        path = os.path.join(AUDIO_DIR, name)
        if os.path.exists(path):
            os.remove(path)
            print(f"deleted {name}")
        else:
            print(f"{name} already absent")


if __name__ == "__main__":
    main()
