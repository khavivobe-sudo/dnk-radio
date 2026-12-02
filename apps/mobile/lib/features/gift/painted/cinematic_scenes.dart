import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'cinematic_kit.dart';
import 'painted_gift_scene.dart';

/// v3.7.0 cinematic gifts — the ones the client asked for by name.
///
/// Each scene is a *composition with choreography*: a subject that performs a
/// scripted motion, a foreground/background particle field on separate depth
/// layers, and a lighting pass. Nothing here is a single filled blob.
abstract final class CinematicGiftScenes {
  static List<PaintedGiftScene> get all => const <PaintedGiftScene>[
        ChangEDanceScene(),
        SakuraRainScene(),
        PhoenixRiseScene(),
        ButterflyGardenScene(),
        MoonLanternScene(),
      ];
}

// =============================================================================
// 1. HẰNG NGA NHẢY MÚA — the moon goddess dancing
// =============================================================================
class ChangEDanceScene extends PaintedGiftScene {
  const ChangEDanceScene();

  @override
  String get code => 'hangnga';

  @override
  String get name => 'Hằng Nga nhảy múa';

  @override
  int get durationMs => 14000;

  @override
  int get drawBudget => 58;

  // ---- choreography -------------------------------------------------------
  //
  // Five named poses, held and blended in sequence. Speaking of the dance as a
  // list of poses (rather than as sine waves) is what makes the figure look like
  // it is *dancing to music* instead of vibrating.
  static const DancerPose _poseOpen = DancerPose(
    spineLean: -0.06,
    headTilt: 0.05,
    leftUpperArm: -2.35,
    leftForearm: -0.35,
    rightUpperArm: 2.35,
    rightForearm: 0.35,
    leftThigh: 0.16,
    leftShin: -0.10,
    rightThigh: -0.16,
    rightShin: -0.10,
    floorY: 0,
    rotation: 0,
  );

  static const DancerPose _poseSweepLeft = DancerPose(
    spineLean: -0.20,
    headTilt: 0.16,
    leftUpperArm: -1.05,
    leftForearm: -0.90,
    rightUpperArm: 2.95,
    rightForearm: 0.10,
    leftThigh: 0.34,
    leftShin: -0.42,
    rightThigh: -0.10,
    rightShin: -0.06,
    floorY: -2,
    rotation: -0.20,
  );

  static const DancerPose _poseSpinUp = DancerPose(
    spineLean: 0.02,
    headTilt: -0.10,
    leftUpperArm: -2.85,
    leftForearm: -0.10,
    rightUpperArm: 2.85,
    rightForearm: 0.10,
    leftThigh: 0.02,
    leftShin: -0.26,
    rightThigh: -0.02,
    rightShin: -0.26,
    floorY: -16,
    rotation: 0.35,
  );

  static const DancerPose _poseSweepRight = DancerPose(
    spineLean: 0.20,
    headTilt: -0.16,
    leftUpperArm: -2.95,
    leftForearm: -0.10,
    rightUpperArm: 1.05,
    rightForearm: 0.90,
    leftThigh: 0.10,
    leftShin: -0.06,
    rightThigh: -0.34,
    rightShin: -0.42,
    floorY: -2,
    rotation: 0.20,
  );

  static const DancerPose _poseBow = DancerPose(
    spineLean: 0.30,
    headTilt: 0.22,
    leftUpperArm: -0.55,
    leftForearm: -1.30,
    rightUpperArm: 0.55,
    rightForearm: 1.30,
    leftThigh: 0.22,
    leftShin: -0.18,
    rightThigh: -0.22,
    rightShin: -0.18,
    floorY: 6,
    rotation: 0,
  );

  static final List<DancerPose> _poses = <DancerPose>[
    _poseOpen,
    _poseSweepLeft,
    _poseSpinUp,
    _poseSweepRight,
    _poseOpen,
    _poseBow,
  ];

  /// Samples the choreography at normalised time [t] with smooth hold-and-blend.
  static DancerPose poseAt(double t) {
    final n = _poses.length;
    final scaled = (t * (n - 1)).clamp(0.0, (n - 1).toDouble());
    final i = scaled.floor().clamp(0, n - 2);
    final local = scaled - i;
    // Hold the pose for the first 25 %, then ease into the next one — this is
    // the "snap then settle" rhythm dancers actually have.
    final eased = easeInOutCubic(((local - 0.25) / 0.75).clamp(0.0, 1.0));
    return DancerPose.lerp(_poses[i], _poses[i + 1], eased);
  }

  @override
  void paint(Canvas canvas, Size size, double t, PaintedDetail detail) {
    if (size.isEmpty || size.width <= 1 || size.height <= 1) return;
    final opacity = PaintedGiftScene.opacity(t);
    if (opacity <= 0.001) return;

    canvas.saveLayer(Offset.zero & size, Paint()..color = Colors.white.withValues(alpha: opacity));

    final enter = easeOutCubic((t / 0.22).clamp(0.0, 1.0));
    final exit = PaintedGiftScene.exit(t);
    final center = Offset(size.width * 0.5, size.height * 0.56);
    final rng = CinematicRng(code.hashCode);

    // ---- night sky with a huge moon -----------------------------------------
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = ui.Gradient.linear(
          rect.topCenter,
          rect.bottomCenter,
          const [Color(0xFF060A20), Color(0xFF101A3A), Color(0xFF03050F)],
          const [0.0, 0.55, 1.0],
        ),
    );

    final moonCenter = Offset(size.width * 0.50, size.height * 0.34);
    final moonR = size.shortestSide * 0.30 * (0.85 + 0.15 * enter);
    // Halo
    canvas.drawCircle(
      moonCenter,
      moonR * 2.1,
      Paint()
        ..shader = ui.Gradient.radial(
          moonCenter,
          moonR * 2.1,
          [
            const Color(0xFFFFE9B8).withValues(alpha: 0.26 * exit),
            const Color(0xFFFFE9B8).withValues(alpha: 0.07 * exit),
            const Color(0xFFFFE9B8).withValues(alpha: 0),
          ],
          const [0.0, 0.5, 1.0],
        ),
    );
    // Moon disc with a soft crater texture
    canvas.drawCircle(
      moonCenter,
      moonR,
      Paint()
        ..shader = ui.Gradient.radial(
          moonCenter + Offset(-moonR * 0.3, -moonR * 0.3),
          moonR * 1.35,
          const [Color(0xFFFFF8E0), Color(0xFFF2DCA8), Color(0xFFC8A868)],
          const [0.0, 0.6, 1.0],
        ),
    );
    for (var i = 0; i < 7; i++) {
      final a = rng.range(0, math.pi * 2);
      final r = rng.range(0.15, 0.78) * moonR;
      final cr = rng.range(0.05, 0.14) * moonR;
      canvas.drawCircle(
        moonCenter + Offset(math.cos(a) * r, math.sin(a) * r),
        cr,
        Paint()..color = const Color(0xFFD8BE84).withValues(alpha: 0.35 * exit),
      );
    }

    // ---- distant stars ------------------------------------------------------
    for (var i = 0; i < detail.scaled(40, 80, 130); i++) {
      final x = rng.range(0, size.width);
      final y = rng.range(0, size.height * 0.72);
      final tw = 0.45 + 0.55 * math.sin(t * 9 + i).abs();
      canvas.drawCircle(
        Offset(x, y),
        rng.range(0.4, 1.4),
        Paint()..color = Colors.white.withValues(alpha: 0.45 * tw * exit),
      );
    }

    // ---- cloud sea below ----------------------------------------------------
    _paintCloudSea(canvas, size, t, detail, exit);

    // ---- ribbons: two silk streamers that follow the dance ------------------
    //
    // The ribbons lead the dancer's arms by ~0.12 s, which is what makes the
    // motion read as "fabric dragged by movement" rather than as a separate
    // decoration.
    final poseNow = poseAt(t);
    final poseLead = poseAt((t - 0.035).clamp(0.0, 1.0));
    final bodyH = size.shortestSide * 0.46 * (0.55 + 0.45 * enter);
    final bodyAt = Offset(center.dx, center.dy + size.height * 0.06);

    for (final side in <int>[-1, 1]) {
      final shoulderX = bodyAt.dx + side * bodyH * 0.14;
      final shoulderY = bodyAt.dy - bodyH * 0.30;
      final armAngle = side < 0 ? poseLead.leftUpperArm : poseLead.rightUpperArm;
      final tipX = shoulderX + math.sin(armAngle) * bodyH * 0.55;
      final tipY = shoulderY + math.cos(armAngle) * bodyH * 0.55;
      paintRibbon(
        canvas,
        Offset(shoulderX, shoulderY),
        Offset(
          lerpD(shoulderX, tipX, 0.55) + side * bodyH * 0.22,
          lerpD(shoulderY, tipY, 0.55) - bodyH * 0.12 + organic(t * 0.7, side.toDouble()) * bodyH * 0.06,
        ),
        Offset(tipX + side * bodyH * 0.10, tipY + bodyH * 0.30),
        bodyH * 0.055,
        const Color(0xFFFFF0C0),
        const Color(0xFFFFC24D),
        0.55 * exit,
      );
    }

    // ---- the dancer ---------------------------------------------------------
    final dancer = Dancer(
      robeColor: const Color(0xFFF6F0E4),
      robeShadow: const Color(0xFFC8B89A),
      skinColor: const Color(0xFFFFE8D0),
      hairColor: const Color(0xFF2A1A14),
      sashColor: const Color(0xFFE85D7A),
    );
    dancer.paint(canvas, bodyAt, bodyH, poseNow, opacity: 0.98 * exit);

    // ---- petals drifting around her -----------------------------------------
    if (detail != PaintedDetail.low) {
      final petals = _buildPetals(rng, detail == PaintedDetail.high ? 26 : 16);
      for (final p in petals) {
        // Petals swirl toward the centre, following the dance.
        p.paint(canvas, size, t * 0.55, opacity: 0.85 * exit);
      }
    }

    // ---- moonlight shafts ---------------------------------------------------
    if (detail.blurAllowed) {
      for (var i = 0; i < 3; i++) {
        paintLightShaft(
          canvas,
          Offset(size.width * (0.30 + i * 0.20), size.height * 0.42),
          size.width * 0.14,
          size.height * 1.15,
          const Color(0xFFFFF3D0),
          0.055 * exit,
          angle: -0.20 + i * 0.06 + math.sin(t * math.pi * 0.8) * 0.02,
        );
      }
    }

    // ---- sparkles on the silhouette ----------------------------------------
    for (var i = 0; i < detail.scaled(6, 12, 20); i++) {
      final ph = (t * 1.4 + i * 0.13) % 1.0;
      final a = math.sin(ph * math.pi);
      if (a < 0.4) continue;
      final ang = rng.range(0, math.pi * 2);
      final rad = bodyH * rng.range(0.35, 1.05);
      paintSpark(
        canvas,
        bodyAt + Offset(math.cos(ang) * rad, math.sin(ang) * rad * 0.85),
        size.shortestSide * 0.016 * a,
        a * 0.8 * exit,
        color: const Color(0xFFFFF3D0),
      );
    }

    canvas.restore();
  }

  void _paintCloudSea(Canvas canvas, Size size, double t, PaintedDetail detail, double exit) {
    // Three parallax layers of soft cloud, each drifting at its own speed.
    for (var layer = 0; layer < 3; layer++) {
      final baseY = size.height * (0.74 + layer * 0.07);
      final speed = 0.012 + layer * 0.010;
      final alpha = (0.30 - layer * 0.06) * exit;
      final rng = CinematicRng(900 + layer);
      final puffs = detail.scaled(5, 8, 12);
      for (var i = 0; i < puffs; i++) {
        final x = ((rng.range(0, 1.0) + t * speed) % 1.4 - 0.2) * size.width;
        final w = size.width * rng.range(0.22, 0.46);
        final h = w * 0.36;
        final cy = baseY + rng.range(-1, 1) * size.height * 0.022;
        canvas.drawOval(
          Rect.fromCenter(center: Offset(x, cy), width: w, height: h),
          Paint()
            ..shader = ui.Gradient.radial(
              Offset(x, cy),
              w * 0.55,
              [
                const Color(0xFFFFF3D0).withValues(alpha: alpha),
                const Color(0xFFCFD8E8).withValues(alpha: alpha * 0.35),
                const Color(0xFF101A3A).withValues(alpha: 0),
          ],
          const [0.0, 0.5, 1.0],
        ),
        );
      }
    }
  }

  List<Petal> _buildPetals(CinematicRng rng, int count) {
    final out = <Petal>[];
    for (var i = 0; i < count; i++) {
      out.add(Petal(
        origin: Offset(rng.range(0, 1), rng.range(0, 1.4)),
        size: rng.range(0.030, 0.062),
        fallSpeed: rng.range(0.10, 0.22),
        swayAmp: rng.range(0.02, 0.06),
        swayFreq: rng.range(0.4, 1.1),
        spinSpeed: rng.range(-0.35, 0.35),
        tumbleSpeed: rng.range(0.25, 0.7),
        phase: rng.range(0, math.pi * 2),
        tint: Color.lerp(const Color(0xFFFFD3E0), const Color(0xFFFFF0F5), rng.next())!,
        flipPhase: rng.range(0, math.pi * 2),
      ));
    }
    return out;
  }
}

// =============================================================================
// 2. HOA ANH ĐÀO RƠI — sakura rain
// =============================================================================
class SakuraRainScene extends PaintedGiftScene {
  const SakuraRainScene();

  @override
  String get code => 'anhdau';

  @override
  String get name => 'Hoa anh đào rơi';

  @override
  int get durationMs => 12000;

  @override
  int get drawBudget => 56;

  @override
  void paint(Canvas canvas, Size size, double t, PaintedDetail detail) {
    if (size.isEmpty || size.width <= 1 || size.height <= 1) return;
    final opacity = PaintedGiftScene.opacity(t);
    if (opacity <= 0.001) return;

    canvas.saveLayer(Offset.zero & size, Paint()..color = Colors.white.withValues(alpha: opacity));

    final exit = PaintedGiftScene.exit(t);
    final rng = CinematicRng(code.hashCode);

    // Warm dusk gradient: the sky behind sakura is always soft, never black.
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = ui.Gradient.linear(
          rect.topCenter,
          rect.bottomCenter,
          const [Color(0xFF3A1E2A), Color(0xFF6B3548), Color(0xFF231018)],
          const [0.0, 0.48, 1.0],
        ),
    );

    // Sun glow low centre.
    canvas.drawCircle(
      Offset(size.width * 0.5, size.height * 0.18),
      size.shortestSide * 0.5,
      Paint()
        ..shader = ui.Gradient.radial(
          Offset(size.width * 0.5, size.height * 0.18),
          size.shortestSide * 0.5,
          [
            const Color(0xFFFFD9A8).withValues(alpha: 0.30 * exit),
            const Color(0xFFFFD9A8).withValues(alpha: 0),
          ],
          const [0.0, 1.0],
        ),
    );

    // ---- background branches ------------------------------------------------
    _paintBranch(canvas, size, t, detail, exit, back: true, rng: rng);

    // ---- petals: three depth layers, near ones bigger and faster -----------
    void petalLayer(int count, double sizeMin, double sizeMax, double speedMin, double speedMax, double alpha) {
      for (var i = 0; i < count; i++) {
        Petal(
          origin: Offset(rng.range(-0.1, 1.1), rng.range(-0.3, 1.0)),
          size: rng.range(sizeMin, sizeMax),
          fallSpeed: rng.range(speedMin, speedMax),
          swayAmp: rng.range(0.02, 0.075),
          swayFreq: rng.range(0.30, 1.0),
          spinSpeed: rng.range(-0.45, 0.45),
          tumbleSpeed: rng.range(0.20, 0.75),
          phase: rng.range(0, math.pi * 2),
          tint: Color.lerp(const Color(0xFFFFB7CC), const Color(0xFFFFF2F7), rng.next())!,
          flipPhase: rng.range(0, math.pi * 2),
        ).paint(canvas, size, t * 0.5, opacity: alpha * exit);
      }
    }

    petalLayer(detail.scaled(8, 14, 20), 0.020, 0.034, 0.16, 0.30, 0.55);
    petalLayer(detail.scaled(6, 11, 16), 0.034, 0.052, 0.26, 0.42, 0.80);
    petalLayer(detail.scaled(4, 7, 10), 0.055, 0.085, 0.40, 0.60, 1.0);

    // ---- foreground branches -----------------------------------------------
    _paintBranch(canvas, size, t, detail, exit, back: false, rng: rng);

    // ---- floating dust in the light ---------------------------------------
    if (detail.blurAllowed) {
      for (var i = 0; i < detail.scaled(10, 20, 34); i++) {
        final ph = (t * 0.35 + i * 0.061) % 1.0;
        final x = ((i * 0.137) % 1.0 + math.sin(t * math.pi * 0.9 + i) * 0.02) * size.width;
        final y = (1.0 - ph) * size.height;
        canvas.drawCircle(
          Offset(x, y),
          size.shortestSide * rng.range(0.0016, 0.0045),
          Paint()..color = const Color(0xFFFFE8D8).withValues(alpha: 0.5 * exit),
        );
      }
    }

    canvas.restore();
  }

  void _paintBranch(Canvas canvas, Size size, double t, PaintedDetail detail, double exit,
      {required bool back, required CinematicRng rng}) {
    // A branch is a tapered polyline with side twigs and blossom clusters. It is
    // drawn *behind* or *in front of* the petal field to create depth, which is
    // the trick that makes the scene look filmed rather than layered.
    final sway = organic(t * 0.25, back ? 1.0 : 2.0) * 0.012;
    final y0 = back ? size.height * 0.06 : size.height * 0.02;
    final thick = size.shortestSide * (back ? 0.016 : 0.028);

    Path branch = Path();
    final pts = <Offset>[];
    if (back) {
      for (var i = 0; i <= 8; i++) {
        final u = i / 8.0;
        pts.add(Offset(
          size.width * (0.02 + u * 0.72 + sway),
          y0 + u * size.height * 0.30 + math.sin(u * 5.0) * size.height * 0.03,
        ));
      }
    } else {
      for (var i = 0; i <= 7; i++) {
        final u = i / 7.0;
        pts.add(Offset(
          size.width * (1.02 - u * 0.52 - sway),
          y0 + u * size.height * 0.20 + math.cos(u * 4.4) * size.height * 0.025,
        ));
      }
    }

    branch.moveTo(pts.first.dx, pts.first.dy);
    for (var i = 1; i < pts.length; i++) {
      branch.lineTo(pts[i].dx, pts[i].dy);
    }
    canvas.drawPath(
      branch,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = thick
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..shader = ui.Gradient.linear(
          pts.first,
          pts.last,
          const [Color(0xFF4A2630), Color(0xFF6B3548)],
        ),
    );

    // blossom clusters along the branch
    final clusters = detail.scaled(4, 7, 10);
    for (var c = 0; c < clusters && c < pts.length; c++) {
      final at = pts[(c * pts.length ~/ clusters).clamp(0, pts.length - 1)];
      final n = detail.scaled(3, 5, 7);
      for (var k = 0; k < n; k++) {
        _paintBlossom(
          canvas,
          at + Offset(rng.range(-1, 1) * thick * 3.2, rng.range(-1, 1) * thick * 2.6),
          size.shortestSide * rng.range(0.014, 0.030),
          rng.range(0, math.pi * 2) + t * 0.4,
          0.9 * exit,
        );
      }
      // a few petals shedding from the cluster
      for (var k = 0; k < 2; k++) {
        Petal(
          origin: Offset(at.dx / size.width, at.dy / size.height),
          size: rng.range(0.018, 0.030),
          fallSpeed: rng.range(0.10, 0.20),
          swayAmp: rng.range(0.02, 0.05),
          swayFreq: rng.range(0.4, 0.9),
          spinSpeed: rng.range(-0.3, 0.3),
          tumbleSpeed: rng.range(0.3, 0.6),
          phase: rng.range(0, math.pi * 2),
          tint: const Color(0xFFFFC8DA),
          flipPhase: rng.range(0, math.pi * 2),
        ).paint(canvas, size, t * 0.5 + rng.range(0.0, 0.2), opacity: 0.8 * exit);
      }
    }
  }

  /// A five-petal blossom with a yellow centre.
  void _paintBlossom(Canvas canvas, Offset at, double r, double rot, double alpha) {
    if (r < 0.5 || alpha <= 0.01) return;
    for (var i = 0; i < 5; i++) {
      final a = rot + i * (math.pi * 2 / 5);
      final pc = at + Offset(math.cos(a) * r * 0.58, math.sin(a) * r * 0.58);
      final petal = Path()
        ..addOval(Rect.fromCenter(center: pc, width: r * 1.15, height: r * 0.86));
      canvas.drawPath(
        petal,
        Paint()
          ..shader = ui.Gradient.radial(
            pc,
            r * 0.6,
            [
              const Color(0xFFFFF4F8).withValues(alpha: alpha),
              const Color(0xFFFFB0CC).withValues(alpha: alpha * 0.85),
          ],
          const [0.0, 1.0],
        ),
      );
    }
    canvas.drawCircle(
      at,
      r * 0.30,
      Paint()..color = const Color(0xFFFFD86B).withValues(alpha: alpha),
    );
    canvas.drawCircle(
      at,
      r * 0.14,
      Paint()..color = const Color(0xFFE8952A).withValues(alpha: alpha),
    );
  }
}

// =============================================================================
// 3. PHƯỢNG HOÀNG LỬA — phoenix rising
// =============================================================================
class PhoenixRiseScene extends PaintedGiftScene {
  const PhoenixRiseScene();

  @override
  String get code => 'phuonghoang';

  @override
  String get name => 'Phượng hoàng lửa';

  @override
  int get durationMs => 13000;

  @override
  int get drawBudget => 58;

  @override
  void paint(Canvas canvas, Size size, double t, PaintedDetail detail) {
    if (size.isEmpty || size.width <= 1 || size.height <= 1) return;
    final opacity = PaintedGiftScene.opacity(t);
    if (opacity <= 0.001) return;

    canvas.saveLayer(Offset.zero & size, Paint()..color = Colors.white.withValues(alpha: opacity));

    final exit = PaintedGiftScene.exit(t);
    final enter = easeOutCubic((t / 0.25).clamp(0.0, 1.0));
    final rng = CinematicRng(code.hashCode);

    // Ember sky: deep red-black at the top, molten at the bottom.
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = ui.Gradient.linear(
          rect.topCenter,
          rect.bottomCenter,
          const [Color(0xFF12040A), Color(0xFF3D0A08), Color(0xFF7A2408)],
          const [0.0, 0.55, 1.0],
        ),
    );

    // ---- the bird: two wings sampled as feather fans ------------------------
    //
    // A wing is a fan of individual *feathers*, each a tapered sliver with a
    // bright shaft and a molten tip. Drawing ~14 feathers per wing (instead of
    // one big triangle) is the entire difference between "phoenix" and "orange
    // blob".
    final center = Offset(size.width * 0.5, size.height * 0.58);
    final flap = math.sin(t * math.pi * 2 * 1.6); // wing beat
    final rise = -size.height * 0.10 * easeInOutCubic(t.clamp(0.0, 1.0));
    final bodyAt = center + Offset(0, rise);
    final bodyH = size.shortestSide * (0.38 + 0.06 * enter);

    // Glow behind the bird.
    canvas.drawCircle(
      bodyAt,
      bodyH * 1.5,
      Paint()
        ..shader = ui.Gradient.radial(
          bodyAt,
          bodyH * 1.5,
          [
            const Color(0xFFFFB040).withValues(alpha: 0.28 * exit),
            const Color(0xFFFF4020).withValues(alpha: 0.06 * exit),
            const Color(0xFF7A2408).withValues(alpha: 0),
          ],
          const [0.0, 0.5, 1.0],
        )
        ..blendMode = BlendMode.plus,
    );

    // Wings (far wing first, dimmer).
    for (final far in <bool>[true, false]) {
      final side = 1.0; // drawn as a fan, mirrored below
      for (var mirror = 0; mirror < 2; mirror++) {
        final dir = mirror == 0 ? -1.0 : 1.0;
        if (far != (mirror == 0)) continue; // depth order
        _paintWing(
          canvas,
          bodyAt,
          bodyH,
          dir,
          flap,
          t,
          detail,
          exit,
          dim: far,
          rng: rng,
          side: side,
        );
      }
    }

    // Body: a teardrop with a long tail of trailing feathers.
    _paintPhoenixBody(canvas, bodyAt, bodyH, t, exit);

    // ---- tail: five long feathers with flame tints -------------------------
    for (var i = 0; i < (detail == PaintedDetail.low ? 3 : 5); i++) {
      final spread = (i - 2) * 0.20;
      final sway = organic(t * 0.9 + i * 0.4, i.toDouble()) * bodyH * 0.06;
      final tip = bodyAt + Offset(spread * bodyH * 1.1 + sway, bodyH * (0.95 + i * 0.05));
      final mid = bodyAt + Offset(spread * bodyH * 0.5, bodyH * 0.55);
      paintRibbon(
        canvas,
        bodyAt + Offset(spread * bodyH * 0.16, bodyH * 0.22),
        mid,
        tip,
        bodyH * 0.055,
        const Color(0xFFFFE9A0),
        Color.lerp(const Color(0xFFFF6A20), const Color(0xFFD82A08), i / 5)!,
        0.85 * exit,
      );
    }

    // ---- embers -------------------------------------------------------------
    for (var i = 0; i < detail.scaled(18, 34, 52); i++) {
      final ph = (t * 0.55 + i * 0.037) % 1.0;
      final x = (rng.range(0, 1) + math.sin(t * 3 + i) * 0.04) * size.width;
      final y = size.height * (1.05 - ph * 1.15);
      final a = math.sin(ph * math.pi) * 0.85 * exit;
      canvas.drawCircle(
        Offset(x, y),
        size.shortestSide * rng.range(0.002, 0.006) * (1 + ph),
        Paint()
          ..color = Color.lerp(const Color(0xFFFFE9A0), const Color(0xFFFF4020), ph)!
              .withValues(alpha: a)
          ..blendMode = BlendMode.plus,
      );
    }

    canvas.restore();
  }

  void _paintWing(
    Canvas canvas,
    Offset bodyAt,
    double bodyH,
    double dir,
    double flap,
    double t,
    PaintedDetail detail,
    double exit, {
    required bool dim,
    required CinematicRng rng,
    required double side,
  }) {
    final featherCount = detail.scaled(7, 11, 15);
    final spreadAngle = 0.35 + flap * 0.30; // radians from horizontal
    for (var i = 0; i < featherCount; i++) {
      final u = i / (featherCount - 1);
      final ang = -spreadAngle - u * 1.05;
      final len = bodyH * (0.95 - u * 0.42);
      final root = bodyAt + Offset(dir * bodyH * 0.10, -bodyH * 0.05);
      final tip = root + Offset(dir * math.sin(ang) * len * -1.0, math.cos(math.pi / 2 - ang) * len * -1.0);
      // Curl the feather so it is not a straight line.
      final mid = Offset(
        lerpD(root.dx, tip.dx, 0.55) + dir * bodyH * 0.06,
        lerpD(root.dy, tip.dy, 0.55) - bodyH * 0.05,
      );
      final c1 = Color.lerp(const Color(0xFFFFF6D6), const Color(0xFFFFB040), u)!;
      final c2 = Color.lerp(const Color(0xFFFF8A2F), const Color(0xFFC82A08), u)!;
      paintRibbon(
        canvas,
        root,
        mid,
        tip,
        bodyH * (0.075 - u * 0.035),
        c1,
        c2,
        (dim ? 0.55 : 0.92) * exit,
      );
      // molten rim
      if (!dim) {
        paintSpark(canvas, tip, bodyH * 0.020, 0.35 * exit, color: const Color(0xFFFFE9A0));
      }
    }
  }

  void _paintPhoenixBody(Canvas canvas, Offset bodyAt, double bodyH, double t, double exit) {
    // Body: an egg-shaped mass with a lit crest and a visible head.
    final body = Path()
      ..moveTo(bodyAt.dx, bodyAt.dy - bodyH * 0.30)
      ..cubicTo(
        bodyAt.dx + bodyH * 0.22, bodyAt.dy - bodyH * 0.22,
        bodyAt.dx + bodyH * 0.24, bodyAt.dy + bodyH * 0.18,
        bodyAt.dx, bodyAt.dy + bodyH * 0.28,
      )
      ..cubicTo(
        bodyAt.dx - bodyH * 0.24, bodyAt.dy + bodyH * 0.18,
        bodyAt.dx - bodyH * 0.22, bodyAt.dy - bodyH * 0.22,
        bodyAt.dx, bodyAt.dy - bodyH * 0.30,
      )
      ..close();
    canvas.drawPath(
      body,
      Paint()
        ..shader = ui.Gradient.linear(
          bodyAt + Offset(0, -bodyH * 0.3),
          bodyAt + Offset(0, bodyH * 0.3),
          [
            const Color(0xFFFFF6D6).withValues(alpha: exit),
            const Color(0xFFFFB040).withValues(alpha: exit),
            const Color(0xFFC82A08).withValues(alpha: exit),
          ],
          const [0.0, 0.5, 1.0],
        ),
    );

    // Head with a crest of three flame feathers.
    final head = bodyAt + Offset(0, -bodyH * 0.34);
    canvas.drawCircle(head, bodyH * 0.10, Paint()..color = const Color(0xFFFFF6D6).withValues(alpha: exit));
    // beak
    canvas.drawPath(
      Path()
        ..moveTo(head.dx + bodyH * 0.07, head.dy - bodyH * 0.01)
        ..lineTo(head.dx + bodyH * 0.19, head.dy + bodyH * 0.015)
        ..lineTo(head.dx + bodyH * 0.07, head.dy + bodyH * 0.045)
        ..close(),
      Paint()..color = const Color(0xFFE8A317).withValues(alpha: exit),
    );
    // eye
    canvas.drawCircle(
      head + Offset(bodyH * 0.035, -bodyH * 0.02),
      bodyH * 0.018,
      Paint()..color = const Color(0xFF12040A).withValues(alpha: exit),
    );
    // crest
    for (var i = 0; i < 3; i++) {
      final a = -0.5 + i * 0.35;
      paintRibbon(
        canvas,
        head + Offset(0, -bodyH * 0.06),
        head + Offset(math.sin(a) * bodyH * 0.10, -bodyH * 0.18),
        head + Offset(math.sin(a) * bodyH * 0.20, -bodyH * 0.30 + i * bodyH * 0.02),
        bodyH * 0.030,
        const Color(0xFFFFF6D6),
        const Color(0xFFFF6A20),
        exit,
      );
    }
  }
}

// =============================================================================
// 4. VƯỜN BƯỚM — butterfly garden
// =============================================================================
class ButterflyGardenScene extends PaintedGiftScene {
  const ButterflyGardenScene();

  @override
  String get code => 'buomvuon';

  @override
  String get name => 'Vườn bướm';

  @override
  int get durationMs => 12000;

  @override
  int get drawBudget => 56;

  @override
  void paint(Canvas canvas, Size size, double t, PaintedDetail detail) {
    if (size.isEmpty || size.width <= 1 || size.height <= 1) return;
    final opacity = PaintedGiftScene.opacity(t);
    if (opacity <= 0.001) return;

    canvas.saveLayer(Offset.zero & size, Paint()..color = Colors.white.withValues(alpha: opacity));

    final exit = PaintedGiftScene.exit(t);
    final rng = CinematicRng(code.hashCode);

    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = ui.Gradient.linear(
          rect.topCenter,
          rect.bottomCenter,
          const [Color(0xFF0A2418), Color(0xFF123A28), Color(0xFF06140C)],
          const [0.0, 0.5, 1.0],
        ),
    );

    // Dappled light blobs.
    for (var i = 0; i < detail.scaled(5, 9, 14); i++) {
      final at = Offset(rng.range(0, size.width), rng.range(0, size.height));
      canvas.drawCircle(
        at,
        size.shortestSide * rng.range(0.10, 0.26),
        Paint()
          ..shader = ui.Gradient.radial(
            at,
            size.shortestSide * 0.26,
            [
              const Color(0xFF7FE0A8).withValues(alpha: 0.10 * exit),
              const Color(0xFF7FE0A8).withValues(alpha: 0),
          ],
          const [0.0, 1.0],
        ),
      );
    }

    // Butterflies on wandering paths.
    final count = detail.scaled(4, 7, 11);
    for (var i = 0; i < count; i++) {
      final seedPhase = rng.range(0, math.pi * 2);
      final speed = rng.range(0.10, 0.22);
      final travel = (t * speed + rng.next()) % 1.4;
      final pathT = travel.clamp(0.0, 1.0);
      // A wandering path: two sines plus a slow drift.
      final x = (0.10 + pathT * 0.80 + math.sin(t * 4.2 + seedPhase) * 0.06) * size.width;
      final y = (0.20 + math.sin(pathT * 3.4 + seedPhase) * 0.22 + organic(t * 0.5, seedPhase) * 0.10) * size.height;
      final wingFlap = math.sin(t * math.pi * 2 * rng.range(3.0, 5.0) + seedPhase);
      final bSize = size.shortestSide * rng.range(0.028, 0.055);
      final tint = Color.lerp(
        const Color(0xFFFFB040),
        const Color(0xFF9B6BE8),
        rng.next(),
      )!;
      _paintButterfly(canvas, Offset(x, y), bSize, wingFlap, tint, exit * 0.95, phase: seedPhase);
    }

    // Pollen motes.
    for (var i = 0; i < detail.scaled(14, 26, 40); i++) {
      final ph = (t * 0.30 + i * 0.041) % 1.0;
      final x = (i * 0.0831 % 1.0 + math.sin(t * 1.2 + i) * 0.02) * size.width;
      canvas.drawCircle(
        Offset(x, (1.0 - ph) * size.height),
        size.shortestSide * rng.range(0.0015, 0.0040),
        Paint()..color = const Color(0xFFFFF3C4).withValues(alpha: 0.55 * exit),
      );
    }

    canvas.restore();
  }

  void _paintButterfly(Canvas canvas, Offset at, double s, double flap, Color tint,
      double alpha, {required double phase}) {
    if (s < 0.5 || alpha <= 0.01) return;
    final squash = 0.35 + 0.65 * flap.abs(); // wings fold toward the body
    canvas.save();
    canvas.translate(at.dx, at.dy);
    canvas.rotate(organic(phase, phase * 1.7) * 0.35);

    for (final dir in <double>[-1.0, 1.0]) {
      // Upper wing
      final upper = Path()
        ..moveTo(0, 0)
        ..cubicTo(dir * s * 0.55, -s * 0.95 * squash, dir * s * 1.25, -s * 0.55, dir * s * 1.05, -s * 0.10)
        ..cubicTo(dir * s * 0.90, s * 0.05, dir * s * 0.35, s * 0.05, 0, 0)
        ..close();
      // Lower wing
      final lower = Path()
        ..moveTo(0, 0)
        ..cubicTo(dir * s * 0.85, s * 0.20, dir * s * 0.80, s * 0.80, dir * s * 0.35, s * 0.75)
        ..cubicTo(dir * s * 0.12, s * 0.62, dir * s * 0.08, s * 0.25, 0, 0)
        ..close();

      final lit = Color.lerp(tint, Colors.white, 0.45)!;
      final dark = Color.lerp(tint, Colors.black, 0.35)!;
      canvas.drawPath(
        upper,
        Paint()
          ..shader = ui.Gradient.radial(
            Offset(dir * s * 0.45, -s * 0.35),
            s * 0.9,
            [lit.withValues(alpha: alpha), dark.withValues(alpha: alpha * 0.9)],
          ),
      );
      canvas.drawPath(
        lower,
        Paint()
          ..shader = ui.Gradient.radial(
            Offset(dir * s * 0.35, s * 0.45),
            s * 0.7,
            [tint.withValues(alpha: alpha * 0.9), dark.withValues(alpha: alpha * 0.85)],
          ),
      );
      // wing spots
      canvas.drawCircle(
        Offset(dir * s * 0.62, -s * 0.42),
        s * 0.14,
        Paint()..color = Colors.white.withValues(alpha: alpha * 0.45),
      );
    }

    // body + antennae
    canvas.drawOval(
      Rect.fromCenter(center: Offset.zero, width: s * 0.16, height: s * 0.85),
      Paint()..color = const Color(0xFF2A1A14).withValues(alpha: alpha),
    );
    final ant = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(0.6, s * 0.035)
      ..strokeCap = StrokeCap.round
      ..color = const Color(0xFF2A1A14).withValues(alpha: alpha);
    for (final dir in <double>[-1.0, 1.0]) {
      canvas.drawPath(
        Path()
          ..moveTo(0, -s * 0.40)
          ..quadraticBezierTo(dir * s * 0.25, -s * 0.75, dir * s * 0.40, -s * 0.85),
        ant,
      );
      canvas.drawCircle(
        Offset(dir * s * 0.40, -s * 0.85),
        s * 0.045,
        Paint()..color = const Color(0xFFFFF3C4).withValues(alpha: alpha),
      );
    }
    canvas.restore();
  }
}

// =============================================================================
// 5. ĐÈN TRỜI — floating lanterns
// =============================================================================
class MoonLanternScene extends PaintedGiftScene {
  const MoonLanternScene();

  @override
  String get code => 'dentroi';

  @override
  String get name => 'Đèn trời thả trôi';

  @override
  int get durationMs => 13000;

  @override
  int get drawBudget => 56;

  @override
  void paint(Canvas canvas, Size size, double t, PaintedDetail detail) {
    if (size.isEmpty || size.width <= 1 || size.height <= 1) return;
    final opacity = PaintedGiftScene.opacity(t);
    if (opacity <= 0.001) return;

    canvas.saveLayer(Offset.zero & size, Paint()..color = Colors.white.withValues(alpha: opacity));

    final exit = PaintedGiftScene.exit(t);
    final rng = CinematicRng(code.hashCode);

    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = ui.Gradient.linear(
          rect.topCenter,
          rect.bottomCenter,
          const [Color(0xFF0A0618), Color(0xFF1A1030), Color(0xFF06030F)],
          const [0.0, 0.5, 1.0],
        ),
    );

    // Stars.
    for (var i = 0; i < detail.scaled(40, 80, 120); i++) {
      final x = rng.range(0, size.width);
      final y = rng.range(0, size.height);
      final tw = 0.4 + 0.6 * math.sin(t * 8 + i).abs();
      canvas.drawCircle(Offset(x, y), rng.range(0.3, 1.2),
          Paint()..color = Colors.white.withValues(alpha: 0.4 * tw * exit));
    }

    // Moon sliver.
    final moonAt = Offset(size.width * 0.78, size.height * 0.16);
    final moonR = size.shortestSide * 0.10;
    canvas.drawCircle(moonAt, moonR, Paint()..color = const Color(0xFFFFF3D0).withValues(alpha: 0.9 * exit));
    canvas.drawCircle(
      moonAt + Offset(moonR * 0.45, -moonR * 0.30),
      moonR * 0.92,
      Paint()..color = const Color(0xFF1A1030).withValues(alpha: exit),
    );

    // Lanterns rising. Bigger ones are nearer, so they rise faster and are
    // brighter — that depth cue is what makes a lantern field read as a sky.
    final count = detail.scaled(8, 14, 22);
    for (var i = 0; i < count; i++) {
      final depth = rng.next(); // 0 = far, 1 = near
      final speed = 0.06 + depth * 0.12;
      final phase = rng.range(0, 1.0);
      final prog = (phase + t * speed) % 1.25;
      final y = size.height * (1.10 - prog * 1.35);
      if (y < -size.height * 0.15) continue;
      final x = size.width * (0.08 + rng.next() * 0.84) +
          organic(t * 0.35 + i, i.toDouble()) * size.width * 0.012;
      final lr = size.shortestSide * (0.030 + depth * 0.040);
      _paintLantern(canvas, Offset(x, y), lr, depth, exit * (0.5 + depth * 0.5), t, i);
    }

    canvas.restore();
  }

  void _paintLantern(Canvas canvas, Offset at, double r, double depth, double alpha, double t, int idx) {
    if (r < 0.5 || alpha <= 0.01) return;
    final glow = 0.55 + 0.45 * math.sin(t * 5 + idx);
    final bodyH = r * 1.55;
    // Outer glow
    canvas.drawCircle(
      at,
      r * 3.0,
      Paint()
        ..shader = ui.Gradient.radial(
          at,
          r * 3.0,
          [
            const Color(0xFFFFC24D).withValues(alpha: 0.22 * alpha * glow),
            const Color(0xFFFF8A2F).withValues(alpha: 0.06 * alpha * glow),
            const Color(0xFFFF8A2F).withValues(alpha: 0),
          ],
          const [0.0, 0.5, 1.0],
        )
        ..blendMode = BlendMode.plus,
    );
    // Paper body: a rounded trapezoid, brighter at the bottom where the flame is.
    final body = Path()
      ..moveTo(at.dx - r * 0.62, at.dy - bodyH * 0.5)
      ..quadraticBezierTo(at.dx, at.dy - bodyH * 0.62, at.dx + r * 0.62, at.dy - bodyH * 0.5)
      ..lineTo(at.dx + r * 0.80, at.dy + bodyH * 0.42)
      ..quadraticBezierTo(at.dx, at.dy + bodyH * 0.58, at.dx - r * 0.80, at.dy + bodyH * 0.42)
      ..close();
    canvas.drawPath(
      body,
      Paint()
        ..shader = ui.Gradient.linear(
          at + Offset(0, -bodyH * 0.5),
          at + Offset(0, bodyH * 0.5),
          [
            const Color(0xFFFFE9A0).withValues(alpha: 0.55 * alpha),
            const Color(0xFFFFC24D).withValues(alpha: 0.85 * alpha),
            const Color(0xFFFF8A2F).withValues(alpha: 0.95 * alpha),
          ],
          const [0.0, 0.5, 1.0],
        ),
    );
    // rim
    canvas.drawPath(
      body,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(0.5, r * 0.06)
        ..color = const Color(0xFFFFF6D6).withValues(alpha: 0.55 * alpha),
    );
    // opening (top) and flame (bottom)
    canvas.drawCircle(
      at + Offset(0, -bodyH * 0.52),
      r * 0.42,
      Paint()..color = const Color(0xFFE8952A).withValues(alpha: 0.85 * alpha),
    );
    canvas.drawCircle(
      at + Offset(0, bodyH * 0.44),
      r * 0.22,
      Paint()
        ..color = const Color(0xFFFFF6D6).withValues(alpha: 0.95 * alpha * glow)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
    );
  }
}
