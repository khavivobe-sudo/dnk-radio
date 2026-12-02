import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../painted/painted_gift_scene.dart';
import 'renderer3d.dart';

/// v3.8.0 detail pass, wave 2 — the five "spectacle" gifts rebuilt with real
/// modelling vocabulary.
///
/// These replace the earlier versions for the same gift codes. The difference is
/// the same one that fixed wave 1: the old scenes were one or two primitives with
/// a glow, the new ones are **assemblies**. A real diamond is a 58-facet cut, not
/// a cone; a crown is a band plus filigree plus five settings plus pearls; a rocket
/// is a nose cone, a fuselage, a bell and four fins.
abstract final class Gift3dDetailScenes2 {
  static List<PaintedGiftScene> get all => const <PaintedGiftScene>[
        DiamondCutScene(),
        RoyalCrownScene(),
        RocketLaunchScene(),
        LivingGlobeScene(),
        SingularityScene(),
      ];
}

// =============================================================================
// shared
// =============================================================================

void _sky(Canvas canvas, Size size, {
  required Color top,
  required Color mid,
  required Color bottom,
  Color? glow,
  Offset? glowAt,
  double glowStrength = 0.24,
}) {
  final rect = Offset.zero & size;
  canvas.drawRect(
    rect,
    Paint()
      ..shader = ui.Gradient.linear(
        rect.topCenter,
        rect.bottomCenter,
        [top, mid, bottom],
        const [0.0, 0.55, 1.0],
      ),
  );
  final at = glowAt ?? Offset(size.width * 0.5, size.height * 0.50);
  final c = glow ?? const Color(0xFFFFFFFF);
  canvas.drawCircle(
    at,
    size.longestSide * 0.62,
    Paint()
      ..shader = ui.Gradient.radial(
        at,
        size.longestSide * 0.62,
        [
          c.withValues(alpha: glowStrength),
          c.withValues(alpha: glowStrength * 0.20),
          c.withValues(alpha: 0),
        ],
        const [0.0, 0.45, 1.0],
      ),
  );
}

void _stars(Canvas canvas, Size size, double t, int seed, {required int count, required double alpha}) {
  if (count <= 0) return;
  final rng = math.Random(seed);
  for (var i = 0; i < count; i++) {
    final x = rng.nextDouble() * size.width;
    final y = rng.nextDouble() * size.height;
    final tw = 0.4 + 0.6 * math.sin(t * 7 + i).abs();
    canvas.drawCircle(
      Offset(x, y),
      rng.nextDouble() * 1.2 + 0.3,
      Paint()..color = Colors.white.withValues(alpha: alpha * tw),
    );
  }
}

void _spark(Canvas canvas, Offset at, double r, double alpha, {Color color = Colors.white}) {
  if (alpha <= 0.01 || r < 0.3) return;
  final p = Paint()
    ..color = color.withValues(alpha: alpha)
    ..strokeCap = StrokeCap.round
    ..strokeWidth = math.max(0.7, r * 0.14)
    ..blendMode = BlendMode.plus;
  canvas.drawLine(at + Offset(-r, 0), at + Offset(r, 0), p);
  canvas.drawLine(at + Offset(0, -r), at + Offset(0, r), p);
  // Two smaller arms at 45° make it read as a star rather than a plus sign.
  final s2 = r * 0.45;
  final d = s2 * 0.707;
  canvas.drawLine(at + Offset(-d, -d), at + Offset(d, d), p..strokeWidth = math.max(0.5, r * 0.08));
  canvas.drawLine(at + Offset(-d, d), at + Offset(d, -d), p);
  canvas.drawCircle(
    at,
    r * 0.35,
    Paint()
      ..color = color.withValues(alpha: alpha * 0.45)
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, r * 0.45)
      ..blendMode = BlendMode.plus,
  );
}

// =============================================================================
// 1. KIM CƯƠNG — a real brilliant cut (58 facets)
// =============================================================================
class DiamondCutScene extends PaintedGiftScene {
  const DiamondCutScene();

  @override
  String get code => 'kimcuong';

  @override
  String get name => 'Kim cương lấp lánh';

  @override
  int get durationMs => 11000;

  @override
  int get drawBudget => 60;

  @override
  void paint(Canvas canvas, Size size, double t, PaintedDetail detail) {
    if (size.isEmpty || size.width <= 1 || size.height <= 1) return;
    final opacity = PaintedGiftScene.opacity(t);
    if (opacity <= 0.001) return;

    canvas.saveLayer(Offset.zero & size, Paint()..color = Colors.white.withValues(alpha: opacity));

    final center = Offset(size.width * 0.5, size.height * 0.47);
    final exit = PaintedGiftScene.exit(t);
    final enter = Curves.easeOutBack.transform((t / 0.26).clamp(0.0, 1.0));

    _sky(
      canvas,
      size,
      top: const Color(0xFF0C1428),
      mid: const Color(0xFF05080F),
      bottom: const Color(0xFF010205),
      glow: const Color(0xFFBFE8FF),
      glowAt: center,
      glowStrength: 0.20 * enter * exit,
    );
    _stars(canvas, size, t, 2201, count: detail.scaled(30, 55, 85), alpha: 0.45 * exit);

    final camera = cameraFitting(size, 1.75, fillFraction: 0.32, fovY: 0.74);
    final renderer = Renderer3D(ambient: 0.34);
    final spin = t * math.pi * 1.7;

    const key = Light3D(direction: V3(-0.34, -0.70, -0.63), color: Color(0xFFFFFFFF), intensity: 2.05);
    const fill = Light3D(direction: V3(0.66, 0.44, -0.32), color: Color(0xFF6FD4FF), intensity: 1.15);

    // ---- the cut ---------------------------------------------------------
    //
    // A brilliant cut is: a flat **table** on top, a **crown** of 32 facets sloping
    // down to the **girdle** (the widest ring), and a **pavilion** of 24 facets
    // converging on the culet at the bottom. Building it as three lathes with
    // different segment counts gives the correct facet rhythm:
    //   crown   → 8-16 sides, two tiers
    //   girdle  → a thin high-segment ring
    //   pavilion→ 8 sides converging to a point
    final segs = detail == PaintedDetail.low ? 8 : (detail == PaintedDetail.medium ? 10 : 16);

    final table = Mesh3D.disc(0.62, segs, thickness: 0.018)
        .transformed(offset: V3(0, 1.34, 0));
    final crown = Mesh3D.lathe(<(double, double)>[
      (0.62, 1.33),
      (1.10, 0.72),
      (1.22, 0.42),
    ], segs, closeBottom: false, closeTop: false);
    final girdle = Mesh3D.disc(1.24, segs * 2, innerRadius: 1.20, thickness: 0.10)
        .transformed(offset: V3(0, 0.36, 0));
    final pavilion = Mesh3D.lathe(<(double, double)>[
      (1.22, 0.31),
      (0.95, -0.42),
      (0.45, -1.02),
      (0.0, -1.34),
    ], segs, closeBottom: false, closeTop: false);

    // The culet: a tiny facet at the very bottom so the point is not razor sharp
    // (a real stone always has one).
    final culet = Mesh3D.disc(0.045, 6, thickness: 0.02)
        .transformed(offset: V3(0, -1.34, 0));

    final body = mergeAll(<Mesh3D>[table, crown, girdle, pavilion, culet])
        .transformed(rotY: spin, rotX: 0.16 + math.sin(t * math.pi * 0.9) * 0.04, scale: 0.80 * enter);

    // ---- dispersion: each facet family gets a slightly different tint -----
    //
    // This is what "fire" means physically: the stone splits white light into
    // colours because different wavelengths refract at different angles. Faking it
    // with a view-dependent hue shift per facet is exactly the right cheat.
    final firePhase = t * math.pi * 2 * 0.55;
    final diamondMaterial = Material3D(
      baseColor: const Color(0xFFEAF9FF),
      specular: 2.9,
      shininess: 240,
      fresnel: 0.20,
      envUp: const Color(0xFFFFFFFF),
      envDown: const Color(0xFF4A6E94),
      envStrength: 0.46,
      transmission: 0.30,
      transmissionColor: const Color(0xFFE8F8FF),
      exposure: 1.30,
      pattern: (pos, normal) {
        // Facet-locked spectral tint. Using the normal's direction (rather than the
        // position) ties the colour to the facet orientation, so as the stone
        // rotates the colours sweep across the faces.
        final v = (normal.x * 0.6 + normal.z * 0.6 + math.sin(firePhase) * 0.30);
        final hue = (v * 140.0 + 200.0) % 360.0;
        final spectral = HSVColor.fromAHSV(1.0, hue, 0.30, 1.0).toColor();
        return Color.lerp(Colors.white, spectral, 0.42)!;
      },
    );

    renderer.render(
      canvas,
      size,
      body,
      camera: camera,
      key: key,
      fill: fill,
      material: diamondMaterial,
      faceted: true,
      rimGlow: true,
    );

    // ---- star burst: the cross-armed flare a diamond throws at the camera -
    if (detail.blurAllowed) {
      final cp = camera.project(V3.zero, size);
      if (cp != null) {
        final pulse = 0.55 + 0.45 * math.sin(t * math.pi * 2 * 1.6).abs();
        for (var i = 0; i < 4; i++) {
          final a = i * math.pi / 4 + t * 0.4;
          final len = size.shortestSide * (0.20 + 0.10 * pulse);
          canvas.drawLine(
            cp,
            cp + Offset(math.cos(a) * len, math.sin(a) * len),
            Paint()
              ..strokeWidth = size.shortestSide * 0.006
              ..strokeCap = StrokeCap.round
              ..shader = ui.Gradient.linear(
                cp,
                cp + Offset(math.cos(a) * len, math.sin(a) * len),
                [
                  const Color(0xFFFFFFFF).withValues(alpha: 0.55 * pulse * exit),
                  const Color(0xFFFFFFFF).withValues(alpha: 0),
                ],
              )
              ..blendMode = BlendMode.plus,
          );
        }
      }
    }

    // ---- caustic sparkles on facet corners ------------------------------
    if (detail != PaintedDetail.low) {
      for (var i = 0; i < detail.scaled(0, 8, 14); i++) {
        final rng = math.Random(4400 + i * 97);
        final ph = (t * 1.30 + rng.nextDouble()) % 1.0;
        final a = math.sin(ph * math.pi);
        if (a < 0.30) continue;
        final ang = rng.nextDouble() * math.pi * 2;
        final rad = size.shortestSide * (0.06 + rng.nextDouble() * 0.22);
        _spark(
          canvas,
          center + Offset(math.cos(ang) * rad, math.sin(ang) * rad * 0.86),
          size.shortestSide * 0.021 * a,
          a * 0.90 * exit,
          color: const Color(0xFFE8F8FF),
        );
      }
    }

    // ---- refracted rainbow fans under the stone -------------------------
    if (detail.blurAllowed) {
      for (var i = 0; i < 5; i++) {
        final hue = (t * 0.30 + i / 5.0) % 1.0;
        final c = HSVColor.fromAHSV(1.0, hue * 360, 0.62, 1.0).toColor();
        canvas.drawCircle(
          center + Offset((i - 2) * size.shortestSide * 0.026, size.height * 0.10),
          size.shortestSide * 0.055,
          Paint()
            ..color = c.withValues(alpha: 0.16 * exit)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 9)
            ..blendMode = BlendMode.plus,
        );
      }
    }

    canvas.restore();
  }
}

// =============================================================================
// 2. VƯƠNG MIỆN — crown with filigree, gems and pearls
// =============================================================================
class RoyalCrownScene extends PaintedGiftScene {
  const RoyalCrownScene();

  @override
  String get code => 'vuongmien';

  @override
  String get name => 'Vương miện hoàng gia';

  @override
  int get durationMs => 12000;

  @override
  int get drawBudget => 60;

  @override
  void paint(Canvas canvas, Size size, double t, PaintedDetail detail) {
    if (size.isEmpty || size.width <= 1 || size.height <= 1) return;
    final opacity = PaintedGiftScene.opacity(t);
    if (opacity <= 0.001) return;

    canvas.saveLayer(Offset.zero & size, Paint()..color = Colors.white.withValues(alpha: opacity));

    final center = Offset(size.width * 0.5, size.height * 0.50);
    final exit = PaintedGiftScene.exit(t);
    final enter = Curves.easeOutBack.transform((t / 0.28).clamp(0.0, 1.0));

    _sky(
      canvas,
      size,
      top: const Color(0xFF20140A),
      mid: const Color(0xFF0C0703),
      bottom: const Color(0xFF020101),
      glow: const Color(0xFFFFC24D),
      glowAt: center,
      glowStrength: 0.26 * enter * exit,
    );

    final camera = cameraFitting(size, 2.35, fillFraction: 0.34, fovY: 0.62);
    final renderer = Renderer3D(ambient: 0.42);
    final spin = t * math.pi * 0.85;

    const key = Light3D(direction: V3(-0.42, -0.62, -0.66), color: Color(0xFFFFF8E4), intensity: 1.95);
    const fill = Light3D(direction: V3(0.68, 0.42, -0.36), color: Color(0xFFFFA63C), intensity: 1.20);

    final gold = Material3D(
      baseColor: const Color(0xFFE8A317),
      specular: 2.15,
      shininess: 150,
      fresnel: 0.42,
      rimColor: const Color(0xFFFFF3C4),
      envUp: const Color(0xFFFFEFB0),
      envDown: const Color(0xFF2E1C05),
      envStrength: 0.52,
      exposure: 2.05,
      anisotropy: 0.40,
      anisotropyDir: const V3(0, 1, 0),
      detailNoise: 0.10,
      detailScale: 16.0,
    );

    // ---- the band: two layers (main band + filigree rim) ----------------
    final band = Mesh3D.torus(1.42, 0.20, detail.scaled(32, 50, 70), detail.scaled(7, 10, 14))
        .transformed(rotX: math.pi / 2 - 0.26, rotY: spin * 0.35, scale: 0.94 * enter);
    renderer.render(canvas, size, band, camera: camera, key: key, fill: fill, material: gold);

    // Filigree: a thinner torus slightly above the band, plus a scalloped arc
    // pattern. Two tori + arcs read as ornament rather than as a plain ring.
    final filigree = Mesh3D.torus(1.52, 0.055, detail.scaled(30, 46, 64), 6)
        .transformed(rotX: math.pi / 2 - 0.26, rotY: spin * 0.35, scale: 0.94 * enter,
            offset: const V3(0, 0.14, 0));
    renderer.render(canvas, size, filigree, camera: camera, key: key, fill: fill, material: gold, rimGlow: false);

    if (detail != PaintedDetail.low) {
      final arcs = <Mesh3D>[];
      final arcCount = detail.scaled(0, 6, 10);
      for (var i = 0; i < arcCount; i++) {
        final a0 = (i / arcCount) * math.pi * 2;
        arcs.add(
          Mesh3D.arcTorus(1.48, 0.035, a0, 0.34, 10, 6).transformed(
            rotX: math.pi / 2 - 0.26,
            rotY: spin * 0.35,
            scale: 0.94 * enter,
            offset: const V3(0, 0.22, 0),
          ),
        );
      }
      renderer.render(canvas, size, mergeAll(arcs), camera: camera, key: key, fill: fill,
          material: gold, rimGlow: false);
    }

    // ---- five points, each a lathed spike with a gem --------------------
    const pointCount = 5;
    final gems = <Mesh3D>[];
    final gemMaterials = <Material3D>[];
    final gemWorldPositions = <V3>[];

    for (var i = 0; i < pointCount; i++) {
      final ang = (i / pointCount) * math.pi * 2 + spin * 0.35 - math.pi * 0.5;
      final px = math.cos(ang) * 1.42;
      final pz = math.sin(ang) * 1.42;
      final isFront = math.sin(ang) > -0.15;
      final height = (isFront ? 1.35 : 1.06) * 0.94 * enter;

      // Spike: a lathed profile with a collar at the base and a taper to a point.
      final spike = Mesh3D.lathe(<(double, double)>[
        (0.24, 0.0),
        (0.28, 0.10),
        (0.17, 0.30),
        (0.13, height * 0.75),
        (0.055, height * 0.94),
        (0.0, height),
      ], detail.scaled(6, 9, 12)).transformed(
        rotX: -math.sin(ang) * 0.12,
        rotZ: math.cos(ang) * 0.12,
        offset: V3(px, 0.30, pz),
      );
      renderer.render(canvas, size, spike, camera: camera, key: key, fill: fill,
          material: gold, faceted: false, rimGlow: false);

      // Gem on the tip: an octahedron reads as a cut stone at this size.
      final gemPos = V3(px, 0.30 + height * 0.92, pz);
      gemWorldPositions.add(gemPos);
      final gem = Mesh3D.octahedron(0.20 + (isFront ? 0.04 : 0.0)).transformed(
        rotX: t * 1.8 + i,
        rotY: -t * 1.4,
        offset: gemPos,
      );
      gems.add(gem);
      gemMaterials.add(Material3D(
        baseColor: _gemColor(i),
        specular: 2.6,
        shininess: 220,
        fresnel: 0.28,
        envUp: Colors.white,
        envDown: const Color(0xFF1A0A20),
        envStrength: 0.5,
        transmission: 0.35,
        transmissionColor: _gemColor(i),
        iridescence: 0.40,
        exposure: 1.45,
      ));
    }
    // Gems share topology but differ in material, so they are drawn per-gem. Nine
    // calls is fine; merging would force one colour.
    for (var i = 0; i < gems.length; i++) {
      renderer.render(canvas, size, gems[i], camera: camera, key: key, fill: fill,
          material: gemMaterials[i], faceted: true, rimGlow: false);
    }

    // ---- centre jewel: the largest stone, front and centre --------------
    final crownJewel = Mesh3D.icosahedron(0.34)
        .transformed(rotY: t * 1.6, rotX: 0.15, offset: const V3(0, 0.20, 1.46));
    renderer.render(
      canvas,
      size,
      crownJewel,
      camera: camera,
      key: key,
      fill: fill,
      material: const Material3D(
        baseColor: Color(0xFFD8324A),
        specular: 2.8,
        shininess: 240,
        fresnel: 0.25,
        envUp: Color(0xFFFFC0D0),
        envDown: Color(0xFF300810),
        envStrength: 0.48,
        transmission: 0.28,
        transmissionColor: Color(0xFFFF6070),
        exposure: 1.50,
      ),
      faceted: true,
    );

    // ---- pearls hanging from the band ----------------------------------
    if (detail != PaintedDetail.low) {
      final pearls = <Mesh3D>[];
      final pearlPositions = <V3>[];
      final strands = detail.scaled(3, 5, 7);
      for (var s = 0; s < strands; s++) {
        final ang = (s / strands) * math.pi * 2 + spin * 0.35;
        final baseX = math.cos(ang) * 1.42;
        final baseZ = math.sin(ang) * 1.42;
        final beadCount = detail.scaled(3, 4, 6);
        for (var b = 0; b < beadCount; b++) {
          final drop = 0.14 + b * 0.16;
          final sway = math.sin(t * 2.2 + s + b * 0.5) * 0.045;
          final pos = V3(baseX + sway, -0.10 - drop, baseZ + sway * 0.5);
          pearlPositions.add(pos);
          pearls.add(Mesh3D.sphere(6, 8, 0.075).transformed(offset: pos));
        }
      }
      renderer.render(
        canvas,
        size,
        mergeAll(pearls),
        camera: camera,
        key: key,
        fill: fill,
        material: const Material3D(
          baseColor: Color(0xFFF6F0E4),
          specular: 1.5,
          shininess: 120,
          fresnel: 0.45,
          rimColor: Color(0xFFFFFFFF),
          envUp: Color(0xFFFFF8F0),
          envDown: Color(0xFF3A3030),
          envStrength: 0.45,
          subsurface: 0.55,
          exposure: 1.85,
        ),
        rimGlow: false,
      );
    }

    // ---- travelling glints around the crown ----------------------------
    if (detail.blurAllowed) {
      for (var i = 0; i < 8; i++) {
        final ph = (t * 0.85 + i / 8.0) % 1.0;
        final a = math.sin(ph * math.pi);
        if (a < 0.35) continue;
        final gp = camera.project(gemWorldPositions[i % gemWorldPositions.length], size);
        if (gp == null) continue;
        _spark(canvas, gp, size.shortestSide * 0.024 * a, a * 0.95 * exit);
      }
      final jp = camera.project(const V3(0, 0.20, 1.46), size);
      if (jp != null) {
        _spark(canvas, jp, size.shortestSide * 0.034 * (0.6 + 0.4 * math.sin(t * 7).abs()),
            0.95 * exit);
      }
    }

    canvas.restore();
  }

  Color _gemColor(int i) {
    const colors = <Color>[
      Color(0xFFD8324A), // ruby
      Color(0xFF2F7FD8), // sapphire
      Color(0xFF2FA85A), // emerald
      Color(0xFF9B4FD8), // amethyst
      Color(0xFFE8A317), // topaz
    ];
    return colors[i % colors.length];
  }
}

// =============================================================================
// 3. PHI THUYỀN — a three-stage rocket with four engines
// =============================================================================
class RocketLaunchScene extends PaintedGiftScene {
  const RocketLaunchScene();

  @override
  String get code => 'phithuyen';

  @override
  String get name => 'Phi thuyền vũ trụ';

  @override
  int get durationMs => 12000;

  @override
  int get drawBudget => 60;

  @override
  void paint(Canvas canvas, Size size, double t, PaintedDetail detail) {
    if (size.isEmpty || size.width <= 1 || size.height <= 1) return;
    final opacity = PaintedGiftScene.opacity(t);
    if (opacity <= 0.001) return;

    canvas.saveLayer(Offset.zero & size, Paint()..color = Colors.white.withValues(alpha: opacity));

    final exit = PaintedGiftScene.exit(t);
    final climb = Curves.easeInOut.transform(t.clamp(0.0, 1.0));

    _sky(
      canvas,
      size,
      top: const Color(0xFF040A18),
      mid: const Color(0xFF071226),
      bottom: const Color(0xFF01030A),
      glow: const Color(0xFF4FB8E8),
      glowAt: Offset(size.width * 0.5, size.height * 0.78),
      glowStrength: 0.22 * exit,
    );
    _stars(canvas, size, t * 0.5, 3301, count: detail.scaled(40, 70, 110), alpha: 0.50 * exit);

    final camera = cameraFitting(size, 2.6, fillFraction: 0.30, fovY: 0.74);
    final renderer = Renderer3D(ambient: 0.30);

    // The rocket climbs and banks slightly.
    final yOffset = 1.5 - climb * 3.6;
    final bank = math.sin(t * math.pi * 1.5) * 0.16;
    final spinY = t * math.pi * 0.55;

    const key = Light3D(direction: V3(-0.40, -0.56, -0.73), color: Color(0xFFF4FAFF), intensity: 1.70);
    const fill = Light3D(direction: V3(0.70, 0.46, -0.34), color: Color(0xFF3F9FE0), intensity: 1.05);

    final hullMat = Material3D(
      baseColor: const Color(0xFFE4ECF6),
      specular: 1.65,
      shininess: 96,
      fresnel: 0.52,
      rimColor: const Color(0xFFD8ECFF),
      envUp: const Color(0xFFF4FAFF),
      envDown: const Color(0xFF1A2A3C),
      envStrength: 0.46,
      exposure: 1.85,
      detailNoise: 0.06,
      detailScale: 20.0,
      pattern: (pos, normal) {
        // A painted racing stripe around the fuselage: this single detail is what
        // makes the hull read as a vehicle rather than a white capsule.
        final band = (pos.y - 0.10).abs() < 0.085 && normal.y.abs() < 0.60;
        return band ? const Color(0xFFE8483A) : Colors.white;
      },
    );
    const metalMat = Material3D(
      baseColor: Color(0xFF98A8BC),
      specular: 1.9,
      shininess: 130,
      fresnel: 0.55,
      envUp: Color(0xFFD8E4F0),
      envDown: Color(0xFF10161E),
      envStrength: 0.48,
      exposure: 1.80,
      detailNoise: 0.14,
      detailScale: 24.0,
    );

    // ---- nose cone: a tangent ogive, not a triangle --------------------
    // Nose cone: profile in ROCKET-LOCAL space (y = 0 is the fuselage base).
    final nose = Mesh3D.lathe(<(double, double)>[
      (0.355, 1.10),
      (0.335, 1.32),
      (0.285, 1.56),
      (0.215, 1.78),
      (0.115, 1.96),
      (0.0, 2.06),
    ], detail.scaled(12, 18, 26), closeBottom: false);

    // ---- fuselage: a lathed cylinder with a slight waist ----------------
    final fuselage = Mesh3D.lathe(<(double, double)>[
      (0.345, 0.0),
      (0.360, 0.10),
      (0.360, 0.55),
      (0.352, 1.00),
      (0.355, 1.10),
    ], detail.scaled(12, 18, 26), closeBottom: false, closeTop: false);

    // ---- engine bell: a flared lathe, clearly separate from the hull ----
    final bell = Mesh3D.lathe(<(double, double)>[
      (0.30, 0.0),
      (0.325, -0.10),
      (0.375, -0.30),
      (0.415, -0.46),
    ], detail.scaled(12, 16, 22), closeBottom: false, closeTop: false);

    // All three hull stages share the rocket's local coordinate system, so they
    // are merged and transformed ONCE. Transforming each stage separately with a
    // different offset was what tore the rocket into floating pieces.
    final hullWorld = mergeAll(<Mesh3D>[fuselage, nose, bell]).transformed(
      rotY: spinY,
      rotZ: bank,
      offset: V3(0, yOffset, 0),
    );
    renderer.render(canvas, size, hullWorld, camera: camera, key: key, fill: fill, material: hullMat);

    // Engine bell gets the metal material: drawn from the merged mesh would lose
    // the distinction, so it keeps its own small mesh in the same local space.
    final bellWorld = bell.transformed(rotY: spinY, rotZ: bank, offset: V3(0, yOffset, 0));
    renderer.render(canvas, size, bellWorld, camera: camera, key: key, fill: fill,
        material: metalMat, faceted: true);

    // ---- four fins with bevelled leading edges -------------------------
    final fins = <Mesh3D>[];
    for (var i = 0; i < 4; i++) {
      final ang = (i / 4) * math.pi * 2 + spinY;
      fins.add(
        // Fins sit at the BASE of the fuselage (local y ≈ 0.05) and stick out
        // radially. The same single transform puts them on the rocket.
        Mesh3D.beveledCube(0.58, bevel: 0.24).transformed(
          scale: 0.85,
          rotZ: ang,
          offset: V3(
            math.cos(ang) * 0.52,
            0.08,
            math.sin(ang) * 0.52,
          ),
        ).transformed(rotY: spinY, rotZ: bank, offset: V3(0, yOffset, 0)),
      );
    }
    renderer.render(canvas, size, mergeAll(fins), camera: camera, key: key, fill: fill,
        material: metalMat, faceted: true, rimGlow: false);

    // ---- portholes: emissive discs on the sunward side -----------------
    if (detail != PaintedDetail.low) {
      final ports = <Mesh3D>[];
      for (var p = 0; p < 3; p++) {
        ports.add(
          Mesh3D.disc(0.062, 12, thickness: 0.02).transformed(
            rotX: math.pi / 2,
            offset: V3(0, 0.92 - p * 0.30, 0.352),
          ).transformed(rotY: spinY, rotZ: bank, offset: V3(0, yOffset, 0)),
        );
      }
      renderer.render(
        canvas,
        size,
        mergeAll(ports),
        camera: camera,
        key: key,
        fill: fill,
        material: const Material3D(
          baseColor: Color(0xFF8FE8FF),
          specular: 2.2,
          shininess: 180,
          emissive: 0.85,
          exposure: 2.4,
        ),
        rimGlow: false,
      );
    }

    // ---- exhaust: three plasma cones -----------------------------------
    if (detail != PaintedDetail.low) {
      // The bell's mouth is at local y = -0.46, so the plume starts there.
      final plumeBase = camera.project(V3(0, yOffset - 0.50, 0), size);
      if (plumeBase != null) {
        for (var i = 0; i < 3; i++) {
          final ph = i / 3.0;
          final len = size.height * (0.10 + ph * 0.16) * (0.85 + 0.15 * math.sin(t * 20 + i));
          final w = size.width * (0.055 - ph * 0.030);
          canvas.drawPath(
            Path()
              ..moveTo(plumeBase.dx - w, plumeBase.dy)
              ..lineTo(plumeBase.dx + w, plumeBase.dy)
              ..lineTo(plumeBase.dx, plumeBase.dy + len)
              ..close(),
            Paint()
              ..shader = ui.Gradient.linear(
                plumeBase,
                plumeBase + Offset(0, len),
                [
                  const Color(0xFFFFFFF0).withValues(alpha: 0.90 * exit),
                  const Color(0xFFFFC24D).withValues(alpha: 0.55 * exit),
                  const Color(0xFFFF3A10).withValues(alpha: 0),
                ],
                const [0.0, 0.42, 1.0],
              )
              ..blendMode = BlendMode.plus,
          );
        }
        // Shock diamonds: the bright spots in a supersonic exhaust plume.
        for (var i = 0; i < 3; i++) {
          canvas.drawCircle(
            plumeBase + Offset(0, size.height * (0.045 + i * 0.035)),
            size.width * (0.020 - i * 0.005),
            Paint()
              ..color = const Color(0xFFFFFFFF).withValues(alpha: 0.55 * exit)
              ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3)
              ..blendMode = BlendMode.plus,
          );
        }
      }
    }

    // ---- smoke vortices trailing behind --------------------------------
    if (detail.blurAllowed) {
      final rng = math.Random(6601);
      for (var i = 0; i < detail.scaled(8, 16, 26); i++) {
        final prog = ((rng.nextDouble() + t * (0.35 + rng.nextDouble() * 0.5)) % 1.0);
        final x = size.width * (0.35 + (rng.nextDouble() - 0.5) * 0.35) +
            math.sin(t * 3 + i) * size.width * 0.05;
        final y = size.height * (0.55 + prog * 0.50);
        final r = size.width * (0.02 + prog * 0.06) * (0.6 + rng.nextDouble() * 0.8);
        canvas.drawCircle(
          Offset(x, y),
          r,
          Paint()
            ..color = const Color(0xFF9FD4FF).withValues(alpha: 0.10 * (1 - prog) * exit)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8),
        );
      }
    }

    canvas.restore();
  }
}

// =============================================================================
// 4. ĐỊA CẦU — a world with continents, clouds, night lights and a moon
// =============================================================================
class LivingGlobeScene extends PaintedGiftScene {
  const LivingGlobeScene();

  @override
  String get code => 'diaucau';

  @override
  String get name => 'Địa cầu xanh';

  @override
  int get durationMs => 13000;

  @override
  int get drawBudget => 60;

  @override
  void paint(Canvas canvas, Size size, double t, PaintedDetail detail) {
    if (size.isEmpty || size.width <= 1 || size.height <= 1) return;
    final opacity = PaintedGiftScene.opacity(t);
    if (opacity <= 0.001) return;

    canvas.saveLayer(Offset.zero & size, Paint()..color = Colors.white.withValues(alpha: opacity));

    final center = Offset(size.width * 0.5, size.height * 0.48);
    final exit = PaintedGiftScene.exit(t);
    final enter = Curves.easeOutCubic.transform((t / 0.28).clamp(0.0, 1.0));

    _sky(
      canvas,
      size,
      top: const Color(0xFF02040A),
      mid: const Color(0xFF040A14),
      bottom: const Color(0xFF010205),
      glow: const Color(0xFF2F7FD8),
      glowAt: center,
      glowStrength: 0.18 * exit,
    );
    _stars(canvas, size, t * 0.03, 7701, count: detail.scaled(55, 95, 145), alpha: 0.50 * exit);

    final camera = cameraFitting(size, 1.55, fillFraction: 0.30, fovY: 0.78);
    final renderer = Renderer3D(ambient: 0.20);
    final spin = t * math.pi * 1.25;

    const key = Light3D(direction: V3(-0.68, -0.36, -0.64), color: Color(0xFFFFF6E0), intensity: 1.85);
    const fill = Light3D(direction: V3(0.66, 0.34, -0.28), color: Color(0xFF2F5FB8), intensity: 0.60);

    // ---- the planet: four-octave continent noise ------------------------
    //
    // The previous version used two sines and produced blobs. Summing four
    // incommensurate octaves at decreasing amplitude gives coastlines with
    // headlands and islands — the difference between "green blobs" and "a map".
    final earth = Mesh3D.sphere(detail.scaled(20, 30, 44), detail.scaled(26, 40, 58), 1.0)
        .transformed(rotY: spin, rotX: 0.16 + math.sin(t * math.pi * 0.6) * 0.04, scale: enter);
    renderer.render(
      canvas,
      size,
      earth,
      camera: camera,
      key: key,
      fill: fill,
      material: Material3D(
        baseColor: const Color(0xFF16508E),
        specular: 0.95,
        shininess: 60,
        fresnel: 0.60,
        rimColor: const Color(0xFF9FD4FF),
        envUp: const Color(0xFFBFE8FF),
        envDown: const Color(0xFF03080F),
        envStrength: 0.34,
        exposure: 1.75,
        pattern: (pos, normal) {
          final lon = math.atan2(normal.z, normal.x);
          final lat = math.asin(normal.y.clamp(-1.0, 1.0));

          double octave(double fx, double fy, double phase) =>
              math.sin(lon * fx + phase) * math.cos(lat * fy + phase * 0.7);

          final h = octave(2.1, 2.8, 1.1) * 1.00 +
              octave(4.3, 5.7, 2.6) * 0.55 +
              octave(8.7, 11.3, 0.4) * 0.28 +
              octave(17.1, 22.9, 3.9) * 0.14;

          // Ice caps.
          if (lat.abs() > 1.18) {
            return const Color(0xFFE8F6FF);
          }
          if (h > 0.42) {
            // Land: greener near the equator, drier toward the poles.
            final dryness = (lat.abs() / 1.4).clamp(0.0, 1.0);
            return Color.lerp(
              const Color(0xFF2F7A3A),
              const Color(0xFF9A8A4A),
              dryness,
            )!;
          }
          if (h > 0.12) {
            // Shelf water: shallower, brighter.
            return const Color(0xFF2A7AB8);
          }
          return Colors.white;
        },
      ),
    );

    // ---- cloud layer: a slightly larger sphere with its own noise ------
    if (detail != PaintedDetail.low) {
      final clouds = Mesh3D.sphere(detail.scaled(14, 22, 32), detail.scaled(20, 30, 44), 1.022)
          .transformed(rotY: spin * 1.06, rotX: 0.16 + math.sin(t * math.pi * 0.6) * 0.04, scale: enter);
      renderer.render(
        canvas,
        size,
        clouds,
        camera: camera,
        key: key,
        fill: fill,
        material: Material3D(
          baseColor: const Color(0xFFFFFFFF),
          specular: 0.4,
          shininess: 20,
          fresnel: 0.30,
          envUp: const Color(0xFFFFFFFF),
          envDown: const Color(0xFF8A9AB0),
          envStrength: 0.25,
          exposure: 1.55,
          pattern: (pos, normal) {
            final lon = math.atan2(normal.z, normal.x);
            final lat = math.asin(normal.y.clamp(-1.0, 1.0));
            final c = math.sin(lon * 3.7 + 0.8) * math.cos(lat * 4.9) +
                math.sin(lon * 7.1) * math.cos(lat * 9.3) * 0.5 +
                math.sin(lat * 3.1) * 0.4;
            // Only the peaks of the noise show as cloud; the rest is transparent,
            // which is what gives broken cloud cover instead of a white shell.
            final a = ((c - 0.15) / 0.85).clamp(0.0, 1.0);
            return Color.fromARGB(
              (a * 235).round(),
              255,
              255,
              255,
            );
          },
        ),
        opacity: 0.75,
        rimGlow: false,
      );
    }

    // ---- night lights on the dark side --------------------------------
    if (detail.blurAllowed) {
      final gp = camera.project(V3.zero, size);
      if (gp != null) {
        final rPx = size.width * 0.128 * enter;
        final rng = math.Random(8802);
        // Warm city lights clustered on the shadow limb.
        for (var i = 0; i < detail.scaled(10, 20, 32); i++) {
          final ang = rng.nextDouble() * math.pi * 2;
          final rr = rng.nextDouble() * rPx * 0.82;
          final pos = gp + Offset(
            math.cos(ang) * rr + rPx * 0.35,
            math.sin(ang) * rr * 0.9,
          );
          canvas.drawCircle(
            pos,
            size.width * (0.0018 + rng.nextDouble() * 0.0032),
            Paint()
              ..color = const Color(0xFFFFE9A0).withValues(alpha: 0.55 * exit)
              ..blendMode = BlendMode.plus,
          );
        }
      }
    }

    // ---- atmosphere shell ---------------------------------------------
    if (detail.blurAllowed) {
      final gp = camera.project(V3.zero, size);
      if (gp != null) {
        final rPx = size.width * 0.128 * enter;
        canvas.drawCircle(
          gp,
          rPx * 1.55,
          Paint()
            ..shader = ui.Gradient.radial(
              gp,
              rPx * 1.55,
              [
                const Color(0xFF6FC0FF).withValues(alpha: 0),
                const Color(0xFF6FC0FF).withValues(alpha: 0.22 * exit),
                const Color(0xFF6FC0FF).withValues(alpha: 0),
              ],
              const [0.64, 0.86, 1.0],
            )
            ..blendMode = BlendMode.plus,
        );
      }
    }

    // ---- two satellite rings -------------------------------------------
    if (detail != PaintedDetail.low) {
      final rings = <Mesh3D>[
        Mesh3D.torus(1.48, 0.010, detail.scaled(34, 50, 70), 4)
            .transformed(rotX: math.pi / 2 - 0.30, rotY: spin * 0.55, scale: enter),
        Mesh3D.torus(1.72, 0.008, detail.scaled(30, 46, 62), 4)
            .transformed(rotX: math.pi / 2 + 0.24, rotY: -spin * 0.42, scale: enter),
      ];
      renderer.render(
        canvas,
        size,
        mergeAll(rings),
        camera: camera,
        key: key,
        fill: fill,
        material: const Material3D(
          baseColor: Color(0xFF9FE0FF),
          specular: 2.4,
          shininess: 200,
          fresnel: 0.30,
          envStrength: 0.5,
          emissive: 0.65,
          exposure: 2.6,
        ),
        opacity: 0.80,
        rimGlow: false,
      );
    }

    // ---- the Moon ------------------------------------------------------
    final moonOrb = spin * 1.7;
    final moon = Mesh3D.sphere(detail.scaled(6, 9, 12), detail.scaled(8, 12, 16), 0.135)
        .transformed(
          offset: V3(
            math.cos(moonOrb) * 2.15,
            math.sin(moonOrb * 0.55) * 0.30,
            math.sin(moonOrb) * 2.15,
          ),
        );
    renderer.render(
      canvas,
      size,
      moon,
      camera: camera,
      key: key,
      fill: fill,
      material: const Material3D(
        baseColor: Color(0xFFCFD6E0),
        specular: 0.30,
        shininess: 18,
        fresnel: 0.32,
        envStrength: 0.22,
        exposure: 1.60,
        detailNoise: 0.40,
        detailScale: 40.0,
      ),
      rimGlow: false,
    );

    canvas.restore();
  }
}

// =============================================================================
// 5. HỐ ĐEN — accretion disk, photon ring, jets, lensing
// =============================================================================
class SingularityScene extends PaintedGiftScene {
  const SingularityScene();

  @override
  String get code => 'hoden';

  @override
  String get name => 'Hố đen vũ trụ';

  @override
  int get durationMs => 15000;

  @override
  int get drawBudget => 60;

  @override
  void paint(Canvas canvas, Size size, double t, PaintedDetail detail) {
    if (size.isEmpty || size.width <= 1 || size.height <= 1) return;
    final opacity = PaintedGiftScene.opacity(t);
    if (opacity <= 0.001) return;

    canvas.saveLayer(Offset.zero & size, Paint()..color = Colors.white.withValues(alpha: opacity));

    final center = Offset(size.width * 0.5, size.height * 0.50);
    final exit = PaintedGiftScene.exit(t);
    final enter = Curves.easeOutCubic.transform((t / 0.30).clamp(0.0, 1.0));

    _sky(
      canvas,
      size,
      top: const Color(0xFF05030A),
      mid: const Color(0xFF090612),
      bottom: const Color(0xFF010103),
      glow: const Color(0xFFFF8A2F),
      glowAt: center,
      glowStrength: 0.14 * exit,
    );
    _stars(canvas, size, t * 0.03, 9901, count: detail.scaled(45, 80, 125), alpha: 0.42 * exit);

    final camera = cameraFitting(size, 3.0, fillFraction: 0.32, fovY: 0.72);
    final renderer = Renderer3D(ambient: 0.12);
    final spin = t * math.pi * 0.80;

    const key = Light3D(direction: V3(-0.52, -0.34, -0.79), color: Color(0xFFFFC87A), intensity: 2.10);
    const fill = Light3D(direction: V3(0.64, 0.60, -0.46), color: Color(0xFF7A5FE0), intensity: 0.85);

    // ---- accretion disk: three concentric bands, hottest inside ---------
    //
    // A single torus reads as a doughnut. Real disks have a temperature gradient:
    // white-hot at the ISCO, orange mid-disk, deep red at the outer edge. Building
    // it as three nested bands with different materials produces that gradient and
    // also gives the disk visible structure.
    final diskBands = <(double radius, double tube, Color hot, Color cool, double exposure)>[
      (1.30, 0.20, const Color(0xFFFFFFFF), const Color(0xFFFFE9B8), 2.85),
      (1.85, 0.26, const Color(0xFFFFE9B8), const Color(0xFFFF7A20), 2.35),
      (2.44, 0.30, const Color(0xFFFF9A3A), const Color(0xFFC82A08), 1.95),
    ];
    for (var i = 0; i < diskBands.length; i++) {
      final (rr, tt, hot, cool, exp) = diskBands[i];
      final disk = Mesh3D.torus(rr, tt, detail.scaled(40, 62, 86), detail.scaled(5, 8, 11))
          .transformed(
            rotX: math.pi / 2 - 0.50,
            rotY: spin * (1.0 + i * 0.12),
            scale: enter,
          );
      renderer.render(
        canvas,
        size,
        disk,
        camera: camera,
        key: key,
        fill: fill,
        material: Material3D(
          baseColor: cool,
          specular: 1.6,
          shininess: 70,
          fresnel: 0.35,
          envUp: hot,
          envDown: const Color(0xFF2A0A00),
          envStrength: 0.40,
          emissive: 0.42,
          exposure: exp,
          pattern: (pos, normal) {
            // Radial temperature gradient inside each band.
            final r = math.sqrt(pos.x * pos.x + pos.z * pos.z);
            final t01 = ((r - (rr - tt)) / (tt * 2)).clamp(0.0, 1.0);
            return Color.lerp(hot, cool, t01)!;
          },
          detailNoise: 0.22,
          detailScale: 28.0,
        ),
        opacity: 0.95,
        rimGlow: false,
      );
    }

    // ---- the event horizon and photon ring ----------------------------
    if (detail.blurAllowed) {
      final ep = camera.project(V3.zero, size);
      if (ep != null) {
        final rPx = size.width * 0.092 * enter;

        // Gravitational lensing: the disk behind the hole is bent up and over it.
        // Drawn as a bright arc above the shadow, which is the single most
        // recognisable feature of a real black-hole image.
        for (var i = 0; i < 2; i++) {
          canvas.drawArc(
            Rect.fromCircle(center: ep, radius: rPx * (1.16 + i * 0.10)),
            math.pi * (1.12 + i * 0.04) + math.sin(t * 0.8) * 0.06,
            math.pi * (0.74 - i * 0.10),
            false,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = rPx * (0.16 - i * 0.05)
              ..color = Color.lerp(const Color(0xFFFFFFF0), const Color(0xFFFFC24D), i / 2.0)!
                  .withValues(alpha: (0.75 - i * 0.25) * exit)
              ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4)
              ..blendMode = BlendMode.plus,
          );
        }

        // Photon ring: the sharp bright circle at the shadow's edge.
        canvas.drawCircle(
          ep,
          rPx,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = rPx * 0.10
            ..shader = ui.Gradient.sweep(
              ep,
              [
                const Color(0xFFFFFFF0).withValues(alpha: 0.95 * exit),
                const Color(0xFFFFB050).withValues(alpha: 0.80 * exit),
                const Color(0xFFFF6A20).withValues(alpha: 0.95 * exit),
                const Color(0xFFFFFFF0).withValues(alpha: 0.95 * exit),
              ],
              const [0.0, 0.35, 0.70, 1.0],
            )
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.6)
            ..blendMode = BlendMode.plus,
        );

        // The shadow itself.
        canvas.drawCircle(ep, rPx * 0.92, Paint()..color = const Color(0xFF000000));
        canvas.drawCircle(
          ep,
          rPx * 0.92,
          Paint()
            ..color = const Color(0xFF000000).withValues(alpha: 0.92)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
        );
      }
    }

    // ---- relativistic jets: two opposed cones -------------------------
    if (detail != PaintedDetail.low) {
      final ep = camera.project(V3.zero, size);
      if (ep != null) {
        for (final dir in <double>[-1.0, 1.0]) {
          final len = size.height * 0.30 * enter;
          final w = size.width * 0.030;
          canvas.drawPath(
            Path()
              ..moveTo(ep.dx - w, ep.dy)
              ..lineTo(ep.dx + w, ep.dy)
              ..lineTo(ep.dx + w * 0.25 + dir * w * 0.2, ep.dy + dir * len)
              ..lineTo(ep.dx - w * 0.25 + dir * w * 0.2, ep.dy + dir * len)
              ..close(),
            Paint()
              ..shader = ui.Gradient.linear(
                ep,
                ep + Offset(0, dir * len),
                [
                  const Color(0xFFE8F0FF).withValues(alpha: 0.50 * exit),
                  const Color(0xFF7A9FFF).withValues(alpha: 0.22 * exit),
                  const Color(0xFF7A9FFF).withValues(alpha: 0),
                ],
                const [0.0, 0.45, 1.0],
              )
              ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 10)
              ..blendMode = BlendMode.plus,
          );
        }
      }
    }

    // ---- infalling matter: streaks spiralling in ----------------------
    if (detail != PaintedDetail.low) {
      final rng = math.Random(9901);
      for (var i = 0; i < detail.scaled(0, 16, 28); i++) {
        final phase = rng.nextDouble();
        final cyc = ((t * 0.5 + phase) % 1.0);
        final r = 2.4 - cyc * 1.85;
        final ang = rng.nextDouble() * math.pi * 2 + cyc * 6.0;
        final sx = size.width * 0.5 + math.cos(ang) * r * size.width * 0.055;
        final sy = size.height * 0.5 + math.sin(ang) * r * size.width * 0.055 * 0.40;
        final nx = size.width * 0.5 + math.cos(ang + 0.30) * r * size.width * 0.055;
        final ny = size.height * 0.5 + math.sin(ang + 0.30) * r * size.width * 0.055 * 0.40;
        final a = math.sin(cyc * math.pi) * 0.80 * exit;
        canvas.drawLine(
          Offset(sx, sy),
          Offset(nx, ny),
          Paint()
            ..strokeWidth = 1.5
            ..strokeCap = StrokeCap.round
            ..color = Color.lerp(const Color(0xFFFFF0C0), const Color(0xFFFF5A10), cyc)!
                .withValues(alpha: a)
            ..blendMode = BlendMode.plus,
        );
      }
    }

    canvas.restore();
  }
}
