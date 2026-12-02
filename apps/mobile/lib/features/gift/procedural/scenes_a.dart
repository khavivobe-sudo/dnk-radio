import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../gift3d/renderer3d.dart';
import '../painted/painted_gift_scene.dart';
import 'particle_pool.dart';
import 'procedural_kit.dart';
import 'procedural_types.dart';

/// Procedural gifts, wave A — dragon, diamond rain, crown, roses, spaceship.
///
/// Each scene is a pure function of `(canvas, size, t, detail, comboCount)`.
/// Nothing is stored between frames, so any frame can be rendered in isolation
/// (that is what the golden harness does) and two viewers at different moments
/// of the same gift always see the same geometry.
///
/// **Anatomy of a scene in this file.** Every one follows the same four beats:
///
///  1. backdrop      — sky, stars, haze, ground shadow;
///  2. assembly      — the subject's mesh built from primitives, scaled by
///                     `Beat.enter` so it "arrives" rather than pops;
///  3. performance   — per-frame transforms (rotation, breathing, orbiting
///                     props) driven by `Beat.perform(t)`;
///  4. atmosphere    — particles in front, glints on highlights, then the
///                     envelope from `Beat.alpha`.
///
/// The combo count never changes the shape. It raises the *quantity* of the
/// atmosphere layers and the intensity of the bloom, which is what makes a
/// repeated gift feel bigger without making it feel like a different gift.

// =============================================================================
// 1. GOLDEN DRAGON — a serpentine body of spheres, coiled around a pearl
// =============================================================================

class GoldenDragonSpec extends ProceduralSpec {
  const GoldenDragonSpec();

  @override
  String get code => 'rongvang_proc';

  @override
  String get name => 'Kim Long quấn ngọc';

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

    final energy = Combo.energy(comboCount);
    final enter = Beat.enter(t);
    final leave = Beat.leave(t);
    final perf = Beat.perform(t);

    canvas.saveLayer(Offset.zero & size, Paint()..color = Colors.white.withValues(alpha: alpha));

    final centre = Offset(size.width * 0.5, size.height * 0.50);
    Kit.sky(
      canvas,
      size,
      top: const Color(0xFF1B0E05),
      mid: const Color(0xFF0A0503),
      bottom: const Color(0xFF010101),
      glow: Kit.gold,
      glowAt: centre,
      glowStrength: 0.30 * enter * leave * energy,
      glowRadiusFactor: 0.55,
    );
    Kit.drawStars(canvas, size, code,
        count: detail.scaled(50, 110, 170), alpha: 0.55 * leave, t: t);
    Kit.haze(canvas, size, Kit.goldDeep, 0.22 * enter * leave, fromY: 0.55, toY: 1.0);

    final camera = cameraFitting(size, 2.6, fillFraction: 0.40, fovY: 0.68);
    const renderer = Renderer3D(ambient: 0.40);
    final gold = Kit.goldMaterial(exposure: 2.15);

    // The body is a chain of spheres along a slow helix. Building it each frame
    // keeps the scene stateless; merging first means one draw call for the whole
    // snake.
    //
    // Segment density is the dominant frame cost here (profiled: 8 ms of a
    // 16 ms frame at high, and mesh time was ~90 % of it), so the tiers differ
    // by real triangle count, not just by particle count. The low tier also
    // drops to a 4×6 sphere: at the on-screen size of a 0.2-unit bead, 4×6 and
    // 6×10 spheres are indistinguishable, but the difference is 3× the
    // triangles.
    final body = <Mesh3D>[];
    final segments = detail.scaled(14, 22, 32);
    final bodyLat = detail.scaled(4, 5, 6);
    final bodyLon = detail.scaled(6, 8, 10);
    final coilSpin = perf * math.pi * 1.55;
    for (var i = 0; i < segments; i++) {
      final u = i / (segments - 1);
      final ang = coilSpin + u * math.pi * 2.35;
      // A slimmer tail: radius tapers from head to tip.
      final r = 1.06 - u * 0.62;
      final y = 0.72 - u * 1.42 + math.sin(u * math.pi * 2.2) * 0.16;
      final pos = V3(math.cos(ang) * r, y, math.sin(ang) * r);
      final bodyR = (0.30 - u * 0.20) * enter;
      if (bodyR <= 0.01) continue;
      body.add(Mesh3D.sphere(bodyLat, bodyLon, bodyR).transformed(offset: pos));
    }

    // Dorsal ridge spines: small cones standing along the same helix, which is
    // what turns a "bead chain" into a dragon.
    final spines = <Mesh3D>[];
    for (var i = 1; i < segments - 2; i += 2) {
      final u = i / (segments - 1);
      final ang = coilSpin + u * math.pi * 2.35;
      final r = 1.06 - u * 0.62;
      final y = 0.72 - u * 1.42 + math.sin(u * math.pi * 2.2) * 0.16;
      final h = (0.34 - u * 0.22) * enter;
      if (h <= 0.02) continue;
      spines.add(
        Mesh3D.cone(0.075, h, 5).transformed(
          rotZ: math.cos(ang) * -0.5,
          rotX: math.sin(ang) * 0.5,
          offset: V3(math.cos(ang) * (r + 0.20), y + 0.20, math.sin(ang) * (r + 0.20)),
        ),
      );
    }

    // Head: a larger sphere with two horns and a muzzle, tilted toward the eye.
    final headAng = coilSpin;
    final headPos = V3(math.cos(headAng) * 1.06, 0.72, math.sin(headAng) * 1.06);
    final headScale = 0.42 * enter;
    final horns = <Mesh3D>[
      Mesh3D.cone(0.085, 0.44, 5).transformed(
        rotZ: -0.42, rotX: -0.30, offset: headPos + const V3(-0.16, 0.34, 0.02)),
      Mesh3D.cone(0.085, 0.40, 5).transformed(
        rotZ: 0.46, rotX: 0.22, offset: headPos + const V3(0.16, 0.33, -0.02)),
      Mesh3D.sphere(6, 8, headScale * 1.15).transformed(offset: headPos),
    ];

    // `rimGlow: false` on the body is a measured decision, not an aesthetic
    // one: the silhouette glow sorts every projected vertex and blurs a large
    // path, which cost ~6 ms of a 16 ms frame on this mesh (≈1200 triangles)
    // regardless of detail tier — so it defeated the whole tier system. The
    // dragon is dense enough that its own shaded surface already reads; the
    // cheap `Kit.halo` below replaces the bleed at a fraction of the cost.
    final whole = mergeAll(<Mesh3D>[...body, ...spines, ...horns]);
    renderer.render(canvas, size, whole,
        camera: camera, key: Kit.keyLight, fill: Kit.coolFill,
        material: gold, rimGlow: false);
    final dragonScreen = camera.project(const V3(0, 0, 0), size);
    if (dragonScreen != null) {
      Kit.halo(canvas, dragonScreen, size.shortestSide * 0.34, Kit.goldDeep,
          0.30 * enter * leave * energy);
    }

    // Pearl the dragon guards.
    final pearlR = 0.30 * enter;
    if (pearlR > 0.02) {
      final pearl = Mesh3D.sphere(10, 14, pearlR).transformed(
        rotY: perf * 2.2,
        offset: V3(0, -0.12 + math.sin(t * 4.2) * 0.055, 0.92),
      );
      renderer.render(
        canvas,
        size,
        pearl,
        camera: camera,
        key: Kit.keyLight,
        fill: Kit.coolFill,
        material: const Material3D(
          baseColor: Color(0xFFF5FBFF),
          specular: 2.6,
          shininess: 240,
          fresnel: 0.5,
          rimColor: Colors.white,
          envUp: Color(0xFFFFFFFF),
          envDown: Color(0xFF26405A),
          envStrength: 0.6,
          iridescence: 0.45,
          exposure: 2.0,
        ),
      );
      final pp = camera.project(V3(0, -0.12, 0.92), size);
      if (pp != null) {
        Kit.halo(canvas, pp, size.shortestSide * 0.16, Kit.goldLight,
            0.55 * enter * leave * energy);
        Kit.spark(canvas, pp, size.shortestSide * 0.030, 0.9 * leave);
      }
    }

    // Embers rising past the coil, plus extra wisps on a big combo.
    final embers = ParticlePool.of(
      code: code,
      motion: ParticleMotion.rise,
      count: (detail.scaled(40, 90, 150) * Combo.particles(comboCount)).round(),
    );
    Kit.drawPool(canvas, size, embers, t,
        ramp: const <Color>[Kit.goldDeep, Kit.gold, Kit.goldLight],
        alpha: 0.85 * leave,
        spread: 1.0 + Combo.excess(comboCount) * 0.5,
        detail: detail);

    if (comboCount > 1) {
      final orbit = ParticlePool.of(
        code: '$code|radius',
        motion: ParticleMotion.orbit,
        count: detail.scaled(16, 30, 46),
        minRadius: 0.30,
        maxRadius: 0.48,
      );
      Kit.drawPool(canvas, size, orbit, perf,
          ramp: const <Color>[Kit.gold, Kit.goldLight],
          alpha: 0.7 * leave * Combo.excess(comboCount),
          detail: detail);
    }

    Kit.title(canvas, size, comboCount > 1 ? 'Kim Long ×$comboCount' : 'Kim Long',
        0.9 * leave);
    Kit.vignette(canvas, size, strength: 0.40);
    canvas.restore();
  }
}

// =============================================================================
// 2. DIAMOND RAIN — a storm of cut stones falling through a cold blue night
// =============================================================================

class DiamondRainSpec extends ProceduralSpec {
  const DiamondRainSpec();

  @override
  String get code => 'kimcuong_proc';

  @override
  String get name => 'Mưa kim cương';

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

    final centre = Offset(size.width * 0.5, size.height * 0.44);
    Kit.sky(
      canvas,
      size,
      top: const Color(0xFF061018),
      mid: const Color(0xFF03080D),
      bottom: const Color(0xFF010203),
      glow: Kit.ice,
      glowAt: centre,
      glowStrength: 0.22 * enter * leave * energy,
    );
    Kit.drawStars(canvas, size, code,
        count: detail.scaled(40, 90, 140), alpha: 0.7 * leave, t: t);

    final camera = cameraFitting(size, 2.2, fillFraction: 0.30, fovY: 0.66);
    const renderer = Renderer3D(ambient: 0.30);
    final ice = Kit.iceMaterial();

    // The hero stone: a lathed brilliant cut, the same construction the diamond
    // scene uses. It hangs in the middle and turns slowly while the storm falls.
    final stoneScale = 0.86 * enter;
    if (stoneScale > 0.02) {
      final brilliant = Mesh3D.lathe(<(double, double)>[
        (0.00, -0.62),
        (0.30, -0.52),
        (0.62, -0.30),
        (0.74, -0.04),
        (0.74, 0.06),
        (0.54, 0.30),
        (0.30, 0.44),
        (0.00, 0.46),
      ], detail.scaled(14, 22, 30)).transformed(
        rotY: t * math.pi * 1.15,
        rotX: 0.18 + math.sin(t * 3.1) * 0.06,
        scale: stoneScale,
        offset: V3(0, 0.10 + math.sin(t * 3.6) * 0.06, 0.30),
      );
      renderer.render(canvas, size, brilliant,
          camera: camera,
          key: Kit.keyLight,
          fill: const Light3D(
            direction: V3(0.2, 0.7, -0.6),
            color: Color(0xFF9FE8FF),
            intensity: 1.4,
          ),
          material: ice,
          faceted: true);

      final sp = camera.project(const V3(0, 0.10, 0.30), size);
      if (sp != null) {
        Kit.halo(canvas, sp, size.shortestSide * 0.22, Kit.ice, 0.40 * enter * leave);
      }
    }

    // Small falling stones, drawn as real meshes at high detail and as glinting
    // points at low detail — the mid-tier is where a phone's fill rate starts to
    // matter, and a 6-face icosahedron is visually identical to a dot at 3 px.
    final shards = detail.scaled(0, 7, 13);
    if (shards > 0) {
      final merged = <Mesh3D>[];
      final rng = math.Random(991);
      for (var i = 0; i < shards; i++) {
        final phase = rng.nextDouble();
        final yNorm = (phase + t * (0.85 + rng.nextDouble() * 0.6)) % 1.0;
        final x = (rng.nextDouble() - 0.5) * 2.4 * (0.7 + Combo.excess(comboCount) * 0.4);
        final z = rng.nextDouble() * 1.6 - 0.4;
        final s = 0.10 + rng.nextDouble() * 0.10;
        merged.add(
          Mesh3D.icosahedron(s).transformed(
            rotX: t * 3 + i,
            rotY: t * 2.2 + i * 0.7,
            offset: V3(x, 1.9 - yNorm * 3.6, z),
          ),
        );
      }
      renderer.render(canvas, size, mergeAll(merged),
          camera: camera,
          key: Kit.keyLight,
          fill: Kit.coolFill,
          material: ice,
          faceted: true,
          rimGlow: false);
    }

    // Cold motes front and back: the layer that makes the storm read as depth
    // rather than a curtain.
    final motes = ParticlePool.of(
      code: code,
      motion: ParticleMotion.fall,
      count: (detail.scaled(60, 140, 230) * Combo.particles(comboCount)).round(),
    );
    Kit.drawPool(canvas, size, motes, t,
        ramp: const <Color>[Kit.iceDeep, Kit.ice, Colors.white],
        alpha: 0.80 * leave,
        detail: detail);

    if (detail.blurAllowed) {
      // Slanted light shafts, the classic "storm in a spotlight" cue.
      final shaft = Paint()
        ..shader = ui.Gradient.linear(
          Offset(size.width * 0.18, 0),
          Offset(size.width * 0.40, size.height),
          <Color>[
            Colors.white.withValues(alpha: 0),
            Kit.ice.withValues(alpha: 0.10 * enter * leave),
            Colors.white.withValues(alpha: 0),
          ],
          const <double>[0.0, 0.5, 1.0],
        );
      canvas.drawRect(Offset.zero & size, shaft);
    }

    Kit.ground(canvas, size, Offset(size.width * 0.5, size.height * 0.78),
        size.width * 0.46, 0.24 * enter * leave, color: Kit.iceDeep);
    Kit.title(canvas, size, comboCount > 1 ? 'Kim cương ×$comboCount' : 'Kim cương',
        0.9 * leave);
    Kit.vignette(canvas, size, strength: 0.45);
    canvas.restore();
  }
}

// =============================================================================
// 3. CROWN — band, five points, gems and pearls, rising into place
// =============================================================================

class CrownSpec extends ProceduralSpec {
  const CrownSpec();

  @override
  String get code => 'vuongmien_proc';

  @override
  String get name => 'Vương miện hoàng kim';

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
      top: const Color(0xFF241305),
      mid: const Color(0xFF0C0602),
      bottom: const Color(0xFF010101),
      glow: Kit.gold,
      glowAt: centre,
      glowStrength: 0.34 * enter * leave * energy,
      glowRadiusFactor: 0.58,
    );
    Kit.drawStars(canvas, size, code,
        count: detail.scaled(36, 80, 130), alpha: 0.5 * leave, t: t);

    final camera = cameraFitting(size, 2.3, fillFraction: 0.34, fovY: 0.62);
    const renderer = Renderer3D(ambient: 0.42);
    final gold = Kit.goldMaterial(exposure: 2.05);

    // The crown rises: a 0.35 world-unit lift that settles with a small overshoot.
    final rise = (1.0 - enter) * -0.55 + math.sin(t * 5.0) * 0.02 * enter;
    final spin = perf * math.pi * 0.95;

    Mesh3D place(Mesh3D m, {V3 extra = V3.zero}) => m.transformed(
          rotY: spin,
          scale: 0.92 * enter,
          offset: V3(extra.x, extra.y + rise, extra.z),
        );

    // The band is the crown's largest single mesh. At 30×7 the low tier spent
    // 2.4 ms on it alone; 18×5 costs a third of that and the band is a smooth
    // ring at screen size, so the facets never show.
    final band = place(
      Mesh3D.torus(1.38, 0.19, detail.scaled(20, 40, 60), detail.scaled(5, 8, 12)),
    );
    // Silhouette glow on the band cost ~3 ms on every tier; the torus reads
    // fine without it because its curvature already carries a bright rim.
    renderer.render(canvas, size, band,
        camera: camera, key: Kit.keyLight, fill: Kit.coolFill,
        material: gold, rimGlow: false);

    final filigree = place(
      Mesh3D.torus(1.47, 0.05, detail.scaled(18, 34, 52), 5),
      extra: const V3(0, 0.13, 0),
    );
    renderer.render(canvas, size, filigree,
        camera: camera, key: Kit.keyLight, fill: Kit.coolFill,
        material: gold, rimGlow: false);

    // Five points. Front points are taller: that is a deliberate trick of
    // perspective staging — a symmetric crown seen head-on reads as a ring.
    const points = 5;
    final spikes = <Mesh3D>[];
    final gems = <Mesh3D>[];
    final gemColors = <Color>[
      const Color(0xFFD8324A),
      const Color(0xFF2F7FD8),
      const Color(0xFF2FA85A),
      const Color(0xFF9B4FD8),
      const Color(0xFFE8B23A),
    ];
    final gemWorld = <V3>[];
    for (var i = 0; i < points; i++) {
      // The point positions carry `spin` in the angle, so they orbit with the
      // band. Rotating the lathe mesh itself would be a no-op (it is radially
      // symmetric) while leaving the offsets behind.
      final ang = (i / points) * math.pi * 2 - math.pi * 0.5 + spin;
      final px = math.cos(ang) * 1.38;
      final pz = math.sin(ang) * 1.38;
      final front = math.sin(ang) > -0.15;
      final h = (front ? 1.30 : 1.02) * 0.92 * enter;
      final spike = Mesh3D.lathe(<(double, double)>[
        (0.23, 0.0),
        (0.27, 0.10),
        (0.16, 0.29),
        (0.12, h * 0.74),
        (0.05, h * 0.93),
        (0.0, h),
      ], detail.scaled(6, 9, 12));
      spikes.add(
        spike.transformed(
          scale: 0.92 * enter,
          offset: V3(px, 0.28 + rise, pz),
        ),
      );
      final gemPos = V3(px, 0.28 + h * 0.93 + rise, pz);
      gemWorld.add(gemPos);
      gems.add(
        Mesh3D.octahedron(front ? 0.22 : 0.18).transformed(
          rotX: t * 1.6 + i,
          rotY: -t * 1.3,
          offset: gemPos,
        ),
      );
    }
    renderer.render(canvas, size, mergeAll(spikes),
        camera: camera, key: Kit.keyLight, fill: Kit.coolFill,
        material: gold, rimGlow: false);

    for (var i = 0; i < gems.length; i++) {
      final c = gemColors[i % gemColors.length];
      renderer.render(
        canvas,
        size,
        gems[i],
        camera: camera,
        key: Kit.keyLight,
        fill: Kit.coolFill,
        material: Material3D(
          baseColor: c,
          specular: 2.7,
          shininess: 230,
          fresnel: 0.26,
          envUp: Colors.white,
          envDown: const Color(0xFF1C0A22),
          envStrength: 0.5,
          transmission: 0.32,
          transmissionColor: c,
          iridescence: 0.38,
          exposure: 1.5,
        ),
        faceted: true,
        rimGlow: false,
      );
    }

    // Centre jewel — the largest stone, and the one the combo brightens.
    final jewelPos = V3(0, 0.30 + rise, 1.42);
    renderer.render(
      canvas,
      size,
      Mesh3D.icosahedron(0.32).transformed(
        rotY: t * 1.5, rotX: 0.14, offset: jewelPos),
      camera: camera,
      key: Kit.keyLight,
      fill: Kit.coolFill,
      material: Material3D(
        baseColor: const Color(0xFFD8324A),
        specular: 2.9,
        shininess: 250,
        fresnel: 0.24,
        envUp: const Color(0xFFFFC6D2),
        envDown: const Color(0xFF320812),
        envStrength: 0.48,
        transmission: 0.30,
        transmissionColor: const Color(0xFFFF6070),
        exposure: 1.55 + Combo.excess(comboCount) * 0.5,
      ),
      faceted: true,
    );

    // Pearls hanging off the band.
    if (detail != PaintedDetail.low) {
      final pearls = <Mesh3D>[];
      final strands = detail.scaled(0, 5, 7);
      for (var s = 0; s < strands; s++) {
        final ang = (s / strands) * math.pi * 2;
        final baseX = math.cos(ang) * 1.38;
        final baseZ = math.sin(ang) * 1.38;
        final beads = detail.scaled(0, 4, 6);
        for (var b = 0; b < beads; b++) {
          final drop = 0.14 + b * 0.15;
          final sway = math.sin(t * 2.1 + s + b * 0.6) * 0.040;
          pearls.add(
            Mesh3D.sphere(6, 8, 0.072).transformed(
              offset: V3(baseX + sway, -0.12 - drop + rise, baseZ + sway * 0.5),
            ),
          );
        }
      }
      renderer.render(
        canvas,
        size,
        mergeAll(pearls),
        camera: camera,
        key: Kit.keyLight,
        fill: Kit.coolFill,
        material: const Material3D(
          baseColor: Color(0xFFF6F0E4),
          specular: 1.5,
          shininess: 120,
          fresnel: 0.45,
          rimColor: Colors.white,
          envUp: Color(0xFFFFFAF2),
          envDown: Color(0xFF3A3030),
          envStrength: 0.45,
          subsurface: 0.55,
          exposure: 1.85,
        ),
        rimGlow: false,
      );
    }

    // Glints on the gem tips.
    if (detail.blurAllowed) {
      for (var i = 0; i < gemWorld.length; i++) {
        final phase = (t * 0.9 + i / gemWorld.length) % 1.0;
        final a = math.sin(phase * math.pi);
        if (a < 0.4) continue;
        final p = camera.project(gemWorld[i], size);
        if (p == null) continue;
        Kit.spark(canvas, p, size.shortestSide * 0.022 * a, a * 0.9 * leave);
      }
      final jp = camera.project(jewelPos, size);
      if (jp != null) {
        final pulse = 0.6 + 0.4 * math.sin(t * 7).abs();
        Kit.spark(canvas, jp, size.shortestSide * 0.034 * pulse, 0.95 * leave);
        Kit.halo(canvas, jp, size.shortestSide * 0.12, Kit.goldLight,
            0.30 * pulse * leave * energy);
      }
    }

    final dust = ParticlePool.of(
      code: code,
      motion: ParticleMotion.rise,
      count: (detail.scaled(26, 60, 100) * Combo.particles(comboCount)).round(),
    );
    Kit.drawPool(canvas, size, dust, t,
        ramp: const <Color>[Kit.goldDeep, Kit.gold, Kit.goldLight],
        alpha: 0.75 * leave,
        detail: detail);

    Kit.title(canvas, size,
        comboCount > 1 ? 'Vương miện ×$comboCount' : 'Vương miện', 0.9 * leave);
    Kit.vignette(canvas, size, strength: 0.42);
    canvas.restore();
  }
}

// =============================================================================
// 4. ROSES — a bouquet of lathed petals, opening as the gift plays
// =============================================================================

class RosesSpec extends ProceduralSpec {
  const RosesSpec();

  @override
  String get code => 'bonghong_proc';

  @override
  String get name => 'Bó hoa hồng';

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
      top: const Color(0xFF1A0710),
      mid: const Color(0xFF0A0307),
      bottom: const Color(0xFF020102),
      glow: Kit.rose,
      glowAt: centre,
      glowStrength: 0.26 * enter * leave * energy,
    );
    Kit.drawStars(canvas, size, code,
        count: detail.scaled(30, 70, 110), alpha: 0.4 * leave, t: t);

    final camera = cameraFitting(size, 2.4, fillFraction: 0.32, fovY: 0.64);
    const renderer = Renderer3D(ambient: 0.38);

    final petal = Kit.clothMaterial(const Color(0xFFD8324E), sheen: 0.75);
    final petalLight = Kit.clothMaterial(const Color(0xFFF06A80), sheen: 0.9);
    final stem = Kit.clothMaterial(const Color(0xFF2C6B3A), sheen: 0.25);
    final leafMat = Kit.clothMaterial(const Color(0xFF3E8A4C), sheen: 0.3);

    // The bouquet opens: heads separate and lift as `perf` advances.
    final open = 0.55 + 0.45 * Curves.easeOut.transform(perf.clamp(0.0, 1.0));

    final heads = <Mesh3D>[];
    final stems = <Mesh3D>[];
    final leaves = <Mesh3D>[];
    final centerPoints = <V3>[];

    // Head count is the biggest lever in this scene: each head is three lathe
    // layers. Seven heads at 16 segments was 5.2 ms of mesh time at high; the
    // low tier gets three heads and reads as an intimate bouquet, which is the
    // right look for a small screen anyway.
    final headCount = detail.scaled(3, 4, 6);
    for (var h = 0; h < headCount; h++) {
      final ang = (h / headCount) * math.pi * 2 + 0.4;
      final dist = (0.42 + h * 0.10) * open * enter;
      final base = V3(math.cos(ang) * dist, 0.10 + h * 0.10 * enter, math.sin(ang) * dist * 0.6);
      centerPoints.add(base);

      // A rose head is a stack of petal lathes: an outer open ring, an inner
      // tighter one, and a bud. Three layers is the minimum that reads as a
      // rose rather than a mushroom.
      final rotate = t * 0.35 + h * 0.9;
      final layers = detail.scaled(2, 3, 3);
      final petals = detail.scaled(7, 11, 14);
      for (var l = 0; l < layers; l++) {
        final k = l / layers;
        final profile = <(double, double)>[
          (0.02, 0.00),
          (0.30 - k * 0.10, 0.075 + k * 0.04),
          (0.38 - k * 0.11, 0.19 + k * 0.05),
          (0.28 - k * 0.09, 0.30 + k * 0.04),
          (0.10 - k * 0.04, 0.36 + k * 0.02),
          (0.00, 0.40),
        ];
        // Petal cups are open along the top: a lathe with closeTop:false is
        // exactly that, and the missing cap is what gives the layered look.
        heads.add(
          Mesh3D.lathe(profile, petals,
                  closeBottom: false, closeTop: false)
              .transformed(
            rotY: rotate + k * 1.1,
            rotX: -0.10 * open,
            scale: (0.60 + 0.40 * open) * enter,
            offset: base + V3(0, k * 0.06, 0),
          ),
        );
      }

      // Stem: a slightly curved tube from the head down into the wrap.
      final stemPath = <V3>[
        base,
        base + V3(0.0, -0.5, 0.0),
        V3(0, -1.25 + h * 0.03, 0.02),
      ];
      stems.add(Mesh3D.tubeAlong(stemPath, 5, (u) => 0.035 - u * 0.012));
    }

    // Wrap: a cone of cloth holding the stems, with a ribbon band.
    final wrap = Mesh3D.lathe(<(double, double)>[
      (0.06, -1.62),
      (0.44, -1.02),
      (0.56, -0.72),
      (0.50, -0.66),
    ], detail.scaled(12, 18, 24), closeBottom: true, closeTop: false)
        .transformed(scale: enter);

    renderer.render(canvas, size, mergeAll(stems),
        camera: camera, key: Kit.keyLight, fill: Kit.coolFill,
        material: stem, rimGlow: false);
    renderer.render(canvas, size, wrap,
        camera: camera, key: Kit.keyLight, fill: Kit.coolFill,
        material: Kit.clothMaterial(const Color(0xFF3A2030), sheen: 0.55),
        rimGlow: false);

    // Leaves poking out of the wrap.
    if (detail != PaintedDetail.low) {
      for (var i = 0; i < detail.scaled(0, 4, 6); i++) {
        final ang = (i / 6.0) * math.pi * 2 + 0.8;
        final y = -0.78 - i * 0.06;
        leaves.add(
          Mesh3D.lathe(<(double, double)>[
            (0.0, 0.0),
            (0.13, 0.05),
            (0.15, 0.16),
            (0.06, 0.30),
            (0.0, 0.34),
          ], 6, closeBottom: false, closeTop: false).transformed(
            rotZ: math.cos(ang) * 0.9,
            rotX: -1.15 + math.sin(ang) * 0.5,
            rotY: ang,
            scale: enter,
            offset: V3(math.cos(ang) * 0.5, y, math.sin(ang) * 0.5),
          ),
        );
      }
      renderer.render(canvas, size, mergeAll(leaves),
          camera: camera, key: Kit.keyLight, fill: Kit.coolFill,
          material: leafMat, rimGlow: false);
    }

    renderer.render(canvas, size, mergeAll(heads),
        camera: camera, key: Kit.keyLight, fill: Kit.coolFill,
        material: petal, rimGlow: false);

    // A single brighter head at the front — a highlight rose, which is the
    // compositional anchor that stops a bouquet reading as a uniform mass.
    if (centerPoints.isNotEmpty) {
      renderer.render(
        canvas,
        size,
        Mesh3D.sphere(8, 12, 0.22 * enter).transformed(
          offset: centerPoints.first + const V3(0, 0.20, 0.16)),
        camera: camera,
        key: Kit.keyLight,
        fill: Kit.coolFill,
        material: petalLight,
        rimGlow: false,
      );
    }

    // Petals drifting down.
    final petals = ParticlePool.of(
      code: code,
      motion: ParticleMotion.fall,
      count: (detail.scaled(30, 70, 120) * Combo.particles(comboCount)).round(),
    );
    Kit.drawPool(canvas, size, petals, t,
        ramp: const <Color>[Kit.rose, Kit.roseLight, Color(0xFFFFE0E6)],
        alpha: 0.85 * leave,
        detail: detail);

    Kit.ground(canvas, size, Offset(size.width * 0.5, size.height * 0.80),
        size.width * 0.40, 0.30 * enter * leave);
    Kit.title(canvas, size,
        comboCount > 1 ? 'Hoa hồng ×$comboCount' : 'Hoa hồng', 0.9 * leave);
    Kit.vignette(canvas, size, strength: 0.42);
    canvas.restore();
  }
}

// =============================================================================
// 5. SPACESHIP — a two-stage rocket climbing out of a lit launch pit
// =============================================================================

class SpaceshipSpec extends ProceduralSpec {
  const SpaceshipSpec();

  @override
  String get code => 'phithuyen_proc';

  @override
  String get name => 'Phi thuyền khởi hành';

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
      top: const Color(0xFF050A18),
      mid: const Color(0xFF03050D),
      bottom: const Color(0xFF0B0603),
      glow: Kit.ember,
      glowAt: Offset(size.width * 0.5, size.height * 0.74),
      glowStrength: 0.30 * enter * leave * energy,
      glowRadiusFactor: 0.5,
    );
    Kit.drawStars(canvas, size, code,
        count: detail.scaled(50, 110, 165), alpha: 0.6 * leave, t: t);

    final camera = cameraFitting(size, 2.5, fillFraction: 0.38, fovY: 0.70);
    const renderer = Renderer3D(ambient: 0.34);

    final hull = Material3D(
      baseColor: const Color(0xFFDCE4F0),
      specular: 1.9,
      shininess: 140,
      fresnel: 0.42,
      rimColor: const Color(0xFFFFFFFF),
      envUp: const Color(0xFFEAF4FF),
      envDown: const Color(0xFF1A2030),
      envStrength: 0.45,
      anisotropy: 0.35,
      anisotropyDir: const V3(0, 1, 0),
      detailNoise: 0.05,
      detailScale: 20.0,
      exposure: 1.85,
    );
    final accent = Kit.goldMaterial(exposure: 1.9);

    // The climb: the ship starts low, rises, and the camera follows by moving
    // the model rather than the camera — a moving camera would need the pit
    // rebuilt every frame.
    final climb = Curves.easeInOutCubic.transform(perf.clamp(0.0, 1.0));
    final lift = -0.30 + climb * 1.55;
    final rock = math.sin(t * 11.0) * 0.012 * enter;

    final body = <Mesh3D>[];
    // Stage 1: a wide lathed core with a bell.
    body.add(
      Mesh3D.lathe(<(double, double)>[
        (0.00, -0.95),
        (0.34, -0.86),
        (0.40, -0.55),
        (0.40, 0.30),
        (0.34, 0.48),
        (0.00, 0.52),
      ], detail.scaled(12, 18, 26)).transformed(
        rotZ: rock,
        offset: V3(0, lift, 0),
      ),
    );
    // Stage 2: the upper fuselage, narrower, with the nose cone.
    body.add(
      Mesh3D.lathe(<(double, double)>[
        (0.00, 0.48),
        (0.31, 0.54),
        (0.31, 1.10),
        (0.24, 1.42),
        (0.10, 1.70),
        (0.00, 1.80),
      ], detail.scaled(12, 18, 26)).transformed(
        rotZ: rock,
        offset: V3(0, lift, 0),
      ),
    );
    // Accent band between the stages.
    body.add(
      Mesh3D.torus(0.38, 0.045, detail.scaled(16, 24, 32), 6).transformed(
        rotX: math.pi / 2,
        rotZ: rock,
        offset: V3(0, lift + 0.50, 0),
      ),
    );
    // Engine bell.
    body.add(
      Mesh3D.lathe(<(double, double)>[
        (0.10, -1.05),
        (0.26, -1.00),
        (0.36, -0.86),
        (0.38, -0.78),
      ], detail.scaled(10, 16, 22), closeBottom: false, closeTop: false).transformed(
        rotZ: rock,
        offset: V3(0, lift, 0),
      ),
    );

    // Four fins, swept back.
    final fins = <Mesh3D>[];
    for (var i = 0; i < 4; i++) {
      final ang = i * math.pi / 2 + math.pi / 4;
      fins.add(
        Mesh3D.beveledCube(0.30, bevel: 0.12).transformed(
          rotY: ang,
          rotZ: math.cos(ang) * -0.35,
          scale: 1.0,
          offset: V3(math.cos(ang) * 0.48, lift - 0.55, math.sin(ang) * 0.48),
        ),
      );
    }

    renderer.render(canvas, size, mergeAll(<Mesh3D>[...body, ...fins]),
        camera: camera, key: Kit.keyLight, fill: Kit.coolFill,
        material: hull, rimGlow: false);
    renderer.render(canvas, size, mergeAll(fins),
        camera: camera, key: Kit.keyLight, fill: Kit.coolFill,
        material: accent, rimGlow: false);

    // Exhaust: a stack of additive cones whose length pulses with the throttle.
    final throttle = 0.7 + 0.3 * math.sin(t * 13.0).abs() + Combo.excess(comboCount) * 0.6;
    final plumeTop = V3(0, lift - 1.02, 0);
    final plume = camera.project(plumeTop, size);
    if (plume != null) {
      final len = size.shortestSide * 0.30 * throttle * enter;
      final w = size.shortestSide * 0.075 * throttle;
      canvas.drawPath(
        Path()
          ..moveTo(plume.dx - w, plume.dy)
          ..lineTo(plume.dx + w, plume.dy)
          ..quadraticBezierTo(plume.dx + w * 0.35, plume.dy + len * 0.6, plume.dx, plume.dy + len)
          ..quadraticBezierTo(plume.dx - w * 0.35, plume.dy + len * 0.6, plume.dx - w, plume.dy)
          ..close(),
        Paint()
          ..shader = ui.Gradient.linear(
            plume,
            plume + Offset(0, len),
            <Color>[
              Colors.white.withValues(alpha: 0.95),
              const Color(0xFFFFE07A).withValues(alpha: 0.85),
              Kit.ember.withValues(alpha: 0.45),
              Kit.ember.withValues(alpha: 0),
            ],
            const <double>[0.0, 0.22, 0.6, 1.0],
          )
          ..blendMode = BlendMode.plus,
      );
      Kit.halo(canvas, plume, size.shortestSide * 0.22, Kit.ember,
          0.55 * throttle * enter * leave * energy);
    }

    // Sparks thrown down from the bell — a rising pool with a downward drift
    // would be wrong here, so it is a burst anchored at the plume.
    final sparks = ParticlePool.of(
      code: code,
      motion: ParticleMotion.burst,
      count: (detail.scaled(30, 70, 120) * Combo.particles(comboCount)).round(),
      minRadius: 0.06,
      maxRadius: 0.30,
    );
    if (plume != null) {
      Kit.drawPool(canvas, size, sparks, (t * 2.2) % 1.0,
          ramp: const <Color>[Kit.ember, Color(0xFFFFC24D), Colors.white],
          alpha: 0.8 * enter * leave,
          spread: 1.0 + Combo.excess(comboCount) * 0.6,
          driftX: (plume.dx / size.width) - 0.5,
          driftY: (plume.dy / size.height) - 0.5,
          detail: detail);
    }

    // Launch pad glow at the base.
    Kit.ground(canvas, size, Offset(size.width * 0.5, size.height * 0.83),
        size.width * 0.50, 0.34 * enter * leave, color: Kit.ember);

    Kit.title(canvas, size,
        comboCount > 1 ? 'Phi thuyền ×$comboCount' : 'Phi thuyền', 0.9 * leave);
    Kit.vignette(canvas, size, strength: 0.42);
    canvas.restore();
  }
}
