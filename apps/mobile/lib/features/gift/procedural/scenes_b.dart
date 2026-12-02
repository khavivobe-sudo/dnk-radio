import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../gift3d/renderer3d.dart';
import '../painted/painted_gift_scene.dart';
import 'particle_pool.dart';
import 'procedural_kit.dart';
import 'procedural_types.dart';

/// Procedural gifts, wave B — teddy, fireworks, laser gun, golden cage, snow.
///
/// Same anatomy as wave A (backdrop → assembly → performance → atmosphere);
/// what differs is which primitive carries the identity of the gift:
///
///  * teddy      — spheres with a fur `pattern` and soft cloth response;
///  * fireworks  — no mesh at all; the subject *is* the particle field;
///  * laser gun  — `beveledCube` chassis with an emissive barrel;
///  * cage       — `arcTorus` bars lathed into a dome, plus a bird inside;
///  * snow       — an octahedral crystal field in a rotating vortex.

// =============================================================================
// 6. TEDDY BEAR — furred spheres, weight shift, a slowly turning head
// =============================================================================

class TeddyBearSpec extends ProceduralSpec {
  const TeddyBearSpec();

  @override
  String get code => 'gau_proc';

  @override
  String get name => 'Gấu bông';

  @override
  int get durationMs => 11000;

  @override
  void paint(
    Canvas canvas,
    Size size,
    double t,
    PaintedDetail detail,
    int comboCount,
  ) {
    if (size.isEmpty || size.width <= 1 || size.height <= 1) return;
    final alpha = Beat.alpha(t);
    if (alpha <= 0.002) return;

    final enter = Beat.enter(t);
    final leave = Beat.leave(t);
    final energy = Combo.energy(comboCount);

    canvas.saveLayer(Offset.zero & size, Paint()..color = Colors.white.withValues(alpha: alpha));

    final centre = Offset(size.width * 0.5, size.height * 0.50);
    Kit.sky(
      canvas,
      size,
      top: const Color(0xFF241408),
      mid: const Color(0xFF100806),
      bottom: const Color(0xFF030201),
      glow: const Color(0xFFFFC98A),
      glowAt: centre,
      glowStrength: 0.26 * enter * leave * energy,
    );
    Kit.drawStars(canvas, size, code,
        count: detail.scaled(24, 50, 80), alpha: 0.35 * leave, t: t);

    final camera = cameraFitting(size, 2.4, fillFraction: 0.34, fovY: 0.66);
    const renderer = Renderer3D(ambient: 0.44);

    // Fur: a fine procedural grain over a warm base. The grain is what stops
    // the bear reading as a stack of brown marbles — it is the same trick that
    // fixes plastic-looking surfaces across the catalogue.
    final fur = Material3D(
      baseColor: const Color(0xFF8A5A32),
      specular: 0.28,
      shininess: 18,
      fresnel: 0.34,
      rimColor: const Color(0xFFFFDFB8),
      envUp: const Color(0xFFFFE8CC),
      envDown: const Color(0xFF2A1808),
      envStrength: 0.22,
      sheen: 0.75,
      sheenColor: const Color(0xFFFFF0DC),
      subsurface: 0.42,
      detailNoise: 0.22,
      detailScale: 26.0,
      exposure: 1.35,
      pattern: (V3 pos, V3 normal) {
        // Alternating light/dark tufts, keyed off position so it is stable
        // while the bear turns — a time-varying pattern would shimmer.
        final v = math.sin(pos.x * 19.0) * math.sin(pos.y * 17.0) * math.sin(pos.z * 21.0);
        return Color.lerp(const Color(0xFF7A4E2A), const Color(0xFFA97B4C), (v + 1) * 0.5)!;
      },
    );
    final muzzle = Kit.clothMaterial(const Color(0xFFE8CBA8), sheen: 0.5);
    final nose = Kit.clothMaterial(const Color(0xFF3A2418), sheen: 0.2);
    final ribbon = Kit.clothMaterial(const Color(0xFFC0313F), sheen: 0.8);

    final breathe = math.sin(t * 4.4) * 0.020;
    final bob = math.sin(t * 2.6) * 0.045;
    final sway = math.sin(t * 1.9) * 0.05;
    final s = 0.92 * enter;

    // Body: an egg — a sphere scaled non-uniformly is the cheapest believable
    // torso, because a perfect sphere reads as a ball.
    //
    // Sphere tessellation is tiered: this is eight overlapping spheres, and the
    // torso + head alone were ~900 triangles at the old fixed 14×18. On the low
    // tier the parts are small on screen, so 8×10 reads the same at a third of
    // the cost — mesh time dominated this scene (profiled: ~5 ms of it).
    final big = detail.scaled(8, 12, 14);
    final bigLon = detail.scaled(10, 15, 18);
    final mid = detail.scaled(6, 8, 10);
    final midLon = detail.scaled(8, 11, 14);
    final bodyParts = <Mesh3D>[
      Mesh3D.sphere(big, bigLon, 0.62).transformed(
        scale: s * 0.98,
        offset: V3(sway * 0.4, -0.62 + bob, 0),
      ),
      // Head: larger relative to the body than life, which is the whole reason
      // a "cute" proportion reads as cute.
      Mesh3D.sphere(big, bigLon, 0.50).transformed(
        rotY: math.sin(t * 1.4) * 0.18,
        rotX: math.sin(t * 1.1) * 0.06,
        scale: s * (1.0 + breathe * 0.4),
        offset: V3(sway, 0.28 + bob * 1.2, 0.05),
      ),
      // Ears.
      Mesh3D.sphere(mid, midLon, 0.19).transformed(
        scale: s,
        offset: V3(-0.35 + sway, 0.66 + bob, 0.02),
      ),
      Mesh3D.sphere(mid, midLon, 0.19).transformed(
        scale: s,
        offset: V3(0.35 + sway, 0.66 + bob, 0.02),
      ),
      // Arms — lifted slightly, which reads as "waving hello".
      Mesh3D.sphere(mid, midLon, 0.21).transformed(
        rotZ: 0.45 + math.sin(t * 3.2) * 0.05,
        scale: s,
        offset: V3(-0.62 + sway * 1.4, -0.34 + bob, 0.10),
      ),
      Mesh3D.sphere(mid, midLon, 0.21).transformed(
        rotZ: -0.45 - math.sin(t * 3.2 + 0.6) * 0.05,
        scale: s,
        offset: V3(0.62 + sway * 1.4, -0.34 + bob, 0.10),
      ),
      // Feet.
      Mesh3D.sphere(mid, midLon, 0.26).transformed(
        scale: s,
        offset: V3(-0.32 + sway * 0.5, -1.18 + bob * 0.6, 0.14),
      ),
      Mesh3D.sphere(mid, midLon, 0.26).transformed(
        scale: s,
        offset: V3(0.32 + sway * 0.5, -1.18 + bob * 0.6, 0.14),
      ),
    ];
    // Same measured trade as the dragon: the bear is ~1400 triangles of
    // overlapping spheres, and the silhouette-glow hull over that costs ~5 ms
    // on every tier while adding almost nothing — the bear's own fur pattern
    // and the per-part highlights already separate it from the background.
    renderer.render(canvas, size, mergeAll(bodyParts),
        camera: camera, key: Kit.keyLight, fill: Kit.coolFill,
        material: fur, rimGlow: false);
    final bearScreen = camera.project(const V3(0, -0.15, 0), size);
    if (bearScreen != null) {
      Kit.halo(canvas, bearScreen, size.shortestSide * 0.36,
          const Color(0xFFFFC98A), 0.22 * enter * leave * energy);
    }

    // Muzzle + nose.
    final faceParts = <Mesh3D>[
      Mesh3D.sphere(10, 14, 0.22).transformed(
        scale: s,
        offset: V3(sway, 0.17 + bob * 1.2, 0.44),
      ),
    ];
    renderer.render(canvas, size, mergeAll(faceParts),
        camera: camera, key: Kit.keyLight, fill: Kit.coolFill,
        material: muzzle, rimGlow: false);
    renderer.render(
      canvas,
      size,
      Mesh3D.sphere(8, 10, 0.085).transformed(
        scale: s,
        offset: V3(sway, 0.24 + bob * 1.2, 0.64),
      ),
      camera: camera,
      key: Kit.keyLight,
      fill: Kit.coolFill,
      material: nose,
      rimGlow: false,
    );

    // Eyes: two dark beads plus a specular glint, drawn in screen space so the
    // highlight never lands on the wrong side as the bear turns.
    final eyeL = camera.project(V3(-0.17 + sway, 0.40 + bob, 0.47), size);
    final eyeR = camera.project(V3(0.17 + sway, 0.40 + bob, 0.47), size);
    final eyeR2 = size.shortestSide * 0.026 * s;
    for (final e in <Offset?>[eyeL, eyeR]) {
      if (e == null) continue;
      canvas.drawCircle(e, eyeR2, Paint()..color = const Color(0xFF1A1008));
      canvas.drawCircle(
        e + Offset(-eyeR2 * 0.30, -eyeR2 * 0.32),
        eyeR2 * 0.36,
        Paint()..color = Colors.white.withValues(alpha: 0.9),
      );
    }

    // Ribbon bow at the neck.
    final bowParts = <Mesh3D>[
      Mesh3D.torus(0.26, 0.055, detail.scaled(18, 26, 34), 8).transformed(
        rotX: math.pi / 2 + 0.18,
        scale: s,
        offset: V3(sway * 0.8, -0.14 + bob, 0.02),
      ),
      Mesh3D.sphere(6, 8, 0.10).transformed(
        scale: s,
        offset: V3(sway * 0.8, -0.14 + bob, 0.26),
      ),
    ];
    renderer.render(canvas, size, mergeAll(bowParts),
        camera: camera, key: Kit.keyLight, fill: Kit.coolFill,
        material: ribbon, rimGlow: false);

    // Hearts floating up — the emotional cue, not decoration.
    final hearts = ParticlePool.of(
      code: code,
      motion: ParticleMotion.rise,
      count: (detail.scaled(24, 54, 88) * Combo.particles(comboCount)).round(),
    );
    final heartCount = detail == PaintedDetail.low ? hearts.length ~/ 2 : hearts.length ~/ 3;
    for (var i = 0; i < heartCount; i++) {
      final p = Offset(
        hearts.xAt(i, t * 0.8) * size.width,
        hearts.yAt(i, t * 0.8) * size.height,
      );
      final a = hearts.alphaAt(i, t) * 0.8 * leave;
      if (a <= 0.02) continue;
      _heart(canvas, p, size.shortestSide * 0.016 * hearts.sizeAt(i, size),
          const Color(0xFFFF6E88), a);
    }
    Kit.drawPool(canvas, size, hearts, t,
        ramp: const <Color>[Color(0xFFFF9BB0), Color(0xFFFFD0D8)],
        alpha: 0.5 * leave,
        detail: detail,
        glow: false);

    Kit.ground(canvas, size, Offset(size.width * 0.5, size.height * 0.79),
        size.width * 0.42, 0.34 * enter * leave);
    Kit.title(canvas, size,
        comboCount > 1 ? 'Gấu bông ×$comboCount' : 'Gấu bông', 0.9 * leave);
    Kit.vignette(canvas, size, strength: 0.40);
    canvas.restore();
  }

  /// A heart as two arcs and a point — cheaper and crisper than a font glyph.
  void _heart(Canvas canvas, Offset at, double r, Color color, double alpha) {
    if (alpha <= 0.01 || r < 0.3) return;
    final p = Paint()
      ..color = color.withValues(alpha: alpha)
      ..blendMode = BlendMode.plus;
    final path = Path()
      ..moveTo(at.dx, at.dy + r * 0.85)
      ..cubicTo(
        at.dx - r * 1.55, at.dy - r * 0.25,
        at.dx - r * 0.55, at.dy - r * 1.30,
        at.dx, at.dy - r * 0.42,
      )
      ..cubicTo(
        at.dx + r * 0.55, at.dy - r * 1.30,
        at.dx + r * 1.55, at.dy - r * 0.25,
        at.dx, at.dy + r * 0.85,
      )
      ..close();
    canvas.drawPath(path, p);
  }
}

// =============================================================================
// 7. FIREWORKS — the subject is the light: three shells, three bursts
// =============================================================================

class FireworksSpec extends ProceduralSpec {
  const FireworksSpec();

  @override
  String get code => 'phoahoa_proc';

  @override
  String get name => 'Pháo hoa rực trời';

  @override
  int get durationMs => 11000;

  @override
  void paint(
    Canvas canvas,
    Size size,
    double t,
    PaintedDetail detail,
    int comboCount,
  ) {
    if (size.isEmpty || size.width <= 1 || size.height <= 1) return;
    final alpha = Beat.alpha(t);
    if (alpha <= 0.002) return;

    final enter = Beat.enter(t);
    final leave = Beat.leave(t);
    final energy = Combo.energy(comboCount);

    // Fireworks are additive throughout, so the layer is cleared to transparent
    // and every element composites with `plus` — that is what makes overlapping
    // bursts glow instead of muddying into grey.
    canvas.saveLayer(Offset.zero & size, Paint()..color = Colors.white.withValues(alpha: alpha));

    Kit.sky(
      canvas,
      size,
      top: const Color(0xFF08040F),
      mid: const Color(0xFF030208),
      bottom: const Color(0xFF010102),
      glow: Kit.violet,
      glowAt: Offset(size.width * 0.5, size.height * 0.42),
      glowStrength: 0.14 * enter * leave * energy,
    );
    Kit.drawStars(canvas, size, code,
        count: detail.scaled(50, 110, 170), alpha: 0.5 * leave, t: t);

    // Three bursts, staggered so there is always something happening. Each has
    // its own origin (normalised), colour ramp and start moment.
    final shells = <({double x, double y, double start, List<Color> ramp, double size})>[
      (
        x: 0.32,
        y: 0.36,
        start: 0.06,
        ramp: const <Color>[Kit.gold, Color(0xFFFFE9A8), Colors.white],
        size: 0.30,
      ),
      (
        x: 0.68,
        y: 0.30,
        start: 0.22,
        ramp: const <Color>[Kit.rose, Color(0xFFFFB0C0), Colors.white],
        size: 0.26,
      ),
      (
        x: 0.50,
        y: 0.46,
        start: 0.40,
        ramp: const <Color>[Kit.ice, Color(0xFFB9F0FF), Colors.white],
        size: 0.34,
      ),
    ];

    for (var s = 0; s < shells.length; s++) {
      final shell = shells[s];
      // Local time for this shell: 0 at launch, 1 when the burst is spent.
      final lt = ((t - shell.start) / 0.42).clamp(0.0, 1.0);
      if (lt <= 0) continue;
      final cx = size.width * shell.x;
      final cy = size.height * shell.y;

      // Rising trail: the rocket climbing to the burst point.
      if (lt < 0.32) {
        final climb = lt / 0.32;
        final y = size.height * 0.92 - (size.height * 0.92 - cy) * Curves.easeOut.transform(climb);
        final trailAlpha = 0.9 * (1.0 - climb) * leave;
        for (var k = 0; k < 5; k++) {
          canvas.drawCircle(
            Offset(cx + math.sin(climb * 6 + k) * 1.5, y + k * size.shortestSide * 0.02),
            size.shortestSide * 0.004 * (1 - k / 6),
            Paint()
              ..color = shell.ramp.first.withValues(alpha: trailAlpha * (1 - k / 5))
              ..blendMode = BlendMode.plus,
          );
        }
        continue;
      }

      // Burst: an expanding radial field. Progress within the burst.
      final bt = ((lt - 0.32) / 0.68).clamp(0.0, 1.0);
      if (bt <= 0) continue;

      final flash = (1.0 - bt * 1.7).clamp(0.0, 1.0);
      if (flash > 0.01) {
        Kit.halo(canvas, Offset(cx, cy), size.shortestSide * shell.size * 0.70,
            shell.ramp.first, 0.55 * flash * leave * energy);
      }

      final spokes = detail.scaled(18, 34, 48);
      final rays = shell.ramp;
      final spread = shell.size * size.shortestSide * (0.15 + bt * 1.05);
      for (var i = 0; i < spokes; i++) {
        final ang = (i / spokes) * math.pi * 2 + s * 0.7;
        final jitter = 0.75 + 0.25 * math.sin(i * 12.9898).abs();
        final r = spread * jitter;
        final fade = (1.0 - bt).clamp(0.0, 1.0);
        final tipX = cx + math.cos(ang) * r;
        final tipY = cy + math.sin(ang) * r * 0.92 + bt * bt * size.height * 0.06;
        final color = rays[i % rays.length];
        // The streak: a line from 62 % to the tip, which reads as a falling
        // ember rather than a dot at the end of a stick.
        final tailX = cx + math.cos(ang) * r * 0.62;
        final tailY = cy + math.sin(ang) * r * 0.62 * 0.92 + bt * bt * size.height * 0.05;
        canvas.drawLine(
          Offset(tailX, tailY),
          Offset(tipX, tipY),
          Paint()
            ..color = color.withValues(alpha: 0.75 * fade * leave)
            ..strokeWidth = math.max(0.8, size.shortestSide * 0.0035 * (1 - bt * 0.6))
            ..strokeCap = StrokeCap.round
            ..blendMode = BlendMode.plus,
        );
        // Falling sparks beneath the burst, giving it weight.
        if (detail.blurAllowed && i % 3 == 0) {
          final fall = bt * bt * size.shortestSide * 0.16;
          canvas.drawCircle(
            Offset(tipX, tipY + fall),
            size.shortestSide * 0.004,
            Paint()
              ..color = color.withValues(alpha: 0.55 * fade * leave)
              ..blendMode = BlendMode.plus,
          );
        }
      }

      // Core white-hot point.
      if (flash > 0.01) {
        canvas.drawCircle(
          Offset(cx, cy),
          size.shortestSide * 0.020 * flash,
          Paint()
            ..color = Colors.white.withValues(alpha: 0.95 * flash * leave)
            ..blendMode = BlendMode.plus,
        );
      }
    }

    // Ambient embers drifting up through the whole scene.
    final embers = ParticlePool.of(
      code: code,
      motion: ParticleMotion.rise,
      count: (detail.scaled(40, 90, 150) * Combo.particles(comboCount)).round(),
    );
    Kit.drawPool(canvas, size, embers, t,
        ramp: const <Color>[Kit.ember, Kit.gold, Colors.white],
        alpha: 0.45 * leave,
        detail: detail);

    // Extra shells on a big combo: one per escalation step, placed on a ring.
    final extra = (comboCount - 1).clamp(0, 4);
    for (var i = 0; i < extra; i++) {
      final ang = (i / 4.0) * math.pi * 2 + 1.1;
      final lt = ((t - 0.10 - i * 0.07) / 0.38).clamp(0.0, 1.0);
      if (lt <= 0.3) continue;
      final bt = ((lt - 0.3) / 0.7).clamp(0.0, 1.0);
      final cx = size.width * (0.5 + math.cos(ang) * 0.30);
      final cy = size.height * (0.42 + math.sin(ang) * 0.20);
      for (var k = 0; k < 12; k++) {
        final a2 = (k / 12.0) * math.pi * 2;
        final r = size.shortestSide * 0.20 * (0.2 + bt);
        canvas.drawLine(
          Offset(cx + math.cos(a2) * r * 0.6, cy + math.sin(a2) * r * 0.6),
          Offset(cx + math.cos(a2) * r, cy + math.sin(a2) * r),
          Paint()
            ..color = Kit.goldLight.withValues(alpha: 0.6 * (1 - bt) * leave)
            ..strokeWidth = math.max(0.7, size.shortestSide * 0.003)
            ..blendMode = BlendMode.plus,
        );
      }
    }

    Kit.title(canvas, size,
        comboCount > 1 ? 'Pháo hoa ×$comboCount' : 'Pháo hoa', 0.95 * leave);
    Kit.vignette(canvas, size, strength: 0.38);
    canvas.restore();
  }
}

// =============================================================================
// 8. LASER GUN — a hammered alloy chassis with a charging emitter
// =============================================================================

class LaserGunSpec extends ProceduralSpec {
  const LaserGunSpec();

  @override
  String get code => 'sunglaser_proc';

  @override
  String get name => 'Súng laser';

  @override
  int get durationMs => 11000;

  @override
  void paint(
    Canvas canvas,
    Size size,
    double t,
    PaintedDetail detail,
    int comboCount,
  ) {
    if (size.isEmpty || size.width <= 1 || size.height <= 1) return;
    final alpha = Beat.alpha(t);
    if (alpha <= 0.002) return;

    final enter = Beat.enter(t);
    final leave = Beat.leave(t);
    final perf = Beat.perform(t);
    final energy = Combo.energy(comboCount);

    canvas.saveLayer(Offset.zero & size, Paint()..color = Colors.white.withValues(alpha: alpha));

    Kit.sky(
      canvas,
      size,
      top: const Color(0xFF050C16),
      mid: const Color(0xFF03060C),
      bottom: const Color(0xFF010102),
      glow: const Color(0xFF37E8FF),
      glowAt: Offset(size.width * 0.56, size.height * 0.46),
      glowStrength: 0.24 * enter * leave * energy,
    );
    Kit.drawStars(canvas, size, code,
        count: detail.scaled(30, 70, 110), alpha: 0.45 * leave, t: t);

    final camera = cameraFitting(size, 2.3, fillFraction: 0.36, fovY: 0.64);
    const renderer = Renderer3D(ambient: 0.38);

    final alloy = Material3D(
      baseColor: const Color(0xFF4E5A6E),
      specular: 1.9,
      shininess: 120,
      fresnel: 0.48,
      rimColor: const Color(0xFFA8E8FF),
      envUp: const Color(0xFFCFE8FF),
      envDown: const Color(0xFF0A0E16),
      envStrength: 0.55,
      anisotropy: 0.55,
      anisotropyDir: const V3(1, 0, 0),
      detailNoise: 0.12,
      detailScale: 30.0,
      exposure: 1.55,
    );
    final trim = Kit.goldMaterial(exposure: 1.7);

    // Charging: the emitter's intensity ramps with `perf` and pulses on a beat.
    final charge = (0.25 + 0.75 * Curves.easeIn.transform(perf.clamp(0.0, 1.0))) *
        (0.85 + 0.15 * math.sin(t * 18.0)) *
        enter *
        leave;
    final recoil = math.max(0.0, math.sin(t * 9.0)) * 0.02 * enter;
    // The gun floats and tilts: a static slab is a product shot, not a gift.
    final floatY = math.sin(t * 2.4) * 0.04;
    final tilt = -0.20 + math.sin(t * 1.6) * 0.05;
    final yaw = math.sin(t * 1.2) * 0.12;

    Mesh3D place(Mesh3D m) => m.transformed(
          rotY: yaw,
          rotZ: tilt,
          scale: 0.92 * enter,
          offset: V3(recoil, floatY, 0),
        );

    final chassis = <Mesh3D>[
      // Receiver.
      Mesh3D.beveledCube(0.92, bevel: 0.10).transformed(
        scale: 1.42, // stretched along X into a receiver block
        offset: const V3(0.05, 0.02, 0),
      ),
      // Barrel housing.
      Mesh3D.lathe(<(double, double)>[
        (0.00, -0.34),
        (0.17, -0.32),
        (0.17, 0.30),
        (0.12, 0.36),
        (0.00, 0.38),
      ], detail.scaled(12, 18, 24)).transformed(
        rotZ: -math.pi / 2,
        offset: const V3(0.78, 0.06, 0),
      ),
      // Grip, angled back like a real pistol.
      Mesh3D.beveledCube(0.44, bevel: 0.14).transformed(
        scale: 0.9,
        rotZ: 0.34,
        offset: const V3(-0.26, -0.52, 0),
      ),
      // Trigger guard: a partial torus, open at the top.
      Mesh3D.arcTorus(0.20, 0.035, math.pi * 0.15, math.pi * 0.9, 14, 6).transformed(
        rotY: 0,
        offset: const V3(-0.06, -0.28, 0),
      ),
      // Cooling fins on top.
      for (var i = 0; i < 3; i++)
        Mesh3D.beveledCube(0.30, bevel: 0.18).transformed(
          scale: 1.0,
          offset: V3(0.10 + i * 0.22, 0.30, 0),
        ),
    ];
    renderer.render(canvas, size, mergeAll(chassis.map(place).toList()),
        camera: camera, key: Kit.keyLight,
        fill: const Light3D(
          direction: V3(0.2, -0.4, -0.85),
          color: Color(0xFF66E8FF),
          intensity: 1.3,
        ),
        material: alloy, rimGlow: false);

    // Gold trim strip along the receiver.
    final trims = <Mesh3D>[
      Mesh3D.beveledCube(0.10, bevel: 0.2).transformed(
        scale: 3.4,
        offset: const V3(0.02, -0.16, 0.30),
      ),
      Mesh3D.torus(0.16, 0.028, 18, 6).transformed(
        rotZ: -math.pi / 2,
        offset: const V3(0.50, 0.06, 0),
      ),
    ];
    renderer.render(canvas, size, mergeAll(trims.map(place).toList()),
        camera: camera, key: Kit.keyLight, fill: Kit.coolFill,
        material: trim, rimGlow: false);

    // Emitter lens: an emissive disc that is the scene's only true light source.
    final muzzlePos = V3(1.16, floatY + 0.06, 0);
    renderer.render(
      canvas,
      size,
      Mesh3D.lathe(<(double, double)>[
        (0.00, -0.02),
        (0.15, -0.02),
        (0.15, 0.02),
        (0.00, 0.02),
      ], 18).transformed(
        rotZ: -math.pi / 2,
        scale: enter,
        offset: muzzlePos,
      ),
      camera: camera,
      key: Kit.keyLight,
      fill: Kit.coolFill,
      material: Material3D(
        baseColor: const Color(0xFF8FF6FF),
        emissive: 1.6 * charge,
        specular: 2.0,
        shininess: 200,
        fresnel: 0.2,
        exposure: 2.4,
      ),
      rimGlow: false,
    );

    final muzzle = camera.project(muzzlePos, size);
    if (muzzle != null) {
      Kit.halo(canvas, muzzle, size.shortestSide * (0.10 + 0.10 * charge),
          const Color(0xFF6FF0FF), 0.75 * charge * energy);
      // The beam: a tapered quad that only exists while the gun is charged.
      final beamLen = size.longestSide * 1.25 * charge;
      final beamW = size.shortestSide * (0.010 + 0.014 * charge);
      canvas.drawPath(
        Path()
          ..moveTo(muzzle.dx, muzzle.dy - beamW)
          ..lineTo(muzzle.dx + beamLen, muzzle.dy - beamW * 0.35)
          ..lineTo(muzzle.dx + beamLen, muzzle.dy + beamW * 0.35)
          ..lineTo(muzzle.dx, muzzle.dy + beamW)
          ..close(),
        Paint()
          ..shader = ui.Gradient.linear(
            muzzle,
            muzzle + Offset(beamLen, 0),
            <Color>[
              Colors.white.withValues(alpha: 0.95),
              const Color(0xFF8FF6FF).withValues(alpha: 0.75),
              const Color(0xFF37C8FF).withValues(alpha: 0.30),
              const Color(0xFF37C8FF).withValues(alpha: 0),
            ],
            const <double>[0.0, 0.10, 0.45, 1.0],
          )
          ..blendMode = BlendMode.plus,
      );
      // Impact glow where the beam leaves the frame — implies a target.
      Kit.halo(canvas, Offset(size.width * 1.02, muzzle.dy),
          size.shortestSide * 0.16, const Color(0xFF8FF6FF), 0.35 * charge);
      if (detail.blurAllowed) {
        Kit.spark(canvas, muzzle, size.shortestSide * 0.030 * charge,
            0.9 * charge);
      }
    }

    // Charge motes converging on the emitter.
    final motes = ParticlePool.of(
      code: code,
      motion: ParticleMotion.orbit,
      count: (detail.scaled(20, 46, 80) * Combo.particles(comboCount)).round(),
      minRadius: 0.16,
      maxRadius: 0.30,
    );
    if (muzzle != null) {
      Kit.drawPool(canvas, size, motes, (t * 1.6) % 1.0,
          ramp: const <Color>[Color(0xFF37C8FF), Color(0xFFB9F6FF)],
          alpha: 0.8 * charge,
          driftX: (muzzle.dx / size.width) - 0.5,
          driftY: (muzzle.dy / size.height) - 0.5,
          detail: detail);
    }

    Kit.title(canvas, size,
        comboCount > 1 ? 'Súng laser ×$comboCount' : 'Súng laser', 0.9 * leave);
    Kit.vignette(canvas, size, strength: 0.40);
    canvas.restore();
  }
}

// =============================================================================
// 9. GOLDEN CAGE — a filigree dome, a bird inside, the door swinging open
// =============================================================================

class GoldenCageSpec extends ProceduralSpec {
  const GoldenCageSpec();

  @override
  String get code => 'longchim_proc';

  @override
  String get name => 'Lồng chim vàng';

  @override
  int get durationMs => 12000;

  @override
  void paint(
    Canvas canvas,
    Size size,
    double t,
    PaintedDetail detail,
    int comboCount,
  ) {
    if (size.isEmpty || size.width <= 1 || size.height <= 1) return;
    final alpha = Beat.alpha(t);
    if (alpha <= 0.002) return;

    final enter = Beat.enter(t);
    final leave = Beat.leave(t);
    final perf = Beat.perform(t);
    final energy = Combo.energy(comboCount);

    canvas.saveLayer(Offset.zero & size, Paint()..color = Colors.white.withValues(alpha: alpha));

    final centre = Offset(size.width * 0.5, size.height * 0.46);
    Kit.sky(
      canvas,
      size,
      top: const Color(0xFF1E1206),
      mid: const Color(0xFF0B0603),
      bottom: const Color(0xFF010101),
      glow: const Color(0xFFFFB347),
      glowAt: centre,
      glowStrength: 0.30 * enter * leave * energy,
    );
    Kit.drawStars(canvas, size, code,
        count: detail.scaled(30, 70, 110), alpha: 0.4 * leave, t: t);

    final camera = cameraFitting(size, 2.6, fillFraction: 0.38, fovY: 0.66);
    const renderer = Renderer3D(ambient: 0.40);
    final gold = Kit.goldMaterial(exposure: 2.0);

    final spin = perf * math.pi * 0.75;
    final lift = math.sin(t * 2.2) * 0.045;
    final s = 0.92 * enter;

    // Base: a plinth with a rim.
    final baseParts = <Mesh3D>[
      Mesh3D.lathe(<(double, double)>[
        (0.00, -1.28),
        (0.86, -1.28),
        (0.90, -1.16),
        (0.86, -1.06),
        (0.00, -1.06),
      ], detail.scaled(16, 26, 38)).transformed(
        rotY: spin,
        scale: s,
        offset: V3(0, lift, 0),
      ),
      Mesh3D.torus(0.86, 0.05, detail.scaled(18, 30, 42), 6).transformed(
        rotX: math.pi / 2,
        rotY: spin,
        scale: s,
        offset: V3(0, -1.06 + lift, 0),
      ),
    ];
    // Plinth: lathed, smooth and large. Its silhouette glow cost ~2 ms per
    // frame; the lathe's own normal curvature gives it a bright rim already.
    renderer.render(canvas, size, mergeAll(baseParts),
        camera: camera, key: Kit.keyLight, fill: Kit.coolFill,
        material: gold, rimGlow: false);

    // Bars: vertical tubes arranged on a circle, each with a slight inward
    // bow. Straight bars read as a fence; a bow reads as a crafted cage.
    //
    // This was the most expensive scene in the set (12 ms at high, almost all
    // of it mesh): every bar is a swept tube with a 4‑point path, and the old
    // 18 bars × 18 hoops-segments × 8 tube-segments added up. The tier values
    // below cut triangle count by ~3× on the low tier with no visible change —
    // the bars are thin enough that their cross-section never resolves.
    final bars = <Mesh3D>[];
    final barCount = detail.scaled(9, 12, 15);
    final tubeSeg = detail.scaled(3, 4, 6);
    for (var i = 0; i < barCount; i++) {
      final ang = (i / barCount) * math.pi * 2 + spin;
      final r = 0.80;
      final bx = math.cos(ang) * r;
      final bz = math.sin(ang) * r;
      // Door gap: skip two bars on the front-right so the door has an opening.
      if (i == 1 || i == 2) continue;
      bars.add(
        Mesh3D.tubeAlong(<V3>[
          V3(bx, -1.04, bz),
          V3(bx * 1.02, -0.30, bz * 1.02),
          V3(bx * 0.86, 0.42, bz * 0.86),
          V3(bx * 0.42, 0.92, bz * 0.42),
        ], tubeSeg, (u) => 0.030 - u * 0.008).transformed(
          rotY: 0,
          scale: s,
          offset: V3(0, lift, 0),
        ),
      );
    }
    // Horizontal hoops.
    final hoopSeg = detail.scaled(14, 22, 30);
    for (var h = 0; h < 3; h++) {
      final hy = -0.72 + h * 0.52;
      final hr = 0.80 - (h == 2 ? 0.20 : h * 0.06);
      bars.add(
        Mesh3D.torus(hr, 0.026, hoopSeg, detail.scaled(4, 5, 6)).transformed(
          rotX: math.pi / 2,
          rotY: spin,
          scale: s,
          offset: V3(0, hy + lift, 0),
        ),
      );
    }
    // Crown ring and finial on top.
    bars.add(
      Mesh3D.arcTorus(0.34, 0.030, 0, math.pi, detail.scaled(14, 20, 26),
              detail.scaled(4, 5, 6))
          .transformed(
        rotX: math.pi / 2,
        rotY: spin,
        scale: s,
        offset: V3(0, 0.98 + lift, 0),
      ),
    );
    bars.add(
      Mesh3D.sphere(detail.scaled(6, 8, 10), detail.scaled(8, 10, 12), 0.075)
          .transformed(
        scale: s,
        offset: V3(0, 1.36 + lift, 0),
      ),
    );
    renderer.render(canvas, size, mergeAll(bars),
        camera: camera, key: Kit.keyLight, fill: Kit.coolFill,
        material: gold, rimGlow: false);

    // The door: a small arc that swings outward as the gift plays.
    final doorOpen = 0.18 + 0.82 * Curves.easeInOut.transform(perf.clamp(0.0, 1.0));
    final doorAng = math.pi * 0.5 + doorOpen * 1.15;
    renderer.render(
      canvas,
      size,
      Mesh3D.arcTorus(0.32, 0.024, -0.9, 1.8, 16, 6).transformed(
        rotY: doorAng,
        rotX: math.pi / 2,
        scale: s,
        offset: V3(math.cos(spin) * 0.80, -0.30 + lift, math.sin(spin) * 0.80),
      ),
      camera: camera,
      key: Kit.keyLight,
      fill: Kit.coolFill,
      material: gold,
      rimGlow: false,
    );

    // The bird: body, head, tail fan, and a wing that beats.
    final hop = math.sin(t * 3.4).abs() * 0.10;
    final birdY = -0.42 + hop + lift;
    final birdParts = <Mesh3D>[
      Mesh3D.sphere(10, 14, 0.185).transformed(
        scale: 1.0,
        offset: V3(math.sin(t * 1.1) * 0.08, birdY, 0.10),
      ),
      Mesh3D.sphere(8, 10, 0.115).transformed(
        offset: V3(math.sin(t * 1.1) * 0.08 + 0.10, birdY + 0.18, 0.16),
      ),
      // Tail: a flattened cone fanned back.
      Mesh3D.cone(0.14, 0.34, 5).transformed(
        rotZ: 1.85,
        scale: 0.8,
        offset: V3(math.sin(t * 1.1) * 0.08 - 0.20, birdY - 0.02, 0.06),
      ),
    ];
    renderer.render(canvas, size, mergeAll(birdParts),
        camera: camera, key: Kit.keyLight, fill: Kit.coolFill,
        material: Kit.clothMaterial(const Color(0xFF3FA8E8), sheen: 0.85),
        rimGlow: false);
    // Wing, beating.
    final wingFlap = math.sin(t * 12.0) * 0.55;
    renderer.render(
      canvas,
      size,
      Mesh3D.lathe(<(double, double)>[
        (0.00, 0.00),
        (0.20, 0.05),
        (0.26, 0.16),
        (0.10, 0.26),
        (0.00, 0.30),
      ], 8, closeBottom: false, closeTop: false).transformed(
        rotZ: wingFlap,
        rotY: -0.4,
        offset: V3(math.sin(t * 1.1) * 0.08 + 0.06, birdY + 0.06, 0.20),
      ),
      camera: camera,
      key: Kit.keyLight,
      fill: Kit.coolFill,
      material: Kit.clothMaterial(const Color(0xFF7FCFF8), sheen: 0.9),
      rimGlow: false,
    );

    // Glints on the cage hoops.
    if (detail.blurAllowed) {
      for (var i = 0; i < 6; i++) {
        final ang = (i / 6.0) * math.pi * 2 + spin;
        final p = camera.project(
            V3(math.cos(ang) * 0.80, -0.72 + (i % 3) * 0.52 + lift, math.sin(ang) * 0.80),
            size);
        if (p == null) continue;
        final a = math.sin(((t * 0.9 + i / 6.0) % 1.0) * math.pi);
        if (a < 0.4) continue;
        Kit.spark(canvas, p, size.shortestSide * 0.020 * a, a * 0.85 * leave);
      }
    }

    // Feathers drifting out through the open door.
    final feathers = ParticlePool.of(
      code: code,
      motion: ParticleMotion.fall,
      count: (detail.scaled(18, 42, 72) * Combo.particles(comboCount)).round(),
    );
    Kit.drawPool(canvas, size, feathers, t,
        ramp: const <Color>[Color(0xFF3FA8E8), Color(0xFFB9E8FF), Kit.goldLight],
        alpha: 0.75 * leave * (0.4 + 0.6 * doorOpen),
        detail: detail);

    Kit.ground(canvas, size, Offset(size.width * 0.5, size.height * 0.80),
        size.width * 0.44, 0.32 * enter * leave);
    Kit.title(canvas, size,
        comboCount > 1 ? 'Lồng chim ×$comboCount' : 'Lồng chim vàng', 0.9 * leave);
    Kit.vignette(canvas, size, strength: 0.42);
    canvas.restore();
  }
}

// =============================================================================
// 10. SNOW STORM — a vortex of ice crystals around a bright core
// =============================================================================

class SnowStormSpec extends ProceduralSpec {
  const SnowStormSpec();

  @override
  String get code => 'baotuyet_proc';

  @override
  String get name => 'Bão tuyết';

  @override
  int get durationMs => 11000;

  @override
  void paint(
    Canvas canvas,
    Size size,
    double t,
    PaintedDetail detail,
    int comboCount,
  ) {
    if (size.isEmpty || size.width <= 1 || size.height <= 1) return;
    final alpha = Beat.alpha(t);
    if (alpha <= 0.002) return;

    final enter = Beat.enter(t);
    final leave = Beat.leave(t);
    final perf = Beat.perform(t);
    final energy = Combo.energy(comboCount);

    canvas.saveLayer(Offset.zero & size, Paint()..color = Colors.white.withValues(alpha: alpha));

    final centre = Offset(size.width * 0.5, size.height * 0.46);
    Kit.sky(
      canvas,
      size,
      top: const Color(0xFF0A1622),
      mid: const Color(0xFF050B12),
      bottom: const Color(0xFF010306),
      glow: const Color(0xFFBCEEFF),
      glowAt: centre,
      glowStrength: 0.26 * enter * leave * energy,
    );
    Kit.drawStars(canvas, size, code,
        count: detail.scaled(26, 60, 95), alpha: 0.3 * leave, t: t);

    final camera = cameraFitting(size, 2.0, fillFraction: 0.30, fovY: 0.66);
    const renderer = Renderer3D(ambient: 0.36);
    final ice = Kit.iceMaterial();

    // The core: a slowly turning snow star — six lathed arms from a hexagonal
    // hub, which is what real snow crystals look like and what distinguishes
    // this gift from a generic "shiny sphere".
    final coreScale = 0.90 * enter;
    if (coreScale > 0.02) {
      final arms = <Mesh3D>[];
      final armCount = 6;
      for (var i = 0; i < armCount; i++) {
        final ang = (i / armCount) * math.pi * 2 + perf * 0.55;
        final arm = Mesh3D.lathe(<(double, double)>[
          (0.00, 0.00),
          (0.10, 0.10),
          (0.13, 0.44),
          (0.06, 0.62),
          (0.00, 0.72),
        ], 5, closeBottom: false, closeTop: false).transformed(
          rotZ: math.pi / 2,
          rotY: ang,
          offset: V3(math.cos(ang) * 0.34, math.sin(ang) * 0.34, 0),
        );
        arms.add(arm);
      }
      // Hub.
      arms.add(Mesh3D.lathe(<(double, double)>[
        (0.00, -0.10),
        (0.22, -0.06),
        (0.22, 0.06),
        (0.00, 0.10),
      ], 12));
      final star = mergeAll(arms).transformed(
        rotZ: math.sin(t * 0.7) * 0.25,
        rotX: 0.18 + math.sin(t * 0.9) * 0.12,
        scale: coreScale,
        offset: V3(0, 0.05 + math.sin(t * 2.4) * 0.05, 0),
      );
      renderer.render(canvas, size, star,
          camera: camera,
          key: Kit.keyLight,
          fill: const Light3D(
            direction: V3(0.3, -0.5, -0.8),
            color: Color(0xFFBCEEFF),
            intensity: 1.5,
          ),
          material: ice,
          faceted: true);
      final cp = camera.project(const V3(0, 0.05, 0), size);
      if (cp != null) {
        Kit.halo(canvas, cp, size.shortestSide * 0.26, const Color(0xFFBCEEFF),
            0.45 * enter * leave * energy);
        Kit.spark(canvas, cp, size.shortestSide * 0.036, 0.9 * leave);
      }
    }

    // Vortex: three counter-rotating orbit pools at different radii. Layering
    // opposite rotations is what reads as a storm rather than a carousel.
    final inner = ParticlePool.of(
      code: '$code|in',
      motion: ParticleMotion.orbit,
      count: (detail.scaled(24, 54, 90) * Combo.particles(comboCount)).round(),
      minRadius: 0.10,
      maxRadius: 0.22,
    );
    final outer = ParticlePool.of(
      code: code,
      motion: ParticleMotion.orbit,
      count: (detail.scaled(40, 90, 150) * Combo.particles(comboCount)).round(),
      minRadius: 0.24,
      maxRadius: 0.52,
    );
    Kit.drawPool(canvas, size, outer, perf,
        ramp: const <Color>[Kit.iceDeep, Kit.ice, Colors.white],
        alpha: 0.85 * leave,
        spread: 1.0 + Combo.excess(comboCount) * 0.25,
        detail: detail);
    Kit.drawPool(canvas, size, inner, 1.0 - perf,
        ramp: const <Color>[Colors.white, Color(0xFFE6FAFF)],
        alpha: 0.75 * leave,
        sizeScale: 0.8,
        detail: detail);

    // Crystals: real octahedra tumbling through the storm, on the high tier.
    if (detail != PaintedDetail.low) {
      final crystals = <Mesh3D>[];
      final rng = math.Random(4471);
      final count = detail.scaled(0, 8, 14);
      for (var i = 0; i < count; i++) {
        final phase = rng.nextDouble();
        final ang = (phase + perf * 0.7) * math.pi * 2;
        final radius = 0.9 + rng.nextDouble() * 0.9;
        final y = ((phase * 1.7 + t * 0.9) % 1.0) * 3.2 - 1.6;
        final s = 0.055 + rng.nextDouble() * 0.055;
        crystals.add(
          Mesh3D.octahedron(s).transformed(
            rotX: t * 2.4 + i,
            rotY: t * 1.9 + i * 0.5,
            offset: V3(math.cos(ang) * radius, y, math.sin(ang) * radius),
          ),
        );
      }
      renderer.render(canvas, size, mergeAll(crystals),
          camera: camera, key: Kit.keyLight, fill: Kit.coolFill,
          material: ice, faceted: true, rimGlow: false);
    }

    // Frost haze at the edges — cold air pooling at the bottom of the frame.
    Kit.haze(canvas, size, const Color(0xFF9BD8F0), 0.20 * enter * leave,
        fromY: 0.55, toY: 1.0);

    Kit.title(canvas, size,
        comboCount > 1 ? 'Bão tuyết ×$comboCount' : 'Bão tuyết', 0.9 * leave);
    Kit.vignette(canvas, size, strength: 0.48);
    canvas.restore();
  }
}
