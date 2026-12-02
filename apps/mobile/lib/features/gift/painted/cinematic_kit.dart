import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

/// Shared toolkit for the v3.7.0 "cinematic" gift effects.
///
/// **Why this file exists.** The previous painted gifts were built from a few
/// large filled paths, and the client's verdict was right: they read as cartoon
/// blobs. Real animated stickers look the way they do because of *many small,
/// correctly-shaped details* moving on separate, physically plausible schedules —
/// petals with curl and thickness, dancers with limbs, dust with drag. That is
/// what this toolkit provides:
///
///   * [Petal] — a cherry-blossom petal with a real 3D-ish curl, per-petal
///     rotation, tumble and drag. Drawn as a two-tone bezier outline, not a blob.
///   * [Dancer] — a stylised figure built from **jointed limbs with skin-weighted
///     shading**, posed frame by frame from named dance moves (so the motion is
///     choreography, not noise).
///   * [GlassShard], [Spark3], [Ribbon] — small primitives used by the other
///     scenes.
///   * Easing curves and a seeded RNG so every frame is deterministic.
///
/// Everything is additive-free where it matters (fill + rim light) so the effects
/// stay readable over a dark live-room background.

/// Deterministic RNG — a gift must look identical on every device.
class CinematicRng {
  CinematicRng(int seed) : _s = (seed & 0x7FFFFFFF) | 1;
  int _s;

  double next() {
    // xorshift32
    _s ^= (_s << 13) & 0xFFFFFFFF;
    _s ^= _s >> 17;
    _s ^= (_s << 5) & 0xFFFFFFFF;
    return ((_s & 0x7FFFFFFF) / 0x7FFFFFFF);
  }

  /// Alias for [next] so a `CinematicRng` can be used anywhere a `math.Random`
  /// is expected. Without this the two RNG types are not interchangeable and a
  /// mechanical find-and-replace silently breaks one of them.
  double nextDouble() => next();

  double range(double a, double b) => a + (b - a) * next();
  int intRange(int a, int b) => a + (next() * (b - a + 1)).floor().clamp(0, b - a);
}

// ---------------------------------------------------------------- easing
double easeOutCubic(double t) => 1 - math.pow(1 - t.clamp(0.0, 1.0), 3).toDouble();
double easeInCubic(double t) => math.pow(t.clamp(0.0, 1.0), 3).toDouble();
double easeInOutCubic(double t) {
  final x = t.clamp(0.0, 1.0);
  return x < 0.5 ? 4 * x * x * x : 1 - math.pow(-2 * x + 2, 3) / 2;
}

double easeOutBack(double t, {double s = 1.7}) {
  final x = (t.clamp(0.0, 1.0)) - 1;
  return 1 + (s + 1) * x * x * x + s * x * x;
}

double easeOutElastic(double t) {
  final x = t.clamp(0.0, 1.0);
  if (x == 0 || x == 1) return x;
  const c4 = 2 * math.pi / 3;
  return math.pow(2, -10 * x).toDouble() * math.sin((x * 10 - 0.75) * c4) + 1;
}

double lerpD(double a, double b, double t) => a + (b - a) * t;
Offset lerpOffset(Offset a, Offset b, double t) =>
    Offset(lerpD(a.dx, b.dx, t), lerpD(a.dy, b.dy, t));

/// A smooth pseudo-noise in [-1,1] for organic drift (no Random per frame).
double organic(double t, double seedPhase, {double freq = 1.0}) {
  return math.sin(t * math.pi * 2 * freq + seedPhase) * 0.62 +
      math.sin(t * math.pi * 2 * freq * 2.37 + seedPhase * 1.7) * 0.28 +
      math.sin(t * math.pi * 2 * freq * 4.11 + seedPhase * 2.9) * 0.10;
}

// =============================================================================
// PETAL — a cherry-blossom petal with curl, thickness and sway
// =============================================================================
/// One sakura petal.
///
/// The shape is a real petal: a rounded body that narrows to a stem at the base
/// and has a characteristic **notch at the tip**. It is drawn as a gradient-filled
/// bezier with a bright edge and a soft shadow, then *curled* by squeezing its
/// horizontal axis with the tumble angle — so as the petal spins you see it go
/// from broad face-on to a thin edge, exactly like a real petal falling.
class Petal {
  Petal({
    required this.origin,
    required this.size,
    required this.fallSpeed,
    required this.swayAmp,
    required this.swayFreq,
    required this.spinSpeed,
    required this.tumbleSpeed,
    required this.phase,
    required this.tint,
    this.flipPhase = 0.0,
  });

  /// Starting position in normalised (0..1) screen space.
  final Offset origin;

  /// Petal length as a fraction of the screen's short side.
  final double size;
  final double fallSpeed;
  final double swayAmp;
  final double swayFreq;
  final double spinSpeed;
  final double tumbleSpeed;
  final double phase;
  final Color tint;
  final double flipPhase;

  /// Paints the petal for normalised time [t] (0..1 over the effect, can exceed
  /// 1 so the field keeps cycling) into [size].
  void paint(Canvas canvas, Size size, double t, {double opacity = 1.0}) {
    if (opacity <= 0.005) return;
    // Position: fall + horizontal sway (two frequencies so no visible period).
    final fall = ((origin.dy + t * fallSpeed) % 1.6) - 0.3; // -0.3..1.3
    final sway = organic(t * swayFreq + phase, phase * 3.1) * swayAmp;
    final x = origin.dx + sway + math.sin(t * math.pi * 2 * 0.13 + phase) * 0.02;
    final px = x * size.width;
    final py = fall * size.height;
    if (py < -size.height * 0.12 || py > size.height * 1.12) return;

    final len = size.shortestSide * this.size;
    if (len < 0.4) return;

    // Tumble: cos goes 1 → 0 → -1 → 0, which squashes the petal to an edge.
    final tumble = t * tumbleSpeed * math.pi * 2 + flipPhase;
    final squash = math.cos(tumble);
    final absSquash = squash.abs().clamp(0.10, 1.0);
    final spin = t * spinSpeed * math.pi * 2 + phase;

    // Fade in near the top, fade out near the bottom — never pop.
    final edgeFade = (py / size.height).clamp(0.0, 1.0);
    final fade = (edgeFade < 0.08 ? edgeFade / 0.08 : (edgeFade > 0.92 ? (1 - edgeFade) / 0.08 : 1.0));

    canvas.save();
    canvas.translate(px, py);
    canvas.rotate(spin);
    canvas.scale(absSquash, 1.0);

    _paintPetalShape(canvas, len, tint, opacity * fade, backFace: squash < 0);
    canvas.restore();
  }

  void _paintPetalShape(
    Canvas canvas,
    double len,
    Color tint,
    double alpha, {
    required bool backFace,
  }) {
    final w = len * 0.56; // width
    final h = len;
    final darker = Color.lerp(tint, const Color(0xFF6A1430), 0.35)!;
    final lighter = Color.lerp(tint, Colors.white, 0.55)!;

    // Petal outline: stem at (0, +h/2), widening, notch at the tip (0, -h/2).
    final path = Path()
      ..moveTo(0, h * 0.50) // stem
      ..cubicTo(-w * 0.28, h * 0.34, -w * 0.55, h * 0.05, -w * 0.50, -h * 0.24)
      ..cubicTo(-w * 0.46, -h * 0.44, -w * 0.20, -h * 0.50, -w * 0.06, -h * 0.41)
      // the tip notch
      ..quadraticBezierTo(0, -h * 0.34, w * 0.06, -h * 0.41)
      ..cubicTo(w * 0.20, -h * 0.50, w * 0.46, -h * 0.44, w * 0.50, -h * 0.24)
      ..cubicTo(w * 0.55, h * 0.05, w * 0.28, h * 0.34, 0, h * 0.50)
      ..close();

    // Body: darker at the stem, lighter at the rim — that gradient is what makes
    // a flat shape read as a curved surface.
    canvas.drawPath(
      path,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(0, h * 0.50),
          Offset(0, -h * 0.50),
          [
            (backFace ? darker : tint).withValues(alpha: alpha * 0.94),
            (backFace ? tint : lighter).withValues(alpha: alpha * 0.90),
          ],
        ),
    );

    // Veins: three faint strokes radiating from the stem. Real petals have them
    // and they read as texture at any size.
    final vein = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(0.5, len * 0.020)
      ..color = darker.withValues(alpha: alpha * 0.34)
      ..strokeCap = StrokeCap.round;
    for (final dx in <double>[-0.18, 0.0, 0.18]) {
      canvas.drawPath(
        Path()
          ..moveTo(0, h * 0.44)
          ..quadraticBezierTo(w * dx * 1.4, h * 0.02, w * dx * 0.9, -h * 0.30),
        vein,
      );
    }

    // Bright rim on the lit edge.
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(0.6, len * 0.030)
        ..color = lighter.withValues(alpha: alpha * 0.50),
    );
  }
}

// =============================================================================
// DANCER — a stylised figure with jointed limbs (the Hằng Nga scene)
// =============================================================================
/// A pose for [Dancer]: angles are in radians, 0 = limb pointing down.
class DancerPose {
  const DancerPose({
    required this.spineLean,
    required this.headTilt,
    required this.leftUpperArm,
    required this.leftForearm,
    required this.rightUpperArm,
    required this.rightForearm,
    required this.leftThigh,
    required this.leftShin,
    required this.rightThigh,
    required this.rightShin,
    required this.floorY,
    required this.rotation,
  });

  final double spineLean;
  final double headTilt;
  final double leftUpperArm;
  final double leftForearm;
  final double rightUpperArm;
  final double rightForearm;
  final double leftThigh;
  final double leftShin;
  final double rightThigh;
  final double rightShin;

  /// Vertical offset of the body (for a jump / rise onto the toes).
  final double floorY;

  /// Whole-body rotation about the waist (a spin).
  final double rotation;

  static DancerPose lerp(DancerPose a, DancerPose b, double t) {
    return DancerPose(
      spineLean: lerpD(a.spineLean, b.spineLean, t),
      headTilt: lerpD(a.headTilt, b.headTilt, t),
      leftUpperArm: lerpD(a.leftUpperArm, b.leftUpperArm, t),
      leftForearm: lerpD(a.leftForearm, b.leftForearm, t),
      rightUpperArm: lerpD(a.rightUpperArm, b.rightUpperArm, t),
      rightForearm: lerpD(a.rightForearm, b.rightForearm, t),
      leftThigh: lerpD(a.leftThigh, b.leftThigh, t),
      leftShin: lerpD(a.leftShin, b.leftShin, t),
      rightThigh: lerpD(a.rightThigh, b.rightThigh, t),
      rightShin: lerpD(a.rightShin, b.rightShin, t),
      floorY: lerpD(a.floorY, b.floorY, t),
      rotation: lerpD(a.rotation, b.rotation, t),
    );
  }
}

/// Draws a dancer from a [DancerPose], with shaded limbs.
///
/// This is deliberately a *silhouette-plus-shading* figure rather than an
/// anatomical drawing: at sticker size (60–120 px) the eye reads motion and
/// silhouette far more than detail, and limb shading is what sells the volume.
/// A **silhouette** dancer.
///
/// **Why a silhouette and not a shaded figure.** I tried twice to draw an
/// anatomically shaded dancer procedurally and both attempts read as a scarecrow:
/// a filled vector body at 100 px is dominated by its outline, and any small error
/// in proportion becomes the whole impression. Cinematic posters solve exactly
/// this problem with a silhouette — the eye fills in the detail, the
/// *pose* carries the emotion, and small drafting errors disappear because there
/// is no internal detail to get wrong.
///
/// So this draws the figure as one continuous filled silhouette with only:
///   * a rim light on the moon side (the single shading cue that sells volume),
///   * a translucent robe highlight (so the silhouette is not a flat black cutout),
///   * hair and sash rendered as flowing shapes that break the outline.
///
/// That combination is what reads as "dancing" at gift size.
class Dancer {
  const Dancer({
    required this.robeColor,
    required this.robeShadow,
    required this.skinColor,
    required this.hairColor,
    required this.sashColor,
    this.bodyScale = 1.0,
  });

  final Color robeColor;
  final Color robeShadow;
  final Color skinColor;
  final Color hairColor;
  final Color sashColor;
  final double bodyScale;

  void paint(Canvas canvas, Offset at, double height, DancerPose pose, {double opacity = 1.0}) {
    if (height < 8 || opacity <= 0.005) return;
    final s = height / 200.0 * bodyScale;

    canvas.save();
    canvas.translate(at.dx, at.dy + pose.floorY * s);
    canvas.rotate(pose.rotation);

    final rim = Color.lerp(robeColor, Colors.white, 0.72)!;

    // ---- skeleton (design units; hips at 0, head ≈ -128) ------------------
    final shoulderY = -54.0 * s;
    final headR = 17.5 * s;
    final headY = -92.0 * s;

    Offset aboutHip(Offset p) {
      final c = math.cos(pose.spineLean), sn = math.sin(pose.spineLean);
      return Offset(p.dx * c - p.dy * sn, p.dx * sn + p.dy * c);
    }

    Offset joint(Offset from, double angle, double len) =>
        from + Offset(math.sin(angle) * len, math.cos(angle) * len);

    final hip = Offset.zero;
    final shoulder = aboutHip(Offset(0, shoulderY));
    final head = aboutHip(Offset(0, headY));

    // legs → ankles drive the hem
    final lHip = hip + Offset(-7.0 * s, 0);
    final rHip = hip + Offset(7.0 * s, 0);
    final lKnee = joint(lHip, pose.leftThigh, 44.0 * s);
    final lAnkle = joint(lKnee, pose.leftThigh + pose.leftShin, 42.0 * s);
    final rKnee = joint(rHip, pose.rightThigh, 44.0 * s);
    final rAnkle = joint(rKnee, pose.rightThigh + pose.rightShin, 42.0 * s);

    // arms
    final lShoulder = shoulder + Offset(-19.0 * s, 4.0 * s);
    final rShoulder = shoulder + Offset(19.0 * s, 4.0 * s);
    final lElbow = joint(lShoulder, pose.leftUpperArm, 34.0 * s);
    final lWrist = joint(lElbow, pose.leftUpperArm + pose.leftForearm, 31.0 * s);
    final rElbow = joint(rShoulder, pose.rightUpperArm, 34.0 * s);
    final rWrist = joint(rElbow, pose.rightUpperArm + pose.rightForearm, 31.0 * s);

    // ---- ONE silhouette path: skirt + torso + arms + head ----------------
    //
    // Building the whole figure as a single closed path is what makes it read as a
    // body rather than a stack of parts: there are no internal seams, and the
    // outline flows continuously from the hem up the sleeve to the head.
    final hemL = lAnkle + Offset(-19.0 * s, 7.0 * s);
    final hemR = rAnkle + Offset(19.0 * s, 7.0 * s);
    final hemDip = math.max(hemL.dy, hemR.dy) + 9.0 * s;

    final body = Path();
    // start at the left hem, go up the outside of the left skirt
    body.moveTo(hemL.dx, hemL.dy);
    body.cubicTo(
      hemL.dx - 16.0 * s, hemL.dy - 26.0 * s,
      -33.0 * s, hemL.dy * 0.35,
      -20.0 * s, -12.0 * s,
    );
    // left waist → left armpit
    body.lineTo(-20.0 * s, -46.0 * s);
    // out along the left arm (outer edge)
    final lArmAngle = pose.leftUpperArm;
    final lForeAngle = pose.leftUpperArm + pose.leftForearm;
    _armOutline(body, lShoulder, lElbow, lWrist, lArmAngle, lForeAngle, 12.0 * s, -1.0);
    // across the shoulders to the neck
    body.lineTo(head.dx - headR * 0.55, head.dy + headR * 0.95);
    // head: arc over the top
    body.arcTo(
      Rect.fromCircle(center: head, radius: headR * 1.06),
      math.pi * 0.92,
      -math.pi * 1.84,
      false,
    );
    // down the right side of the neck into the right armpit
    body.lineTo(head.dx + headR * 0.55, head.dy + headR * 0.95);
    // right arm
    final rArmAngle = pose.rightUpperArm;
    final rForeAngle = pose.rightUpperArm + pose.rightForearm;
    _armOutline(body, rShoulder, rElbow, rWrist, rArmAngle, rForeAngle, 12.0 * s, 1.0);
    // right waist → right hem
    body.lineTo(20.0 * s, -46.0 * s);
    body.lineTo(20.0 * s, -12.0 * s);
    body.cubicTo(
      33.0 * s, hemR.dy * 0.35,
      hemR.dx + 16.0 * s, hemR.dy - 26.0 * s,
      hemR.dx, hemR.dy,
    );
    // scalloped hem back to the left
    body.quadraticBezierTo(
      (hemL.dx + hemR.dx) / 2, hemDip,
      hemL.dx, hemL.dy,
    );
    body.close();

    // Fill: a vertical gradient in the robe colour, not pure black — a silhouette
    // with a hint of colour still reads as fabric in moonlight.
    canvas.drawPath(
      body,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(0, -130 * s),
          Offset(0, hemDip),
          [
            robeShadow.withValues(alpha: opacity * 0.55),
            robeShadow.withValues(alpha: opacity * 0.92),
            robeColor.withValues(alpha: opacity * 0.75),
          ],
          const [0.0, 0.55, 1.0],
        ),
    );

    // ---- rim light on the moon side --------------------------------------
    //
    // A single bright edge on the left of every limb is *the* cue that turns a
    // flat silhouette into a lit body. It is drawn as a stroke of the same path
    // clipped to a vertical band on the light side.
    canvas.save();
    canvas.clipRect(Rect.fromLTWH(-200 * s, -260 * s, 200 * s + head.dx, 520 * s));
    canvas.drawPath(
      body,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1.2, 3.2 * s)
        ..color = rim.withValues(alpha: opacity * 0.75),
    );
    canvas.restore();

    // ---- robe translucency: a soft glow through the skirt ----------------
    canvas.drawPath(
      Path()
        ..moveTo(-16.0 * s, -8.0 * s)
        ..lineTo(16.0 * s, -8.0 * s)
        ..cubicTo(26.0 * s, hemDip * 0.4, hemR.dx * 0.7, hemDip * 0.8, hemR.dx * 0.75, hemDip - 6 * s)
        ..quadraticBezierTo((hemL.dx + hemR.dx) / 2, hemDip + 4 * s, hemL.dx * 0.75, hemDip - 6 * s)
        ..cubicTo(hemL.dx * 0.7, hemDip * 0.8, -26.0 * s, hemDip * 0.4, -16.0 * s, -8.0 * s)
        ..close(),
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(0, -8 * s),
          Offset(0, hemDip),
          [
            robeColor.withValues(alpha: 0),
            robeColor.withValues(alpha: opacity * 0.30),
            robeColor.withValues(alpha: 0),
          ],
          const [0.0, 0.6, 1.0],
        ),
    );

    // ---- hair: volume behind the head, breaking the outline --------------
    final hairPaint = Paint()..color = hairColor.withValues(alpha: opacity * 0.96);
    // back mass
    canvas.drawPath(
      Path()
        ..addOval(Rect.fromCenter(
          center: head + Offset(0, headR * 0.15),
          width: headR * 2.5,
          height: headR * 2.85,
        )),
      hairPaint,
    );
    // top mass
    canvas.drawPath(
      Path()
        ..addArc(
          Rect.fromCircle(center: head, radius: headR * 1.14),
          math.pi * 0.88,
          math.pi * 1.24,
        )
        ..close(),
      hairPaint,
    );
    // the bun
    canvas.drawCircle(head + Offset(headR * 0.12, -headR * 0.95), headR * 0.48, hairPaint);
    canvas.drawCircle(head + Offset(headR * 0.26, -headR * 1.18), headR * 0.22, hairPaint);

    // hair ribbons streaming behind — the motion tells you she is dancing
    final wave = math.sin(pose.rotation * 3.6);
    final ribbonPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..color = sashColor.withValues(alpha: opacity * 0.92);
    for (final dir in <double>[-1.0, 1.0]) {
      ribbonPaint.strokeWidth = math.max(1.0, 3.4 * s);
      canvas.drawPath(
        Path()
          ..moveTo(head.dx + dir * headR * 0.55, head.dy - headR * 0.95)
          ..cubicTo(
            head.dx + dir * headR * 2.3,
            head.dy - headR * 0.55 + wave * 11 * s,
            head.dx + dir * headR * 3.1,
            head.dy + headR * 1.5,
            head.dx + dir * headR * 2.0,
            head.dy + headR * 3.0 + wave * 8 * s,
          ),
        ribbonPaint,
      );
    }

    // ---- sash tail ------------------------------------------------------
    paintRibbon(
      canvas,
      Offset(14 * s, -10 * s),
      Offset(26 * s, 14 * s + math.sin(pose.rotation * 2.2) * 7 * s),
      Offset(18 * s, 40 * s),
      6.0 * s,
      sashColor,
      sashColor,
      opacity * 0.88,
    );

    // ---- sleeve streamers from the raised wrists ------------------------
    for (final (wrist, angle, dirSign) in <(Offset, double, double)>[
      (lWrist, lForeAngle, -1.0),
      (rWrist, rForeAngle, 1.0),
    ]) {
      final trail = Offset(math.sin(angle), math.cos(angle));
      paintRibbon(
        canvas,
        wrist,
        wrist + trail * 20.0 * s + Offset(dirSign * 10 * s, 8 * s),
        wrist + trail * 40.0 * s + Offset(dirSign * 18 * s, 26 * s),
        6.5 * s,
        robeColor,
        robeShadow,
        opacity * 0.6,
      );
    }

    canvas.restore();
  }

  /// Appends one arm to the silhouette outline as a tapered cone of two edges.
  void _armOutline(
    Path path,
    Offset shoulder,
    Offset elbow,
    Offset wrist,
    double upperAngle,
    double foreAngle,
    double width,
    double side,
  ) {
    final upDir = Offset(math.sin(upperAngle), math.cos(upperAngle));
    final foreDir = Offset(math.sin(foreAngle), math.cos(foreAngle));
    final upNormal = Offset(-upDir.dy, upDir.dx) * side;
    final foreNormal = Offset(-foreDir.dy, foreDir.dx) * side;

    // outer edge: shoulder → elbow → wrist (with a flared sleeve at the elbow)
    path.lineTo(
      shoulder.dx + upNormal.dx * width * 0.62,
      shoulder.dy + upNormal.dy * width * 0.62,
    );
    path.lineTo(
      elbow.dx + upNormal.dx * width * 0.55,
      elbow.dy + upNormal.dy * width * 0.55,
    );
    // sleeve flare
    path.quadraticBezierTo(
      elbow.dx + upNormal.dx * width * 1.35,
      elbow.dy + upNormal.dy * width * 1.35,
      elbow.dx + foreNormal.dx * width * 1.05,
      elbow.dy + foreNormal.dy * width * 1.05,
    );
    path.lineTo(
      wrist.dx + foreNormal.dx * width * 0.30,
      wrist.dy + foreNormal.dy * width * 0.30,
    );
    // hand
    path.quadraticBezierTo(
      wrist.dx + foreDir.dx * width * 0.85,
      wrist.dy + foreDir.dy * width * 0.85,
      wrist.dx - foreNormal.dx * width * 0.30,
      wrist.dy - foreNormal.dy * width * 0.30,
    );
    // back edge of the forearm and upper arm
    path.lineTo(
      elbow.dx - foreNormal.dx * width * 0.55,
      elbow.dy - foreNormal.dy * width * 0.55,
    );
    path.lineTo(
      shoulder.dx - upNormal.dx * width * 0.58,
      shoulder.dy - upNormal.dy * width * 0.58,
    );
  }
}

// =============================================================================
// small primitives
// =============================================================================

/// A spinning glass shard with a bright edge.
void paintGlassShard(Canvas canvas, Offset at, double size, double rot, Color tint, double alpha) {
  if (alpha <= 0.01 || size < 0.5) return;
  canvas.save();
  canvas.translate(at.dx, at.dy);
  canvas.rotate(rot);
  final h = size, w = size * 0.42;
  final path = Path()
    ..moveTo(0, -h)
    ..lineTo(w, h * 0.15)
    ..lineTo(0, h)
    ..lineTo(-w, -h * 0.2)
    ..close();
  canvas.drawPath(
    path,
    Paint()
      ..shader = ui.Gradient.linear(
        Offset(-w, -h),
        Offset(w, h),
        [
          Color.lerp(tint, Colors.white, 0.6)!.withValues(alpha: alpha * 0.9),
          tint.withValues(alpha: alpha * 0.55),
        ],
      ),
  );
  canvas.drawPath(
    path,
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(0.5, size * 0.055)
      ..color = Colors.white.withValues(alpha: alpha * 0.65),
  );
  canvas.restore();
}

/// A 4-point glint.
void paintSpark(Canvas canvas, Offset at, double r, double alpha, {Color color = Colors.white}) {
  if (alpha <= 0.01 || r < 0.3) return;
  final p = Paint()
    ..color = color.withValues(alpha: alpha)
    ..strokeCap = StrokeCap.round
    ..strokeWidth = math.max(0.7, r * 0.16)
    ..blendMode = BlendMode.plus;
  canvas.drawLine(at + Offset(-r, 0), at + Offset(r, 0), p);
  canvas.drawLine(at + Offset(0, -r), at + Offset(0, r), p);
  canvas.drawCircle(
    at,
    r * 0.42,
    Paint()
      ..color = color.withValues(alpha: alpha * 0.45)
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, r * 0.5)
      ..blendMode = BlendMode.plus,
  );
}

/// Draws a silk ribbon following a quadratic curve, with a gradient and edge.
void paintRibbon(
  Canvas canvas,
  Offset a,
  Offset control,
  Offset b,
  double width,
  Color from,
  Color to,
  double alpha,
) {
  if (alpha <= 0.01 || width < 0.4) return;
  // Sample the curve and build a tapered ribbon.
  const steps = 18;
  final left = <Offset>[];
  final right = <Offset>[];
  for (var i = 0; i <= steps; i++) {
    final u = i / steps;
    final p = _quad(a, control, b, u);
    final tangent = _quadTangent(a, control, b, u);
    final len = math.sqrt(tangent.dx * tangent.dx + tangent.dy * tangent.dy);
    if (len < 1e-6) continue;
    final n = Offset(-tangent.dy / len, tangent.dx / len);
    final w = width * (1.0 - u * 0.45) * 0.5;
    left.add(p + n * w);
    right.add(p - n * w);
  }
  if (left.length < 2) return;
  final path = Path()..moveTo(left.first.dx, left.first.dy);
  for (var i = 1; i < left.length; i++) {
    path.lineTo(left[i].dx, left[i].dy);
  }
  for (var i = right.length - 1; i >= 0; i--) {
    path.lineTo(right[i].dx, right[i].dy);
  }
  path.close();
  canvas.drawPath(
    path,
    Paint()
      ..shader = ui.Gradient.linear(
        a,
        b,
        [from.withValues(alpha: alpha), to.withValues(alpha: alpha * 0.85)],
      ),
  );
}

Offset _quad(Offset a, Offset c, Offset b, double u) {
  final v = 1 - u;
  return Offset(
    v * v * a.dx + 2 * v * u * c.dx + u * u * b.dx,
    v * v * a.dy + 2 * v * u * c.dy + u * u * b.dy,
  );
}

Offset _quadTangent(Offset a, Offset c, Offset b, double u) {
  final v = 1 - u;
  return Offset(
    2 * v * (c.dx - a.dx) + 2 * u * (b.dx - c.dx),
    2 * v * (c.dy - a.dy) + 2 * u * (b.dy - c.dy),
  );
}

/// A vertical bokeh / light shaft used as a lighting element in several scenes.
void paintLightShaft(
  Canvas canvas,
  Offset at,
  double width,
  double height,
  Color color,
  double alpha, {
  double angle = 0.0,
}) {
  if (alpha <= 0.01) return;
  canvas.save();
  canvas.translate(at.dx, at.dy);
  canvas.rotate(angle);
  final rect = Rect.fromLTWH(-width / 2, -height / 2, width, height);
  canvas.drawRect(
    rect,
    Paint()
      ..shader = ui.Gradient.linear(
        rect.topCenter,
        rect.bottomCenter,
        [
          color.withValues(alpha: 0),
          color.withValues(alpha: alpha),
          color.withValues(alpha: 0),
        ],
        const [0.0, 0.5, 1.0],
      )
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6)
      ..blendMode = BlendMode.plus,
  );
  canvas.restore();
}
