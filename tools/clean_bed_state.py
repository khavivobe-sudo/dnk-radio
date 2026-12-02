import io
import re
import sys

sys.stdout.reconfigure(encoding="utf-8")

p = r"C:\Users\dunuk\Documents\deepseek-harness\default-workspace\DNK-Radio-v3.3.0\app\lib\core\audio\ambient_sound.dart"
s = io.open(p, encoding="utf-8").read()


def remove_method(src: str, signature_prefix: str) -> str:
    i = src.find(signature_prefix)
    if i < 0:
        return src
    brace = src.find("{", i)
    if brace < 0:
        return src
    depth = 0
    j = brace
    while j < len(src):
        if src[j] == "{":
            depth += 1
        elif src[j] == "}":
            depth -= 1
            if depth == 0:
                break
        j += 1
    if depth != 0:
        return src
    end = j + 1
    while end < len(src) and src[end] == "\n":
        end += 1
    return src[:i] + src[end:]


# Remove the remaining bed lifecycle wrappers; their only callers were the entry
# points already neutralised.
for sig in (
    "  void _resumeBeds() {",
    "  void _stopBeds() {",
    "  Future<void> _fadeOne(",
):
    before = len(s)
    s = remove_method(s, sig)
    if len(s) != before:
        print(f"removed {sig.strip().split('(')[0].split()[-1]}")

# Drop the now-unused player/fade state. Keeping it would only generate
# `unused_field` warnings and imply a bed still exists.
s = s.replace(
    "  // Retained for lifecycle symmetry only; never fed audio (v3.12.0).\n"
    "  AudioPlayer? _bedA;\n"
    "  AudioPlayer? _bedB;\n"
    "  AudioPlayer? _active;\n"
    "  AudioPlayer? _idle;\n",
    "  // v3.12.0: the looping ambience bed is gone, so there are no bed players.\n",
)

s = s.replace(
    "  AmbientBed _bed = AmbientBed.none;\n"
    "  AmbientBed? _playingBed;\n"
    "  Timer? _fade;\n"
    "  int _fadeEpoch = 0;\n",
    "  AmbientBed _bed = AmbientBed.none;\n",
)

# Any leftover disposal loop entries.
s = s.replace(
    "    for (final player in <AudioPlayer?>[_bedA, _bedB, _sfx, ..._heartPool]) {",
    "    for (final player in <AudioPlayer?>[_sfx, ..._heartPool]) {",
)
s = s.replace(
    "    _bedA = _bedB = _active = _idle = _sfx = null;",
    "    _sfx = null;",
)

io.open(p, "w", encoding="utf-8", newline="").write(s)
print("bed state removed")
