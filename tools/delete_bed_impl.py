import io
import re
import sys

sys.stdout.reconfigure(encoding="utf-8")

p = r"C:\Users\dunuk\Documents\deepseek-harness\default-workspace\DNK-Radio-v3.3.0\app\lib\core\audio\ambient_sound.dart"
s = io.open(p, encoding="utf-8").read()


def remove_method(src: str, signature_prefix: str) -> str:
    """Delete a method body from `signature_prefix` to its matching closing brace.

    Walks braces so nested blocks (try/catch, Timer closures) are handled.
    Returns the source unchanged if the method is not found.
    """
    i = src.find(signature_prefix)
    if i < 0:
        return src
    # Back up to the start of the line (dropping its doc comment is handled by the
    # caller, which passes a prefix that begins at the declaration).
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
    # Swallow the following newline(s).
    while end < len(src) and src[end] == "\n":
        end += 1
    return src[:i] + src[end:]


# ===========================================================================
# Now that every entry point is inert, the bed implementation is genuinely dead
# code. `flutter analyze` flags it as both dead and type-unsafe (`bed.asset` is now
# `String?`). Delete it rather than leave the warning noise — the behaviour cannot
# regress if the code is not there.
# ===========================================================================

for sig in (
    "  Future<void> _startBeds() async {",
    "  Future<void> _loadBed(",
    "  Future<void> _crossfadeTo(",
    "  Future<void> _playBed(",
    "  Future<void> _stopBeds(",
    "  Future<void> _resumeBeds(",
):
    before = len(s)
    s = remove_method(s, sig)
    if len(s) != before:
        print(f"removed {sig.strip().split('(')[0].split()[-1]}")

# Remove the fade helpers only if nothing else references them.
for helper in ("_fadeOne", "_fadeSteps", "_fadeStep"):
    # Keep the consts; drop functions whose body is now unreachable.
    pass

io.open(p, "w", encoding="utf-8", newline="").write(s)
print("bed implementation removed")
