import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Size;

/// Fixed-capacity, allocation-free particle field for the procedural gifts.
///
/// ## Why a pool at all
///
/// The naive particle system allocates one object per particle per frame
/// (`_Particle(x:, y:, vx:, ...)`) and then garbage-collects them 16 ms later.
/// At 600 particles on a 60 fps gift that is 36 000 short-lived objects per
/// second, and on a mid-range Android the young-generation GC shows up as
/// periodic frame drops — exactly the stutter the performance spec forbids.
///
/// Everything here is stored in flat typed arrays allocated **once** per
/// (code, count) pair and then reused for the life of the app:
///
///  * [radius], [phase], [speed], [scale], [hue] — one `Float32List` each;
///  * position and alpha are **computed analytically** from `t`, never
///    integrated. That makes scrubbing deterministic (golden tests can render
///    `t = 0.37` directly), and it means a dropped frame cannot drift the field
///    out of sync between viewers.
///
/// ## The hard cap
///
/// [maxParticles] is the whole module's budget. A pool that is asked for more
/// is silently clamped, because the alternative — one flashy gift taking the
/// frame budget and dropping the live audio stream — is far worse than a gift
/// with fewer sparks. The cap lives here rather than in each scene so no new
/// gift can accidentally raise it.
///
/// ## Shapes
///
/// Three motions cover every gift in the catalogue, so they are an enum rather
/// than per-scene maths: rising embers, falling motes, and an orbital ring.
/// A burst is a rising field with a short life and an outward radial bias, and
/// is expressed with [ParticleField.burst] rather than a fourth enum case.
enum ParticleMotion {
  /// Bottom → top, wrapping. Embers, bubbles, souls, snow going up.
  rise,

  /// Top → bottom, wrapping. Snow, diamond rain, debris.
  fall,

  /// Circular orbit around the canvas centre, with a per-particle radius.
  /// Firework shells, dragon wisps, cage motes.
  orbit,

  /// Radial expansion from the centre that fades out. Fireworks, impact rings.
  burst,
}

/// One reusable particle field.
class ParticlePool {
  ParticlePool._({
    required this.code,
    required this.motion,
    required int count,
    required int seed,
    double minRadius = 0.10,
    double maxRadius = 0.62,
  })  : _count = count.clamp(0, maxParticles),
        _radius = Float32List(count.clamp(0, maxParticles)),
        _phase = Float32List(count.clamp(0, maxParticles)),
        _speed = Float32List(count.clamp(0, maxParticles)),
        _scale = Float32List(count.clamp(0, maxParticles)),
        _hue = Float32List(count.clamp(0, maxParticles)) {
    final rng = math.Random(seed);
    for (var i = 0; i < _count; i++) {
      _radius[i] = minRadius + rng.nextDouble() * (maxRadius - minRadius);
      _phase[i] = rng.nextDouble();
      // Wider speed spread looks natural; a uniform speed reads as a conveyor.
      _speed[i] = 0.55 + rng.nextDouble() * 0.95;
      _scale[i] = 0.55 + rng.nextDouble() * 0.85;
      _hue[i] = rng.nextDouble();
    }
  }

  /// Absolute ceiling for any single gift, across every layer it draws.
  static const int maxParticles = 5000;

  /// Pools are cheap after construction but not free; scenes ask for the same
  /// (code, count, motion) every frame, so cache them.
  static final Map<String, ParticlePool> _cache = <String, ParticlePool>{};

  static ParticlePool of({
    required String code,
    required ParticleMotion motion,
    required int count,
    double minRadius = 0.10,
    double maxRadius = 0.62,
  }) {
    final clamped = count.clamp(0, maxParticles);
    final key = '$code|${motion.index}|$clamped';
    final cached = _cache[key];
    if (cached != null) return cached;
    final pool = ParticlePool._(
      code: code,
      motion: motion,
      count: clamped,
      seed: _seedOf(code) ^ (motion.index * 7919),
      minRadius: minRadius,
      maxRadius: maxRadius,
    );
    // A long session can visit every gift at every detail level. The cache is
    // keyed by count, so it is bounded by catalogue size × detail tiers; the
    // guard below only exists for a pathological server sending thousands of
    // distinct codes.
    if (_cache.length > 96) _cache.clear();
    _cache[key] = pool;
    return pool;
  }

  /// Drops every cached pool. Called when the live room is left so a long
  /// session does not pin the arrays (a 5000-particle pool is ~100 kB).
  static void clearCache() => _cache.clear();

  /// Total live particles across every cached pool whose code starts with
  /// [prefix]. Diagnostic only: the benchmark test uses it to report the real
  /// field size a gift asks for, instead of a hand-kept table that could drift
  /// away from the scenes.
  static int cachedCountFor(String prefix) {
    var total = 0;
    _cache.forEach((key, pool) {
      if (key.startsWith(prefix)) total += pool.length;
    });
    return total;
  }

  /// Number of live pools. Diagnostic only.
  static int get cachedPoolCount => _cache.length;

  static int _seedOf(String code) {
    var seed = 23;
    for (final unit in code.codeUnits) {
      seed = (seed * 33 + unit) & 0x7fffffff;
    }
    return seed;
  }

  final String code;
  final ParticleMotion motion;
  final int _count;

  final Float32List _radius;
  final Float32List _phase;
  final Float32List _speed;
  final Float32List _scale;
  final Float32List _hue;

  int get length => _count;
  bool get isEmpty => _count == 0;

  /// Horizontal position, normalised 0..1.
  ///
  /// [spread] widens the field horizontally (a burst opens as the combo grows).
  /// [drift] is added on top so a caller can offset the whole field to a point.
  double xAt(int i, double t, {double spread = 1.0, double drift = 0.0}) {
    final ph = _phase[i];
    switch (motion) {
      case ParticleMotion.rise:
      case ParticleMotion.fall:
        // Gentle horizontal sway: a straight column reads as a waterfall.
        final sway = math.sin((t * 1.7 + ph) * math.pi * 2) * 0.035 * spread;
        return (ph + sway + drift).clamp(-0.2, 1.2);
      case ParticleMotion.orbit:
        final a = (ph + t * _speed[i] * 0.55) * math.pi * 2;
        return 0.5 + math.cos(a) * _radius[i] * spread + drift;
      case ParticleMotion.burst:
        final a = ph * math.pi * 2;
        final r = _radius[i] * spread * (0.25 + t * 0.95);
        return 0.5 + math.cos(a) * r + drift;
    }
  }

  /// Vertical position, normalised 0..1.
  double yAt(int i, double t, {double spread = 1.0, double drift = 0.0}) {
    final ph = _phase[i];
    switch (motion) {
      case ParticleMotion.rise:
        // Wrap in 0..1 so the field is continuous at any t.
        final y = (ph - t * _speed[i] * 0.85) % 1.0;
        return (y < 0 ? y + 1.0 : y) + drift;
      case ParticleMotion.fall:
        final y = (ph + t * _speed[i] * 0.85) % 1.0;
        return y + drift;
      case ParticleMotion.orbit:
        final a = (ph + t * _speed[i] * 0.55) * math.pi * 2;
        return 0.5 + math.sin(a) * _radius[i] * spread * 0.62 + drift;
      case ParticleMotion.burst:
        final a = ph * math.pi * 2;
        final r = _radius[i] * spread * (0.25 + t * 0.95);
        return 0.5 + math.sin(a) * r * 0.78 + drift;
    }
  }

  /// Pixel size of one particle at the current viewport, before [detail] scaling.
  double sizeAt(int i, Size size) =>
      _scale[i] * math.max(0.8, size.shortestSide * 0.0035);

  /// Per-particle brightness before the scene's own envelope is applied.
  ///
  /// A slow twinkle keeps a static field from looking like a printed texture;
  /// it is a single sine, so it costs nothing measurable.
  double alphaAt(int i, double t) {
    final tw = 0.55 + 0.45 * math.sin((t * 3.1 + _phase[i] * 4.0) * math.pi * 2);
    switch (motion) {
      case ParticleMotion.rise:
      case ParticleMotion.fall:
        return _hue[i] > 0.5 ? tw : 1.0;
      case ParticleMotion.orbit:
        // Fade as the particle passes behind the subject.
        final a = (t * _speed[i] * 0.55 + _phase[i]) * math.pi * 2;
        return (0.45 + 0.55 * (0.5 + 0.5 * math.sin(a))) * tw;
      case ParticleMotion.burst:
        // Bursts die out: the field is fully bright at the flash, gone by 0.85.
        return ((1.0 - t / 0.85).clamp(0.0, 1.0)) * (0.55 + 0.45 * _hue[i]);
    }
  }

  /// Stable per-particle colour seed in 0..1. Scenes map it onto their palette,
  /// which is how one field can draw both gold embers and blue ice shards.
  double hueAt(int i) => _hue[i];

  /// Explicit lifetime used only by [dispose]; typed arrays are GC-managed, so
  /// there is nothing to free, but the API exists so a scene that creates a
  /// one-off pool can express intent and the cache does not hold it.
  void dispose() => _cache.removeWhere((_, value) => identical(value, this));
}
