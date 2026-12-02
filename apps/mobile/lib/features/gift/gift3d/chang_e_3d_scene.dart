import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../painted/painted_gift_scene.dart';
import 'renderer3d.dart';

/// Hằng Nga — the most expensive gift in the catalogue, modelled as real 3D.
///
/// Every earlier Chang'e attempt was a photograph with a warp mesh behind it
/// (`ChangEArtScene`) or a 2.5D cutout puppet. They read as illustration, which
/// is exactly what a 2999-diamond gift must not look like next to a rendered
/// MP4. This scene is an assembly in the same grammar as the other detail
/// scenes: a lathed gown, a swept sash, tube-built sleeves and hair, a layered
/// lotus, a jade rabbit and rising lanterns — all lit per vertex by [Renderer3D]
/// with a real perspective camera that dolls in and orbits during the dance.
///
/// The animation is authored in five beats over 15 s:
///
///   0.00 – 0.22  the moon rises and the figure materialises out of mist
///   0.22 – 0.36  she settles, sleeves unfurl
///   0.36 – 0.72  the dance: body sway, sash waves, sleeves drift, lanterns lift
///   0.72 – 0.88  petals scatter, the jade rabbit hops once
///   0.88 – 1.00  dissolve (the host's opacity envelope closes the frame)
///
/// Cost discipline: every static mesh is built once as a `static final` and
/// only transformed per frame; per-frame geometry is limited to the two sashes,
/// the two sleeves and the lantern cloud, whose counts scale with
/// [PaintedDetail].
class ChangE3dScene extends PaintedGiftScene {
  const ChangE3dScene();

  @override
  String get code => 'hangnga';

  @override
  String get name => 'Hằng Nga — Vũ khúc Nguyệt cung';

  @override
  int get durationMs => 15000;

  @override
  int get drawBudget => 58;

  // ---------------------------------------------------------------- materials
  //
  // Built per frame because several patterns read `t`, but construction is just
  // a handful of doubles — no allocations beyond the closure itself.

  Material3D _silk(double t) => Material3D(
        baseColor: const Color(0xFFF2F5FF),
        specular: 1.05,
        shininess: 46,
        fresnel: 0.44,
        rimColor: const Color(0xFFCFE4FF),
        envUp: const Color(0xFFFFFFFF),
        envDown: const Color(0xFF2B2144),
        envStrength: 0.52,
        sheen: 0.85,
        sheenColor: const Color(0xFFD8E6FF),
        anisotropy: 0.55,
        anisotropyDir: const V3(0, 1, 0),
        detailNoise: 0.055,
        detailScale: 14.0,
        exposure: 1.15,
        // Silk is never one colour: the hem picks up the moon's warmth while the
        // shoulders cool into the night sky. This is what stops the gown reading
        // as a white cone.
        pattern: (pos, normal) {
          final height = ((pos.y + 1.45) / 2.4).clamp(0.0, 1.0);
          final shimmer = math.sin(pos.y * 9.0 + t * 6.0) * 0.045;
          final c = Color.lerp(const Color(0xFFFFE9CF), const Color(0xFFD9E4FF), height)!;
          return Color.lerp(c, Colors.white, 0.35 + shimmer)!;
        },
      );

  Material3D _sashSilk(double t) => Material3D(
        baseColor: const Color(0xFFFFD9E4),
        specular: 1.35,
        shininess: 70,
        fresnel: 0.40,
        rimColor: const Color(0xFFFFC7DC),
        envUp: const Color(0xFFFFF3F8),
        envDown: const Color(0xFF3A1E30),
        envStrength: 0.48,
        sheen: 1.0,
        sheenColor: const Color(0xFFFFE2EE),
        anisotropy: 0.70,
        anisotropyDir: const V3(0, 1, 0),
        exposure: 1.22,
        pattern: (pos, normal) {
          final band = math.sin(pos.x * 6.2 + pos.y * 4.1 - t * 7.0) * 0.5 + 0.5;
          return Color.lerp(const Color(0xFFFFC4D6), const Color(0xFFFFF0F6), band)!;
        },
      );

  Material3D get _skin => const Material3D(
        baseColor: Color(0xFFF8DAC2),
        specular: 0.55,
        shininess: 26,
        fresnel: 0.34,
        rimColor: Color(0xFFFFE7D2),
        envUp: Color(0xFFFFF4E8),
        envDown: Color(0xFF40302C),
        envStrength: 0.34,
        subsurface: 0.46,
        exposure: 1.12,
      );

  Material3D get _hair => const Material3D(
        baseColor: Color(0xFF1A1626),
        specular: 1.75,
        shininess: 96,
        fresnel: 0.52,
        rimColor: Color(0xFF9FB6FF),
        envUp: Color(0xFFCFD8FF),
        envDown: Color(0xFF07050C),
        envStrength: 0.46,
        sheen: 0.55,
        sheenColor: Color(0xFF8FA4FF),
        anisotropy: 0.62,
        anisotropyDir: V3(0, 1, 0),
        exposure: 1.25,
      );

  Material3D get _moon => Material3D(
        baseColor: const Color(0xFFFFF6DF),
        specular: 0.30,
        shininess: 12,
        fresnel: 0.22,
        rimColor: const Color(0xFFFFF0C4),
        envUp: const Color(0xFFFFFDF4),
        envDown: const Color(0xFFB9A886),
        envStrength: 0.22,
        emissive: 0.26,
        exposure: 1.34,
        // Maria: the pale-grey seas that make the moon read as a moon rather
        // than as a glowing coin.
        pattern: Material3D.latitudeBands(
          a: const Color(0xFFFFF8E6),
          b: const Color(0xFFD9CDB2),
          bands: 6,
          wobble: 2.6,
          noiseScale: 3.4,
        ),
      );

  Material3D get _jade => const Material3D(
        baseColor: Color(0xFFBFEBD6),
        specular: 1.20,
        shininess: 84,
        fresnel: 0.30,
        rimColor: Color(0xFFE2FFF1),
        envUp: Color(0xFFF2FFFA),
        envDown: Color(0xFF1B3A30),
        envStrength: 0.36,
        transmission: 0.34,
        transmissionColor: Color(0xFFB8F5DA),
        subsurface: 0.58,
        exposure: 1.16,
      );

  Material3D get _lotus => const Material3D(
        baseColor: Color(0xFFFFE4EE),
        specular: 1.10,
        shininess: 62,
        fresnel: 0.38,
        rimColor: Color(0xFFFFD4E4),
        envUp: Color(0xFFFFF6FA),
        envDown: Color(0xFF43233A),
        envStrength: 0.40,
        sheen: 0.75,
        sheenColor: Color(0xFFFFDCEA),
        anisotropy: 0.35,
        anisotropyDir: V3(1, 0, 0),
        exposure: 1.20,
      );

  Material3D get _lantern => const Material3D(
        baseColor: Color(0xFFFFC86A),
        specular: 1.0,
        shininess: 40,
        fresnel: 0.30,
        rimColor: Color(0xFFFFE7B0),
        envUp: Color(0xFFFFF4D6),
        envDown: Color(0xFF3A2208),
        envStrength: 0.30,
        emissive: 0.62,
        exposure: 1.55,
      );

  Material3D get _mist => const Material3D(
        baseColor: Color(0xFFB9C8EC),
        specular: 0.0,
        shininess: 4,
        fresnel: 0.10,
        envUp: Color(0xFFE6EEFF),
        envDown: Color(0xFF1A1830),
        envStrength: 0.20,
        exposure: 1.0,
      );

  // ------------------------------------------------------------------ geometry
  //
  // Built once, transformed per frame. Nothing here depends on `t`.

  /// The gown and torso as a single lathe: hem → waist → shoulders → neck.
  static final Mesh3D _gown = Mesh3D.lathe(
    const <(double, double)>[
      (0.00, -1.44),
      (0.66, -1.42),
      (0.635, -1.16),
      (0.575, -0.88),
      (0.50, -0.56),
      (0.43, -0.25),
      (0.375, 0.02),
      (0.355, 0.19),
      (0.345, 0.35),
      (0.385, 0.50),
      (0.355, 0.60),
      (0.245, 0.70),
      (0.125, 0.77),
    ],
    26,
    closeBottom: false,
  );

  static final Mesh3D _head = _squash(Mesh3D.sphere(12, 16, 0.235), 0.92, 1.0, 0.95);

  /// The hair is a *shell*, not a ball: a sphere slightly larger than the head,
  /// pushed back along z and squashed front-to-back so the face sphere pokes out
  /// in front of it. Mirrored across x = 0, it reads as hair framing the face.
  ///
  /// As a full sphere at the head's own height it simply covered her face — for
  /// two review passes the figure had no visible head at all, just a dark oval
  /// with a jaw. The push-back is what makes the difference.
  static final Mesh3D _hairCap =
      _squash(Mesh3D.sphere(12, 16, 0.252), 1.06, 1.02, 0.72);

  static final Mesh3D _bun = Mesh3D.sphere(10, 14, 0.125);

  static final Mesh3D _hand = Mesh3D.sphere(6, 8, 0.072);

  static final Mesh3D _moonDisc = _squash(Mesh3D.sphere(20, 30, 1.0), 2.05, 2.05, 0.30);

  static final Mesh3D _rabbitBody = _squash(Mesh3D.sphere(10, 14, 0.255), 0.92, 1.0, 0.86);

  static final Mesh3D _rabbitHead = Mesh3D.sphere(9, 12, 0.155);

  static final Mesh3D _rabbitTail = Mesh3D.sphere(6, 8, 0.078);

  /// The whole rabbit in local space, so the hop needs one transform.
  static final Mesh3D _rabbit = mergeAll(<Mesh3D>[
    _rabbitBody,
    _rabbitHead.transformed(offset: const V3(0.03, 0.20, 0.02)),
    _rabbitTail.transformed(offset: const V3(-0.20, -0.05, -0.10)),
    for (final side in const <double>[-1, 1])
      Mesh3D.tubeAlong(_earPath(side), 5, (u) => 0.050 - 0.018 * u),
  ]);

  static final Mesh3D _mistBank =
      _squash(Mesh3D.sphere(10, 18, 1.0), 2.6, 0.30, 1.0);

  static final Mesh3D _lanternMesh = Mesh3D.lathe(
    const <(double, double)>[
      (0.000, -0.140),
      (0.070, -0.108),
      (0.112, -0.046),
      (0.126, 0.020),
      (0.104, 0.086),
      (0.062, 0.126),
      (0.000, 0.148),
    ],
    10,
  );

  static final Mesh3D _lotusPetals = _buildLotusPetals();

  static final Mesh3D _lotusCore = Mesh3D.lathe(
    const <(double, double)>[
      (0.00, -0.06),
      (0.16, -0.03),
      (0.19, 0.03),
      (0.12, 0.08),
      (0.00, 0.10),
    ],
    14,
  );

  /// Non-uniform scale with the correct normal transform (inverse transpose).
  ///
  /// [Mesh3D.transformed] only offers a uniform scale, and a petal or a moon
  /// disc needs to be flattened: scaling positions alone would leave the normals
  /// pointing too far along the squashed axis and the object would shade like a
  /// sphere seen edge-on.
  static Mesh3D _squash(Mesh3D mesh, double sx, double sy, double sz) {
    final verts = <Vert3>[
      for (final v in mesh.vertices)
        Vert3(
          V3(v.position.x * sx, v.position.y * sy, v.position.z * sz),
          V3(v.normal.x / sx, v.normal.y / sy, v.normal.z / sz).normalized,
        ),
    ];
    return Mesh3D(verts, mesh.triangles);
  }

  /// Two rings of petals: eight open at the base, six cupped inside them.
  static Mesh3D _buildLotusPetals() {
    final petal = _squash(Mesh3D.cone(0.30, 0.70, 9), 1.0, 1.0, 0.34);
    final parts = <Mesh3D>[];
    for (var i = 0; i < 8; i++) {
      final a = (i / 8) * math.pi * 2;
      parts.add(
        petal.transformed(
          rotX: 1.02,
          rotY: a,
          offset: V3(math.cos(a) * 0.13, -1.34, math.sin(a) * 0.13),
        ),
      );
    }
    for (var i = 0; i < 6; i++) {
      final a = (i / 6) * math.pi * 2 + 0.42;
      parts.add(
        petal.transformed(
          rotX: 0.58,
          rotY: a,
          scale: 0.76,
          offset: V3(math.cos(a) * 0.07, -1.28, math.sin(a) * 0.07),
        ),
      );
    }
    return mergeAll(parts);
  }

  // -------------------------------------------------------------------- paths

  /// A sash streamer leaving the waist, sweeping up and out, then trailing away.
  ///
  /// Rebuilt every frame because the whole point is that it flows: the phase of
  /// the travelling wave is `t` and the tip lags the root, which is what reads
  /// as cloth rather than as a rigid tube.
  static List<V3> _sashPath(double t, double side) {
    const n = 16;
    final pts = <V3>[];
    for (var i = 0; i <= n; i++) {
      final u = i / n;
      final wave = math.sin(t * math.pi * 3.1 - u * 5.4) * 0.30 * u;
      final lift = math.sin(u * math.pi) * 1.02;
      pts.add(
        V3(
          side * (0.10 + u * 1.62) + wave * 0.18,
          0.06 + lift - u * 1.22 + wave * 0.42,
          math.sin(u * 2.4 * math.pi + t * 2.0) * 0.36 - u * 0.50,
        ),
      );
    }
    return pts;
  }

  /// A sleeve: from the shoulder, out and down, flaring at the cuff.
  static List<V3> _sleevePath(double t, double side) {
    const n = 9;
    final pts = <V3>[];
    for (var i = 0; i <= n; i++) {
      final u = i / n;
      final drift = math.sin(t * math.pi * 3.0 + u * 3.0) * 0.09 * u;
      pts.add(
        V3(
          side * (0.30 + u * 0.50),
          0.52 - u * 0.72 + drift,
          0.02 + u * 0.28 + drift,
        ),
      );
    }
    return pts;
  }

  /// One lock of hair hanging from the temple down past the shoulder.
  static List<V3> _lockPath(double side) {
    const n = 8;
    final pts = <V3>[];
    for (var i = 0; i <= n; i++) {
      final u = i / n;
      pts.add(
        V3(
          side * (0.17 + u * 0.10),
          1.04 - u * 0.66,
          -0.04 + math.sin(u * math.pi) * 0.10,
        ),
      );
    }
    return pts;
  }

  /// A rabbit ear, in the rabbit's OWN local space.
  ///
  /// These used to be written in world coordinates (y ≈ -0.90 … -0.44) even
  /// though they are merged into [_rabbit], which is then translated to the
  /// rabbit's position. The result was two ears hanging under the bottom edge of
  /// the frame in every single frame — a pair of bright vertical bars that read
  /// as a rendering artefact for two whole review passes. Local space: the body
  /// sphere is centred on the origin, so the head is around y ≈ 0.20.
  static List<V3> _earPath(double side) {
    const n = 6;
    final pts = <V3>[];
    for (var i = 0; i <= n; i++) {
      final u = i / n;
      pts.add(
        V3(
          side * (0.045 + u * 0.045),
          0.24 + u * 0.30,
          0.02 - u * 0.02,
        ),
      );
    }
    return pts;
  }

  // --------------------------------------------------------------------- paint

  @override
  void paint(Canvas canvas, Size size, double t, PaintedDetail detail) {
    if (size.isEmpty || size.width <= 1 || size.height <= 1) return;
    final opacity = PaintedGiftScene.opacity(t);
    if (opacity <= 0.001) return;

    canvas.saveLayer(
      Offset.zero & size,
      Paint()..color = Colors.white.withValues(alpha: opacity),
    );

    final exit = PaintedGiftScene.exit(t);
    final enter = Curves.easeOutBack.transform((t / 0.22).clamp(0.0, 1.0));
    final settle = Curves.easeOutCubic.transform(((t - 0.18) / 0.20).clamp(0.0, 1.0));
    final dance = ((t - 0.34) / 0.52).clamp(0.0, 1.0);

    final moonRise = Curves.easeOutCubic.transform((t / 0.30).clamp(0.0, 1.0));

    // ---- sky ---------------------------------------------------------------
    // Matches where the 3D disc projects (see the camera block below), so the
    // halo sits behind the moon instead of a few hundred pixels to its left.
    final moonCenter = Offset(
      size.width * (0.79 + 0.02 * math.sin(t * math.pi)),
      size.height * (0.21 + 0.22 * (1.0 - moonRise)),
    );
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = ui.Gradient.linear(
          rect.topCenter,
          rect.bottomCenter,
          const <Color>[
            Color(0xFF0A1030),
            Color(0xFF141A3C),
            Color(0xFF070610),
            Color(0xFF020106),
          ],
          const <double>[0.0, 0.38, 0.74, 1.0],
        ),
    );
    // Moon halo: the whole frame is lit by it, so it is drawn before anything.
    // Radius follows the 3D disc rather than the viewport diagonal — a halo
    // wider than the moon is a fog bank, and it was washing the figure out.
    final haloR = size.width * 0.86;
    canvas.drawCircle(
      moonCenter,
      haloR,
      Paint()
        ..shader = ui.Gradient.radial(
          moonCenter,
          haloR,
          <Color>[
            const Color(0xFFFFF6D8).withValues(alpha: 0.20 * moonRise),
            const Color(0xFFBFD4FF).withValues(alpha: 0.07 * moonRise),
            const Color(0xFF000000).withValues(alpha: 0.0),
          ],
          const <double>[0.0, 0.40, 1.0],
        ),
    );
    _stars(canvas, size, t, detail.scaled(40, 80, 130), 0.55 * exit);

    // ---- camera ------------------------------------------------------------
    //
    // The figure spans y ≈ -1.44 … 1.34 (the bun), a little under 2.8 units, so
    // it is framed by *height* rather than by [cameraFitting]'s bounding sphere:
    // fitting a 3.05 radius put her at roughly a sixth of the frame, which reads
    // as a postage stamp on a phone. `framedZ` solves the projection directly —
    // screen_px = world * focal / z — for the height we want her to occupy.
    //
    // A slow dolly-in rides on top (z shrinks, so she grows), and the lateral
    // orbit is gated on `settle` so it never fights the entrance scale-up.
    final focal = (size.height / 2) / math.tan(0.72 / 2);
    // Two constraints, and the tighter one wins: she must fit the frame's
    // *height* (2.86 units tall, of which we want ~66 %) and its *width* (hem
    // 1.32 across, sleeves and sashes reaching ~2.0). Framing on height alone
    // ran the gown off both edges on a phone.
    final byHeight = 2.86 * focal / math.max(1.0, size.height * 0.66 * enter);
    final byWidth = 2.00 * focal / math.max(1.0, size.width * 0.88 * enter);
    final framedZ = math.max(byHeight, byWidth);
    final orbit = math.sin((dance - 0.5) * math.pi * 0.92) * 0.26 * settle;
    final dolly = 1.0 - 0.09 * Curves.easeInOut.transform(dance);
    // The figure spans y ≈ -1.44 … 1.22, so its own mid-line is y ≈ -0.11. Both
    // the eye and the target sit on that line: any difference between them tilts
    // the camera, and a tilted camera slides a vertically-framed subject off
    // screen far faster than it looks like it should.
    final midY = -0.11;
    final camera = Camera3D(
      eye: V3(
        orbit - 0.20,
        midY + 0.09 * math.sin(t * math.pi) * settle,
        framedZ * dolly,
      ),
      target: V3(0.10, midY, 0),
      fovY: 0.72,
    );
    final renderer = Renderer3D(ambient: 0.20);

    // `Light3D.direction` points from the surface *towards* the light, and the
    // camera sits at +z. A negative z here therefore lights the back of the
    // figure and leaves her front on ambient alone — which is exactly why an
    // earlier pass rendered white silk as flat grey. Moonlight from the upper
    // left, in front: warm key, cool sky fill.
    const key = Light3D(
      direction: V3(-0.46, -0.52, 0.72),
      color: Color(0xFFFFF8E8),
      intensity: 1.64,
    );
    const fill = Light3D(
      direction: V3(0.68, 0.26, 0.50),
      color: Color(0xFF7FA8FF),
      intensity: 0.80,
    );

    final figureScale = (0.80 + 0.20 * enter) * (1.0 + 0.02 * math.sin(t * math.pi * 3.0));
    final sway = math.sin(t * math.pi * 4.2) * 0.085 * settle;
    final bob = math.sin(t * math.pi * 3.0) * 0.030 * settle;

    // ---- stage shadow ------------------------------------------------------
    //
    // A wide, soft darkening behind the figure. Without it she stands inside the
    // moon's own glow and her white silk dissolves into it; with it the moon
    // stays a disc *behind* her instead of a light box around her.
    final stage = Rect.fromCircle(
      center: Offset(size.width * 0.44, size.height * 0.56),
      radius: size.shortestSide * 0.62,
    );
    canvas.drawRect(
      stage,
      Paint()
        ..shader = ui.Gradient.radial(
          stage.center,
          stage.width * 0.5,
          <Color>[
            const Color(0xFF05030C).withValues(alpha: 0.62 * enter),
            const Color(0xFF05030C).withValues(alpha: 0.0),
          ],
          const <double>[0.0, 1.0],
        ),
    );

    // ---- moon --------------------------------------------------------------
    //
    // Up and to the right, roughly 40 % of the frame's width: the iconic
    // Chang'e composition, and it leaves the centre column for the figure and
    // the lanterns. Sizing is derived, not guessed — the disc's world radius at
    // this depth lands just over a third of the viewport's width, so it reads as
    // a moon behind her instead of a light box that swallows her.
    renderer.render(
      canvas,
      size,
      _moonDisc.transformed(
        rotY: -0.16 + 0.05 * math.sin(t * math.pi),
        scale: 0.27,
        offset: V3(
          0.80 + 0.04 * math.sin(t * math.pi),
          2.16 + (1.0 - moonRise) * -2.8,
          -3.55,
        ),
      ),
      camera: camera,
      key: key,
      fill: fill,
      material: _moon,
      opacity: (0.25 + 0.75 * moonRise) * 0.92,
    );

    // ---- distant mist bank, so nothing floats on a hard edge ----------------
    renderer.render(
      canvas,
      size,
      _mistBank.transformed(offset: const V3(0, -1.30, -0.60)),
      camera: camera,
      key: key,
      fill: fill,
      material: _mist,
      opacity: 0.34 * enter,
      rimGlow: false,
    );

    // ---- gown + torso ------------------------------------------------------
    renderer.render(
      canvas,
      size,
      _gown.transformed(rotY: sway, scale: figureScale, offset: V3(0, bob, 0)),
      camera: camera,
      key: key,
      fill: fill,
      material: _silk(t),
    );

    // ---- sleeves, hands ----------------------------------------------------
    final sleeveMat = _silk(t);
    for (final side in const <double>[-1, 1]) {
      final sleeve = Mesh3D.tubeAlong(
        _sleevePath(t, side),
        detail.scaled(4, 6, 8),
        (u) => 0.075 + 0.155 * u * u,
      ).transformed(scale: figureScale, offset: V3(0, bob, 0));
      // The cuff point is in the same local space as the sleeve, so it is
      // scaled with it; adding `bob` afterwards keeps the hand on the cuff.

      renderer.render(
        canvas,
        size,
        sleeve,
        camera: camera,
        key: key,
        fill: fill,
        material: sleeveMat,
        rimGlow: false,
      );

      final cuff = _sleevePath(t, side).last;
      renderer.render(
        canvas,
        size,
        _hand.transformed(
          scale: figureScale,
          offset: V3(cuff.x * figureScale, cuff.y * figureScale + bob, cuff.z * figureScale),
        ),
        camera: camera,
        key: key,
        fill: fill,
        material: _skin,
        rimGlow: false,
      );
    }

    // ---- sashes ------------------------------------------------------------
    final sashMat = _sashSilk(t);
    for (final side in const <double>[-1, 1]) {
      final sash = Mesh3D.tubeAlong(
        _sashPath(t, side),
        detail.scaled(4, 5, 7),
        (u) => 0.052 * (1.0 - u) + 0.012,
      ).transformed(scale: figureScale, offset: V3(0, bob, 0));
      renderer.render(
        canvas,
        size,
        sash,
        camera: camera,
        key: key,
        fill: fill,
        material: sashMat,
        rimGlow: false,
      );
    }

    // ---- head, hair, locks -------------------------------------------------
    //
    // Hair is drawn BEFORE the face. Each render() call sorts only its own
    // triangles, so there is no depth test between calls — whichever is drawn
    // second wins wherever the two overlap on screen. With the face first and
    // the hair second, the cap painted straight over her face and the figure
    // had no visible head. Back-to-front draw order is the fix.
    renderer.render(
      canvas,
      size,
      _hairCap.transformed(
        rotY: -sway * 0.6,
        scale: figureScale,
        // Pushed back so the face sphere sits proud of the shell: the squashed
        // cap's half-depth is ~0.18, so the face's front pokes out in front.
        offset: V3(0, (1.012 + bob) * figureScale, -0.10 * figureScale),
      ),
      camera: camera,
      key: key,
      fill: fill,
      material: _hair,
      rimGlow: false,
    );
    renderer.render(
      canvas,
      size,
      _bun.transformed(
        scale: figureScale,
        offset: V3(0, (1.19 + bob) * figureScale, -0.115 * figureScale),
      ),
      camera: camera,
      key: key,
      fill: fill,
      material: _hair,
      rimGlow: false,
    );
    for (final side in const <double>[-1, 1]) {
      final lock = Mesh3D.tubeAlong(
        _lockPath(side),
        6,
        (u) => 0.055 - 0.030 * u,
      ).transformed(scale: figureScale, offset: V3(0, bob, 0));
      renderer.render(
        canvas,
        size,
        lock,
        camera: camera,
        key: key,
        fill: fill,
        material: _hair,
        rimGlow: false,
      );
    }
    // The face goes on LAST, after the hair shell, the bun and the locks. At
    // this scale the head is ~20 px wide: hair that overlaps it even slightly
    // erases it, and the figure reads as a faceless monk.
    renderer.render(
      canvas,
      size,
      _head.transformed(
        rotY: -sway * 0.6,
        scale: figureScale,
        offset: V3(0, (0.985 + bob) * figureScale, 0.055 * figureScale),
      ),
      camera: camera,
      key: key,
      fill: fill,
      material: _skin,
      rimGlow: false,
    );
    // Hair ornament: a small gold ring and a bead, the one warm accent on the
    // silhouette so the head does not disappear against the moon.
    renderer.render(
      canvas,
      size,
      Mesh3D.torus(0.085, 0.020, detail.scaled(12, 18, 24), 6).transformed(
        rotX: math.pi / 2 - 0.5,
        rotY: sway,
        scale: figureScale,
        offset: V3(0.17 * figureScale, (1.06 + bob) * figureScale, 0.02 * figureScale),
      ),
      camera: camera,
      key: key,
      fill: fill,
      material: _lantern,
      rimGlow: false,
    );

    // ---- lotus base --------------------------------------------------------
    renderer.render(
      canvas,
      size,
      _lotusPetals.transformed(scale: figureScale, offset: V3(0, bob, 0)),
      camera: camera,
      key: key,
      fill: fill,
      material: _lotus,
      rimGlow: false,
    );
    renderer.render(
      canvas,
      size,
      _lotusCore.transformed(scale: figureScale, offset: V3(0, -1.36 + bob, 0)),
      camera: camera,
      key: key,
      fill: fill,
      material: _jade,
      rimGlow: false,
    );

    // ---- jade rabbit (front right) ----------------------------------------
    //
    // One hop at the 0.74 beat: a single sin hump, never a loop.
    final hop = t > 0.72 && t < 0.86
        ? math.sin(((t - 0.72) / 0.14) * math.pi) * 0.16
        : 0.0;
    final rabbitAt = V3(0.86, -1.20 + hop, 0.52);
    renderer.render(
      canvas,
      size,
      _rabbit.transformed(
        rotY: -0.5 + 0.10 * math.sin(t * math.pi * 2.0),
        scale: 0.92 * figureScale,
        offset: rabbitAt,
      ),
      camera: camera,
      key: key,
      fill: fill,
      material: _jade,
      rimGlow: false,
    );

    // ---- lanterns rising ---------------------------------------------------
    final rise = Curves.easeInOut.transform(((t - 0.26) / 0.62).clamp(0.0, 1.0));
    final lanternCount = detail.scaled(5, 9, 14);
    final lanterns = <Mesh3D>[];
    for (var i = 0; i < lanternCount; i++) {
      final rng = math.Random(9100 + i * 37);
      final ang = rng.nextDouble() * math.pi * 2;
      // 1.05 … 1.70 units out, squeezed horizontally and nudged right: the
      // frame is only ~1.7 units wide at the figure's depth and the camera is
      // offset left, so an unconstrained ring threw a third of the lanterns off
      // the edge of the phone. They should ring her, not leave the picture.
      final radius = 1.05 + rng.nextDouble() * 0.65;
      final phase = rng.nextDouble();
      final y = -1.55 + (phase * 0.45) + rise * (2.9 + rng.nextDouble() * 1.1);
      final drift = math.sin(t * math.pi * 1.6 + i * 1.7) * 0.07;
      lanterns.add(
        _lanternMesh.transformed(
          rotY: t * 1.4 + i,
          scale: 0.60 + rng.nextDouble() * 0.30,
          offset: V3(
            math.cos(ang) * radius * 0.72 + 0.34 + drift,
            y,
            math.sin(ang) * radius * 0.55 - 0.35,
          ),
        ),
      );
    }
    renderer.render(
      canvas,
      size,
      mergeAll(lanterns),
      camera: camera,
      key: key,
      fill: fill,
      material: _lantern,
      opacity: 0.92 * exit,
      rimGlow: false,
    );

    // ---- 2D finish: sparkles, drifting petals, final title ------------------
    if (detail.blurAllowed) {
      _sparkles(canvas, size, t, detail);
      _petals(canvas, size, t, detail);
    }

    canvas.restore();
  }

  // ------------------------------------------------------------------ 2D layer

  void _stars(Canvas canvas, Size size, double t, int count, double alpha) {
    if (count <= 0) return;
    final rng = math.Random(771);
    for (var i = 0; i < count; i++) {
      final x = rng.nextDouble() * size.width;
      final y = rng.nextDouble() * size.height * 0.80;
      final twinkle = 0.35 + 0.65 * math.sin(t * 6.0 + i * 1.3).abs();
      canvas.drawCircle(
        Offset(x, y),
        rng.nextDouble() * 1.15 + 0.25,
        Paint()..color = Colors.white.withValues(alpha: alpha * twinkle),
      );
    }
  }

  void _sparkles(Canvas canvas, Size size, double t, PaintedDetail detail) {
    final count = detail.scaled(0, 7, 12);
    final rng = math.Random(3311);
    for (var i = 0; i < count; i++) {
      final phase = (t * 1.25 + rng.nextDouble()) % 1.0;
      final a = math.sin(phase * math.pi);
      if (a < 0.35) continue;
      final at = Offset(
        rng.nextDouble() * size.width,
        size.height * (0.16 + rng.nextDouble() * 0.62),
      );
      final r = size.shortestSide * 0.016 * a;
      final p = Paint()
        ..color = const Color(0xFFFFF2CF).withValues(alpha: a * 0.85)
        ..strokeWidth = math.max(0.7, r * 0.30)
        ..strokeCap = StrokeCap.round
        ..blendMode = BlendMode.plus;
      canvas.drawLine(at + Offset(-r, 0), at + Offset(r, 0), p);
      canvas.drawLine(at + Offset(0, -r), at + Offset(0, r), p);
    }
  }

  void _petals(Canvas canvas, Size size, double t, PaintedDetail detail) {
    final count = detail.scaled(0, 16, 26);
    final rng = math.Random(5519);
    for (var i = 0; i < count; i++) {
      final speed = 0.55 + rng.nextDouble() * 0.75;
      final phase = (rng.nextDouble() + t * speed) % 1.0;
      final x0 = rng.nextDouble() * size.width;
      final swayAmp = size.width * (0.02 + rng.nextDouble() * 0.05);
      final x = x0 + math.sin(t * math.pi * 2.0 * speed + i) * swayAmp;
      final y = -size.height * 0.06 + phase * size.height * 1.12;
      final r = size.shortestSide * (0.007 + rng.nextDouble() * 0.010);
      final rot = t * math.pi * 4.0 + i * 0.8;
      canvas.save();
      canvas.translate(x, y);
      canvas.rotate(rot);
      final path = Path()
        ..moveTo(0, -r)
        ..quadraticBezierTo(r * 1.25, -r * 0.15, 0, r)
        ..quadraticBezierTo(-r * 1.25, -r * 0.15, 0, -r);
      canvas.drawPath(
        path,
        Paint()
          ..color = const Color(0xFFFFD8E6).withValues(alpha: 0.55)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, r * 0.55),
      );
      canvas.restore();
    }
  }
}
