import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../post_process.dart';

import '../../../core/models/models.dart';
import '../dnk_universe_mask_overlay.dart';
import '../gift_banner.dart';
import '../gift_safe_zone.dart';
import 'dnk_universe_scene.dart';

/// Painted (code-drawn) gift effects — tier 4 of the gift contract.
///
/// The client rejected the offline-rendered WebP sprites ("không khác gì cục
/// nhựa"): flat-lit blobs with no depth. Every scene here is drawn with
/// [CustomPainter] instead, layered background → mid → particles → bloom so the
/// result reads as illustration rather than as a plastic toy.
///
/// Contract (unchanged from `gift_effect_host.dart` docs):
///  * total wall time == the gift's `durationMs` (the player owns that clock);
///  * `MediaQuery.disableAnimations` → calm static banner, never a frozen frame;
///  * everything is disposed, nothing touches the network in `paint()`;
///  * a low-end device gets fewer particles, not a white screen.
///
/// How the three detail levels are chosen: see [_Detail.forSize]. The threshold
/// is the *shortest* screen side, because a gift covers the whole viewport and a
/// short side is the best proxy for "how many pixels can we afford".

/// How heavy a scene is allowed to be on the current device.
enum PaintedDetail {
  /// Cheap: no blur, few particles, no reflections. Used on small/low-end.
  low,

  /// Balanced: blur on the hero only, moderate particle count.
  medium,

  /// Full: large canvas, all layers.
  high;

  static PaintedDetail forSize(Size size, {required bool reduceMotion}) {
    if (reduceMotion) return PaintedDetail.low;
    final shortSide = math.min(size.width, size.height);
    if (shortSide < 380) return PaintedDetail.low;
    if (shortSide < 620) return PaintedDetail.medium;
    return PaintedDetail.high;
  }

  int scaled(int low, int medium, int high) {
    switch (this) {
      case PaintedDetail.low:
        return low;
      case PaintedDetail.medium:
        return medium;
      case PaintedDetail.high:
        return high;
    }
  }

  bool get blurAllowed => this != PaintedDetail.low;
}

/// One painted gift scene: a pure painter plus the metadata the host needs.
///
/// A scene is stateless. All animation state lives in the single
/// [AnimationController] owned by [PaintedGiftPlayer]; the painter reads the
/// normalised progress `t ∈ [0, 1]` and draws the frame for it. That keeps the
/// scenes testable (hand a value to `paint`, compare pixels) without needing a
/// running ticker.
abstract class PaintedGiftScene {
  const PaintedGiftScene();

  /// Gift code this scene renders (matches the backend catalog).
  String get code;

  /// Human name, used by the preview page.
  String get name;

  /// Total wall time the animation should run for.
  int get durationMs;

  /// Paints one frame at normalised time [t] (0 = start, 1 = end).
  void paint(Canvas canvas, Size size, double t, PaintedDetail detail);

  /// Cheap approximation of how many draw calls one frame costs, for the QA
  /// budget in the spec (≤ 60 path draws/frame). Not used at runtime.
  int get drawBudget;

  /// When true, this scene is authored as a **transparent-background vector
  /// overlay** (TikTok / Bigo YYEVA style): `_ScenePainter` skips opaque shadow
  /// lift, dark vignette, and full-screen dissolve washes so the Live Room
  /// seats and chat stay crystal clear behind the effect.
  bool get transparentBackdrop => false;

  /// When true, `_ScenePainter` translates & frames the scene into
  /// [LivestreamSafeZone.rectFor] (excluding Top 12%, Bottom 34%, Right 12%)
  /// so vector fallback scenes strictly respect the 9:16 Livestream Safe Zone.
  bool get frameToSafeZone => false;

  /// Convenience: the arc of the effect — appear (0→25 %), live (25→75 %),
  /// dissolve (75→100 %). Scenes use it so every gift has the same shape of
  /// motion and never "pops" in or out.
  static double entrance(double t) => (t / 0.25).clamp(0.0, 1.0);

  static double exit(double t) => (1.0 - (t - 0.75) / 0.25).clamp(0.0, 1.0);

  static double live(double t) => ((t - 0.25) / 0.5).clamp(0.0, 1.0);

  /// Overall opacity envelope: fade in over the first 12 %, out over the last
  /// 18 %. Returned separately from the motion so a scene can draw a solid core
  /// while its outer glow fades.
  static double opacity(double t) {
    if (t <= 0) return 0.0;
    if (t < 0.12) return Curves.easeOut.transform(t / 0.12);
    if (t > 0.82) return Curves.easeIn.transform((1.0 - t) / 0.18);
    return 1.0;
  }
}

// =============================================================================
// PLAYER — owns the clock, the RepaintBoundary and the reduce-motion fallback.
// =============================================================================

/// Plays one [PaintedGiftScene] full-screen for its `durationMs`.
class PaintedGiftPlayer extends StatefulWidget {
  const PaintedGiftPlayer({
    super.key,
    required this.scene,
    required this.event,
    this.durationMs,
    this.onFinished,
  });

  final PaintedGiftScene scene;

  /// The event that triggered the gift (used for the banner in calm mode).
  final GiftEvent event;

  /// Overrides the scene duration (the host may cap it on a busy stage).
  final int? durationMs;

  /// Called once when the animation reached its end.
  final VoidCallback? onFinished;

  @override
  State<PaintedGiftPlayer> createState() => _PaintedGiftPlayerState();
}

class _PaintedGiftPlayerState extends State<PaintedGiftPlayer>
    with SingleTickerProviderStateMixin {
  late final int _durationMs = widget.durationMs ?? widget.scene.durationMs;
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: _durationMs),
  );

  @override
  void initState() {
    super.initState();
    _c.addStatusListener(_onStatus);
    _c.forward(from: 0);
  }

  void _onStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed) widget.onFinished?.call();
  }

  @override
  void dispose() {
    _c.removeStatusListener(_onStatus);
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (reduce) return _PaintedCalmMoment(event: widget.event);

    return LayoutBuilder(
      builder: (context, constraints) {
        final size = Size(constraints.maxWidth, constraints.maxHeight);
        final detail = PaintedDetail.forSize(size, reduceMotion: reduce);
        return RepaintBoundary(
          child: AnimatedBuilder(
            animation: _c,
            builder: (context, _) {
              final t = _c.value;
              return Stack(
                fit: StackFit.expand,
                children: [
                  // The scene itself.
                  CustomPaint(
                    painter: _ScenePainter(
                      scene: widget.scene,
                      t: t,
                      detail: detail,
                    ),
                    isComplex: true,
                    willChange: true,
                    size: Size.infinite,
                  ),
                  if (widget.scene.code == DnkUniverseMaskSpec.code) ...[
                    Positioned(
                      top: LivestreamSafeZone.rectFor(size).top + 6,
                      left: LivestreamSafeZone.rectFor(size).left,
                      right: size.width - LivestreamSafeZone.rectFor(size).right,
                      child: IgnorePointer(
                        child: Opacity(
                          opacity: PaintedGiftScene.opacity(t),
                          child: Center(
                            child: Image.asset(
                              DnkUniverseVectorScene.badgeAssetPath,
                              width: 60,
                              height: 60,
                              fit: BoxFit.contain,
                              errorBuilder: (_, __, ___) =>
                                  const SizedBox.shrink(),
                            ),
                          ),
                        ),
                      ),
                    ),
                    DnkUniverseMaskOverlay(
                      event: widget.event,
                      elapsedSec: t * (_durationMs / 1000.0),
                    ),
                  ],
                  // Name + sender card, strictly inside Safe Zone for transparent YYEVA scenes
                  // so it never obscures the bottom 34% live chat & interaction rail.
                  Positioned(
                    left: widget.scene.transparentBackdrop
                        ? LivestreamSafeZone.rectFor(size).left
                        : 16,
                    right: widget.scene.transparentBackdrop
                        ? size.width - LivestreamSafeZone.rectFor(size).right
                        : 16,
                    bottom: widget.scene.transparentBackdrop
                        ? LivestreamSafeZone.bannerBottomInset(size)
                        : 92,
                    child: IgnorePointer(
                      child: Opacity(
                        opacity: PaintedGiftScene.opacity(t),
                        child: Center(child: GiftBanner.fromEvent(widget.event)),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        );
      },
    );
  }
}

class _ScenePainter extends CustomPainter {
  _ScenePainter({required this.scene, required this.t, required this.detail});

  final PaintedGiftScene scene;
  final double t;
  final PaintedDetail detail;

  @override
  void paint(Canvas canvas, Size size) {
    // A gift can land while the room is still laying out (0×0) or in a tiny
    // split-screen window. A zero-size canvas makes every normalised division
    // (x / width) produce NaN, and `Canvas.drawCircle(NaN)` throws in debug —
    // which would take the whole live room down. Nothing to draw anyway.
    if (size.isEmpty || !size.width.isFinite || !size.height.isFinite) return;
    if (size.width <= 1 || size.height <= 1) return;
    canvas.save();
    if (scene.transparentBackdrop) {
      // Transparent YYEVA/VAP-style vector scene: paint directly over the Live Room
      // with zero dark lift, vignette, or opaque dissolve backdrop.
      if (scene.frameToSafeZone) {
        final safe = LivestreamSafeZone.rectFor(size);
        canvas.translate(safe.left, safe.top);
        scene.paint(canvas, safe.size, t, detail);
      } else {
        scene.paint(canvas, size, t, detail);
      }
      canvas.restore();
      return;
    }
    // ---- cinematic finish (v3.10) -------------------------------------
    //
    // Every gift goes through the same post-process: entrance flash → scene →
    // bloom / colour grade / vignette / grain → exit dissolve. Doing it here means
    // a scene author only has to draw the subject; the finish is automatic and
    // identical across the catalogue.
    final grade = giftGradeForCode(scene.code);
    canvas.saveLayer(Offset.zero & size, Paint());
    giftPostProcess.entranceFlash(canvas, size, t, grade.gain);
    scene.paint(canvas, size, t, detail);
    giftPostProcess.apply(
      canvas,
      size,
      grade,
      t: t,
      // The low tier keeps the grade and vignette (they are nearly free) but drops
      // the bloom and grain, which are the only steps that cost real time.
      bloom: detail != PaintedDetail.low,
      grain: detail != PaintedDetail.low,
      aberration: detail == PaintedDetail.high,
    );
    giftPostProcess.exitDissolve(canvas, size, t, grade.gain);
    canvas.restore();
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _ScenePainter old) =>
      old.t != t || old.scene != scene || old.detail != detail;
}

/// Reduced-motion fallback: a calm card over a dimmed room, exactly like the
/// host's own `_ReducedMotionMoment` so the two paths look the same.
class _PaintedCalmMoment extends StatelessWidget {
  const _PaintedCalmMoment({required this.event});

  final GiftEvent event;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.maybeOf(context);
    final top = (media?.padding.top ?? 0) + 16;
    return ColoredBox(
      color: Colors.black.withValues(alpha: 0.55),
      child: Align(
        alignment: Alignment.topCenter,
        child: Padding(
          padding: EdgeInsets.fromLTRB(16, top, 16, 0),
          child: GiftBanner.fromEvent(event),
        ),
      ),
    );
  }
}

// =============================================================================
// REUSABLE PAINTING HELPERS
//
// These are the difference between "shapes on a canvas" and an illustration:
// soft glows, metallic gradients, depth haze and additive light. Every scene
// builds on them so the five gifts share one visual language.
// =============================================================================

/// Palette + light helpers shared by the painted scenes.
abstract final class PaintedPalette {
  static const Color night = Color(0xFF07060C);
  static const Color deepInk = Color(0xFF0B0A14);

  static Paint glow(Color color, double radius, {double blur = 18, double alpha = 1.0}) {
    return Paint()
      ..color = color.withValues(alpha: alpha)
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, blur)
      ..style = PaintingStyle.fill;
  }

  static Paint additive(Color color, {double alpha = 1.0}) {
    return Paint()
      ..color = color.withValues(alpha: alpha)
      ..blendMode = BlendMode.plus;
  }

  static Paint stroke(Color color, double width, {double alpha = 1.0}) {
    return Paint()
      ..color = color.withValues(alpha: alpha)
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
  }

  /// Radial falloff with several stops — the cheapest convincing glow.
  static Paint radialGlow(
    List<Color> colors,
    Offset center,
    double radius, {
    List<double>? stops,
  }) {
    return Paint()
      ..shader = ui.Gradient.radial(
        center,
        radius,
        colors,
        stops,
        TileMode.clamp,
      );
  }

  /// Metal / silk: dark edge → mid tone → near-white highlight → base.
  static Shader metal(
    Rect rect,
    List<Color> colors, {
    List<double>? stops,
    Alignment from = Alignment.topLeft,
    Alignment to = Alignment.bottomRight,
  }) {
    return ui.Gradient.linear(
      from.withinRect(rect),
      to.withinRect(rect),
      colors,
      stops,
    );
  }

  /// Drop a soft elliptical shadow under a subject (grounds it in the scene).
  static void groundShadow(
    Canvas canvas,
    Offset center,
    double width,
    double alpha, {
    double heightFactor = 0.20,
  }) {
    canvas.drawOval(
      Rect.fromCenter(
        center: center,
        width: width,
        height: width * heightFactor,
      ),
      radialGlow(
        [Colors.black.withValues(alpha: alpha), Colors.black.withValues(alpha: 0)],
        center,
        width * 0.55,
        stops: const [0.0, 1.0],
      ),
    );
  }

  /// Atmospheric haze: a wide, very soft band. Layers of this create depth.
  static void haze(
    Canvas canvas,
    Rect rect,
    Color color,
    double alpha, {
    bool horizontal = true,
  }) {
    final colors = [
      color.withValues(alpha: 0),
      color.withValues(alpha: alpha),
      color.withValues(alpha: 0),
    ];
    canvas.drawRect(
      rect,
      Paint()
        ..shader = ui.Gradient.linear(
          horizontal
              ? Offset(rect.left, rect.center.dy)
              : Offset(rect.center.dx, rect.top),
          horizontal
              ? Offset(rect.right, rect.center.dy)
              : Offset(rect.center.dx, rect.bottom),
          colors,
          const [0.0, 0.5, 1.0],
        ),
    );
  }
}

/// Deterministic RNG so a scene looks identical on every viewer's device (and
/// so golden tests are stable). Seeded from the gift code.
class SceneRng {
  SceneRng(String code) : _r = math.Random(_seedOf(code));

  final math.Random _r;

  static int _seedOf(String code) {
    var seed = 17;
    for (final unit in code.codeUnits) {
      seed = (seed * 31 + unit) & 0x7fffffff;
    }
    return seed;
  }

  double next() => _r.nextDouble();

  double range(double a, double b) => a + _r.nextDouble() * (b - a);

  int intRange(int a, int b) => a + _r.nextInt(b - a + 1);

  T pick<T>(List<T> items) => items[_r.nextInt(items.length)];
}

// =============================================================================
// PARTICLE PRIMITIVES
// =============================================================================

/// A single drifting mote (firefly, snowflake, ember, star).
class Mote {
  Mote({
    required this.baseX,
    required this.baseY,
    required this.speed,
    required this.size,
    required this.phase,
    required this.sway,
  });

  /// Normalised 0..1 positions inside the canvas.
  final double baseX;
  final double baseY;

  /// Vertical travel per unit progress (negative = rising).
  final double speed;
  final double size;
  final double phase;
  final double sway;

  Offset positionAt(double t, Size size) {
    final y = (baseY + speed * t) % 1.0;
    final x = baseX + math.sin((t * 2 + phase) * math.pi * 2) * sway;
    return Offset(x * size.width, y * size.height);
  }
}

/// Draws a soft round light with a bright core — the "additive spark" every
/// scene uses for fireflies/embers/stars.
///
/// **Performance note (measured, not guessed):** the first implementation gave
/// every spark a `MaskFilter.blur`, which is *catastrophically* slow when a
/// scene draws 100+ sparks per frame — the CPU rasteriser allocates and blurs a
/// separate layer per spark, and a single gift frame took seconds in the test
/// harness. A radial-gradient sprite is a single draw with no offscreen layer, it
/// looks near-identical at these sizes, and it keeps the whole effect inside the
/// frame budget on a mid-range phone. Reserve `MaskFilter` for the handful of
/// large, one-per-frame glows (hero rim light, moon halo).
void drawSpark(
  Canvas canvas,
  Offset center,
  double radius,
  Color color,
  double alpha, {
  bool additive = true,
  bool blur = true,
}) {
  if (alpha <= 0.01 || radius <= 0) return;

  if (blur) {
    // Cheap glow: one radial-gradient disc instead of a blurred layer.
    canvas.drawCircle(
      center,
      radius * 3.2,
      Paint()
        ..shader = ui.Gradient.radial(
          center,
          radius * 3.2,
          [
            color.withValues(alpha: alpha * 0.34),
            color.withValues(alpha: alpha * 0.10),
            color.withValues(alpha: 0),
          ],
          const [0.0, 0.42, 1.0],
        )
        ..blendMode = additive ? BlendMode.plus : BlendMode.srcOver,
    );
  }
  canvas.drawCircle(
    center,
    radius,
    Paint()
      ..color = Color.lerp(color, Colors.white, 0.55)!.withValues(alpha: alpha)
      ..blendMode = additive ? BlendMode.plus : BlendMode.srcOver,
  );
}


// =============================================================================
// Shared cinematic finish (v3.10)
// =============================================================================

/// One shared instance: [GiftPostProcess] is stateless, so allocating per frame
/// would be wasteful on a 60 fps path.
const GiftPostProcess giftPostProcess = GiftPostProcess();

/// The film stock each gift is graded with.
///
/// Grouping by palette is what makes the catalogue feel curated: every cold gift
/// shares the moonlit stock, every fiery one the warm stock, and so on. A gift
/// with no entry gets the neutral warm stock.
GiftGrade giftGradeForCode(String code) {
  switch (code) {
    // Cold, glassy, lunar.
    case 'tinhthe':
    case 'kimcuong':
    case 'bienthung':
    case 'xoayoc':
    case 'thanhlau':
    case 'hangngamua':
      return GiftGrade.moonlit;

    // Deep space.
    case 'hanhtinh':
    case 'hoden':
    case 'tinhtoi':
    case 'diaucau':
    case 'dentroi':
      return GiftGrade.cosmic;

    // Fire, gold and molten metal.
    case 'khoidiem':
    case 'nutthat':
    case 'vuongmien':
    case 'phuongbay':
    case 'phuonghoang':
    case 'phaohoa':
      return GiftGrade.fiery;

    // Spring, blossom and soft daylight.
    case 'muavu':
    case 'hoasen':
    case 'anhdau':
    case 'hangnga':
    case 'canhdong':
      return GiftGrade.dawn;

    // Everything else: neutral warm film.
    default:
      return GiftGrade.warm;
  }
}
