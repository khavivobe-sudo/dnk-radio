import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../procedural/particle_pool.dart';
import 'painted_gift_scene.dart';

/// Pháo hoa — 6 s, particle-led.
///
/// Every shell follows the same four beats, offset in time so the sky is never
/// empty: **launch → flash → burst → fall**. Each burst is built from three
/// separate fields rather than one:
///
///   * the **core** (tight, fast, white-hot) — the initial flash of the explosion,
///   * the **shell** (wide, slightly slower, tinted) — the visible fireball,
///   * the **embers** (slow, drag-heavy, long-lived) — what makes it look like
///     burning material rather than a sparkle.
///
/// A single field cannot do this: uniform speed reads as a ring, and uniform
/// colour reads as a sticker. Per-particle variance comes from [ParticlePool],
/// which stores one `Float32List` per attribute and computes position
/// analytically from `t` — no allocation per frame.
///
/// ## Why the sparks are batched
///
/// `drawSpark` is two Skia draws (a gradient halo plus a core disc). Five shells
/// × three fields is up to ~900 sparks, i.e. ~1 800 draws a frame, which is far
/// past what a mid-range phone can do at 60 fps — the same trap the painted kit
/// documents for per-particle `MaskFilter.blur`. So every spark goes into
/// [_SparkBatch], which emits at most sixteen `drawPoints` calls *for the whole
/// frame*. The glow each spark used to carry is replaced by one additive bloom
/// per burst, which is both cheaper and more truthful: a fireball glows as a
/// body, not as a thousand individually-haloed dots.
class FireworksScene extends PaintedGiftScene {
  const FireworksScene();

  @override
  String get code => 'phaohoa';

  @override
  String get name => 'Pháo hoa';

  @override
  int get durationMs => 6000;

  @override
  int get drawBudget => 60;

  // ------------------------------------------------------------------ palette
  static const Color _night = Color(0xFF04050C);
  static const Color _gold = Color(0xFFFFD24A);
  static const Color _red = Color(0xFFFF3B3B);
  static const Color _violet = Color(0xFF8A5CFF);
  static const Color _white = Color(0xFFFFF6E0);

  /// Colour slots the batch can address. Each shell contributes two.
  static const int _slotGold = 0;
  static const int _slotRed = 1;
  static const int _slotViolet = 2;
  static const int _slotWhite = 3;

  /// One shell: when it launches, where it bursts, and its colour pair.
  static const List<_Shell> _shells = <_Shell>[
    // The hero — centre, gold core into red tail.
    _Shell(launchAt: 0.00, burstAt: 0.085, x: 0.50, apex: 0.30, coreSlot: _slotGold, tailSlot: _slotRed, size: 1.0),
    // Two secondary violet bursts, offset in space and time.
    _Shell(launchAt: 0.24, burstAt: 0.33, x: 0.24, apex: 0.36, coreSlot: _slotViolet, tailSlot: _slotWhite, size: 0.62),
    _Shell(launchAt: 0.34, burstAt: 0.43, x: 0.76, apex: 0.33, coreSlot: _slotViolet, tailSlot: _slotGold, size: 0.66),
    // A late gold pair so the 4–5 s window is not empty.
    _Shell(launchAt: 0.52, burstAt: 0.60, x: 0.36, apex: 0.26, coreSlot: _slotGold, tailSlot: _slotWhite, size: 0.55),
    _Shell(launchAt: 0.58, burstAt: 0.66, x: 0.66, apex: 0.24, coreSlot: _slotRed, tailSlot: _slotGold, size: 0.52),
  ];

  static Color colorOfSlot(int slot) {
    switch (slot) {
      case _slotGold:
        return _gold;
      case _slotRed:
        return _red;
      case _slotViolet:
        return _violet;
      default:
        return _white;
    }
  }

  @override
  void paint(Canvas canvas, Size size, double t, PaintedDetail detail) {
    if (size.isEmpty || size.width <= 1 || size.height <= 1) return;
    final opacity = PaintedGiftScene.opacity(t);
    if (opacity <= 0.001) return;

    canvas.saveLayer(Offset.zero & size, Paint()..color = Colors.white.withValues(alpha: opacity));

    final batch = _SparkBatch(size.shortestSide);

    _paintSky(canvas, size);
    _paintStars(batch, size, t, detail);
    // Smoke goes behind the light: it is lit by the burst it trails.
    _paintSmoke(canvas, size, t, detail);

    // Burst bodies first — the sparks must sit on top of their own glow.
    for (final shell in _shells) {
      _paintBurstGlow(canvas, size, t, shell);
    }
    for (final shell in _shells) {
      _collectShell(batch, size, t, detail, shell);
    }
    batch.flush(canvas);

    // A handful of four-point glints, one per burst and one on each rocket
    // head. These are the sharp highlights the eye reads as "explosion"; they
    // are far too expensive per spark, which is why there are eight a frame.
    for (final shell in _shells) {
      _paintHighlights(canvas, size, t, shell);
    }

    _paintVignette(canvas, size);

    canvas.restore();
  }

  void _paintSky(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = ui.Gradient.linear(
          rect.topCenter,
          rect.bottomCenter,
          const [Color(0xFF0A0E22), _night, Color(0xFF06060E)],
          const [0.0, 0.55, 1.0],
        ),
    );
    // Faint city glow along the bottom — the sky is over a place, not over void.
    canvas.drawRect(
      Rect.fromLTWH(0, size.height * 0.78, size.width, size.height * 0.22),
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(0, size.height * 0.78),
          Offset(0, size.height),
          [const Color(0xFF2A1A0E).withValues(alpha: 0.0), const Color(0xFF3A2210).withValues(alpha: 0.34)],
        ),
    );
  }

  void _paintStars(_SparkBatch batch, Size size, double t, PaintedDetail detail) {
    final rng = SceneRng('fireworks-stars');
    final count = detail.scaled(40, 80, 150);
    for (var i = 0; i < count; i++) {
      final x = rng.next() * size.width;
      final y = rng.next() * size.height * 0.72;
      final depth = rng.next();
      final twinkle = 0.5 + 0.5 * math.sin((t * (0.5 + depth * 1.6) + rng.next()) * math.pi * 2);
      batch.add(
        _slotWhite,
        Color.lerp(_white, _violet, depth * 0.5)!,
        (0.14 + 0.34 * depth) * twinkle,
        size.shortestSide * (0.0016 + 0.0018 * depth),
        x,
        y,
      );
    }
  }

  // ----------------------------------------------------------------- smoke
  void _paintSmoke(Canvas canvas, Size size, double t, PaintedDetail detail) {
    final rng = SceneRng('fireworks-smoke');
    final puffs = detail.scaled(5, 8, 11);
    for (var i = 0; i < puffs; i++) {
      final birth = 0.40 + rng.next() * 0.18;
      final life = ((t - birth) / 0.22).clamp(0.0, 1.0);
      if (life <= 0.01 || life >= 0.99) continue;
      final shell = _pickShell(rng);
      final c = Offset(
        size.width * (shell.x + rng.range(-0.14, 0.14)),
        size.height * (shell.apex + rng.range(-0.06, 0.10)),
      );
      final lowered = c + Offset(0, -life * size.height * 0.05);
      final r = size.shortestSide * (0.10 + 0.22 * life) * rng.range(0.7, 1.3);
      final a = math.sin(life * math.pi) * 0.20;
      canvas.drawCircle(
        lowered,
        r,
        Paint()
          ..shader = ui.Gradient.radial(
            lowered,
            r,
            [
              colorOfSlot(shell.coreSlot).withValues(alpha: a * 0.55),
              const Color(0xFF3A3038).withValues(alpha: a * 0.8),
              Colors.transparent,
            ],
            const [0.0, 0.55, 1.0],
          ),
      );
    }
  }

  static _Shell _pickShell(SceneRng rng) => _shells[rng.intRange(0, _shells.length - 1)];

  // ------------------------------------------------------------- burst body
  void _paintBurstGlow(Canvas canvas, Size size, double t, _Shell shell) {
    if (t < shell.burstAt) return;
    final age = (t - shell.burstAt) / (1.0 - shell.burstAt);
    if (age <= 0) return;
    // Classic fireball decay: an instant spike, then a smooth fall. The spike is
    // what makes the explosion feel like a release of energy rather than a fade.
    final spike = (age / 0.10).clamp(0.0, 1.0);
    final decay = math.pow(1 - age, 1.6).toDouble();
    final f = (spike < 1 ? spike : 1.0) * decay;
    if (f <= 0.01) return;

    final c = Offset(size.width * shell.x, size.height * shell.apex);
    final r = size.shortestSide * (0.16 + 0.34 * math.sqrt(age)) * shell.size;
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..blendMode = BlendMode.plus
        ..shader = ui.Gradient.radial(
          c,
          r,
          [
            _white.withValues(alpha: 0.55 * f),
            colorOfSlot(shell.coreSlot).withValues(alpha: 0.26 * f),
            colorOfSlot(shell.tailSlot).withValues(alpha: 0.08 * f),
            Colors.transparent,
          ],
          const [0.0, 0.28, 0.62, 1.0],
        ),
    );
  }

  // ----------------------------------------------------------------- sparks
  void _collectShell(_SparkBatch batch, Size size, double t, PaintedDetail detail, _Shell shell) {
    // ---- launch: a bright rocket climbing, its trail a chain of short streaks
    // along the path it just travelled.
    if (t >= shell.launchAt && t < shell.burstAt) {
      final p = (t - shell.launchAt) / (shell.burstAt - shell.launchAt);
      final head = _rocketAt(size, shell, p);
      for (var k = 0; k < 9; k++) {
        final q0 = (p - (k + 1) * 0.030).clamp(0.0, 1.0);
        final q1 = (p - k * 0.030).clamp(0.0, 1.0);
        final tail = _rocketAt(size, shell, q0);
        final at = _rocketAt(size, shell, q1);
        batch.add(
          _slotGold,
          _gold,
          (1 - k / 9) * 0.75 * p,
          size.shortestSide * 0.0038 * (1 - k * 0.09),
          at.dx,
          at.dy,
          tailX: tail.dx,
          tailY: tail.dy,
        );
      }
      batch.add(_slotWhite, _white, 0.95, size.shortestSide * 0.0075, head.dx, head.dy);
      return;
    }

    if (t < shell.burstAt) return;

    final age = (t - shell.burstAt) / (1.0 - shell.burstAt);
    if (age <= 0) return;
    final c = Offset(size.width * shell.x, size.height * shell.apex);
    final scale = shell.size;

    // Core: tight, fast, white-hot. Delay 0 so it leads the burst.
    _field(
      batch, size, age, c,
      ParticlePool.of(
        code: '${shell.x}-core',
        motion: ParticleMotion.burst,
        count: detail.scaled(40, 80, 120),
        minRadius: 0.02,
        maxRadius: 0.20,
      ),
      shell.coreSlot, _slotWhite, 0.0, scale * 0.9,
    );
    // Shell: the visible fireball.
    _field(
      batch, size, age, c,
      ParticlePool.of(
        code: '${shell.x}-shell',
        motion: ParticleMotion.burst,
        count: detail.scaled(80, 160, 240),
        minRadius: 0.10,
        maxRadius: 0.62,
      ),
      shell.coreSlot, shell.tailSlot, 0.12, scale,
    );
    // Embers: slow, drag-heavy, they drop out of the burst and keep burning.
    _field(
      batch, size, age, c,
      ParticlePool.of(
        code: '${shell.x}-embers',
        motion: ParticleMotion.fall,
        count: detail.scaled(20, 44, 72),
        minRadius: 0.05,
        maxRadius: 0.50,
      ),
      shell.tailSlot, _slotGold, 0.28, scale * 0.72,
      drifty: true,
    );
  }

  static Offset _rocketAt(Size size, _Shell shell, double p) {
    final e = _easeOutQuad(p);
    return Offset(
      size.width * shell.x + math.sin(p * math.pi * 2.2) * size.width * 0.008,
      size.height * (1.02 + (shell.apex - 1.02) * e),
    );
  }

  /// Collects one pooled field at [age] (0..1 of this shell's life).
  void _field(
    _SparkBatch batch,
    Size size,
    double age,
    Offset centre,
    ParticlePool pool,
    int nearSlot,
    int farSlot,
    double delay,
    double spread, {
    bool drifty = false,
  }) {
    final local = ((age - delay) / (1 - delay)).clamp(0.0, 1.0);
    if (local <= 0.001) return;
    final span = size.shortestSide * 1.9;
    // The tail is the particle's own position a moment ago, so every seed gets a
    // streak pointing the way it is actually travelling — outward for a burst,
    // upward for falling embers — with no extra geometry to write.
    final tailT = (local - 0.055).clamp(0.0, 1.0);
    for (var i = 0; i < pool.length; i++) {
      var a = pool.alphaAt(i, local);
      if (drifty) a *= math.sin(local * math.pi);
      if (a <= 0.02) continue;

      final x = (pool.xAt(i, local, spread: spread) - 0.5) * span + centre.dx;
      final y = (pool.yAt(i, local, spread: spread) - 0.5) * span +
          centre.dy +
          (drifty ? local * size.height * 0.16 : 0);
      final tx = (pool.xAt(i, tailT, spread: spread) - 0.5) * span + centre.dx;
      final ty = (pool.yAt(i, tailT, spread: spread) - 0.5) * span +
          centre.dy +
          (drifty ? tailT * size.height * 0.16 : 0);

      final slot = pool.hueAt(i) < 0.45 ? nearSlot : farSlot;
      batch.add(slot, colorOfSlot(slot), a, pool.sizeAt(i, size), x, y, tailX: tx, tailY: ty);
    }
  }

  // -------------------------------------------------------------- highlights
  void _paintHighlights(Canvas canvas, Size size, double t, _Shell shell) {
    if (t >= shell.launchAt && t < shell.burstAt) {
      final head = _rocketAt(size, shell, (t - shell.launchAt) / (shell.burstAt - shell.launchAt));
      _crossGlint(canvas, head, size.shortestSide * 0.012, 0.8);
      return;
    }
    if (t < shell.burstAt) return;
    final age = (t - shell.burstAt) / (1.0 - shell.burstAt);
    // Only for the first third of the burst's life: a glint that outlives the
    // flash looks like a lens artefact.
    if (age <= 0 || age > 0.33) return;
    final fade = 1 - age / 0.33;
    final c = Offset(size.width * shell.x, size.height * shell.apex);
    final rng = SceneRng('glint-${shell.x}');
    for (var i = 0; i < 5; i++) {
      final a = rng.next() * math.pi * 2;
      final d = size.shortestSide * rng.range(0.03, 0.16) * shell.size;
      _crossGlint(
        canvas,
        c + Offset(math.cos(a) * d, math.sin(a) * d * 0.85),
        size.shortestSide * rng.range(0.006, 0.013),
        fade * 0.75,
      );
    }
  }

  /// A four-point star. Two lines and a dot — the cheapest sharp highlight.
  void _crossGlint(Canvas canvas, Offset at, double r, double alpha) {
    if (alpha <= 0.02) return;
    final p = Paint()
      ..color = _white.withValues(alpha: alpha * 0.9)
      ..strokeCap = StrokeCap.round
      ..strokeWidth = math.max(0.7, r * 0.16)
      ..blendMode = BlendMode.plus;
    canvas.drawLine(at + Offset(-r, 0), at + Offset(r, 0), p);
    canvas.drawLine(at + Offset(0, -r), at + Offset(0, r), p);
    canvas.drawCircle(
      at,
      math.max(0.6, r * 0.22),
      Paint()
        ..color = _white.withValues(alpha: alpha)
        ..blendMode = BlendMode.plus,
    );
  }

  void _paintVignette(Canvas canvas, Size size) {
    // Keeps focus centre-frame and hides the edges of the particle fields, which
    // is what stops a wide burst from looking like a flat disc.
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = ui.Gradient.radial(
          Offset(size.width * 0.5, size.height * 0.42),
          size.longestSide * 0.80,
          [Colors.transparent, Colors.black.withValues(alpha: 0.52)],
          const [0.42, 1.0],
        ),
    );
  }
}

/// Batches sparks into one `drawRawPoints` call per (colour, alpha, size) tier.
///
/// Four colour slots × three alpha tiers × two size tiers = at most 24 Skia
/// calls for an entire frame, whatever the particle count. Each key owns a
/// pre-allocated `Float32List`, so there is no per-frame list churn either; the
/// buffer holds more segments than [ParticlePool.maxParticles] allows across all
/// tiers, so it can only overflow if a scene broke the module's own ceiling.
///
/// **Segments, not dots.** A spark with no tail reads as confetti — that was
/// exactly what the first version looked like. Every spark is emitted as a short
/// line from `head` back to `tail`, which costs the same (the buffer already
/// stores two points per segment) and is the single thing that makes a burst
/// read as fire rather than as scattered pixels.
///
/// Alpha and width are quantised. That is deliberate: at 2–5 px the eye cannot
/// resolve finer steps, and a per-spark paint would put us straight back to
/// ~2 000 draws a frame.
class _SparkBatch {
  _SparkBatch(this.shortestSide);

  final double shortestSide;

  static const int _slots = 4;
  static const int _alphaTiers = 3;
  static const int _sizeTiers = 2;
  static const int _keys = _slots * _alphaTiers * _sizeTiers;
  static const double _alphaStep = 1.0 / _alphaTiers;
  static const int _capacity = ParticlePool.maxParticles + 512;

  final List<Float32List> _buf =
      List<Float32List>.generate(_keys, (_) => Float32List(_capacity * 4));
  final List<int> _n = List<int>.filled(_keys, 0);
  final List<Color> _color = List<Color>.filled(_keys, Colors.white);
  final List<double> _alpha = List<double>.filled(_keys, 1.0);
  final List<double> _width = List<double>.filled(_keys, 1.0);

  int _emitted = 0;

  /// Queues one spark from `(tailX, tailY)` to `(x, y)`. A tail equal to the
  /// head gives a round dot (round caps cover the degenerate segment).
  void add(
    int slot,
    Color color,
    double alpha,
    double radius,
    double x,
    double y, {
    double? tailX,
    double? tailY,
  }) {
    if (alpha <= 0.02 || radius <= 0) return;
    final alphaTier = ((alpha / _alphaStep).ceil() - 1).clamp(0, _alphaTiers - 1);
    final sizeTier = radius < shortestSide * 0.0032 ? 0 : 1;
    final key = (slot.clamp(0, _slots - 1) * _alphaTiers + alphaTier) * _sizeTiers + sizeTier;
    final i = _n[key];
    if (i + 4 > _capacity * 4) return; // hard ceiling, never grows mid-frame
    final buf = _buf[key];
    buf[i] = tailX ?? x;
    buf[i + 1] = tailY ?? y;
    buf[i + 2] = x;
    buf[i + 3] = y;
    _n[key] = i + 4;
    _emitted++;
    _color[key] = color;
    _alpha[key] = (alphaTier + 1) * _alphaStep;
    _width[key] = sizeTier == 0
        ? math.max(0.9, shortestSide * 0.0042)
        : math.max(1.5, shortestSide * 0.0084);
  }

  /// Sparks queued this frame. Diagnostic only (the tests assert it stays under
  /// the pool ceiling); it is reset by [flush].
  int get emitted => _emitted;

  void flush(Canvas canvas) {
    for (var k = 0; k < _keys; k++) {
      final n = _n[k];
      if (n == 0) continue;
      canvas.drawRawPoints(
        ui.PointMode.lines,
        Float32List.sublistView(_buf[k], 0, n),
        Paint()
          ..color = _color[k].withValues(alpha: _alpha[k])
          ..strokeWidth = _width[k]
          ..strokeCap = StrokeCap.round
          ..blendMode = BlendMode.plus,
      );
      _n[k] = 0;
    }
    _emitted = 0;
  }
}

/// Timing and palette of one shell.
class _Shell {
  const _Shell({
    required this.launchAt,
    required this.burstAt,
    required this.x,
    required this.apex,
    required this.coreSlot,
    required this.tailSlot,
    required this.size,
  });

  /// Normalised time the rocket leaves the ground.
  final double launchAt;

  /// Normalised time it explodes.
  final double burstAt;

  /// Horizontal position, 0..1 of the canvas.
  final double x;

  /// Burst height, 0..1 from the top.
  final double apex;

  final int coreSlot;
  final int tailSlot;

  /// Relative burst size (1.0 = the hero).
  final double size;
}

/// Quadratic ease-out: fast at the start, slowing into the apex. Used for the
/// rocket, which loses speed to gravity as it climbs.
double _easeOutQuad(double t) {
  final x = t.clamp(0.0, 1.0);
  return 1 - (1 - x) * (1 - x);
}
