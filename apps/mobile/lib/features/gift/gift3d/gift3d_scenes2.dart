import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../painted/painted_gift_scene.dart';
import 'renderer3d.dart';

/// The second wave of 3D gifts (v3.6.0), built on the smooth/HDR renderer.
///
/// Each of these deliberately uses a *different* visual language from the first
/// five so the catalogue does not feel like one effect recoloured:
///   * [DiamondScene]   — hard facets, caustics, sparkle burst (a cut stone).
///   * [CrownScene]     — multiple assembled parts (band + points + gems).
///   * [RocketScene]    — motion: exhaust plume, banking turn, speed lines.
///   * [GlobeScene]     — a lit world map, atmosphere shell, night side.
///   * [BlackHoleScene] — accretion disk, gravitational lensing ring, infall.
abstract final class Gift3dScenes2 {
  static List<PaintedGiftScene> get all => const <PaintedGiftScene>[
        DiamondScene(),
        CrownScene(),
        RocketScene(),
        GlobeScene(),
        BlackHoleScene(),
      ];
}

// =============================================================================
// shared
// =============================================================================

void _studioBackdrop(
  Canvas canvas,
  Size size, {
  required Color top,
  required Color mid,
  required Color bottom,
  Color? glowColor,
  Offset? glowAt,
  double glowStrength = 0.28,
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
  final at = glowAt ?? Offset(size.width * 0.5, size.height * 0.5);
  final c = glowColor ?? const Color(0xFFFFFFFF);
  canvas.drawCircle(
    at,
    size.longestSide * 0.60,
    Paint()
      ..shader = ui.Gradient.radial(
        at,
        size.longestSide * 0.60,
        [c.withValues(alpha: glowStrength), c.withValues(alpha: glowStrength * 0.25), c.withValues(alpha: 0)],
        const [0.0, 0.45, 1.0],
      ),
  );
}

void _motes(
  Canvas canvas,
  Size size,
  double t,
  int seed, {
  int count = 36,
  Color color = const Color(0xFFE8F0FF),
  double alpha = 0.5,
  double rise = 0.25,
}) {
  if (count <= 0) return;
  final rng = math.Random(seed);
  for (var i = 0; i < count; i++) {
    final bx = rng.nextDouble();
    final by = rng.nextDouble();
    final speed = rise * (0.4 + rng.nextDouble());
    final sway = 0.008 + rng.nextDouble() * 0.022;
    final r = 0.5 + rng.nextDouble() * 1.3;
    final phase = rng.nextDouble() * math.pi * 2;

    final y = ((by - t * speed) % 1.0 + 1.0) % 1.0;
    final x = bx + math.sin(t * math.pi * 2 + phase) * sway;
    final tw = 0.4 + 0.6 * math.sin((t * 3.1 + phase) * math.pi).abs();
    canvas.drawCircle(
      Offset(x * size.width, y * size.height),
      r,
      Paint()..color = color.withValues(alpha: alpha * tw),
    );
  }
}

/// A 4-point sparkle — the classic "jewel glint" primitive.
void _sparkle(Canvas canvas, Offset at, double radius, double alpha, {Color color = Colors.white}) {
  if (alpha <= 0.01 || radius <= 0.2) return;
  final paint = Paint()
    ..color = color.withValues(alpha: alpha)
    ..strokeCap = StrokeCap.round
    ..strokeWidth = math.max(0.8, radius * 0.18)
    ..blendMode = BlendMode.plus;
  canvas.drawLine(at + Offset(-radius, 0), at + Offset(radius, 0), paint);
  canvas.drawLine(at + Offset(0, -radius), at + Offset(0, radius), paint);
  // Soft cross-glow underneath.
  canvas.drawCircle(
    at,
    radius * 0.55,
    Paint()
      ..color = color.withValues(alpha: alpha * 0.35)
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, radius * 0.5)
      ..blendMode = BlendMode.plus,
  );
}

// =============================================================================
// 1. KIM CƯƠNG — diamond with caustics
// =============================================================================
class DiamondScene extends PaintedGiftScene {
  const DiamondScene();

  @override
  String get code => 'kimcuong';

  @override
  String get name => 'Kim cương lấp lánh';

  @override
  int get durationMs => 10000;

  @override
  int get drawBudget => 56;

  @override
  void paint(Canvas canvas, Size size, double t, PaintedDetail detail) {
    if (size.isEmpty || size.width <= 1 || size.height <= 1) return;
    final opacity = PaintedGiftScene.opacity(t);
    if (opacity <= 0.001) return;

    canvas.saveLayer(Offset.zero & size, Paint()..color = Colors.white.withValues(alpha: opacity));

    final enter = Curves.easeOutBack.transform((t / 0.28).clamp(0.0, 1.0));
    final exit = PaintedGiftScene.exit(t);
    final center = Offset(size.width * 0.5, size.height * 0.48);

    _studioBackdrop(
      canvas,
      size,
      top: const Color(0xFF101830),
      mid: const Color(0xFF070B18),
      bottom: const Color(0xFF010206),
      glowColor: const Color(0xFFBFE8FF),
      glowAt: center,
      glowStrength: 0.22,
    );

    drawGlowBehind(canvas, center, size.width * 0.34, const Color(0xFFCFEFFF), 0.26 * enter * exit);

    final camera = cameraFitting(size, 1.5, fillFraction: 0.46, fovY: 0.80);
    final renderer = const Renderer3D(ambient: 0.30);
    final spin = t * math.pi * 1.8;

    // Hard white key from above-left, cyan fill from below-right: this is the
    // light rig that makes a diamond read as "bright, cold, crystalline".
    const key = Light3D(direction: V3(-0.36, -0.72, -0.60), color: Color(0xFFFFFFFF), intensity: 1.85);
    const fill = Light3D(direction: V3(0.62, 0.46, -0.35), color: Color(0xFF6FD4FF), intensity: 1.05);

    final stone = Material3D(
      // Near-white with a cool cast; the facets supply the contrast, not the albedo.
      baseColor: const Color(0xFFE8F8FF),
      specular: 2.6,
      shininess: 220,
      fresnel: 0.15,
      envUp: const Color(0xFFFFFFFF),
      envDown: const Color(0xFF3A5A80),
      envStrength: 0.42,
      exposure: 1.05,
      // Facet tinting: each plane lands on a slightly different blue, which is
      // what makes a cut stone glitter instead of glowing as one white mass.
      pattern: (pos, normal) {
        final v = (normal.x * 0.5 + normal.z * 0.5 + 0.5).clamp(0.0, 1.0);
        return Color.lerp(const Color(0xFFCFEEFF), const Color(0xFFFFFFFF), v)!;
      },
    );

    // ---- brilliant cut: a wide crown cone over a deep pavilion cone.
    final crown = Mesh3D.cone(1.35, 0.62, detail.scaled(10, 16, 24))
        .transformed(rotX: math.pi, scale: 1.0, offset: const V3(0, 0.42, 0));
    renderer.render(
      canvas,
      size,
      crown.transformed(rotY: spin * 0.55, scale: 0.85 * enter),
      camera: camera,
      key: key,
      fill: fill,
      material: stone,
      faceted: true,
    );

    final pavilion = Mesh3D.cone(1.35, 1.55, detail.scaled(10, 16, 24))
        .transformed(rotY: spin * 0.55, scale: 0.85 * enter, offset: V3(0, -0.30 * 0.85 * enter, 0));
    renderer.render(
      canvas,
      size,
      pavilion,
      camera: camera,
      key: key,
      fill: fill,
      material: stone,
      faceted: true,
    );

    // ---- caustic sparkles: short bursts of light on facet corners.
    if (detail != PaintedDetail.low) {
      final n = detail.scaled(0, 7, 12);
      for (var i = 0; i < n; i++) {
        final rng = math.Random(2200 + i * 131);
        final phase = rng.nextDouble();
        // Each sparkle flashes on its own rhythm.
        final cycle = ((t * 1.25 + phase) % 1.0);
        final a = math.sin(cycle * math.pi * 2).abs();
        if (a < 0.25) continue;
        final ang = rng.nextDouble() * math.pi * 2;
        final rad = size.width * (0.05 + rng.nextDouble() * 0.19);
        _sparkle(
          canvas,
          center + Offset(math.cos(ang) * rad, math.sin(ang) * rad * 0.85),
          size.width * 0.020 * a,
          a * 0.85 * exit,
          color: const Color(0xFFDFF6FF),
        );
      }
    }

    // ---- rainbow dispersion on the lower facets (a real diamond does this).
    if (detail.blurAllowed) {
      for (var i = 0; i < 3; i++) {
        final hue = (t * 0.35 + i / 3.0) % 1.0;
        final c = HSVColor.fromAHSV(1.0, hue * 360, 0.72, 1.0).toColor();
        canvas.drawCircle(
          center + Offset(0, size.height * (0.045 + i * 0.012)),
          size.width * (0.045 - i * 0.010),
          Paint()
            ..color = c.withValues(alpha: 0.16 * exit)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 7)
            ..blendMode = BlendMode.plus,
        );
      }
    }

    _motes(canvas, size, t, 3311, count: detail.scaled(14, 26, 40), color: const Color(0xFFDFF6FF), alpha: 0.55);

    canvas.restore();
  }
}

// =============================================================================
// 2. VƯƠNG MIỆN — assembled crown
// =============================================================================
class CrownScene extends PaintedGiftScene {
  const CrownScene();

  @override
  String get code => 'vuongmien';

  @override
  String get name => 'Vương miện hoàng gia';

  @override
  int get durationMs => 11000;

  @override
  int get drawBudget => 58;

  @override
  void paint(Canvas canvas, Size size, double t, PaintedDetail detail) {
    if (size.isEmpty || size.width <= 1 || size.height <= 1) return;
    final opacity = PaintedGiftScene.opacity(t);
    if (opacity <= 0.001) return;

    canvas.saveLayer(Offset.zero & size, Paint()..color = Colors.white.withValues(alpha: opacity));

    final enter = Curves.easeOutBack.transform((t / 0.30).clamp(0.0, 1.0));
    final exit = PaintedGiftScene.exit(t);
    final center = Offset(size.width * 0.5, size.height * 0.48);

    _studioBackdrop(
      canvas,
      size,
      top: const Color(0xFF20140A),
      mid: const Color(0xFF0D0803),
      bottom: const Color(0xFF030201),
      glowColor: const Color(0xFFFFC24D),
      glowAt: center,
      glowStrength: 0.30,
    );

    drawGlowBehind(canvas, center, size.width * 0.40, const Color(0xFFFFC24D), 0.30 * enter * exit);

    final camera = cameraFitting(size, 1.9, fillFraction: 0.32, fovY: 0.72);
    final renderer = const Renderer3D(ambient: 0.30);
    final spin = t * math.pi * 1.1;

    const key = Light3D(direction: V3(-0.44, -0.66, -0.61), color: Color(0xFFFFF6D8), intensity: 1.60);
    const fill = Light3D(direction: V3(0.66, 0.40, -0.34), color: Color(0xFFFF9E3C), intensity: 0.95);

    final gold = Material3D(
      baseColor: const Color(0xFFE8A317),
      specular: 1.85,
      shininess: 120,
      fresnel: 0.45,
      envUp: const Color(0xFFFFEFB0),
      envDown: const Color(0xFF2E1C05),
      envStrength: 0.50,
      exposure: 1.55,
      pattern: (pos, normal) {
        // Slight vertical sheen variation so the band does not read as one tube.
        final v = (math.sin(pos.y * 12.0) * 0.5 + 0.5);
        return Color.lerp(const Color(0xFFD89210), const Color(0xFFFFD86A), v)!;
      },
    );

    final gemRed = Material3D(
      baseColor: const Color(0xFFD8324A),
      specular: 2.4,
      shininess: 200,
      fresnel: 0.30,
      envUp: const Color(0xFFFFB0C0),
      envDown: const Color(0xFF300810),
      envStrength: 0.50,
      exposure: 1.20,
    );
    final gemBlue = Material3D(
      baseColor: const Color(0xFF2F7FD8),
      specular: 2.4,
      shininess: 200,
      fresnel: 0.30,
      envUp: const Color(0xFFB0D8FF),
      envDown: const Color(0xFF081830),
      envStrength: 0.50,
      exposure: 1.20,
    );

    // ---- the band: a thick gold ring, tilted so the opening shows.
    final band = Mesh3D.torus(1.30, 0.26, detail.scaled(28, 44, 60), detail.scaled(6, 9, 12))
        .transformed(rotX: math.pi / 2 - 0.30, rotY: spin * 0.40, scale: 0.92 * enter);
    renderer.render(canvas, size, band, camera: camera, key: key, fill: fill, material: gold);

    // ---- five points rising from the band, each capped with a gem.
    const points = 5;
    for (var i = 0; i < points; i++) {
      final ang = (i / points) * math.pi * 2 + spin * 0.40;
      final px = math.cos(ang) * 1.30;
      final pz = math.sin(ang) * 1.30;
      // The back points sit lower so the silhouette stays readable.
      final isFront = math.sin(ang) > -0.1;
      final height = (isFront ? 1.15 : 0.92) * 0.92 * enter;

      final spike = Mesh3D.cone(0.26, height, detail.scaled(7, 11, 16))
          .transformed(
            rotX: 0.18 * math.cos(ang),
            rotZ: -0.18 * math.sin(ang),
            offset: V3(px, height * 0.42, pz),
          );
      renderer.render(
        canvas,
        size,
        spike,
        camera: camera,
        key: key,
        fill: fill,
        material: gold,
        faceted: true,
      );

      // Gem on the tip.
      final gemPos = V3(px, height * 0.92, pz);
      final gem = Mesh3D.icosahedron(0.20).transformed(
        rotX: t * 2.0 + i,
        rotY: -t * 1.6,
        offset: gemPos,
      );
      renderer.render(
        canvas,
        size,
        gem,
        camera: camera,
        key: key,
        fill: fill,
        material: i.isEven ? gemRed : gemBlue,
        faceted: true,
      );
      // A glint that travels around the crown.
      final gp = camera.project(gemPos, size);
      if (gp != null && detail.blurAllowed) {
        final ph = ((t * 0.9 + i / points) % 1.0);
        final a = math.sin(ph * math.pi).abs();
        _sparkle(canvas, gp, size.width * 0.016 * a, a * 0.9 * exit);
      }
    }

    // ---- center jewel: bigger, on the front of the band.
    final centerGem = Mesh3D.icosahedron(0.30).transformed(
      rotY: t * 1.5,
      rotX: 0.2,
      offset: V3(0, 0.06, 1.34),
    );
    renderer.render(
      canvas,
      size,
      centerGem,
      camera: camera,
      key: key,
      fill: fill,
      material: gemRed,
      faceted: true,
    );
    final cgp = camera.project(const V3(0, 0.06, 1.34), size);
    if (cgp != null && detail.blurAllowed) {
      _sparkle(canvas, cgp, size.width * 0.030 * (0.7 + 0.3 * math.sin(t * 9)), 0.9 * exit);
    }

    _motes(canvas, size, t, 4477, count: detail.scaled(12, 24, 36), color: const Color(0xFFFFE0A0), alpha: 0.5);

    canvas.restore();
  }
}

// =============================================================================
// 3. PHI THUYỀN — rocket with exhaust
// =============================================================================
class RocketScene extends PaintedGiftScene {
  const RocketScene();

  @override
  String get code => 'phithuyen';

  @override
  String get name => 'Phi thuyền vũ trụ';

  @override
  int get durationMs => 11000;

  @override
  int get drawBudget => 58;

  @override
  void paint(Canvas canvas, Size size, double t, PaintedDetail detail) {
    if (size.isEmpty || size.width <= 1 || size.height <= 1) return;
    final opacity = PaintedGiftScene.opacity(t);
    if (opacity <= 0.001) return;

    canvas.saveLayer(Offset.zero & size, Paint()..color = Colors.white.withValues(alpha: opacity));

    final exit = PaintedGiftScene.exit(t);

    _studioBackdrop(
      canvas,
      size,
      top: const Color(0xFF07101F),
      mid: const Color(0xFF0A1830),
      bottom: const Color(0xFF01040C),
      glowColor: const Color(0xFF4FB8E8),
      glowAt: Offset(size.width * 0.5, size.height * 0.72),
      glowStrength: 0.24,
    );

    _motes(canvas, size, t * 0.6, 5501, count: detail.scaled(40, 70, 110), color: const Color(0xFFCFE4FF), alpha: 0.5, rise: 0.9);

    final camera = cameraFitting(size, 2.2, fillFraction: 0.30, fovY: 0.78);
    final renderer = const Renderer3D(ambient: 0.26);

    // The rocket climbs, then banks: two sine terms give a believable arc.
    final climb = Curves.easeInOut.transform(t.clamp(0.0, 1.0));
    final yOffset = 1.4 - climb * 3.3;
    final bank = math.sin(t * math.pi * 1.6) * 0.30;
    final spinY = t * math.pi * 0.9;

    const key = Light3D(direction: V3(-0.40, -0.58, -0.71), color: Color(0xFFF0F8FF), intensity: 1.45);
    const fill = Light3D(direction: V3(0.70, 0.50, -0.30), color: Color(0xFF3F9FE0), intensity: 0.95);

    final hull = Material3D(
      baseColor: const Color(0xFFD8E4F0),
      specular: 1.30,
      shininess: 70,
      fresnel: 0.55,
      rimColor: const Color(0xFFCFE8FF),
      envUp: const Color(0xFFF0F8FF),
      envDown: const Color(0xFF1A2A3C),
      envStrength: 0.45,
      exposure: 1.35,
      pattern: (pos, normal) {
        // A red band around the hull at a fixed height.
        final band = (pos.y - 0.15).abs() < 0.12 && normal.y.abs() < 0.55;
        return band ? const Color(0xFFE84A3A) : Colors.white;
      },
    );
    final metal = Material3D(
      baseColor: const Color(0xFF9AA8B8),
      specular: 1.6,
      shininess: 95,
      fresnel: 0.55,
      envUp: const Color(0xFFD8E4F0),
      envDown: const Color(0xFF141C26),
      envStrength: 0.45,
      exposure: 1.35,
    );

    final rocket = Mesh3D.cone(0.30, 1.05, detail.scaled(12, 18, 26))
        .transformed(
          rotX: math.pi, // point the nose up
          rotY: spinY,
          rotZ: bank,
          scale: 1.0,
          offset: V3(0, yOffset + 1.25, 0),
        );
    renderer.render(canvas, size, rocket, camera: camera, key: key, fill: fill, material: hull);

    // Body: a cylinder approximated by a low-segment torus stack is expensive;
    // a scaled sphere reads as a rounded fuselage and is far cheaper.
    final body = Mesh3D.sphere(detail.scaled(8, 12, 16), detail.scaled(10, 16, 22), 0.34)
        .transformed(
          rotY: spinY,
          rotZ: bank,
          scale: 1.0,
          offset: V3(0, yOffset + 0.55, 0),
        );
    renderer.render(canvas, size, body, camera: camera, key: key, fill: fill, material: hull);

    // Three fins.
    for (var i = 0; i < 3; i++) {
      final ang = (i / 3) * math.pi * 2 + spinY;
      final fin = Mesh3D.cone(0.16, 0.62, 4)
          .transformed(
            rotX: math.pi / 2,
            rotZ: ang,
            offset: V3(math.cos(ang) * 0.30, yOffset + 0.12, math.sin(ang) * 0.30),
          );
      renderer.render(canvas, size, fin, camera: camera, key: key, fill: fill, material: metal, faceted: true);
    }

    // ---- exhaust plume: additive cones that flicker.
    if (detail != PaintedDetail.low) {
      final plumeBase = camera.project(V3(0, yOffset + 0.16, 0), size);
      if (plumeBase != null) {
        for (var i = 0; i < detail.scaled(3, 5, 7); i++) {
          final ph = i / 6.0;
          final len = size.width * (0.10 + ph * 0.16) * (0.8 + 0.2 * math.sin(t * 22 + i));
          final w = size.width * (0.045 - ph * 0.028);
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
                  const Color(0xFFFFFFE0).withValues(alpha: 0.85 * exit),
                  const Color(0xFFFFB040).withValues(alpha: 0.45 * exit),
                  const Color(0xFFFF4020).withValues(alpha: 0),
                ],
                const [0.0, 0.45, 1.0],
              )
              ..blendMode = BlendMode.plus,
          );
        }
      }
    }

    // ---- speed lines behind the climb.
    if (detail.blurAllowed) {
      final rng = math.Random(6601);
      for (var i = 0; i < detail.scaled(6, 12, 20); i++) {
        final x = size.width * (0.12 + rng.nextDouble() * 0.76);
        final p = ((t * 1.6 + rng.nextDouble()) % 1.0);
        final y = size.height * (0.15 + p * 0.85);
        final len = size.height * (0.04 + rng.nextDouble() * 0.09);
        canvas.drawLine(
          Offset(x, y),
          Offset(x, y + len),
          Paint()
            ..strokeWidth = 1.0 + rng.nextDouble()
            ..color = const Color(0xFF9FD4FF).withValues(alpha: 0.32 * exit)
            ..blendMode = BlendMode.plus,
        );
      }
    }

    canvas.restore();
  }
}

// =============================================================================
// 4. ĐỊA CẦU — lit globe
// =============================================================================
class GlobeScene extends PaintedGiftScene {
  const GlobeScene();

  @override
  String get code => 'diaucau';

  @override
  String get name => 'Địa cầu xanh';

  @override
  int get durationMs => 12000;

  @override
  int get drawBudget => 58;

  @override
  void paint(Canvas canvas, Size size, double t, PaintedDetail detail) {
    if (size.isEmpty || size.width <= 1 || size.height <= 1) return;
    final opacity = PaintedGiftScene.opacity(t);
    if (opacity <= 0.001) return;

    canvas.saveLayer(Offset.zero & size, Paint()..color = Colors.white.withValues(alpha: opacity));

    final enter = Curves.easeOutCubic.transform((t / 0.30).clamp(0.0, 1.0));
    final exit = PaintedGiftScene.exit(t);
    final center = Offset(size.width * 0.5, size.height * 0.50);

    _studioBackdrop(
      canvas,
      size,
      top: const Color(0xFF03060E),
      mid: const Color(0xFF050C1A),
      bottom: const Color(0xFF010208),
      glowColor: const Color(0xFF2F7FD8),
      glowAt: center,
      glowStrength: 0.20,
    );

    _motes(canvas, size, t * 0.05, 7701, count: detail.scaled(50, 90, 140), color: const Color(0xFFDDE6FF), alpha: 0.5, rise: 0.02);

    drawGlowBehind(canvas, center, size.width * 0.42, const Color(0xFF3F9FE0), 0.24 * enter * exit);

    final camera = cameraFitting(size, 1.35, fillFraction: 0.30, fovY: 0.80);
    final renderer = const Renderer3D(ambient: 0.20);
    final spin = t * math.pi * 1.4;

    const key = Light3D(direction: V3(-0.62, -0.42, -0.66), color: Color(0xFFFFF4D8), intensity: 1.55);
    const fill = Light3D(direction: V3(0.70, 0.36, -0.20), color: Color(0xFF2F5FB8), intensity: 0.55);

    // Land vs water from a procedural map: bands of latitude plus a wobble.
    // Not geography — a believable *planet*, which is what the gift needs.
    final earth = Material3D(
      baseColor: const Color(0xFF1E5FA8),
      specular: 0.85,
      shininess: 55,
      fresnel: 0.55,
      rimColor: const Color(0xFF9FD4FF),
      envUp: const Color(0xFFBFE8FF),
      envDown: const Color(0xFF04101E),
      envStrength: 0.35,
      exposure: 1.45,
      pattern: (pos, normal) {
        // Continent mask: sum of a few sines in longitude/latitude.
        final lon = math.atan2(normal.z, normal.x);
        final lat = math.asin(normal.y.clamp(-1.0, 1.0));
        final v = math.sin(lon * 2.3 + 1.1) * math.cos(lat * 3.1) +
            math.sin(lon * 3.7 - 0.6) * math.cos(lat * 4.9) * 0.7 +
            math.sin(lat * 2.1) * 0.5;
        if (v > 0.35) {
          // Land: green-brown, greener near the equator.
          return Color.lerp(const Color(0xFF2F7A3A), const Color(0xFF8A7A3A), (lat.abs() / 1.4).clamp(0.0, 1.0))!;
        }
        // Ice caps.
        if (lat.abs() > 1.15) return const Color(0xFFE8F4FF);
        return Colors.white;
      },
    );

    final globe = Mesh3D.sphere(detail.scaled(16, 26, 36), detail.scaled(20, 34, 48), 1.0)
        .transformed(rotY: spin, rotX: 0.18 + math.sin(t * math.pi * 0.8) * 0.05, scale: enter);
    renderer.render(canvas, size, globe, camera: camera, key: key, fill: fill, material: earth);

    // ---- atmosphere: a thin blue shell that glows on the lit limb.
    if (detail.blurAllowed) {
      final gp = camera.project(V3.zero, size);
      if (gp != null) {
        final rPx = size.width * 0.128 * enter;
        canvas.drawCircle(
          gp,
          rPx,
          Paint()
            ..shader = ui.Gradient.radial(
              gp,
              rPx * 1.45,
              [
                const Color(0xFF6FC0FF).withValues(alpha: 0),
                const Color(0xFF6FC0FF).withValues(alpha: 0.26 * exit),
                const Color(0xFF6FC0FF).withValues(alpha: 0),
              ],
              const [0.62, 0.86, 1.0],
            )
            ..blendMode = BlendMode.plus,
        );
      }
    }

    // ---- an orbiting satellite ring (Starlink-ish) for modern flavour.
    if (detail != PaintedDetail.low) {
      final ring = Mesh3D.torus(1.42, 0.012, detail.scaled(30, 46, 60), 4)
          .transformed(rotX: math.pi / 2 - 0.34, rotY: spin * 0.6, scale: enter);
      renderer.render(
        canvas,
        size,
        ring,
        camera: camera,
        key: key,
        fill: fill,
        material: const Material3D(
          baseColor: Color(0xFF8FD8FF),
          specular: 2.0,
          shininess: 140,
          fresnel: 0.35,
          envStrength: 0.5,
          exposure: 2.2,
          emissive: 0.35,
        ),
        opacity: 0.7,
        rimGlow: false,
      );
    }

    canvas.restore();
  }
}

// =============================================================================
// 5. HỐ ĐEN — black hole with accretion disk
// =============================================================================
class BlackHoleScene extends PaintedGiftScene {
  const BlackHoleScene();

  @override
  String get code => 'hoden';

  @override
  String get name => 'Hố đen vũ trụ';

  @override
  int get durationMs => 14000;

  @override
  int get drawBudget => 60;

  @override
  void paint(Canvas canvas, Size size, double t, PaintedDetail detail) {
    if (size.isEmpty || size.width <= 1 || size.height <= 1) return;
    final opacity = PaintedGiftScene.opacity(t);
    if (opacity <= 0.001) return;

    canvas.saveLayer(Offset.zero & size, Paint()..color = Colors.white.withValues(alpha: opacity));

    final enter = Curves.easeOutCubic.transform((t / 0.32).clamp(0.0, 1.0));
    final exit = PaintedGiftScene.exit(t);
    final center = Offset(size.width * 0.5, size.height * 0.50);

    _studioBackdrop(
      canvas,
      size,
      top: const Color(0xFF06040C),
      mid: const Color(0xFF0A0714),
      bottom: const Color(0xFF010104),
      glowColor: const Color(0xFFFF8A2F),
      glowAt: center,
      glowStrength: 0.18,
    );

    _motes(canvas, size, t * 0.04, 8801, count: detail.scaled(40, 80, 120), color: const Color(0xFFE8E0FF), alpha: 0.45, rise: 0.02);

    final camera = cameraFitting(size, 2.6, fillFraction: 0.32, fovY: 0.80);
    final renderer = const Renderer3D(ambient: 0.10);
    final spin = t * math.pi * 0.85;

    // Warm key raking across the disk, cool fill from above: the classic
    // Interstellar look, and it is what separates the disk from the void.
    const key = Light3D(direction: V3(-0.50, -0.30, -0.81), color: Color(0xFFFFC27A), intensity: 1.90);
    const fill = Light3D(direction: V3(0.62, 0.62, -0.48), color: Color(0xFF7A5FE0), intensity: 0.85);

    // ---- accretion disk: a hot torus, tilted toward the camera.
    final disk = Mesh3D.torus(1.85, 0.36, detail.scaled(40, 64, 88), detail.scaled(5, 8, 11))
        .transformed(rotX: math.pi / 2 - 0.52, rotY: spin, scale: enter);
    renderer.render(
      canvas,
      size,
      disk,
      camera: camera,
      key: key,
      fill: fill,
      material: Material3D(
        baseColor: const Color(0xFFFF8A2F),
        specular: 1.5,
        shininess: 60,
        fresnel: 0.35,
        envUp: const Color(0xFFFFE0A0),
        envDown: const Color(0xFF2A0A00),
        envStrength: 0.40,
        exposure: 1.85,
        emissive: 0.30,
        // Hot inner edge, cooler outer edge.
        pattern: (pos, normal) {
          final r = math.sqrt(pos.x * pos.x + pos.z * pos.z);
          final t01 = ((r - 1.5) / 0.8).clamp(0.0, 1.0);
          return Color.lerp(const Color(0xFFFFF0C0), const Color(0xFFD83A08), t01)!;
        },
      ),
    );

    // ---- photon ring: the bright circle of lensed light, drawn additively
    // ON the event horizon so it reads as light bending, not paint.
    if (detail.blurAllowed) {
      final ep = camera.project(V3.zero, size);
      if (ep != null) {
        final rr = size.width * 0.098 * enter;
        canvas.drawCircle(
          ep,
          rr,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = size.width * 0.010 * enter
            ..shader = ui.Gradient.sweep(
              ep,
              [
                const Color(0xFFFFF0C0).withValues(alpha: 0.85 * exit),
                const Color(0xFFFFB050).withValues(alpha: 0.70 * exit),
                const Color(0xFFFF6A20).withValues(alpha: 0.85 * exit),
                const Color(0xFFFFF0C0).withValues(alpha: 0.85 * exit),
              ],
              const [0.0, 0.35, 0.7, 1.0],
            )
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3.2)
            ..blendMode = BlendMode.plus,
        );

        // ---- the void itself: pure black disk over everything behind it.
        canvas.drawCircle(ep, rr * 0.90, Paint()..color = const Color(0xFF000000).withValues(alpha: 0.96 * enter));
      }
    }

    // ---- infalling matter: short streaks spiralling inward.
    if (detail != PaintedDetail.low) {
      final rng = math.Random(9901);
      final n = detail.scaled(0, 14, 24);
      for (var i = 0; i < n; i++) {
        final phase = rng.nextDouble();
        // Each streak falls from r=2.1 to r=0.45 over its own cycle.
        final cyc = ((t * 0.55 + phase) % 1.0);
        final r = 2.1 - cyc * 1.65;
        final ang = rng.nextDouble() * math.pi * 2 + cyc * 5.2;
        final sx = size.width * 0.5 + math.cos(ang) * r * size.width * 0.062;
        final sy = size.height * 0.5 + math.sin(ang) * r * size.width * 0.062 * 0.42;
        final nx = size.width * 0.5 + math.cos(ang + 0.22) * r * size.width * 0.062;
        final ny = size.height * 0.5 + math.sin(ang + 0.22) * r * size.width * 0.062 * 0.42;
        final a = math.sin(cyc * math.pi) * 0.75 * exit;
        canvas.drawLine(
          Offset(sx, sy),
          Offset(nx, ny),
          Paint()
            ..strokeWidth = 1.4
            ..strokeCap = StrokeCap.round
            ..color = Color.lerp(const Color(0xFFFFF0C0), const Color(0xFFFF5A10), cyc)!
                .withValues(alpha: a)
            ..blendMode = BlendMode.plus,
        );
      }
    }

    _motes(canvas, size, t, 1212, count: detail.scaled(10, 20, 32), color: const Color(0xFFFFC88A), alpha: 0.4);

    canvas.restore();
  }
}
