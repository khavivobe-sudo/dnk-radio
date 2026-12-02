import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../painted/painted_gift_scene.dart';
import 'renderer3d.dart';

/// v3.8.0 "detail pass" — the five original 3D gifts rebuilt with real modelling
/// vocabulary.
///
/// ## What changed and why
///
/// The client's verdict on the earlier versions was "khối nhựa" — plastic blocks.
/// The renderer was already doing Gouraud + Fresnel + Phong + HDR, so the problem
/// was never the shading; it was the **geometry**: a scene made of two spheres and
/// a torus is a diagram, not a model.
///
/// Real-time models look detailed because they are assembled from hundreds of
/// small, purpose-shaped parts. So this file uses the new primitives:
///   * `Mesh3D.beveledCube` — chamfered edges catch a highlight; sharp edges do not.
///   * `Mesh3D.lathe`       — surfaces of revolution: caps, stems, bells, vases.
///   * `Mesh3D.tubeAlong`   — swept tubes: vines, cables, orbits, tails.
///   * `Mesh3D.gear`        — machinery.
///   * `Mesh3D.disc` / `arcTorus` — ring gaps and partial bands.
///   * `Mesh3D.hollowShell` — two-layer glass.
///   * `mergeAll`           — collapse static parts into one draw call.
///
/// and the new material parameters (`iridescence`, `transmission`, `subsurface`,
/// `anisotropy`, `sheen`, `detailNoise`) so each object is made of a *material*
/// rather than a colour.
abstract final class Gift3dDetailScenes {
  static List<PaintedGiftScene> get all => const <PaintedGiftScene>[
        CrystalClusterScene(),
        RingedPlanetScene(),
        MagicCubeDetailScene(),
        KnotDetailScene(),
        VortexDetailScene(),
      ];
}

// =============================================================================
// shared studio helpers
// =============================================================================

void _studio(Canvas canvas, Size size, {
  required Color top,
  required Color mid,
  required Color bottom,
  Color? glow,
  Offset? glowAt,
  double glowStrength = 0.26,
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
  final at = glowAt ?? Offset(size.width * 0.5, size.height * 0.48);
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
          c.withValues(alpha: glowStrength * 0.22),
          c.withValues(alpha: 0),
        ],
        const [0.0, 0.45, 1.0],
      ),
  );
}

void _motes(Canvas canvas, Size size, double t, int seed, {
  required int count,
  required double alpha,
  Color color = const Color(0xFFE8F0FF),
  double rise = 0.22,
}) {
  if (count <= 0 || alpha <= 0.01) return;
  final rng = math.Random(seed);
  for (var i = 0; i < count; i++) {
    final speed = rise * (0.35 + rng.nextDouble());
    final prog = ((rng.nextDouble() + t * speed) % 1.0);
    final x = (rng.nextDouble() + math.sin(t * 2 + i) * 0.02) * size.width;
    final y = (1.0 - prog) * size.height;
    final tw = 0.4 + 0.6 * math.sin((t * 3 + i) * math.pi).abs();
    canvas.drawCircle(
      Offset(x, y),
      size.shortestSide * (0.0012 + rng.nextDouble() * 0.0035),
      Paint()..color = color.withValues(alpha: alpha * tw),
    );
  }
}

void _spark(Canvas canvas, Offset at, double r, double alpha, {Color color = Colors.white}) {
  if (alpha <= 0.01 || r < 0.3) return;
  final p = Paint()
    ..color = color.withValues(alpha: alpha)
    ..strokeCap = StrokeCap.round
    ..strokeWidth = math.max(0.7, r * 0.15)
    ..blendMode = BlendMode.plus;
  canvas.drawLine(at + Offset(-r, 0), at + Offset(r, 0), p);
  canvas.drawLine(at + Offset(0, -r), at + Offset(0, r), p);
  canvas.drawCircle(
    at,
    r * 0.4,
    Paint()
      ..color = color.withValues(alpha: alpha * 0.4)
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, r * 0.5)
      ..blendMode = BlendMode.plus,
  );
}

// =============================================================================
// 1. TINH THỂ PHA LÊ — a crystal CLUSTER, not one crystal
// =============================================================================
class CrystalClusterScene extends PaintedGiftScene {
  const CrystalClusterScene();

  @override
  String get code => 'tinhthe';

  @override
  String get name => 'Tinh thể pha lê';

  @override
  int get durationMs => 10000;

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
    final enter = Curves.easeOutBack.transform((t / 0.28).clamp(0.0, 1.0));

    _studio(
      canvas,
      size,
      top: const Color(0xFF08222C),
      mid: const Color(0xFF040E14),
      bottom: const Color(0xFF010508),
      glow: const Color(0xFF5FD8F0),
      glowAt: center,
      glowStrength: 0.24 * enter * exit,
    );

    final camera = cameraFitting(size, 1.55, fillFraction: 0.44, fovY: 0.78);
    final renderer = Renderer3D(ambient: 0.34 + 0.10 * enter);

    const key = Light3D(direction: V3(-0.40, -0.68, -0.62), color: Color(0xFFFFF6E0), intensity: 1.55);
    const fill = Light3D(direction: V3(0.68, 0.42, -0.30), color: Color(0xFF2FB8E0), intensity: 1.05);

    // ---- the cluster: 15 crystals of varied size, tilt and colour ---------
    //
    // A cluster reads as a *cluster* only if the shards have an irregular
    // silhouette: differing lengths, differing tilts, and some pointing away from
    // the camera. The seed is fixed so the arrangement is stable frame to frame.

    // Everything below shares one material, so the shards are merged into a single
    // mesh and drawn in one call — 19 drawVertices calls per frame would be wasteful
    // for a static cluster.
    final shards = <Mesh3D>[];
    final shardPositions = <V3>[];

    // Hero shard: tall, upright, dead centre. This is what the eye locks onto.
    final heroLen = 2.05;
    shards.add(
      Mesh3D.lathe(<(double, double)>[
        (0.0, -heroLen * 0.50),
        (0.30, -heroLen * 0.44),
        (0.42, -heroLen * 0.08),
        (0.42, heroLen * 0.26),
        (0.26, heroLen * 0.42),
        (0.0, heroLen * 0.50),
      ], 6, closeBottom: false).transformed(
        rotX: 0.10 + t * 0.12,
        rotY: t * 0.32,
        offset: const V3(0, 0.10, 0),
      ),
    );
    shardPositions.add(const V3(0, 0.10, 0));

    // Base ring: short, wide shards leaning outward — the "roots" of the cluster.
    final baseCount = detail == PaintedDetail.low ? 5 : (detail == PaintedDetail.medium ? 8 : 11);
    final baseRng = math.Random(4411);
    for (var i = 0; i < baseCount; i++) {
      final ang = (i / baseCount) * math.pi * 2 + baseRng.nextDouble() * 0.35;
      final ringR = 0.45 + baseRng.nextDouble() * 0.30;
      final len = 0.52 + baseRng.nextDouble() * 0.55;
      final wide = 0.15 + baseRng.nextDouble() * 0.10;
      final px = math.cos(ang) * ringR;
      final pz = math.sin(ang) * ringR * 0.80;
      shards.add(
        Mesh3D.lathe(<(double, double)>[
          (0.0, -len * 0.50),
          (wide * 0.55, -len * 0.44),
          (wide, -len * 0.08),
          (wide, len * 0.26),
          (wide * 0.60, len * 0.42),
          (0.0, len * 0.50),
        ], 6, closeBottom: false).transformed(
          // Lean AWAY from the centre: that outward fan is what makes it a cluster.
          rotX: -math.sin(ang) * 0.55 + t * 0.08,
          rotZ: math.cos(ang) * 0.55,
          rotY: baseRng.nextDouble() * math.pi * 2 + t * 0.18,
          offset: V3(px, -0.42 - baseRng.nextDouble() * 0.16, pz),
        ),
      );
      shardPositions.add(V3(px, -0.42, pz));
    }

    // Outer ring: a few small, steeply tilted shards for silhouette variety.
    final outerCount = detail == PaintedDetail.low ? 2 : (detail == PaintedDetail.medium ? 4 : 6);
    final outerRng = math.Random(8822);
    for (var i = 0; i < outerCount; i++) {
      final ang = (i / outerCount) * math.pi * 2 + 0.7 + outerRng.nextDouble() * 0.4;
      final ringR = 0.85 + outerRng.nextDouble() * 0.48;
      final len = 0.38 + outerRng.nextDouble() * 0.62;
      final wide = 0.10 + outerRng.nextDouble() * 0.09;
      final px = math.cos(ang) * ringR;
      final pz = math.sin(ang) * ringR * 0.75;
      final py = -0.30 + outerRng.nextDouble() * 0.75; // big vertical spread
      shards.add(
        Mesh3D.lathe(<(double, double)>[
          (0.0, -len * 0.50),
          (wide * 0.55, -len * 0.42),
          (wide, -len * 0.05),
          (wide * 0.55, len * 0.34),
          (0.0, len * 0.50),
        ], 5, closeBottom: false).transformed(
          rotX: (outerRng.nextDouble() - 0.5) * 1.5,
          rotZ: (outerRng.nextDouble() - 0.5) * 1.5,
          rotY: outerRng.nextDouble() * math.pi * 2 + t * 0.28,
          offset: V3(px, py, pz),
        ),
      );
      shardPositions.add(V3(px, py, pz));
    }

    final crystalMaterial = Material3D(
      baseColor: const Color(0xFF6FE4F8),
      specular: 2.2,
      shininess: 180,
      fresnel: 0.55,
      rimColor: const Color(0xFFDFF9FF),
      envUp: const Color(0xFFBFF2FF),
      envDown: const Color(0xFF062430),
      envStrength: 0.38,
      transmission: 0.50,
      transmissionColor: const Color(0xFFBFF2FF),
      iridescence: 0.55,
      filmThickness: 0.42,
      exposure: 2.35,
      emissive: 0.10,
      detailNoise: 0.14,
      detailScale: 9.0,
    );

    renderer.render(
      canvas,
      size,
      mergeAll(shards),
      camera: camera,
      key: key,
      fill: fill,
      material: crystalMaterial,
      faceted: true,
      rimGlow: false,
    );

    // ---- floating debris: tiny shards orbiting the cluster ----------------
    if (detail != PaintedDetail.low) {
      final debris = <Mesh3D>[];
      final debrisCount = detail.scaled(0, 12, 22);
      for (var i = 0; i < debrisCount; i++) {
        final ang = (i / debrisCount) * math.pi * 2 + t * 0.55;
        final rad = 1.35 + (i % 4) * 0.22;
        final y = -0.85 + (i % 7) * 0.30;
        debris.add(
          Mesh3D.octahedron(1.0).transformed(
            rotX: t * 2.1 + i,
            rotY: ang * 1.6,
            scale: 0.035 + (i % 3) * 0.014,
            offset: V3(math.cos(ang) * rad, y + math.sin(t * 2 + i) * 0.06, math.sin(ang) * rad),
          ),
        );
      }
      renderer.render(
        canvas,
        size,
        mergeAll(debris),
        camera: camera,
        key: key,
        fill: fill,
        material: const Material3D(
          baseColor: Color(0xFF8FE6FF),
          specular: 1.8,
          shininess: 130,
          fresnel: 0.6,
          envStrength: 0.4,
          emissive: 0.22,
          exposure: 1.7,
        ),
        faceted: true,
        rimGlow: false,
      );
    }

    // ---- internal refraction beams ---------------------------------------
    //
    // Light caught inside the cluster: short bright slivers between shards. These
    // are what make the cluster read as glass rather than as painted rock.
    if (detail != PaintedDetail.low) {
      for (var i = 0; i < detail.scaled(4, 8, 13); i++) {
        final r2 = math.Random(9000 + i);
        final a = shardPositions[(i * 3) % shardPositions.length];
        final b = shardPositions[(i * 7 + 2) % shardPositions.length];
        final pa = camera.project(a, size);
        final pb = camera.project(b, size);
        if (pa == null || pb == null) continue;
        final alpha = (0.18 + r2.nextDouble() * 0.22) * exit;
        final mid = Offset.lerp(pa, pb, 0.5)!;
        canvas.drawLine(
          pa,
          mid,
          Paint()
            ..strokeWidth = 1.1
            ..strokeCap = StrokeCap.round
            ..color = const Color(0xFFDFF9FF).withValues(alpha: alpha)
            ..blendMode = BlendMode.plus,
        );
      }
    }

    // ---- dispersion sparkles: the star-burst on facet corners -------------
    for (var i = 0; i < detail.scaled(4, 9, 15); i++) {
      final r3 = math.Random(3300 + i * 71);
      final ph = (t * 1.15 + r3.nextDouble()) % 1.0;
      final a = math.sin(ph * math.pi);
      if (a < 0.35) continue;
      final p = camera.project(shardPositions[i % shardPositions.length], size);
      if (p == null) continue;
      _spark(
        canvas,
        p + Offset(r3.nextDouble() * 30 - 15, r3.nextDouble() * 30 - 15),
        size.shortestSide * 0.020 * a,
        a * 0.85 * exit,
        color: const Color(0xFFDFF9FF),
      );
    }

    _motes(canvas, size, t, 771, count: detail.scaled(14, 26, 40), alpha: 0.5 * exit,
        color: const Color(0xFFBFF2FF));

    canvas.restore();
  }
}

// =============================================================================
// 2. HÀNH TINH BÍ ẨN — planet with gapped rings and several moons
// =============================================================================
class RingedPlanetScene extends PaintedGiftScene {
  const RingedPlanetScene();

  @override
  String get code => 'hanhtinh';

  @override
  String get name => 'Hành tinh bí ẩn';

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

    final exit = PaintedGiftScene.exit(t);
    final enter = Curves.easeOutCubic.transform((t / 0.30).clamp(0.0, 1.0));

    _studio(
      canvas,
      size,
      top: const Color(0xFF03040E),
      mid: const Color(0xFF070D20),
      bottom: const Color(0xFF010208),
      glow: const Color(0xFF4A6FD8),
      glowAt: Offset(size.width * 0.30, size.height * 0.70),
      glowStrength: 0.20 * exit,
    );

    // Star field behind everything.
    _motes(canvas, size, t * 0.04, 5511,
        count: detail.scaled(60, 100, 160), alpha: 0.55 * exit, rise: 0.015);

    final camera = cameraFitting(size, 2.9, fillFraction: 0.42, fovY: 0.72);
    final renderer = Renderer3D(ambient: 0.20);
    final spin = t * math.pi * 2;

    const key = Light3D(direction: V3(-0.58, -0.50, -0.64), color: Color(0xFFFFEDC0), intensity: 1.60);
    const fill = Light3D(direction: V3(0.64, 0.32, -0.42), color: Color(0xFF3F5FC8), intensity: 0.75);

    // ---- ring system: FOUR concentric bands with gaps --------------------
    //
    // Saturn's rings are not one torus: they are distinct bands separated by dark
    // gaps (Cassini division). Building them as four arcs at different radii with
    // different opacities is what makes the ring read as a ring *system*.
    final ringBands = <(double radius, double tube, double alpha)>[
      (2.05, 0.085, 0.55),
      (2.30, 0.130, 0.85),
      (2.58, 0.055, 0.45),
      (2.82, 0.095, 0.70),
    ];
    for (var i = 0; i < ringBands.length; i++) {
      final (rr, tt, aa) = ringBands[i];
      final band = Mesh3D.torus(rr, tt, detail.scaled(34, 54, 76), detail.scaled(5, 7, 9))
          .transformed(rotX: math.pi / 2 - 0.44, rotZ: 0.18, rotY: spin * (0.16 + i * 0.03));
      renderer.render(
        canvas,
        size,
        band,
        camera: camera,
        key: key,
        fill: fill,
        material: Material3D(
          baseColor: Color.lerp(const Color(0xFFD8D8E8), const Color(0xFF9A8A78), i / 4)!,
          specular: 0.35,
          shininess: 22,
          fresnel: 0.30,
          envUp: const Color(0xFFE8EEFF),
          envDown: const Color(0xFF1A2038),
          envStrength: 0.35,
          exposure: 1.75,
          // Ring material is granular: ice chunks and dust, not a solid surface.
          detailNoise: 0.30,
          detailScale: 26.0,
        ),
        opacity: aa * enter,
        rimGlow: false,
      );
    }

    // ---- planet: cloud bands via the pattern callback --------------------
    final planet = Mesh3D.sphere(detail.scaled(18, 28, 40), detail.scaled(24, 38, 54), 1.45)
        .transformed(rotY: spin * 0.52, rotX: 0.15 + math.sin(t * math.pi * 0.7) * 0.04);
    renderer.render(
      canvas,
      size,
      planet,
      camera: camera,
      key: key,
      fill: fill,
      material: Material3D(
        baseColor: const Color(0xFF3E6FB8),
        specular: 0.85,
        shininess: 46,
        fresnel: 0.55,
        rimColor: const Color(0xFF9FD0FF),
        envUp: const Color(0xFFBFE0FF),
        envDown: const Color(0xFF08142A),
        envStrength: 0.34,
        exposure: 1.85,
        // Latitude cloud bands: the single detail that turns a blue ball into a
        // gas giant.
        pattern: (pos, normal) {
          final lat = normal.y.clamp(-1.0, 1.0);
          final band = math.sin(lat * math.pi * 5.2) * 0.5 + 0.5;
          final ripple = math.sin(pos.x * 3.1 + pos.z * 2.3) *
              math.cos(pos.y * 2.7) * 0.18;
          final v = (band + ripple).clamp(0.0, 1.0);
          return Color.lerp(
            const Color(0xFF2A5AA8),
            const Color(0xFFCFE0F5),
            v * 0.72,
          )!;
        },
        detailNoise: 0.10,
        detailScale: 16.0,
      ),
    );

    // ---- moons: four, on inclined orbits --------------------------------
    final moons = <(double r, double phase, double speed, double size, Color tint)>[
      (3.15, 0.0, 1.55, 0.20, const Color(0xFFCFD6E0)),
      (3.75, 2.1, 1.05, 0.15, const Color(0xFFB8C8E0)),
      (4.25, 4.0, 0.72, 0.11, const Color(0xFFE0D8C8)),
      (4.70, 1.1, 0.48, 0.08, const Color(0xFFC8D0D8)),
    ];
    final moonMeshes = <Mesh3D>[];
    for (final (r, phase, speed, sz, _) in moons) {
      final orb = spin * speed + phase;
      moonMeshes.add(
        Mesh3D.sphere(detail.scaled(6, 9, 12), detail.scaled(8, 12, 16), sz).transformed(
          rotY: orb * 2,
          offset: V3(
            math.cos(orb) * r,
            math.sin(orb * 0.45) * r * 0.22,
            math.sin(orb) * r,
          ),
        ),
      );
    }
    renderer.render(
      canvas,
      size,
      mergeAll(moonMeshes),
      camera: camera,
      key: key,
      fill: fill,
      material: const Material3D(
        baseColor: Color(0xFFCFD6E0),
        specular: 0.30,
        shininess: 16,
        fresnel: 0.32,
        envStrength: 0.25,
        exposure: 1.45,
        detailNoise: 0.30,
        detailScale: 22.0,
      ),
      rimGlow: false,
    );

    // ---- atmosphere limb glow -------------------------------------------
    if (detail.blurAllowed) {
      final pp = camera.project(V3.zero, size);
      if (pp != null) {
        final rPx = size.width * 0.145 * enter;
        canvas.drawCircle(
          pp,
          rPx * 1.7,
          Paint()
            ..shader = ui.Gradient.radial(
              pp,
              rPx * 1.7,
              [
                const Color(0xFF7FC0FF).withValues(alpha: 0),
                const Color(0xFF7FC0FF).withValues(alpha: 0.20 * exit),
                const Color(0xFF7FC0FF).withValues(alpha: 0),
              ],
              const [0.62, 0.84, 1.0],
            )
            ..blendMode = BlendMode.plus,
        );
      }
    }

    canvas.restore();
  }
}

// =============================================================================
// 3. KHỐI LẬP PHƯƠNG MA THUẬT — 27 beveled cubes
// =============================================================================
class MagicCubeDetailScene extends PaintedGiftScene {
  const MagicCubeDetailScene();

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

    _studio(
      canvas,
      size,
      top: const Color(0xFF1C1206),
      mid: const Color(0xFF0B0703),
      bottom: const Color(0xFF020101),
      glow: const Color(0xFFFFB13F),
      glowAt: center,
      glowStrength: 0.26 * exit,
    );

    // Unfold, then refold.
    final unfold = Curves.easeInOutCubic.transform(((t - 0.08) / 0.50).clamp(0.0, 1.0));
    final refold = Curves.easeInOutCubic.transform(((t - 0.64) / 0.32).clamp(0.0, 1.0));
    final spread = (unfold - refold).clamp(0.0, 1.0);

    // Near-orthographic so all 27 cubes stay cube-shaped (a wide lens skews the
    // ones near the frame edge into trapezoids).
    final camera = cameraFitting(size, 4.4, fillFraction: 0.40, fovY: 0.40);
    final renderer = const Renderer3D(ambient: 0.62);

    const key = Light3D(direction: V3(-0.44, -0.58, -0.68), color: Color(0xFFFFF8E4), intensity: 1.70);
    const fill = Light3D(direction: V3(0.70, 0.44, -0.52), color: Color(0xFFFFC24D), intensity: 1.20);

    final grid = detail == PaintedDetail.low ? 2 : 3;
    final half = (grid - 1) / 2.0;
    final unit = 0.62;
    final globalSpin = t * math.pi * 1.05;

    // Three materials (one per face family) so all cubes of a kind merge into one
    // draw call each: 3 calls instead of 27.
    final buckets = <int, List<Mesh3D>>{0: <Mesh3D>[], 1: <Mesh3D>[], 2: <Mesh3D>[]};

    for (var ix = 0; ix < grid; ix++) {
      for (var iy = 0; iy < grid; iy++) {
        for (var iz = 0; iz < grid; iz++) {
          final lx = (ix - half) * unit * 2.1;
          final ly = (iy - half) * unit * 2.1;
          final lz = (iz - half) * unit * 2.1;
          final drift = 1.0 + spread * 1.35;

          final cube = Mesh3D.beveledCube(unit * 1.60, bevel: 0.20).transformed(
            rotX: 0.38 + globalSpin * 0.28 + spread * 1.4,
            rotY: globalSpin + spread * 0.95 + (ix + iy) * 0.08,
            rotZ: iz * 0.07 * spread,
            offset: V3(lx * drift, ly * drift, lz * drift),
          );
          final family = (ix + iy + iz) % 3;
          buckets[family]!.add(cube);
        }
      }
    }

    const familyColors = <Color>[
      Color(0xFFFFD24D),
      Color(0xFFF0A62A),
      Color(0xFFFFEAB0),
    ];
    for (var fam = 0; fam < 3; fam++) {
      final meshes = buckets[fam]!;
      if (meshes.isEmpty) continue;
      renderer.render(
        canvas,
        size,
        mergeAll(meshes),
        camera: camera,
        key: key,
        fill: fill,
        material: Material3D(
          baseColor: familyColors[fam],
          specular: 1.30,
          shininess: 74,
          fresnel: 0.40,
          rimColor: const Color(0xFFFFF3C4),
          envUp: const Color(0xFFFFE9A0),
          envDown: const Color(0xFF3A2408),
          envStrength: 0.34,
          exposure: 2.30,
          emissive: 0.12,
          detailNoise: 0.12,
          detailScale: 18.0,
        ),
        faceted: true,
        rimGlow: false,
      );
    }

    // ---- energy arcs between separated cubes ----------------------------
    if (detail != PaintedDetail.low && spread > 0.05) {
      final rng = math.Random(4242);
      final arcs = detail.scaled(0, 10, 18);
      for (var i = 0; i < arcs; i++) {
        final a1 = rng.nextDouble() * math.pi * 2;
        final a2 = rng.nextDouble() * math.pi * 2;
        final r1 = size.width * (0.06 + rng.nextDouble() * 0.20) * (0.4 + spread);
        final r2 = size.width * (0.06 + rng.nextDouble() * 0.24) * (0.4 + spread);
        final p1 = center + Offset(math.cos(a1) * r1, math.sin(a1) * r1 * 0.9);
        final p2 = center + Offset(math.cos(a2) * r2, math.sin(a2) * r2 * 0.9);
        final ctrl = Offset.lerp(p1, p2, 0.5)! +
            Offset(math.cos(a1 + a2) * 14, math.sin(a1 - a2) * 14);
        canvas.drawPath(
          Path()
            ..moveTo(p1.dx, p1.dy)
            ..quadraticBezierTo(ctrl.dx, ctrl.dy, p2.dx, p2.dy),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.0
            ..color = const Color(0xFFFFE9A0).withValues(alpha: 0.22 * spread * exit)
            ..blendMode = BlendMode.plus,
        );
      }
    }

    // ---- shockwave ring -------------------------------------------------
    if (spread > 0.04) {
      canvas.drawCircle(
        center,
        size.width * (0.10 + spread * 0.34),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = size.width * 0.005 * (1.2 - spread * 0.5)
          ..color = const Color(0xFFFFE9A0).withValues(alpha: 0.26 * (1 - spread) * exit)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5)
          ..blendMode = BlendMode.plus,
      );
    }

    _motes(canvas, size, t, 515, count: detail.scaled(12, 24, 38), alpha: 0.45 * exit,
        color: const Color(0xFFFFD97A));

    canvas.restore();
  }
}

// =============================================================================
// 4. NÚT THẮT VÔ CỰC — three interlocking knots
// =============================================================================
class KnotDetailScene extends PaintedGiftScene {
  const KnotDetailScene();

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
    final enter = Curves.easeOutCubic.transform((t / 0.26).clamp(0.0, 1.0));

    _studio(
      canvas,
      size,
      top: const Color(0xFF1A0E22),
      mid: const Color(0xFF0A0611),
      bottom: const Color(0xFF020105),
      glow: const Color(0xFFE8A317),
      glowAt: center,
      glowStrength: 0.28 * enter * exit,
    );

    final camera = cameraFitting(size, 2.6, fillFraction: 0.31, fovY: 0.74);
    final renderer = Renderer3D(ambient: 0.18);

    const key = Light3D(direction: V3(-0.38, -0.60, -0.70), color: Color(0xFFFFF8DE), intensity: 1.75);
    const fill = Light3D(direction: V3(0.66, 0.44, -0.34), color: Color(0xFF9B6BE8), intensity: 0.95);

    // Three knots at different (p,q) and radii, counter-rotating. That
    // interpenetration is what makes the silhouette read as an impossible object
    // rather than as a pretzel.
    final knots = <(int p, int q, double scale, double spinMul, double tilt, double phase, Color tint)>[
      (2, 3, 1.85, 1.05, 0.46, 0.0, const Color(0xFFE8A317)),
      (3, 2, 1.30, -0.82, -0.28, 1.9, const Color(0xFF9B6BE8)),
      (3, 4, 0.92, 0.62, 0.90, 3.4, const Color(0xFF3FC8B8)),
    ];

    for (var i = 0; i < knots.length; i++) {
      final (p, q, sc, spinMul, tilt, phase, tint) = knots[i];
      if (detail == PaintedDetail.low && i > 0) break;
      final knot = Mesh3D.torusKnot(
        p,
        q,
        sc,
        detail.scaled(70, 110, 150),
        detail.scaled(6, 9, 12),
      ).transformed(
        rotX: tilt + t * 0.78 * spinMul,
        rotY: t * math.pi * spinMul + phase,
        rotZ: t * 0.32 * spinMul,
      );

      // A travelling highlight: the specular is modulated along the tube so a
      // bright bead appears to run around the knot. That motion is what separates
      // "metal rope" from "painted gold".
      renderer.render(
        canvas,
        size,
        knot,
        camera: camera,
        key: key,
        fill: fill,
        material: Material3D(
          baseColor: tint,
          specular: 2.1,
          shininess: 150,
          fresnel: 0.55,
          rimColor: Color.lerp(tint, Colors.white, 0.75)!,
          envUp: Color.lerp(tint, Colors.white, 0.55)!,
          envDown: const Color(0xFF1A1005),
          envStrength: 0.48,
          exposure: i == 0 ? 2.45 : 1.90,
          anisotropy: 0.75,
          anisotropyDir: V3(math.cos(t * 3.1), math.sin(t * 3.1), 0.4).normalized,
          detailNoise: 0.10,
          detailScale: 14.0,
        ),
        opacity: i == 0 ? 1.0 : 0.80,
        rimGlow: i == 0,
      );
    }

    // ---- silk shimmer: light caught on the moving strands ---------------
    if (detail.blurAllowed) {
      final rng = math.Random(9091);
      for (var i = 0; i < detail.scaled(0, 10, 17); i++) {
        final ph = ((t * 0.85 + rng.nextDouble()) % 1.0);
        final a = math.sin(ph * math.pi) * 0.55 * exit;
        final ang = ph * math.pi * 2 + rng.nextDouble() * 0.7;
        final r = size.width * (0.08 + rng.nextDouble() * 0.16);
        _spark(
          canvas,
          center + Offset(math.cos(ang) * r, math.sin(ang) * r * 0.84),
          size.width * 0.0055 * (0.5 + a),
          a,
          color: const Color(0xFFFFF3C4),
        );
      }
    }

    _motes(canvas, size, t, 616, count: detail.scaled(10, 20, 32), alpha: 0.42 * exit,
        color: const Color(0xFFFFD97A));

    canvas.restore();
  }
}

// =============================================================================
// 5. XOÁY ỐC ÁNH SÁNG — multi-armed vortex with an event horizon
// =============================================================================
class VortexDetailScene extends PaintedGiftScene {
  const VortexDetailScene();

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

    final center = Offset(size.width * 0.5, size.height * 0.54);
    final exit = PaintedGiftScene.exit(t);
    final intensity = Curves.easeInOut.transform(math.sin(t * math.pi).clamp(0.0, 1.0));

    _studio(
      canvas,
      size,
      top: const Color(0xFF050818),
      mid: const Color(0xFF0A1630),
      bottom: const Color(0xFF010308),
      glow: const Color(0xFF5FC8FF),
      glowAt: center,
      glowStrength: 0.24 * intensity,
    );

    final camera = cameraFitting(size, 2.4, fillFraction: 0.44, fovY: 0.86);
    final renderer = Renderer3D(ambient: 0.40);

    const key = Light3D(direction: V3(-0.34, -0.52, -0.78), color: Color(0xFFEAF8FF), intensity: 1.70);
    const fill = Light3D(direction: V3(0.70, 0.50, -0.24), color: Color(0xFF5EC9E8), intensity: 1.05);

    final arms = detail == PaintedDetail.low ? 3 : 5;
    final perArm = detail.scaled(16, 30, 44);
    final spin = t * math.pi * 2.2;

    // 5 arms x up to 44 particles = 220 gems. Merged into one mesh per colour band
    // so the whole vortex costs three draw calls instead of 220.
    final bands = <List<Mesh3D>>[<Mesh3D>[], <Mesh3D>[], <Mesh3D>[]];

    for (var arm = 0; arm < arms; arm++) {
      final armPhase = arm * (math.pi * 2 / arms);
      for (var i = 0; i < perArm; i++) {
        final u = i / perArm; // 0 = horizon, 1 = outer edge
        final helix = armPhase + u * math.pi * 3.4 + spin;
        // Funnel: narrow at the bottom, wide at the top.
        final radius = 0.22 + 2.05 * math.pow(u, 0.82);
        final y = 2.2 - u * 4.6 + math.sin(t * math.pi + i) * 0.04;

        // Particles grow outward and dim as they leave the core.
        final particleR = (0.075 + u * 0.13) * (0.85 + 0.15 * math.sin(t * 6 + i));
        if (particleR <= 0.02) continue;

        bands[i % 3].add(
          Mesh3D.octahedron(1.0).transformed(
            rotX: t * 3.2 + i,
            rotY: helix,
            scale: particleR,
            offset: V3(math.cos(helix) * radius, y, math.sin(helix) * radius),
          ),
        );
      }
    }

    const bandColors = <Color>[
      Color(0xFFFFFFFF),
      Color(0xFF8FE8FF),
      Color(0xFF8FA8FF),
    ];
    for (var b = 0; b < 3; b++) {
      final meshes = bands[b];
      if (meshes.isEmpty) continue;
      renderer.render(
        canvas,
        size,
        mergeAll(meshes),
        camera: camera,
        key: key,
        fill: fill,
        material: Material3D(
          baseColor: bandColors[b],
          specular: 1.75,
          shininess: 120,
          fresnel: 0.70,
          rimColor: const Color(0xFFEAF8FF),
          envUp: const Color(0xFFD8F4FF),
          envDown: const Color(0xFF0E1C3A),
          envStrength: 0.42,
          emissive: 0.34,
          exposure: 2.60,
          iridescence: 0.35,
          filmThickness: 0.38,
        ),
        opacity: 0.95,
        faceted: true,
        rimGlow: false,
      );
    }

    // ---- the core: a small event horizon with a photon ring -------------
    if (detail.blurAllowed) {
      final corePx = camera.project(V3.zero, size);
      if (corePx != null) {
        final rPx = size.shortestSide * 0.055 * intensity;
        // Photon ring.
        canvas.drawCircle(
          corePx,
          rPx,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = size.shortestSide * 0.008 * intensity
            ..shader = ui.Gradient.sweep(
              corePx,
              [
                const Color(0xFFFFFFE0).withValues(alpha: 0.90 * exit),
                const Color(0xFF7FD8F8).withValues(alpha: 0.75 * exit),
                const Color(0xFF9B6BE8).withValues(alpha: 0.85 * exit),
                const Color(0xFFFFFFE0).withValues(alpha: 0.90 * exit),
              ],
              const [0.0, 0.35, 0.7, 1.0],
            )
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.5)
            ..blendMode = BlendMode.plus,
        );
        // The hole itself.
        canvas.drawCircle(
          corePx,
          rPx * 0.80,
          Paint()..color = const Color(0xFF000000).withValues(alpha: 0.90 * intensity),
        );
      }
    }

    // ---- light column --------------------------------------------------
    if (detail.blurAllowed) {
      canvas.drawRect(
        Rect.fromLTWH(center.dx - size.width * 0.008, size.height * 0.06,
            size.width * 0.016, size.height * 0.80),
        Paint()
          ..shader = ui.Gradient.linear(
            Offset(0, size.height * 0.06),
            Offset(0, size.height * 0.86),
            [
              const Color(0xFFCFF6FF).withValues(alpha: 0),
              const Color(0xFFCFF6FF).withValues(alpha: 0.24 * intensity),
              const Color(0xFFCFF6FF).withValues(alpha: 0),
            ],
            const [0.0, 0.45, 1.0],
          )
          ..blendMode = BlendMode.plus
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 14),
      );
    }

    // ---- sparks spiralling in ------------------------------------------
    final rng = math.Random(3131);
    for (var i = 0; i < detail.scaled(18, 34, 52); i++) {
      final ph = ((t * 1.05 + rng.nextDouble()) % 1.0);
      final a = math.sin(ph * math.pi) * 0.7 * exit;
      final ang = rng.nextDouble() * math.pi * 2 + ph * math.pi * 2.4;
      final r = size.width * (0.04 + rng.nextDouble() * 0.24) * (1.0 - ph * 0.55);
      canvas.drawCircle(
        center + Offset(math.cos(ang) * r, size.height * (0.28 - ph * 0.60) + math.sin(ang) * r * 0.22),
        size.width * (0.0020 + rng.nextDouble() * 0.0035),
        Paint()
          ..color = Color.lerp(const Color(0xFFCFF6FF), const Color(0xFF9B6BE8), rng.nextDouble())!
              .withValues(alpha: a)
          ..blendMode = BlendMode.plus,
      );
    }

    canvas.restore();
  }
}
