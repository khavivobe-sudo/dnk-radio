import io
import sys

sys.stdout.reconfigure(encoding="utf-8")

p = r"C:\Users\dunuk\Documents\deepseek-harness\default-workspace\DNK-Radio-v3.3.0\app\lib\features\gift\painted\painted_registry.dart"
s = io.open(p, encoding="utf-8").read()

# ===========================================================================
# The catalogue moved to six Blender-rendered gifts (v4.0.0).
#
# The 40-odd painted scenes are still on disk — deleting them would be a huge,
# risky diff for zero user-visible benefit — but they must not be reachable any
# more: `sceneFor` / `sceneForEffect` are asked for whatever code the server sends,
# and a stale or spoofed code should resolve to *nothing* rather than to a gift the
# shop no longer sells.
#
# So resolution goes through an explicit allow-list. The six video gifts are not in
# the painted map at all (they play MP4s), so their codes simply resolve to null and
# the host takes the video path — which is exactly right.
# ===========================================================================

old_scene_for = """  static PaintedGiftScene? sceneFor(String code) => _scenes[_normalise(code)];

  static bool has(String code) => _scenes.containsKey(_normalise(code));"""

new_scene_for = """  /// Codes the shop still sells. Everything else is dead, even if a scene for it
  /// is still registered below (the old catalogue is kept for history/preview but
  /// is no longer reachable from a real gift event).
  ///
  /// v4.0.0: every gift is now a pre-rendered MP4, so this list is EMPTY — there
  /// are no code-painted gifts on sale. It is kept as the single place to add a
  /// code back if a painted fallback is ever reintroduced.
  static const Set<String> _sellable = <String>{};

  static PaintedGiftScene? sceneFor(String code) {
    final key = _normalise(code);
    if (_sellable.isNotEmpty && !_sellable.contains(key)) return null;
    return _scenes[key];
  }

  static bool has(String code) {
    final key = _normalise(code);
    if (_sellable.isNotEmpty && !_sellable.contains(key)) return false;
    return _scenes.containsKey(key);
  }"""

assert s.count(old_scene_for) == 1, "sceneFor block not found"
s = s.replace(old_scene_for, new_scene_for, 1)

# `sceneForEffect` must respect the same allow-list: otherwise a gift whose `effect`
# string happens to match an old scene (`painted_hoa_sen`) would resurrect it.
old_effect = """  static PaintedGiftScene? sceneForEffect(String effect) {
    final e = effect.toLowerCase().trim();
    for (final scene in _scenes.values) {
      final code = scene.code;
      if (e == 'painted_$code' || e == 'painted_${_snake(code)}') return scene;
    }
    return null;
  }"""

new_effect = """  static PaintedGiftScene? sceneForEffect(String effect) {
    final e = effect.toLowerCase().trim();
    for (final scene in _scenes.values) {
      final code = scene.code;
      if (e != 'painted_$code' && e != 'painted_${_snake(code)}') continue;
      // Same allow-list as `sceneFor`: an effect name can only resolve to a gift
      // that is actually on sale.
      if (_sellable.isNotEmpty && !_sellable.contains(_normalise(code))) return null;
      return scene;
    }
    return null;
  }"""

assert s.count(old_effect) == 1, "sceneForEffect block not found"
s = s.replace(old_effect, new_effect, 1)

io.open(p, "w", encoding="utf-8", newline="").write(s)
print("painted registry gated by an allow-list (empty = no painted gifts on sale)")
