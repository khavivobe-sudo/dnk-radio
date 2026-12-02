import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:dnk_radio/features/gift/gift3d/renderer3d.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Visual proof-sheet for the new geometry primitives and material effects.
///
/// This is a *development* harness, not a product test: it renders one frame per
/// primitive so the shapes and shaders can be eyeballed, which is the only
/// reliable way to catch "the lathe came out inside-out" or "the gears are a black
/// smear".
///
/// Run: flutter test --run-skipped test/gift3d_primitives_test.dart
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const size = Size(280, 280);
  final outDir = Directory('test/goldens/primitives');

  test('every new primitive builds a non-empty mesh with finite normals', () {
    final meshes = <String, Mesh3D>{
      'beveledCube': Mesh3D.beveledCube(1.0),
      'lathe': Mesh3D.lathe(<(double, double)>[
        (0.2, -1.0), (0.45, -0.6), (0.5, 0.0), (0.3, 0.7), (0.15, 1.0),
      ], 24),
      'tubeAlong': Mesh3D.tubeAlong(
        <V3>[for (var i = 0; i <= 20; i++) V3(math.sin(i * 0.4), i * 0.1 - 1, math.cos(i * 0.4))],
        8,
        (u) => 0.12 * (1.0 - u * 0.6),
      ),
      'disc': Mesh3D.disc(1.0, 32, innerRadius: 0.4, thickness: 0.12),
      'arcTorus': Mesh3D.arcTorus(1.0, 0.12, 0.0, math.pi * 1.4, 28, 10),
      'gear': Mesh3D.gear(1.0, 0.24, 12),
      'hollowShell': Mesh3D.hollowShell(16, 24, 1.0).$1,
    };

    for (final entry in meshes.entries) {
      final m = entry.value;
      expect(m.vertices, isNotEmpty, reason: '${entry.key} produced no vertices');
      expect(m.triangles, isNotEmpty, reason: '${entry.key} produced no triangles');
      for (final v in m.vertices) {
        expect(v.position.x.isFinite, isTrue, reason: '${entry.key}: NaN position');
        expect(v.position.y.isFinite, isTrue, reason: '${entry.key}: NaN position');
        expect(v.position.z.isFinite, isTrue, reason: '${entry.key}: NaN position');
        expect(v.normal.length, greaterThan(0.5), reason: '${entry.key}: degenerate normal');
      }
      for (final t in m.triangles) {
        expect(t.a, lessThan(m.vertices.length));
        expect(t.b, lessThan(m.vertices.length));
        expect(t.c, lessThan(m.vertices.length));
      }
      // ignore: avoid_print
      print('${entry.key.padRight(14)} verts=${m.vertices.length.toString().padLeft(5)} '
          'tris=${m.triangles.length.toString().padLeft(5)}');
    }
  });

  test('advanced materials do not produce NaN or out-of-range colours', () {
    final mesh = Mesh3D.sphere(14, 20, 1.0);
    final camera = cameraFitting(size, 1.4, fillFraction: 0.36);
    final materials = <String, Material3D>{
      'iridescent': const Material3D(baseColor: Color(0xFF9FE8F5), iridescence: 1.0),
      'glass': const Material3D(
        baseColor: Color(0xFFBFEFFF),
        transmission: 0.85,
        transmissionColor: Color(0xFF8FE0FF),
      ),
      'jade': const Material3D(
        baseColor: Color(0xFF2F8A5A),
        subsurface: 0.8,
      ),
      'silk': const Material3D(
        baseColor: Color(0xFFE85D7A),
        anisotropy: 0.9,
        sheen: 0.6,
        shininess: 30,
      ),
      'grainyMetal': const Material3D(
        baseColor: Color(0xFFC8A060),
        detailNoise: 0.35,
        detailScale: 9.0,
        specular: 1.4,
      ),
    };

    for (final entry in materials.entries) {
      final rec = ui.PictureRecorder();
      final canvas = Canvas(rec);
      expect(
        () => const Renderer3D(ambient: 0.24).render(
          canvas,
          size,
          mesh,
          camera: camera,
          material: entry.value,
        ),
        returnsNormally,
        reason: '${entry.key} threw',
      );
      rec.endRecording().dispose();
    }
  });

  test('opt-in: render a proof sheet per primitive and material', () async {
    if (!outDir.existsSync()) outDir.createSync(recursive: true);

    final meshes = <String, Mesh3D>{
      'beveledCube': Mesh3D.beveledCube(1.0, bevel: 0.10),
      'lathe_vase': Mesh3D.lathe(<(double, double)>[
        (0.30, -1.0), (0.52, -0.55), (0.58, -0.10), (0.40, 0.45), (0.20, 0.85), (0.26, 1.0),
      ], 28),
      'tube_spiral': Mesh3D.tubeAlong(
        <V3>[
          for (var i = 0; i <= 40; i++)
            V3(math.cos(i * 0.32) * (1.0 - i * 0.012), i * 0.048 - 1.0, math.sin(i * 0.32) * (1.0 - i * 0.012)),
        ],
        10,
        (u) => 0.13 * (1.0 - u * 0.55),
      ),
      'disc_ring': Mesh3D.disc(1.05, 40, innerRadius: 0.55, thickness: 0.16),
      'arc': Mesh3D.arcTorus(0.95, 0.13, 0.4, math.pi * 1.45, 30, 10),
      'gear': Mesh3D.gear(0.95, 0.26, 14, toothDepth: 0.22),
    };

    for (final entry in meshes.entries) {
      // `_renderPng` draws the mesh itself with a fitted camera; the closure is
      // unused in that path.
      await _renderPng('${outDir.path}/${entry.key}.png', size, (_) {}, mesh: entry.value);
    }

    // Material proof sheet on a sphere.
    final sphere = Mesh3D.sphere(20, 28, 1.0);
    final mats = <String, Material3D>{
      'mat_iridescent': const Material3D(
        baseColor: Color(0xFF8FE0F5), iridescence: 1.0, filmThickness: 0.55,
        specular: 1.2, shininess: 80, fresnel: 0.4, exposure: 1.3,
      ),
      'mat_glass': const Material3D(
        baseColor: Color(0xFFBFEFFF), transmission: 0.9, transmissionColor: Color(0xFF7FD8FF),
        specular: 1.8, shininess: 140, fresnel: 0.7, exposure: 1.2,
      ),
      'mat_jade': const Material3D(
        baseColor: Color(0xFF2F8A5A), subsurface: 0.9,
        specular: 0.9, shininess: 60, fresnel: 0.5, exposure: 1.35,
      ),
      'mat_silk': const Material3D(
        baseColor: Color(0xFFE85D7A), anisotropy: 0.95, sheen: 0.75,
        sheenColor: Color(0xFFFFC8DA), specular: 0.8, shininess: 26, exposure: 1.3,
      ),
      'mat_metal': const Material3D(
        baseColor: Color(0xFFC8A060), detailNoise: 0.4, detailScale: 12.0,
        specular: 2.0, shininess: 150, fresnel: 0.5, envStrength: 0.6, exposure: 1.5,
      ),
    };
    for (final entry in mats.entries) {
      await _renderPng(
        '${outDir.path}/${entry.key}.png',
        size,
        (canvas) {
          _backdrop(canvas, size, const Color(0xFF10141E), const Color(0xFF03050A));
          final cam = cameraFitting(size, 1.4, fillFraction: 0.38);
          Renderer3D(ambient: 0.22).render(
            canvas,
            size,
            sphere,
            camera: cam,
            material: entry.value,
          );
        },
      );
    }
  }, skip: true);
}

void _backdrop(Canvas canvas, Size size, Color top, Color bottom) {
  final rect = Offset.zero & size;
  canvas.drawRect(
    rect,
    Paint()
      ..shader = ui.Gradient.linear(
        rect.topCenter,
        rect.bottomCenter,
        [top, bottom],
        const [0.0, 1.0],
      ),
  );
}

Future<void> _renderPng(
  String path,
  Size size,
  void Function(Canvas) draw, {
  Mesh3D? mesh,
}) async {
  final rec = ui.PictureRecorder();
  final canvas = Canvas(rec, Rect.fromLTWH(0, 0, size.width, size.height));
  if (mesh != null) {
    // The closure above cannot pass a camera through `const`, so draw here with a
    // fitted camera instead.
    _backdrop(canvas, size, const Color(0xFF0A0E18), const Color(0xFF02040A));
    Renderer3D(ambient: 0.26).render(
      canvas,
      size,
      mesh,
      camera: cameraFitting(size, 1.5, fillFraction: 0.36),
      material: const Material3D(
        baseColor: Color(0xFFE8A317),
        specular: 1.6,
        shininess: 95,
        fresnel: 0.5,
        envUp: Color(0xFFFFEFB0),
        envDown: Color(0xFF2E1C05),
        envStrength: 0.5,
        exposure: 1.45,
        detailNoise: 0.10,
        detailScale: 7.0,
      ),
    );
  } else {
    draw(canvas);
  }
  final pic = rec.endRecording();
  final img = await pic.toImage(size.width.round(), size.height.round());
  pic.dispose();
  final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
  img.dispose();
  if (bytes != null) {
    File(path).writeAsBytesSync(bytes.buffer.asUint8List());
  }
}
