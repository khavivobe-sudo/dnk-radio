import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../painted/painted_gift_scene.dart';
import 'renderer3d.dart';

/// The five v3.6.0 3D gifts, rebuilt on the smooth-shaded renderer.
///
/// The previous pass used flat shading and the client's feedback was exact:
/// they looked like plastic blocks. Every scene here now uses:
///   * Gouraud-interpolated lighting (per-vertex, smoothly blended);
///   * per-material specular / Fresnel / environment reflection;
///   * **multi-part compositions** — a hero object plus orbiting satellites,
///     rings, particles and refraction shards, so the effect fills the frame with
///     depth instead of showing one lonely primitive;
///   * a two-stage light rig (warm key + cool fill) plus an emissive core.
///
/// Geometry is authored in world units around 1.0 and the camera distance is
/// computed by `cameraFitting`, so the composition is resolution-independent.
abstract final class Gift3dScenes {
  static List<PaintedGiftScene> get all => const <PaintedGiftScene>[
        CrystalScene(),
        PlanetScene(),
        MagicCubeScene(),
        KnotScene(),
        SpiralScene(),
      ];
}

// =============================================================================
// Shared helpers
// =============================================================================

/// Draws a soft vertical "studio" backdrop so the object sits in a space rather
/// than on a flat colour. Every scene uses this — it is what makes a render feel
/// composed instead of pasted.
void _backdrop(Canvas canvas, Size size, {required Color top, required Color mid, required Color bottom, Offset? glowAt, Color? glowColor}) {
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
  if (glowAt != null && glowColor != null) {
    canvas.drawCircle(
      glowAt,
      size.longestSide * 0.55,
      Paint()
        ..shader = ui.Gradient.radial(
          glowAt,
          size.longestSide * 0.55,
          [glowColor.withValues(alpha: 0.30), glowColor.withValues(alpha: 0.08), glowColor.withValues(alpha: 0)],
          const [0.0, 0.45, 1.0],
        ),
    );
  }
}

/// A drifting dust mote field — the cheap trick that makes a static frame feel
/// alive and three-dimensional.
void _dust(
  Canvas canvas,
  Size size,
  double t,
  int seed, {
  int count = 40,
  Color color = const Color(0xFFDDE6FF),
  double alpha = 0.5,
}) {
  if (count <= 0) return;
  final rng = math.Random(seed);
  for (var i = 0; i < count; i++) {
    final baseX = rng.nextDouble();
    final baseY = rng.nextDouble();
    final speed = 0.25 + rng.nextDouble() * 0.75;
    final sway = 0.01 + rng.nextDouble() * 0.03;
    final r = 0.6 + rng.nextDouble() * 1.4;
    final phase = rng.nextDouble() * math.pi * 2;

    final y = ((baseY - t * speed) % 1.0 + 1.0) % 1.0;
    final x = baseX + math.sin(t * math.pi * 2 + phase) * sway;
    final twinkle = 0.45 + 0.55 * math.sin((t * 3 + phase) * math.pi).abs();
    canvas.drawCircle(
      Offset(x * size.width, y * size.height),
      r,
      Paint()..color = color.withValues(alpha: alpha * twinkle),
    );
  }
}

// =============================================================================
// 1. TINH THỂ PHA LÊ — crystal cluster
// =============================================================================
class CrystalScene extends PaintedGiftScene {
  const CrystalScene();

  @override
  String get code => 'tinhthe';

  @override
  String get name => 'Tinh thể pha lê';

  @override
  int get durationMs => 9000;

  @override
  int get drawBudget => 55;

  @override
  void paint(Canvas canvas, Size size, double t, PaintedDetail detail) {
    if (size.isEmpty || size.width <= 1 || size.height <= 1) return;
    final opacity = PaintedGiftScene.opacity(t);
    if (opacity <= 0.001) return;

    canvas.saveLayer(Offset.zero & size, Paint()..color = Colors.white.withValues(alpha: opacity));

    final enter = Curves.easeOutBack.transform((t / 0.30).clamp(0.0, 1.0));
    final exit = PaintedGiftScene.exit(t);
    final center = Offset(size.width * 0.5, size.height * 0.50);

    _backdrop(
      canvas,
      size,
      top: const Color(0xFF0A2430),
      mid: const Color(0xFF061218),
      bottom: const Color(0xFF02070A),
      glowAt: center,
      glowColor: const Color(0xFF6FE3F0),
    );

    drawGlowBehind(canvas, center, size.width * 0.30, const Color(0xFF6FE3F0), 0.20 * enter * exit);

    final camera = cameraFitting(size, 1.55, fillFraction: 0.34);
    final renderer = const Renderer3D(ambient: 0.24);
    final spin = t * math.pi * 2;

    // Warm key from upper-left, cool fill from lower-right: a two-colour rig is
    // what gives glass that "cold edge, warm core" look.
    const key = Light3D(direction: V3(-0.42, -0.68, -0.60), color: Color(0xFFFFF1C8), intensity: 1.25);
    const fill = Light3D(direction: V3(0.66, 0.42, -0.28), color: Color(0xFF3FB8E0), intensity: 0.85);

    final hero = Material3D(
      // Saturated cyan core with a bright highlight: a light blue that is close
      // to white leaves the tone mapper nothing to separate facets with, which
      // is exactly why it read as fog.
      baseColor: const Color(0xFF3FC8E8),
      specular: 1.9,
      shininess: 140,
      fresnel: 0.42,
      rimColor: const Color(0xFFBFF4FF),
      envUp: const Color(0xFF9FE8FF),
      envDown: const Color(0xFF06202C),
      envStrength: 0.30,
      emissive: 0.04,
      exposure: 1.55,
      // Facet-to-facet albedo variation: makes the 20 faces of the icosahedron
      // read as separate planes of a crystal instead of one flat mass.
      pattern: (pos, normal) {
        final v = (math.sin(pos.x * 5.1) * math.cos(pos.z * 4.3) * 0.5 + 0.5);
        return Color.lerp(const Color(0xFF8FE0F5), const Color(0xFFD8FAFF), v)!;
      },
    );

    // ---- the hero crystal: an icosahedron gives 20 faces of light-catching
    // facets, far more "gem" than an octahedron's 8.
    final heroMesh = Mesh3D.icosahedron(1.15)
        .transformed(
          rotX: 0.42 + t * 1.15,
          rotY: spin * 0.85,
          rotZ: t * 0.55,
          scale: 0.55 + 0.45 * enter,
        );
    renderer.render(canvas, size, heroMesh, camera: camera, key: key, fill: fill, material: hero, faceted: true);

    // ---- orbiting shards: three smaller crystals so the composition has
    // satellites and reads as a cluster, not a single object.
    final shardCount = detail == PaintedDetail.low ? 2 : 4;
    for (var i = 0; i < shardCount; i++) {
      final orbit = spin * (0.55 + i * 0.12) + i * (math.pi * 2 / shardCount);
      final radius = 1.55 + i * 0.16;
      final shardScale = (0.17 - i * 0.02) * (0.6 + 0.4 * enter);
      final shard = Mesh3D.octahedron(1.0)
          .transformed(
            rotX: t * 2.1 + i,
            rotY: orbit * 1.8,
            scale: shardScale,
            offset: V3(
              math.cos(orbit) * radius,
              math.sin(orbit * 0.8) * 0.42,
              math.sin(orbit) * radius,
            ),
          );
      renderer.render(
        canvas,
        size,
        shard,
        camera: camera,
        key: key,
        fill: fill,
        material: Material3D(
          baseColor: Color.lerp(const Color(0xFF7FE0F8), const Color(0xFF2FA8C8), i / shardCount)!,
          specular: 1.6,
          shininess: 110,
          fresnel: 0.40,
          envStrength: 0.28,
          exposure: 1.45,
        ),
        opacity: 0.95,
        rimGlow: false,
        faceted: true,
      );
    }

    // ---- refraction streaks: bright slivers that sweep across the crystal.
    if (detail != PaintedDetail.low) {
      final streakCount = detail.scaled(0, 6, 11);
      for (var i = 0; i < streakCount; i++) {
        final rng = math.Random(901 + i);
        final phase = rng.nextDouble();
        final p = ((t * 0.85 + phase) % 1.0);
        final y = size.height * (0.22 + rng.nextDouble() * 0.56);
        final sweep = size.width * 0.55;
        final x = size.width * 0.5 + (p - 0.5) * sweep * 2;
        final a = math.sin(p * math.pi) * 0.5 * exit;
        canvas.drawLine(
          Offset(x - size.width * 0.06, y + size.height * 0.03),
          Offset(x + size.width * 0.06, y - size.height * 0.03),
          Paint()
            ..strokeWidth = 1.3
            ..strokeCap = StrokeCap.round
            ..color = const Color(0xFFE8FCFF).withValues(alpha: a)
            ..blendMode = BlendMode.plus,
        );
      }
    }

    _dust(canvas, size, t, 313, count: detail.scaled(16, 30, 48), color: const Color(0xFFCFF6FF), alpha: 0.55);

    canvas.restore();
  }
}

// =============================================================================
// 2. HÀNH TINH BÍ ẨN — planet, ring, moon
// =============================================================================
class PlanetScene extends PaintedGiftScene {
  const PlanetScene();

  @override
  String get code => 'hanhtinh';

  @override
  String get name => 'Hành tinh bí ẩn';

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

    final enter = Curves.easeOutCubic.transform((t / 0.32).clamp(0.0, 1.0));
    final exit = PaintedGiftScene.exit(t);
    final center = Offset(size.width * 0.5, size.height * 0.50);

    _backdrop(
      canvas,
      size,
      top: const Color(0xFF05030E),
      mid: const Color(0xFF0A1226),
      bottom: const Color(0xFF01030A),
      glowAt: Offset(size.width * 0.30, size.height * 0.68),
      glowColor: const Color(0xFF5A3FA8),
    );

    // Star field first so the planet occludes it.
    _dust(canvas, size, t * 0.06, 7717, count: detail.scaled(50, 90, 140), color: const Color(0xFFDDE6FF), alpha: 0.55);

    drawGlowBehind(canvas, center, size.width * 0.48, const Color(0xFF6F8BE8), 0.28 * enter * exit);

    final camera = cameraFitting(size, 3.1, fillFraction: 0.30);
    final renderer = const Renderer3D(ambient: 0.22);
    final spin = t * math.pi * 2;

    const key = Light3D(direction: V3(-0.55, -0.55, -0.63), color: Color(0xFFFFE9B8), intensity: 1.30);
    const fill = Light3D(direction: V3(0.62, 0.30, -0.42), color: Color(0xFF3F63D8), intensity: 0.75);

    // ---- ring: drawn first so the planet's body occludes its far half.
    final ringMesh = Mesh3D.torus(2.05, 0.30, detail.scaled(30, 48, 64), detail.scaled(6, 10, 14))
        .transformed(rotX: math.pi / 2 - 0.46, rotZ: 0.20, rotY: spin * 0.20);
    renderer.render(
      canvas,
      size,
      ringMesh,
      camera: camera,
      key: key,
      fill: fill,
      material: const Material3D(
        baseColor: Color(0xFFC8CFE8),
        specular: 0.45,
        shininess: 26,
        fresnel: 0.40,
        envUp: Color(0xFFE8EEFF),
        envDown: Color(0xFF20263C),
        envStrength: 0.40,
        exposure: 1.30,
      ),
      opacity: 0.88,
    );

    // ---- planet
    final planetMesh = Mesh3D.sphere(detail.scaled(14, 22, 30), detail.scaled(18, 30, 42), 1.35)
        .transformed(rotY: spin * 0.55, rotX: 0.16 + math.sin(t * math.pi * 0.7) * 0.05);
    renderer.render(
      canvas,
      size,
      planetMesh,
      camera: camera,
      key: key,
      fill: fill,
      material: const Material3D(
        baseColor: Color(0xFF4E86C8),
        specular: 0.75,
        shininess: 42,
        fresnel: 0.60,
        rimColor: Color(0xFF9FD0FF),
        envUp: Color(0xFFBFE0FF),
        envDown: Color(0xFF0A1830),
        envStrength: 0.38,
        exposure: 1.55,
      ),
    );

    // ---- moon on an inclined orbit
    final orbit = spin * 1.7;
    final moonMesh = Mesh3D.sphere(detail.scaled(6, 9, 12), detail.scaled(8, 12, 16), 0.34)
        .transformed(
      rotY: orbit * 2,
      offset: V3(
        math.cos(orbit) * 3.05,
        math.sin(orbit * 0.55) * 0.55,
        math.sin(orbit) * 3.05,
      ),
    );
    renderer.render(
      canvas,
      size,
      moonMesh,
      camera: camera,
      key: key,
      fill: fill,
      material: const Material3D(
        baseColor: Color(0xFFCFD6E0),
        specular: 0.30,
        shininess: 18,
        fresnel: 0.35,
        envStrength: 0.28,
      ),
    );

    // ---- atmospheric limb glow: the thin halo that makes a planet read as
    // having air. Drawn additively over the silhouette.
    if (detail.blurAllowed) {
      final planetPx = camera.project(V3(0, 0, 0), size);
      if (planetPx != null) {
        final rPx = size.width * 0.135 * enter;
        canvas.drawCircle(
          planetPx,
          rPx,
          Paint()
            ..shader = ui.Gradient.radial(
              planetPx,
              rPx * 1.6,
              [
                const Color(0xFF7FC0FF).withValues(alpha: 0),
                const Color(0xFF7FC0FF).withValues(alpha: 0.22 * exit),
                const Color(0xFF7FC0FF).withValues(alpha: 0),
              ],
              const [0.55, 0.82, 1.0],
            )
            ..blendMode = BlendMode.plus,
        );
      }
    }

    canvas.restore();
  }
}

// =============================================================================
// 3. KHỐI LẬP PHƯƠNG MA THUẬT — 3x3x3 unfolding cube
// =============================================================================
class MagicCubeScene extends PaintedGiftScene {
  const MagicCubeScene();

  @override
  String get code => 'khoidiem';

  @override
  String get name => 'Khối lập phương ma thuật';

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

    final center = Offset(size.width * 0.5, size.height * 0.50);
    final exit = PaintedGiftScene.exit(t);

    _backdrop(
      canvas,
      size,
      top: const Color(0xFF1A1206),
      mid: const Color(0xFF0B0804),
      bottom: const Color(0xFF030202),
      glowAt: center,
      glowColor: const Color(0xFFFFB13F),
    );

    drawGlowBehind(canvas, center, size.width * 0.46, const Color(0xFFFFC94D), 0.26 * exit);

    // Unfold 0→1, then re-fold: the 27 sub-cubes explode outward and snap back.
    final unfold = Curves.easeInOutCubic.transform(((t - 0.08) / 0.52).clamp(0.0, 1.0));
    final refold = Curves.easeInOutCubic.transform(((t - 0.66) / 0.31).clamp(0.0, 1.0));
    final spread = (unfold - refold).clamp(0.0, 1.0);

    // Narrow FOV = near-orthographic: 27 cubes must all read as cubes, and a
    // wide lens skews the ones near the frame edge into trapezoids.
    final camera = cameraFitting(size, 4.6, fillFraction: 0.34, fovY: 0.42);
    // Higher ambient: a flat-shaded cube has faces that face away from BOTH
    // lights, and those must stay legible or the block reads as a black hole.
    final renderer = const Renderer3D(ambient: 0.55);

    // Three coloured key lights from different directions: the cube reads as
    // dozens of tiny gold cubes with warm/cool variation instead of one flat hue.
    const key = Light3D(direction: V3(-0.42, -0.60, -0.68), color: Color(0xFFFFF6DC), intensity: 1.55);
    const fill = Light3D(direction: V3(0.72, 0.42, -0.55), color: Color(0xFFFFC24D), intensity: 1.15);

    final grid = detail == PaintedDetail.low ? 2 : 3;
    final half = (grid - 1) / 2.0;
    final unit = 0.56;
    final globalSpin = t * math.pi * 1.15;

    for (var ix = 0; ix < grid; ix++) {
      for (var iy = 0; iy < grid; iy++) {
        for (var iz = 0; iz < grid; iz++) {
          final lx = (ix - half) * unit * 2.05;
          final ly = (iy - half) * unit * 2.05;
          final lz = (iz - half) * unit * 2.05;

          final drift = 1.0 + spread * 1.25;
          final cubeMesh = Mesh3D.cube(unit * 1.62).transformed(
            rotX: 0.40 + globalSpin * 0.30 + spread * 1.5,
            rotY: globalSpin + spread * 1.05 + (ix + iy) * 0.09,
            rotZ: iz * 0.08 * spread,
            offset: V3(lx * drift, ly * drift, lz * drift),
          );

          // Per-cell hue variation is what breaks up the "one plastic block" read.
          final warm = (ix + iy + iz) % 3;
          final base = warm == 0
              ? const Color(0xFFFFD24D)
              : warm == 1
                  ? const Color(0xFFF0A62A)
                  : const Color(0xFFFFEAB0);

          renderer.render(
            canvas,
            size,
            cubeMesh,
            camera: camera,
            key: key,
            fill: fill,
            material: Material3D(
              baseColor: base,
              specular: 0.95,
              shininess: 60,
              fresnel: 0.55,
              rimColor: const Color(0xFFFFF3C4),
              envUp: const Color(0xFFFFE9A0),
              envDown: const Color(0xFF3A2408),
              envStrength: 0.40,
              emissive: 0.05,
            ),
            faceted: true,
          );
        }
      }
    }

    // Expanding shockwave ring instead of radiating filaments: the straight
    // lines read as scratches, a ring reads as the cube releasing energy.
    if (spread > 0.04) {
      final ringR = size.width * (0.10 + spread * 0.34);
      canvas.drawCircle(
        center,
        ringR,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = size.width * 0.006 * (1.2 - spread * 0.6)
          ..color = const Color(0xFFFFE9A0).withValues(alpha: 0.30 * (1.0 - spread) * exit)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5)
          ..blendMode = BlendMode.plus,
      );
    }

    _dust(canvas, size, t, 515, count: detail.scaled(12, 24, 38), color: const Color(0xFFFFD97A), alpha: 0.5);

    canvas.restore();
  }
}

// =============================================================================
// 4. NÚT THẮT VÔ CỰC — twin torus knots
// =============================================================================
class KnotScene extends PaintedGiftScene {
  const KnotScene();

  @override
  String get code => 'nutthat';

  @override
  String get name => 'Nút thắt vô cực';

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

    final center = Offset(size.width * 0.5, size.height * 0.50);
    final exit = PaintedGiftScene.exit(t);
    final enter = Curves.easeOutCubic.transform((t / 0.28).clamp(0.0, 1.0));

    _backdrop(
      canvas,
      size,
      top: const Color(0xFF1C1024),
      mid: const Color(0xFF0C0713),
      bottom: const Color(0xFF030206),
      glowAt: center,
      glowColor: const Color(0xFFE8A317),
    );

    drawGlowBehind(canvas, center, size.width * 0.46, const Color(0xFFE8A317), 0.30 * enter * exit);

    final camera = cameraFitting(size, 2.5, fillFraction: 0.31);
    final renderer = const Renderer3D(ambient: 0.20);

    const key = Light3D(direction: V3(-0.40, -0.62, -0.68), color: Color(0xFFFFF6D6), intensity: 1.35);
    const fill = Light3D(direction: V3(0.64, 0.44, -0.32), color: Color(0xFF9B6BE8), intensity: 0.85);

    final goldKnot = Mesh3D.torusKnot(2, 3, 1.75, detail.scaled(60, 96, 132), detail.scaled(6, 9, 12))
        .transformed(rotX: 0.48 + t * 0.82, rotY: t * math.pi * 1.05, rotZ: t * 0.36);
    renderer.render(
      canvas,
      size,
      goldKnot,
      camera: camera,
      key: key,
      fill: fill,
      material: const Material3D(
        baseColor: Color(0xFFE8A317),
        specular: 1.55,
        shininess: 110,
        fresnel: 0.70,
        rimColor: Color(0xFFFFF3C4),
        envUp: Color(0xFFFFF0B0),
        envDown: Color(0xFF2A1A04),
        envStrength: 0.55,
        exposure: 1.95,
      ),
    );

    if (detail != PaintedDetail.low) {
      final violetKnot = Mesh3D.torusKnot(3, 2, 1.22, detail.scaled(40, 64, 88), detail.scaled(5, 7, 9))
          .transformed(rotX: -0.28 - t * 0.62, rotY: -t * math.pi * 0.86, rotZ: 0.75);
      renderer.render(
        canvas,
        size,
        violetKnot,
        camera: camera,
        key: key,
        fill: fill,
        material: const Material3D(
          baseColor: Color(0xFF9B6BE8),
          specular: 1.25,
          shininess: 85,
          fresnel: 0.75,
          rimColor: Color(0xFFD9C0FF),
          envUp: Color(0xFFD8C4FF),
          envDown: Color(0xFF1A0A30),
          envStrength: 0.50,
        ),
        opacity: 0.82,
        rimGlow: false,
      );
    }

    // Silk shimmer: light caught on the moving strands.
    if (detail.blurAllowed) {
      final rng = math.Random(9091);
      final n = detail.scaled(0, 8, 14);
      for (var i = 0; i < n; i++) {
        final p = ((t * 0.85 + rng.nextDouble()) % 1.0);
        final a = math.sin(p * math.pi) * 0.6 * exit;
        final ang = p * math.pi * 2 + rng.nextDouble() * 0.8;
        final r = size.width * (0.09 + rng.nextDouble() * 0.15);
        canvas.drawCircle(
          center + Offset(math.cos(ang) * r, math.sin(ang) * r * 0.82),
          size.width * 0.0042,
          Paint()
            ..color = const Color(0xFFFFF3C4).withValues(alpha: a)
            ..blendMode = BlendMode.plus,
        );
      }
    }

    _dust(canvas, size, t, 616, count: detail.scaled(10, 20, 32), color: const Color(0xFFFFD97A), alpha: 0.45);

    canvas.restore();
  }
}

// =============================================================================
// 5. XOÁY ỐC ÁNH SÁNG — ascending vortex
// =============================================================================
class SpiralScene extends PaintedGiftScene {
  const SpiralScene();

  @override
  String get code => 'xoayoc';

  @override
  String get name => 'Xoáy ốc ánh sáng';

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

    final center = Offset(size.width * 0.5, size.height * 0.52);
    final exit = PaintedGiftScene.exit(t);
    final intensity = Curves.easeInOut.transform(math.sin(t * math.pi).clamp(0.0, 1.0));

    _backdrop(
      canvas,
      size,
      top: const Color(0xFF060A1A),
      mid: const Color(0xFF0C1A38),
      bottom: const Color(0xFF02040A),
      glowAt: center,
      glowColor: const Color(0xFF6FD9FF),
    );

    // Ground haze so the vortex appears to rise out of something.
    canvas.drawRect(
      Rect.fromLTWH(0, size.height * 0.62, size.width, size.height * 0.38),
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(0, size.height * 0.62),
          Offset(0, size.height),
          [const Color(0xFF1A2A50).withValues(alpha: 0.55), const Color(0xFF02040A)],
        ),
    );

    drawGlowBehind(canvas, center, size.width * 0.52, const Color(0xFF6FD9FF), 0.28 * intensity);

    // Closer camera + smaller world radius = the vortex fills the frame.
    final camera = cameraFitting(size, 2.3, fillFraction: 0.40, fovY: 0.92);
    final renderer = const Renderer3D(ambient: 0.30);

    const key = Light3D(direction: V3(-0.32, -0.50, -0.80), color: Color(0xFFE8F6FF), intensity: 1.35);
    const fill = Light3D(direction: V3(0.70, 0.50, -0.24), color: Color(0xFF5EC9E8), intensity: 0.90);

    final arms = detail == PaintedDetail.low ? 2 : 3;
    final perArm = detail.scaled(10, 18, 26);
    final spin = t * math.pi * 2.4;

    for (var arm = 0; arm < arms; arm++) {
      final armPhase = arm * math.pi;
      for (var i = 0; i < perArm; i++) {
        final u = i / perArm; // 0 bottom → 1 top
        final helix = armPhase + u * math.pi * 3.2 + spin;
        // Radius widens then narrows: a vortex, not a cylinder.
        // Funnel: narrow at the bottom, wide at the top, like a real vortex.
        final radius = 0.28 + 1.45 * math.pow(u, 0.85);
        final y = 1.9 - u * 3.9 + math.sin(t * math.pi + i) * 0.05;

        // Particles big enough to shade: below ~0.06 world units at this camera
        // distance they collapse to a couple of pixels and read as noise.
        final particleR = (0.26 - u * 0.13) * (0.88 + 0.12 * math.sin(t * 6 + i));
        if (particleR <= 0.035) continue;

        final shade = Color.lerp(const Color(0xFFBFF4FF), const Color(0xFF7B8BE8), u)!;
        final particle = Mesh3D.octahedron(1.0).transformed(
          rotX: t * 3.2 + i,
          rotY: helix,
          scale: particleR,
          offset: V3(math.cos(helix) * radius, y, math.sin(helix) * radius),
        );
        renderer.render(
          canvas,
          size,
          particle,
          camera: camera,
          key: key,
          fill: fill,
          material: Material3D(
            baseColor: shade,
            specular: 1.20,
            shininess: 80,
            fresnel: 0.80,
            rimColor: const Color(0xFFE8F8FF),
            envUp: const Color(0xFFD8F4FF),
            envDown: const Color(0xFF102040),
            envStrength: 0.45,
            emissive: 0.18,
          ),
          opacity: 0.92,
          faceted: true,
        );
      }
    }

    // Central light column.
    if (detail.blurAllowed) {
      canvas.drawRect(
        Rect.fromLTWH(center.dx - size.width * 0.010, size.height * 0.08, size.width * 0.020, size.height * 0.76),
        Paint()
          ..shader = ui.Gradient.linear(
            Offset(0, size.height * 0.08),
            Offset(0, size.height * 0.84),
            [
              const Color(0xFFCFF6FF).withValues(alpha: 0),
              const Color(0xFFCFF6FF).withValues(alpha: 0.30 * intensity),
              const Color(0xFFCFF6FF).withValues(alpha: 0),
            ],
            const [0.0, 0.45, 1.0],
          )
          ..blendMode = BlendMode.plus
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 14),
      );
    }

    // Rising sparks.
    final rng = math.Random(3131);
    final sparks = detail.scaled(16, 30, 46);
    for (var i = 0; i < sparks; i++) {
      final p = ((t * 1.05 + rng.nextDouble()) % 1.0);
      final a = math.sin(p * math.pi) * 0.75 * exit;
      final ang = rng.nextDouble() * math.pi * 2 + p * math.pi * 2.2;
      final r = size.width * (0.05 + rng.nextDouble() * 0.24) * (1.0 - p * 0.4);
      canvas.drawCircle(
        center + Offset(math.cos(ang) * r, size.height * (0.30 - p * 0.66) + math.sin(ang) * r * 0.22),
        size.width * (0.0022 + rng.nextDouble() * 0.0038),
        Paint()
          ..color = Color.lerp(const Color(0xFFCFF6FF), const Color(0xFF9B6BE8), rng.nextDouble())!
              .withValues(alpha: a)
          ..blendMode = BlendMode.plus,
      );
    }

    canvas.restore();
  }
}
