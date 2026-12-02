import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

/// Concatenates several meshes into one, re-indexing their triangles.
///
/// Scenes with hundreds of small props (crystal shards, ring debris, city lights)
/// would otherwise make one `render()` call per prop, and each call reallocates its
/// vertex buffers and issues a separate `drawVertices`. Merging the static geometry
/// first turns that into a single draw while keeping the per-prop transforms, since
/// the caller bakes the transform before merging.
Mesh3D mergeAll(List<Mesh3D> meshes) {
  if (meshes.isEmpty) return const Mesh3D(<Vert3>[], <Tri3>[]);
  if (meshes.length == 1) return meshes.first;
  final verts = <Vert3>[];
  final tris = <Tri3>[];
  for (final m in meshes) {
    final off = verts.length;
    verts.addAll(m.vertices);
    for (final t in m.triangles) {
      tris.add(Tri3(t.a + off, t.b + off, t.c + off));
    }
  }
  return Mesh3D(verts, tris);
}

/// A real-time 3D software renderer for gift effects.
///
/// **Why this exists.** The client's verdict on the previous generator was blunt
/// and correct — the gifts looked like "khối nhựa" (plastic blocks). The root
/// cause was in *this file*: the first version drew each triangle as a solid
/// colour (`canvas.drawPath` + one flat fill per face). Flat shading on a low-poly
/// mesh is exactly what makes CG look like painted plastic: every facet is a
/// uniform patch, so the eye reads it as a folded paper model.
///
/// This version renders with **Gouraud shading** through `Canvas.drawVertices`:
/// lighting is evaluated *per vertex* and the rasteriser interpolates the colour
/// across each triangle. That single change is what turns faceted plastic into
/// smooth, lit surfaces — it is the difference between a low-poly toy and a
/// rendered object.
///
/// On top of smooth shading it adds the effects that make a surface read as a
/// real material rather than a solid colour:
///   * **Per-vertex normals** — a sphere/cube corner lights up like a sphere/cube,
///     not like a faceted polygon.
///   * **Fresnel rim light** — surfaces facing away from the camera brighten at
///     grazing angles. This is the single strongest "3D" cue in real-time
///     rendering; without it a glass or metal object looks like flat paint.
///   * **Specular highlight** (Blinn-Phong) — a tight, view-dependent glint.
///   * **Environment gradient reflection** — the surface samples a cheap sky/ground
///     gradient by its normal, so metal reflects "up" brighter than "down".
///   * **Additive glow pass** — the silhouette is re-drawn additively to bleed
///     light into the background.
///   * **Depth sorting + back-face culling** — correct occlusion.
///
/// Everything is still pure Flutter: no GPU shader, no 3D package, no asset. The
/// whole effect is computed and drawn on the canvas, so it is identical on every
/// device and impossible to "fail to load".

/// A point or vector in 3D space.
class V3 {
  const V3(this.x, this.y, this.z);

  final double x;
  final double y;
  final double z;

  /// Builds a V3 from a 3-element list — used by the parametric bevel builder.
  factory V3.fromList(List<double> l) => V3(l[0], l[1], l[2]);

  static const V3 zero = V3(0, 0, 0);
  static const V3 up = V3(0, 1, 0);

  V3 operator +(V3 o) => V3(x + o.x, y + o.y, z + o.z);
  V3 operator -(V3 o) => V3(x - o.x, y - o.y, z - o.z);
  V3 operator *(double s) => V3(x * s, y * s, z * s);

  double dot(V3 o) => x * o.x + y * o.y + z * o.z;

  V3 cross(V3 o) => V3(
        y * o.z - z * o.y,
        z * o.x - x * o.z,
        x * o.y - y * o.x,
      );

  double get length => math.sqrt(x * x + y * y + z * z);

  V3 get normalized {
    final len = length;
    if (len < 1e-9) return V3.zero;
    return V3(x / len, y / len, z / len);
  }

  V3 get inverted => V3(-x, -y, -z);

  double get lengthSquared => x * x + y * y + z * z;

  /// Linear interpolation — used to interpolate normals for smooth shading.
  V3 lerp(V3 o, double t) => V3(x + (o.x - x) * t, y + (o.y - y) * t, z + (o.z - z) * t);

  @override
  String toString() => 'V3($x, $y, $z)';
}

/// One vertex: position **and its smoothed normal**.
///
/// The normal is what makes Gouraud shading possible. A cube corner shared by
/// three faces gets the average of those face normals, so the corner lights up
/// smoothly instead of showing a hard facet edge.
class Vert3 {
  const Vert3(this.position, this.normal);

  final V3 position;
  final V3 normal;
}

/// A triangle referencing three [Vert3] entries by index.
class Tri3 {
  const Tri3(this.a, this.b, this.c);

  final int a;
  final int b;
  final int c;
}

/// A 3D object: a shared vertex list plus triangles indexing into it.
///
/// Sharing vertices (rather than duplicating them per face) is what allows
/// smooth normals: neighbouring faces average into one vertex normal.
class Mesh3D {
  const Mesh3D(this.vertices, this.triangles);

  final List<Vert3> vertices;
  final List<Tri3> triangles;

  int get triangleCount => triangles.length;
  int get vertexCount => vertices.length;

  /// Applies rotation (X→Y→Z), uniform scale and translation.
  Mesh3D transformed({
    double rotX = 0,
    double rotY = 0,
    double rotZ = 0,
    double scale = 1.0,
    V3 offset = V3.zero,
  }) {
    final cx = math.cos(rotX), sx = math.sin(rotX);
    final cy = math.cos(rotY), sy = math.sin(rotY);
    final cz = math.cos(rotZ), sz = math.sin(rotZ);

    (V3, V3) xf(V3 p, V3 n) {
      // Rotate the normal with the same matrix so lighting stays correct.
      V3 rot(V3 v) {
        final y1 = v.y * cx - v.z * sx;
        final z1 = v.y * sx + v.z * cx;
        final x2 = v.x * cy + z1 * sy;
        final z2 = -v.x * sy + z1 * cy;
        return V3(x2 * cz - y1 * sz, x2 * sz + y1 * cz, z2);
      }

      final rp = rot(p) * scale + offset;
      final rn = rot(n).normalized;
      return (rp, rn);
    }

    final verts = <Vert3>[];
    for (final v in vertices) {
      final (p, n) = xf(v.position, v.normal);
      verts.add(Vert3(p, n));
    }
    return Mesh3D(verts, triangles);
  }

  // ---------------------------------------------------------------- primitives

  /// Cube with **smooth corner normals**.
  ///
  /// Each corner carries the normalised sum of its three adjacent face normals.
  /// That is the trick that makes a 12-triangle cube shade like a rounded solid
  /// instead of three flat quads — a big win for the "plastic" complaint, because
  /// hard facet edges are the main giveaway of cheap CG.
  static Mesh3D cube(double size) {
    final h = size / 2;
    final corners = <V3>[
      V3(-h, -h, -h), V3(h, -h, -h), V3(h, h, -h), V3(-h, h, -h),
      V3(-h, -h, h), V3(h, -h, h), V3(h, h, h), V3(-h, h, h),
    ];
    // Corner normal = normalised vector from centre (i.e. the average of the
    // three faces meeting there).
    final verts = <Vert3>[
      for (final c in corners) Vert3(c, c.normalized),
    ];
    const idx = <int>[
      0, 1, 2, 0, 2, 3, // -z
      5, 4, 7, 5, 7, 6, // +z
      4, 0, 3, 4, 3, 7, // -x
      1, 5, 6, 1, 6, 2, // +x
      4, 5, 1, 4, 1, 0, // -y
      3, 2, 6, 3, 6, 7, // +y
    ];
    final tris = <Tri3>[
      for (var i = 0; i < idx.length; i += 3) Tri3(idx[i], idx[i + 1], idx[i + 2]),
    ];
    return Mesh3D(verts, tris);
  }

  /// UV sphere with exact per-vertex normals (= normalised position).
  static Mesh3D sphere(int latSeg, int lonSeg, double radius) {
    final rings = latSeg.clamp(4, 32);
    final segs = lonSeg.clamp(4, 48);
    final verts = <Vert3>[];
    for (var i = 0; i <= rings; i++) {
      final theta = math.pi * i / rings;
      final sinT = math.sin(theta);
      final cosT = math.cos(theta);
      for (var j = 0; j <= segs; j++) {
        final phi = 2 * math.pi * j / segs;
        final n = V3(math.cos(phi) * sinT, cosT, math.sin(phi) * sinT);
        verts.add(Vert3(n * radius, n));
      }
    }
    final stride = segs + 1;
    final tris = <Tri3>[];
    for (var i = 0; i < rings; i++) {
      for (var j = 0; j < segs; j++) {
        final a = i * stride + j;
        final b = a + stride;
        // Skip the degenerate triangles at the poles.
        if (i != 0) tris.add(Tri3(a, b, a + 1));
        if (i != rings - 1) tris.add(Tri3(b, b + 1, a + 1));
      }
    }
    return Mesh3D(verts, tris);
  }

  /// Torus (ring) with analytic normals.
  static Mesh3D torus(double ringR, double tubeR, int ringSeg, int tubeSeg) {
    final rs = ringSeg.clamp(8, 48);
    final ts = tubeSeg.clamp(4, 24);
    final verts = <Vert3>[];
    for (var i = 0; i <= rs; i++) {
      final u = 2 * math.pi * i / rs;
      final cu = math.cos(u), su = math.sin(u);
      for (var j = 0; j <= ts; j++) {
        final v = 2 * math.pi * j / ts;
        final cv = math.cos(v), sv = math.sin(v);
        final pos = V3(cu * (ringR + tubeR * cv), tubeR * sv, su * (ringR + tubeR * cv));
        final n = V3(cu * cv, sv, su * cv);
        verts.add(Vert3(pos, n));
      }
    }
    final stride = ts + 1;
    final tris = <Tri3>[];
    for (var i = 0; i < rs; i++) {
      for (var j = 0; j < ts; j++) {
        final a = i * stride + j;
        final b = a + stride;
        tris.add(Tri3(a, b, a + 1));
        tris.add(Tri3(b, b + 1, a + 1));
      }
    }
    return Mesh3D(verts, tris);
  }

  /// Regular octahedron with **smoothed** normals (a crystal reads better with
  /// slightly averaged normals than with razor facet edges).
  static Mesh3D octahedron(double size) {
    final v = <V3>[
      V3(0, size, 0), V3(0, -size, 0),
      V3(size, 0, 0), V3(-size, 0, 0),
      V3(0, 0, size), V3(0, 0, -size),
    ];
    final verts = <Vert3>[for (final p in v) Vert3(p, p.normalized)];
    const faces = <int>[
      0, 4, 2, 0, 2, 5, 0, 5, 3, 0, 3, 4,
      1, 2, 4, 1, 5, 2, 1, 3, 5, 1, 4, 3,
    ];
    final tris = <Tri3>[
      for (var i = 0; i < faces.length; i += 3) Tri3(faces[i], faces[i + 1], faces[i + 2]),
    ];
    return Mesh3D(verts, tris);
  }

  /// Icosahedron — the classic gemstone solid, 20 faces, smooth normals.
  static Mesh3D icosahedron(double size) {
    const t = 1.618033988749895; // golden ratio
    final raw = <V3>[
      V3(-1, t, 0), V3(1, t, 0), V3(-1, -t, 0), V3(1, -t, 0),
      V3(0, -1, t), V3(0, 1, t), V3(0, -1, -t), V3(0, 1, -t),
      V3(t, 0, -1), V3(t, 0, 1), V3(-t, 0, -1), V3(-t, 0, 1),
    ];
    final verts = <Vert3>[
      for (final p in raw) Vert3(p.normalized * size, p.normalized),
    ];
    const faces = <int>[
      0, 11, 5, 0, 5, 1, 0, 1, 7, 0, 7, 10, 0, 10, 11,
      1, 5, 9, 5, 11, 4, 11, 10, 2, 10, 7, 6, 7, 1, 8,
      3, 9, 4, 3, 4, 2, 3, 2, 6, 3, 6, 8, 3, 8, 9,
      4, 9, 5, 2, 4, 11, 6, 2, 10, 8, 6, 7, 9, 8, 1,
    ];
    final tris = <Tri3>[
      for (var i = 0; i < faces.length; i += 3) Tri3(faces[i], faces[i + 1], faces[i + 2]),
    ];
    return Mesh3D(verts, tris);
  }

  /// Cone pointing +Y, with a smooth side and a flat cap.
  static Mesh3D cone(double radius, double height, int seg) {
    final n = seg.clamp(8, 64);
    final verts = <Vert3>[];
    // Apex: normal points straight out of the cone surface average.
    verts.add(Vert3(V3(0, height / 2, 0), V3(0, 1, 0)));
    for (var i = 0; i <= n; i++) {
      final a = 2 * math.pi * i / n;
      final pos = V3(math.cos(a) * radius, -height / 2, math.sin(a) * radius);
      // Side normal slopes outward and up.
      final sideN = V3(math.cos(a) * height, radius, math.sin(a) * height).normalized;
      verts.add(Vert3(pos, sideN));
    }
    final tris = <Tri3>[];
    for (var i = 1; i <= n; i++) {
      tris.add(Tri3(0, i, i + 1));
    }
    return Mesh3D(verts, tris);
  }

  /// A **beveled box**: eight flat faces plus twelve chamfer strips and eight
  /// corner triangles.
  ///
  /// This is the single most useful upgrade for "detail": a sharp cube reads as a
  /// toy block, while a chamfer catches a highlight along every edge and instantly
  /// looks manufactured. [bevel] is the chamfer width as a fraction of [size].
  static Mesh3D beveledCube(double size, {double bevel = 0.06}) {
    final h = size / 2;
    final b = (size * bevel).clamp(size * 0.004, h * 0.45);
    final i = h - b; // inset face half-extent

    final verts = <Vert3>[];
    final tris = <Tri3>[];

    // Adds a quad with an explicit outward normal, fixing the winding if needed.
    void quad(V3 a, V3 bb, V3 c, V3 d, V3 outward) {
      final n = (bb - a).cross(c - a);
      final len = n.length;
      if (len < 1e-9) return;
      final nn = n * (1 / len);
      final ordered = nn.dot(outward) < 0;
      final base = verts.length;
      for (final p in <V3>[a, bb, c, d]) {
        verts.add(Vert3(p, outward.normalized));
      }
      if (ordered) {
        tris.add(Tri3(base, base + 2, base + 1));
        tris.add(Tri3(base, base + 3, base + 2));
      } else {
        tris.add(Tri3(base, base + 1, base + 2));
        tris.add(Tri3(base, base + 2, base + 3));
      }
    }

    // ---- six inset faces -------------------------------------------------
    quad(V3(-i, -i, -h), V3(i, -i, -h), V3(i, i, -h), V3(-i, i, -h), const V3(0, 0, -1));
    quad(V3(i, -i, h), V3(-i, -i, h), V3(-i, i, h), V3(i, i, h), const V3(0, 0, 1));
    quad(V3(-h, -i, i), V3(-h, -i, -i), V3(-h, i, -i), V3(-h, i, i), const V3(-1, 0, 0));
    quad(V3(h, -i, -i), V3(h, -i, i), V3(h, i, i), V3(h, i, -i), const V3(1, 0, 0));
    quad(V3(-i, -h, -i), V3(i, -h, -i), V3(i, -h, i), V3(-i, -h, i), const V3(0, -1, 0));
    quad(V3(-i, h, i), V3(i, h, i), V3(i, h, -i), V3(-i, h, -i), const V3(0, 1, 0));

    // ---- twelve chamfer strips, generated from the cube's edges ----------
    //
    // Each edge of the cube runs along one axis. Its two endpoints are the corners
    // that share that axis. The chamfer quad connects the two *inset face* edges
    // adjacent to it, which we get by pulling each corner inward along the two
    // axes it does not share with the edge.
    //
    // Enumerating (axis, signA, signB) is exhaustive and cannot duplicate an edge,
    // which is exactly what the hand-written version got wrong.
    for (var axis = 0; axis < 3; axis++) {
      final other1 = (axis + 1) % 3;
      final other2 = (axis + 2) % 3;
      for (final s1 in <double>[-1, 1]) {
        for (final s2 in <double>[-1, 1]) {
          // The edge is at (other1 = s1*h, other2 = s2*h), running along `axis`.
          List<double> make(double axisV, double o1, double o2) {
            final v = <double>[0, 0, 0];
            v[axis] = axisV;
            v[other1] = o1;
            v[other2] = o2;
            return v;
          }

          // Four corners of the chamfer quad:
          //   two on one inset face (vary other1), two on the other (vary other2).
          final q1 = V3.fromList(make(-i, s1 * h, s2 * i));
          final q2 = V3.fromList(make(i, s1 * h, s2 * i));
          final q3 = V3.fromList(make(i, s1 * i, s2 * h));
          final q4 = V3.fromList(make(-i, s1 * i, s2 * h));

          final outward = V3.fromList(<double>[
            axis == 0 ? 0 : (other1 == 0 ? s1 : 0) + (other2 == 0 ? s2 : 0),
            axis == 1 ? 0 : (other1 == 1 ? s1 : 0) + (other2 == 1 ? s2 : 0),
            axis == 2 ? 0 : (other1 == 2 ? s1 : 0) + (other2 == 2 ? s2 : 0),
          ]);
          quad(q1, q2, q3, q4, outward);
        }
      }
    }

    // ---- eight corner triangles -----------------------------------------
    for (final sx in <double>[-1, 1]) {
      for (final sy in <double>[-1, 1]) {
        for (final sz in <double>[-1, 1]) {
          final n = V3(sx, sy, sz);
          final base = verts.length;
          verts
            ..add(Vert3(V3(sx * h * 0 + sx * i, sy * h, sz * i), n.normalized))
            ..add(Vert3(V3(sx * h, sy * i, sz * i), n.normalized))
            ..add(Vert3(V3(sx * i, sy * i, sz * h), n.normalized));
          // Winding: order so the geometric normal agrees with `n`.
          final geo = (verts[base + 1].position - verts[base].position)
              .cross(verts[base + 2].position - verts[base].position);
          if (geo.dot(n) < 0) {
            tris.add(Tri3(base, base + 2, base + 1));
          } else {
            tris.add(Tri3(base, base + 1, base + 2));
          }
        }
      }
    }

    return Mesh3D(verts, tris);
  }

  /// A **surface of revolution** from a 2-D profile.
  ///
  /// `profile` is a list of `(radius, height)` points from bottom to top. Sweeping
  /// it 360° is how you build vases, crown points, rocket bells, lantern bodies,
  /// gears — almost every "real" object shape. Normals are derived from the
  /// profile tangent so the result shades smoothly.
  static Mesh3D lathe(
    List<(double radius, double height)> profile,
    int segments, {
    bool closeBottom = true,
    bool closeTop = true,
  }) {
    if (profile.length < 2) return const Mesh3D(<Vert3>[], <Tri3>[]);
    final segs = segments.clamp(6, 96);
    final verts = <Vert3>[];
    final tris = <Tri3>[];

    // Per-profile-point normal in the (radial, height) plane.
    final normals = <(double radial, double height)>[];
    for (var i = 0; i < profile.length; i++) {
      final prev = profile[(i - 1).clamp(0, profile.length - 1)];
      final next = profile[(i + 1).clamp(0, profile.length - 1)];
      final dr = next.$1 - prev.$1;
      final dh = next.$2 - prev.$2;
      final len = math.sqrt(dr * dr + dh * dh);
      if (len < 1e-9) {
        normals.add((1.0, 0.0));
      } else {
        // Outward normal is perpendicular to the tangent, pointing away from axis.
        normals.add((dh / len, -dr / len));
      }
    }

    for (var si = 0; si <= segs; si++) {
      final a = 2 * math.pi * si / segs;
      final ca = math.cos(a), sa = math.sin(a);
      for (var pi = 0; pi < profile.length; pi++) {
        final (r, y) = profile[pi];
        final (nr, ny) = normals[pi];
        verts.add(Vert3(
          V3(ca * r, y, sa * r),
          V3(ca * nr, ny, sa * nr).normalized,
        ));
      }
    }

    final stride = profile.length;
    for (var si = 0; si < segs; si++) {
      for (var pi = 0; pi < profile.length - 1; pi++) {
        final a = si * stride + pi;
        final b = a + stride;
        tris.add(Tri3(a, b, a + 1));
        tris.add(Tri3(b, b + 1, a + 1));
      }
    }

    // Caps: a fan to a centre point, with a flat normal.
    if (closeBottom && profile.first.$1 > 1e-6) {
      final centre = verts.length;
      verts.add(Vert3(V3(0, profile.first.$2, 0), const V3(0, -1, 0)));
      final ring = verts.length;
      for (var si = 0; si <= segs; si++) {
        final a = 2 * math.pi * si / segs;
        verts.add(Vert3(
          V3(math.cos(a) * profile.first.$1, profile.first.$2, math.sin(a) * profile.first.$1),
          const V3(0, -1, 0),
        ));
      }
      for (var si = 0; si < segs; si++) {
        tris.add(Tri3(centre, ring + si + 1, ring + si));
      }
    }
    if (closeTop && profile.last.$1 > 1e-6) {
      final centre = verts.length;
      verts.add(Vert3(V3(0, profile.last.$2, 0), const V3(0, 1, 0)));
      final ring = verts.length;
      for (var si = 0; si <= segs; si++) {
        final a = 2 * math.pi * si / segs;
        verts.add(Vert3(
          V3(math.cos(a) * profile.last.$1, profile.last.$2, math.sin(a) * profile.last.$1),
          const V3(0, 1, 0),
        ));
      }
      for (var si = 0; si < segs; si++) {
        tris.add(Tri3(centre, ring + si, ring + si + 1));
      }
    }

    return Mesh3D(verts, tris);
  }

  /// A **tube swept along an arbitrary 3-D path** with a radius function.
  ///
  /// `radiusAt(u)` gets the normalised position along the path (0..1). This is
  /// how roots, vines, ribbons, cables and tails are built with tapering.
  static Mesh3D tubeAlong(
    List<V3> path,
    int tubeSegments,
    double Function(double u) radiusAt,
  ) {
    if (path.length < 2) return const Mesh3D(<Vert3>[], <Tri3>[]);
    final ts = tubeSegments.clamp(4, 24);
    final verts = <Vert3>[];
    final tris = <Tri3>[];

    V3 tangentAt(int i) {
      final a = path[(i - 1).clamp(0, path.length - 1)];
      final b = path[(i + 1).clamp(0, path.length - 1)];
      return (b - a).normalized;
    }

    for (var i = 0; i < path.length; i++) {
      final u = i / (path.length - 1);
      final t = tangentAt(i);
      final ref = t.y.abs() > 0.92 ? const V3(1, 0, 0) : const V3(0, 1, 0);
      final n1 = t.cross(ref).normalized;
      final n2 = t.cross(n1).normalized;
      final r = radiusAt(u);
      for (var j = 0; j <= ts; j++) {
        final a = 2 * math.pi * j / ts;
        final dir = n1 * math.cos(a) + n2 * math.sin(a);
        verts.add(Vert3(path[i] + dir * r, dir));
      }
    }
    final stride = ts + 1;
    for (var i = 0; i < path.length - 1; i++) {
      for (var j = 0; j < ts; j++) {
        final a = i * stride + j;
        final b = a + stride;
        tris.add(Tri3(a, b, a + 1));
        tris.add(Tri3(b, b + 1, a + 1));
      }
    }
    return Mesh3D(verts, tris);
  }

  /// A flat **disc** in the XZ plane with an optional hole — the workhorse for
  /// ring gaps, portals and lantern openings.
  static Mesh3D disc(
    double radius,
    int segments, {
    double innerRadius = 0.0,
    double thickness = 0.0,
  }) {
    final segs = segments.clamp(6, 96);
    if (thickness <= 1e-6) {
      // Single-sided annulus.
      final verts = <Vert3>[];
      final tris = <Tri3>[];
      final r0 = innerRadius, r1 = radius;
      for (var i = 0; i <= segs; i++) {
        final a = 2 * math.pi * i / segs;
        final ca = math.cos(a), sa = math.sin(a);
        verts.add(Vert3(V3(ca * r0, 0, sa * r0), const V3(0, 1, 0)));
        verts.add(Vert3(V3(ca * r1, 0, sa * r1), const V3(0, 1, 0)));
      }
      for (var i = 0; i < segs; i++) {
        final a = i * 2;
        tris.add(Tri3(a, a + 1, a + 2));
        tris.add(Tri3(a + 1, a + 3, a + 2));
      }
      return Mesh3D(verts, tris);
    }
    // Extruded ring: profile lathe from -t/2 to +t/2.
    final ht = thickness / 2;
    return lathe(<(double, double)>[
      (innerRadius, -ht),
      (radius, -ht),
      (radius, ht),
      (innerRadius, ht),
    ], segs, closeBottom: false, closeTop: false);
  }

  /// A **partial ring** (arc) — Saturn's rings have gaps, crowns have filigree
  /// bands, and a full torus cannot express either.
  static Mesh3D arcTorus(
    double ringR,
    double tubeR,
    double startAngle,
    double sweepAngle,
    int ringSeg,
    int tubeSeg,
  ) {
    final rs = ringSeg.clamp(4, 96);
    final ts = tubeSeg.clamp(4, 20);
    final verts = <Vert3>[];
    final tris = <Tri3>[];
    for (var i = 0; i <= rs; i++) {
      final u = startAngle + sweepAngle * i / rs;
      final cu = math.cos(u), su = math.sin(u);
      for (var j = 0; j <= ts; j++) {
        final v = 2 * math.pi * j / ts;
        final cv = math.cos(v), sv = math.sin(v);
        verts.add(Vert3(
          V3(cu * (ringR + tubeR * cv), tubeR * sv, su * (ringR + tubeR * cv)),
          V3(cu * cv, sv, su * cv),
        ));
      }
    }
    final stride = ts + 1;
    for (var i = 0; i < rs; i++) {
      for (var j = 0; j < ts; j++) {
        final a = i * stride + j;
        final b = a + stride;
        tris.add(Tri3(a, b, a + 1));
        tris.add(Tri3(b, b + 1, a + 1));
      }
    }
    return Mesh3D(verts, tris);
  }

  /// A **cog / gear**: a lathed body plus [teeth] radial blocks.
  ///
  /// Gears are perfect "detail" props — a handful of them reads as machinery.
  static Mesh3D gear(
    double radius,
    double thickness,
    int teeth, {
    double toothDepth = 0.18,
    double hubRadius = 0.30,
  }) {
    final n = teeth.clamp(6, 40);
    final verts = <Vert3>[];
    final tris = <Tri3>[];
    final ht = thickness / 2;
    final hr = radius * hubRadius;

    // Body: a lathed cylinder with a hub hole approximated by an inner profile.
    final body = lathe(<(double, double)>[
      (hr, -ht),
      (radius * 0.88, -ht),
      (radius * 0.88, ht),
      (hr, ht),
    ], 32, closeBottom: false, closeTop: false);
    final off = verts.length;
    for (final v in body.vertices) {
      verts.add(v);
    }
    for (final t in body.triangles) {
      tris.add(Tri3(t.a + off, t.b + off, t.c + off));
    }

    // Teeth: boxes around the rim.
    for (var i = 0; i < n; i++) {
      final a = 2 * math.pi * i / n;
      final ca = math.cos(a), sa = math.sin(a);
      final outer = radius * (1.0 + toothDepth);
      final inner = radius * 0.86;
      final halfW = (2 * math.pi / n) * radius * 0.26;
      final base = verts.length;
      final nrm = V3(ca, 0, sa);
      for (final y in <double>[-ht, ht]) {
        for (final (rr, off2) in <(double, double)>[(inner, -halfW), (outer, -halfW * 0.62), (outer, halfW * 0.62), (inner, halfW)]) {
          final p = V3(ca * rr - sa * off2, y, sa * rr + ca * off2);
          verts.add(Vert3(p, nrm));
        }
      }
      // 8 verts: 0-3 bottom, 4-7 top
      for (var j = 0; j < 3; j++) {
        tris.add(Tri3(base + j, base + j + 1, base + 4 + j));
        tris.add(Tri3(base + j + 1, base + 5 + j, base + 4 + j));
      }
      // outer face
      tris.add(Tri3(base + 5, base + 6, base + 1));
      tris.add(Tri3(base + 6, base + 2, base + 1));
    }

    return Mesh3D(verts, tris);
  }

  /// A **hollow shell**: a sphere rendered with two layers so it reads as glass
  /// (front faces + dimmed back faces). Returned as two meshes because the caller
  /// must render the inner one first.
  static (Mesh3D outer, Mesh3D inner) hollowShell(int latSeg, int lonSeg, double radius, {double wall = 0.06}) {
    final outer = sphere(latSeg, lonSeg, radius);
    final inner = sphere(latSeg, lonSeg, radius * (1.0 - wall));
    // Flip the inner mesh so its faces point inward.
    final flipped = <Tri3>[
      for (final t in inner.triangles) Tri3(t.a, t.c, t.b),
    ];
    final invVerts = <Vert3>[
      for (final v in inner.vertices) Vert3(v.position, v.normal.inverted),
    ];
    return (outer, Mesh3D(invVerts, flipped));
  }

  /// A tube swept along a (p,q) torus knot — the "impossible knot" shape.
  ///
  /// Normals are computed from the frame along the curve, so the tube shades as a
  /// smooth cylinder rather than a chain of flat quads.
  static Mesh3D torusKnot(int p, int q, double scale, int seg, int tubeSeg) {
    final n = seg.clamp(48, 240);
    final ts = tubeSeg.clamp(6, 20);
    final tubeR = scale * 0.24;

    V3 curve(double t) {
      final u = t * 2 * math.pi;
      final r = 2 + math.cos(u * p);
      return V3(r * math.cos(u * q), r * math.sin(u * q), math.sin(u * p)) * (scale * 0.5);
    }

    final verts = <Vert3>[];
    for (var i = 0; i <= n; i++) {
      final t = i / n;
      final p0 = curve(t);
      final p1 = curve((t + 0.001) % 1.0);
      final dir = (p1 - p0).normalized;
      // Parallel-transport-ish frame: any stable perpendicular basis works here
      // because the knot never twists 90° between samples.
      final ref = dir.y.abs() > 0.9 ? const V3(1, 0, 0) : const V3(0, 1, 0);
      final n1 = dir.cross(ref).normalized;
      final n2 = dir.cross(n1).normalized;
      for (var j = 0; j <= ts; j++) {
        final a = 2 * math.pi * j / ts;
        final offset = n1 * (math.cos(a) * tubeR) + n2 * (math.sin(a) * tubeR);
        verts.add(Vert3(p0 + offset, offset.normalized));
      }
    }
    final stride = ts + 1;
    final tris = <Tri3>[];
    for (var i = 0; i < n; i++) {
      for (var j = 0; j < ts; j++) {
        final a = i * stride + j;
        final b = a + stride;
        tris.add(Tri3(a, b, a + 1));
        tris.add(Tri3(b, b + 1, a + 1));
      }
    }
    return Mesh3D(verts, tris);
  }
}

/// Perspective camera looking at the origin.
class Camera3D {
  const Camera3D({
    this.eye = const V3(0, 0, 4.2),
    this.target = V3.zero,
    this.up = V3.up,
    this.fovY = 0.9,
    this.near = 0.1,
  });

  final V3 eye;
  final V3 target;
  final V3 up;
  final double fovY;
  final double near;

  V3 get forward => (target - eye).normalized;
  V3 get right => forward.cross(up).normalized;
  V3 get trueUp => right.cross(forward).normalized;

  V3 toView(V3 world) {
    final d = world - eye;
    return V3(d.dot(right), d.dot(trueUp), d.dot(forward));
  }

  /// Projected position, or null when behind the near plane.
  Offset? project(V3 world, Size viewport) {
    final v = toView(world);
    if (v.z <= near) return null;
    final focal = (viewport.height / 2) / math.tan(fovY / 2);
    final x = viewport.width / 2 + (v.x * focal) / v.z;
    final y = viewport.height / 2 - (v.y * focal) / v.z;
    if (!x.isFinite || !y.isFinite) return null;
    return Offset(x, y);
  }

  double depthOf(V3 world) => toView(world).z;
}

/// Places a camera so a sphere of [worldRadius] fills [fillFraction] of the
/// viewport's short side.
///
/// Hand-picking a camera distance is how the earlier version produced
/// screen-filling slabs: the projection is `screen = world * focal / z`, so the
/// correct `z` depends on the model radius, the viewport and the FOV. Deriving it
/// removes that whole class of bug.
Camera3D cameraFitting(
  Size size,
  double worldRadius, {
  double fillFraction = 0.34,
  double fovY = 0.85,
  double heightFactor = 0.28,
}) {
  final focal = (size.height / 2) / math.tan(fovY / 2);
  final shortSide = math.min(size.width, size.height);
  final targetPx = math.max(1.0, shortSide * fillFraction);
  final z = worldRadius * focal / targetPx;
  return Camera3D(eye: V3(0, worldRadius * heightFactor, z), fovY: fovY);
}

/// A punctual light.
class Light3D {
  const Light3D({
    this.direction = const V3(-0.45, -0.75, -0.55),
    this.color = const Color(0xFFFFF3D6),
    this.intensity = 1.0,
  });

  /// Direction **towards** the light from the surface.
  final V3 direction;
  final Color color;
  final double intensity;
}

/// Surface material parameters.
///
/// [pattern] is what lifts a surface out of "solid plastic": it is a procedural
/// albedo function evaluated per vertex, so a planet gets latitude cloud bands, a
/// crystal gets internal facet variation and a gold knot gets silk colour drift —
/// all without a texture asset.
class Material3D {
  const Material3D({
    required this.baseColor,
    this.specular = 0.55,
    this.shininess = 48.0,
    this.fresnel = 0.55,
    this.rimColor,
    this.envUp = const Color(0xFFBFE8FF),
    this.envDown = const Color(0xFF1A1420),
    this.envStrength = 0.35,
    this.emissive = 0.0,
    this.exposure = 1.0,
    this.pattern,
    this.iridescence = 0.0,
    this.filmThickness = 0.45,
    this.transmission = 0.0,
    this.transmissionColor = const Color(0xFFBFF4FF),
    this.subsurface = 0.0,
    this.anisotropy = 0.0,
    this.anisotropyDir = const V3(1, 0, 0),
    this.sheen = 0.0,
    this.sheenColor = const Color(0xFFFFFFFF),
    this.detailNoise = 0.0,
    this.detailScale = 6.0,
  });

  /// Diffuse albedo.
  final Color baseColor;

  /// Specular weight (0 = matte plastic, 1 = polished metal).
  final double specular;
  final double shininess;

  /// Rim-light strength. The strongest 3D cue: it separates the silhouette from
  /// the background at grazing angles.
  final double fresnel;
  final Color? rimColor;

  /// Cheap environment reflection: sample a vertical gradient by the normal.
  final Color envUp;
  final Color envDown;
  final double envStrength;

  /// Self-illumination (0 = none). Used for glowing cores.
  final double emissive;

  /// Thin-film interference strength (0 = none, 1 = full soap bubble).
  ///
  /// The hue shift comes from `filmThickness` and the view angle: as the normal
  /// turns away from the eye the effective path length changes, so the reflected
  /// colour sweeps through the spectrum. This is the single most convincing
  /// "glass/pearl/gem" cue available per-vertex.
  final double iridescence;

  /// Film thickness in the same arbitrary units as [shininess] (roughly 0.2–1.0).
  final double filmThickness;

  /// Light transmission (0 = opaque, 1 = clear glass). Opaque materials darken at
  /// the rim; transmissive ones brighten toward the centre and pick up the light
  /// from behind them ([transmissionColor]).
  final double transmission;

  /// The colour light takes on passing through the material (jade green, wine
  /// red, ice blue).
  final Color transmissionColor;

  /// Subsurface scattering (0 = none, 1 = wax/jade). Adds a warm glow on the term
  /// where light would have travelled through a thin part.
  final double subsurface;

  /// Anisotropy (0 = round highlight, 1 = stretched). Silk and brushed metal.
  final double anisotropy;

  /// Direction of the anisotropic highlight, in world space. Ignored at 0.
  final V3 anisotropyDir;

  /// Cloth sheen: a soft brightening at grazing angles, tinted by [sheenColor].
  final double sheen;
  final Color sheenColor;

  /// Fine procedural grain applied to the albedo (0 = smooth, 1 = rough). This is
  /// what keeps a large surface from reading as one flat colour, and it costs a
  /// couple of sines per vertex.
  final double detailNoise;

  /// Scale of [detailNoise] in world units.
  final double detailScale;

  /// Overall light multiplier applied before tone mapping.
  final double exposure;

  /// Procedural albedo modulation, evaluated per vertex in **model space**.
  ///
  /// Returning a colour multiplies the base albedo. Used for planet cloud bands,
  /// crystal facet variation and silk colour drift — the details that stop a
  /// smooth-shaded primitive from reading as a single painted solid.
  final Color Function(V3 position, V3 normal)? pattern;

  /// Convenience pattern: horizontal banding by latitude.
  ///
  /// `bands` stripes across the sphere, `wobble` distorts them so they look like
  /// weather rather than a beach ball.
  static Color Function(V3, V3) latitudeBands({
    required Color a,
    required Color b,
    int bands = 5,
    double wobble = 1.4,
    double noiseScale = 2.2,
  }) {
    return (V3 pos, V3 normal) {
      // Latitude in [-1, 1]; the normal's y is exactly sin(latitude).
      final lat = normal.y.clamp(-1.0, 1.0);
      final n = math.sin(lat * math.pi * bands) * 0.5 + 0.5;
      // Pseudo-noise from position so the bands ripple instead of being perfect.
      final ripples = math.sin(pos.x * noiseScale + pos.z * noiseScale * 0.7) *
          math.cos(pos.y * noiseScale * 0.9);
      final t = (n + ripples * (wobble * 0.10)).clamp(0.0, 1.0);
      return Color.lerp(a, b, t)!;
    };
  }
}

/// Renders [Mesh3D] with Gouraud shading, Fresnel rim light, Blinn-Phong
/// specular and a cheap environment reflection.
class Renderer3D {
  const Renderer3D({this.ambient = 0.26});

  final double ambient;

  /// Test-only switch that turns [render] into a no-op so a benchmark can
  /// separate geometry cost from everything else in a scene. It is read once
  /// per mesh (not per triangle), so the production cost is a single branch.
  static bool debugSkipRender = false;

  /// Paints [mesh] into [canvas]. Returns the number of triangles drawn.
  int render(
    Canvas canvas,
    Size size,
    Mesh3D mesh, {
    Camera3D camera = const Camera3D(),
    Light3D key = const Light3D(),
    Light3D? fill,
    required Material3D material,
    double opacity = 1.0,
    bool rimGlow = true,
    /// Flat-shade each triangle from its own face normal instead of Gouraud.
    ///
    /// Crystals and gems read better faceted: smooth shading turns an icosahedron
    /// into a soap bubble, while per-face normals give every facet a distinct
    /// plane the way a cut stone does.
    bool faceted = false,
  }) {
    if (debugSkipRender) return 0;
    if (size.isEmpty || size.width <= 1 || size.height <= 1) return 0;
    if (opacity <= 0.01 || mesh.triangles.isEmpty) return 0;

    final projected = <_Face>[];
    final camRight = camera.right;
    final camUp = camera.trueUp;
    final camFwd = camera.forward;

    for (final tri in mesh.triangles) {
      final vA = mesh.vertices[tri.a];
      final vB = mesh.vertices[tri.b];
      final vC = mesh.vertices[tri.c];

      final pA = camera.project(vA.position, size);
      final pB = camera.project(vB.position, size);
      final pC = camera.project(vC.position, size);
      if (pA == null || pB == null || pC == null) continue;

      // Back-face culling from the average VERTEX normal.
      //
      // Using the winding cross product was wrong for several generators: it is
      // only outward when every triangle is wound consistently, which the
      // parametric meshes do not guarantee. The averaged vertex normal points
      // outward for all of them, so this culls correctly regardless of winding.
      final centroid = (vA.position + vB.position + vC.position) * (1 / 3.0);
      final toEye = (camera.eye - centroid).normalized;
      final avgN = (vA.normal + vB.normal + vC.normal).normalized;
      if (avgN.dot(toEye) <= 0.0) continue;

      // Screen-space area: skip slivers.
      final area =
          ((pB.dx - pA.dx) * (pC.dy - pA.dy) - (pC.dx - pA.dx) * (pB.dy - pA.dy)).abs() * 0.5;
      if (area < 0.30) continue;

      // ---- shading ---------------------------------------------------------
      // Gouraud: evaluate the lighting at each corner and let the rasteriser
      // interpolate (smooth surfaces). Faceted: evaluate once with the face
      // normal and flat-fill the triangle (crystals).
      Color cA, cB, cC;
      if (faceted) {
        final faceN = (vB.position - vA.position).cross(vC.position - vA.position).normalized;
        // Keep the face normal pointing outward.
        final oriented = faceN.dot(toEye) < 0 ? faceN.inverted : faceN;
        final flat = _shadeNormal(oriented, centroid, camera, key, fill, material);
        cA = flat;
        cB = flat;
        cC = flat;
      } else {
        cA = _shadeVertex(vA, camera, camRight, camUp, camFwd, key, fill, material);
        cB = _shadeVertex(vB, camera, camRight, camUp, camFwd, key, fill, material);
        cC = _shadeVertex(vC, camera, camRight, camUp, camFwd, key, fill, material);
      }

      projected.add(_Face(pA, pB, pC, cA, cB, cC, camera.depthOf(centroid)));
    }

    if (projected.isEmpty) return 0;

    // Painter's algorithm: far faces first so nearer ones overwrite them.
    projected.sort((a, b) => b.depth.compareTo(a.depth));

    // ---- additive silhouette bleed so the object lights the room -----------
    //
    // The previous version built a Path through every triangle's first vertex,
    // which drew a scribble over the object instead of an outline. Instead we
    // take the convex hull of the projected vertices and blur *that*: it matches
    // the object's actual footprint, is O(n log n), and reads as light spilling
    // off the edges.
    if (rimGlow) {
      _drawSilhouetteGlow(
        canvas,
        size,
        projected,
        (material.rimColor ?? material.baseColor),
        0.22 * opacity,
      );
    }

    // One drawVertices call for the whole mesh — the rasteriser interpolates the
    // vertex colours across each triangle (Gouraud). This is both faster and much
    // smoother than one drawPath per face.
    final positions = Float32List(projected.length * 6);
    final colors = Int32List(projected.length * 3);
    var pi = 0;
    var ci = 0;
    for (final f in projected) {
      positions[pi++] = f.a.dx;
      positions[pi++] = f.a.dy;
      positions[pi++] = f.b.dx;
      positions[pi++] = f.b.dy;
      positions[pi++] = f.c.dx;
      positions[pi++] = f.c.dy;

      colors[ci++] = _argb(f.cA, opacity);
      colors[ci++] = _argb(f.cB, opacity);
      colors[ci++] = _argb(f.cC, opacity);
    }

    final vertices = ui.Vertices.raw(
      ui.VertexMode.triangles,
      positions,
      colors: colors,
    );
    canvas.drawVertices(
      vertices,
      BlendMode.srcOver,
      Paint()..isAntiAlias = true,
    );
    vertices.dispose();

    return projected.length;
  }

  /// Shades one vertex using an HDR pipeline:
  ///   ambient + Lambert diffuse (key + fill) + Blinn-Phong specular
  ///   + Fresnel rim + environment reflection, then Reinhard tone mapping.
  ///
  /// All terms are accumulated as **radiance**, not as colour lerps. Lerping
  /// towards white was the bug that made every gift render as a white blob: it
  /// has no notion of energy and clips immediately.
  Color _shadeVertex(
    Vert3 v,
    Camera3D camera,
    V3 camRight,
    V3 camUp,
    V3 camFwd,
    Light3D key,
    Light3D? fill,
    Material3D m,
  ) =>
      _shadeNormal(v.normal.normalized, v.position, camera, key, fill, m);

  /// `max(0, n·v)` — how much the surface faces the eye (1 = head on).
  ///
  /// Hoisted into a helper because six different effects need it and an inline
  /// `math.max` at every site is how sign errors creep in.
  double nDotVraw(V3 n, V3 viewDir) => math.max(0.0, n.dot(viewDir));

  /// Schlick's Fresnel term: `F0 + (1-F0)(1-n·v)^5`.
  ///
  /// F0 = 0.04 is the reflectance of a typical dielectric at normal incidence,
  /// which is why glass and water look almost invisible head-on and mirror-bright
  /// at grazing angles.
  double fresnelRawOf(V3 n, V3 viewDir) =>
      0.04 + 0.96 * math.pow(1.0 - nDotVraw(n, viewDir), 5.0).toDouble();

  /// The single shading implementation, parameterised by the surface normal and
  /// the world-space position (needed for the pattern and for the view vector).
  ///
  /// Both Gouraud (per-vertex normal) and faceted (per-face normal) go through
  /// here, so the material response is identical either way.
  Color _shadeNormal(
    V3 n,
    V3 position,
    Camera3D camera,
    Light3D key,
    Light3D? fill,
    Material3D m,
  ) {
    final viewDir = (camera.eye - position).normalized;

    // ---- albedo (with optional procedural pattern + fine grain) ----------
    var albedo = m.baseColor;
    final pattern = m.pattern;
    if (pattern != null) {
      final p = pattern(position, n);
      // Multiply channel-wise in doubles; Color's positional ctor takes ints.
      albedo = Color.fromARGB(
        (albedo.a * 255).round(),
        ((albedo.r * p.r).clamp(0.0, 1.0) * 255).round(),
        ((albedo.g * p.g).clamp(0.0, 1.0) * 255).round(),
        ((albedo.b * p.b).clamp(0.0, 1.0) * 255).round(),
      );
    }
    // Fine procedural grain. Two incommensurate sines in world space give a
    // non-repeating speckle that survives Gouraud interpolation, which is what
    // stops a large smooth surface from reading as one flat colour at close
    // range. Cheap: four sines per vertex.
    if (m.detailNoise > 0.001) {
      final k = m.detailScale;
      final g1 = math.sin(position.x * k + position.y * k * 0.73) *
          math.cos(position.z * k * 0.91 - position.y * k * 0.37);
      final g2 = math.sin(position.z * k * 1.71 + position.x * k * 1.13) *
          math.cos(position.y * k * 1.49);
      final grain = 1.0 + (g1 * 0.6 + g2 * 0.4) * m.detailNoise;
      albedo = Color.fromARGB(
        (albedo.a * 255).round(),
        ((albedo.r * grain).clamp(0.0, 1.0) * 255).round(),
        ((albedo.g * grain).clamp(0.0, 1.0) * 255).round(),
        ((albedo.b * grain).clamp(0.0, 1.0) * 255).round(),
      );
    }

    // ---- irradiance accumulation (HDR, can exceed 1.0) -------------------
    final keyDir = key.direction.normalized;
    final keyLambert = math.max(0.0, n.dot(keyDir));
    final keyE = keyLambert * key.intensity;

    var fillE = 0.0;
    var fillR = 0.0, fillG = 0.0, fillB = 0.0;
    if (fill != null) {
      final fillDir = fill.direction.normalized;
      fillE = math.max(0.0, n.dot(fillDir)) * fill.intensity;
      fillR = fill.color.r * fillE;
      fillG = fill.color.g * fillE;
      fillB = fill.color.b * fillE;
    }

    // Diffuse: albedo × (ambient + key + fill).
    final amb = ambient;
    var r = albedo.r * (amb + key.color.r * keyE) + albedo.r * fillR;
    var g = albedo.g * (amb + key.color.g * keyE) + albedo.g * fillG;
    var b = albedo.b * (amb + key.color.b * keyE) + albedo.b * fillB;

    // ---- subsurface scattering ------------------------------------------
    //
    // Light entering a thin translucent material scatters under the surface and
    // exits displaced, so the terminator glows instead of going dark. Approximated
    // by adding the light colour on the *back* of the surface (n·l < 0) weighted by
    // how thin that part looks (facing away from the eye sees a thin edge).
    if (m.subsurface > 0.001) {
      final backLight = math.max(0.0, -n.dot(keyDir));
      final thin = (1.0 - nDotVraw(n, viewDir)).clamp(0.0, 1.0);
      final ss = backLight * thin * m.subsurface;
      r += albedo.r * key.color.r * ss * 0.85 + key.color.r * ss * 0.25;
      g += albedo.g * key.color.g * ss * 0.85 + key.color.g * ss * 0.25;
      b += albedo.b * key.color.b * ss * 0.85 + key.color.b * ss * 0.25;
    }

    // ---- environment reflection (cheap gradient by normal) --------------
    final envT = (n.y * 0.5 + 0.5).clamp(0.0, 1.0);
    final envCol = Color.lerp(m.envDown, m.envUp, envT)!;
    // Fresnel gates the reflection: grazing angles reflect more, as in reality.
    final nDotV = math.max(0.0, n.dot(viewDir));
    final fresnelRaw = math.pow(1.0 - nDotV, 5.0).toDouble();
    final fresnelTerm = 0.04 + 0.96 * fresnelRaw; // Schlick
    final envK = m.envStrength * fresnelTerm;
    r += envCol.r * envK;
    g += envCol.g * envK;
    b += envCol.b * envK;

    // ---- Blinn-Phong specular (optionally anisotropic) -------------------
    final halfV = (keyDir + viewDir).normalized;
    final nDotH = math.max(0.0, n.dot(halfV));
    if (nDotH > 0.0) {
      var specTerm = math.pow(nDotH, m.shininess).toDouble() * m.specular;
      // Anisotropy: stretch the highlight along one tangent. Silk and brushed
      // metal have a highlight that is a *line*, not a dot, and that is the only
      // cue that separates cloth from plastic.
      if (m.anisotropy > 0.001) {
        final ad = (m.anisotropyDir - n * (m.anisotropyDir.dot(n))).normalized;
        final tangentH = (halfV - n * (halfV.dot(n)));
        final tl = tangentH.length;
        if (tl > 1e-5) {
          final tDotH = math.max(0.0, ad.dot(tangentH * (1 / tl)));
          // Sharpen along the tangent, keep the base term along the normal.
          final stretch = math.pow(tDotH, m.shininess * 0.35).toDouble();
          specTerm *= 1.0 + (stretch - 0.5) * m.anisotropy * 1.6;
        }
      }
      // Normalise so a large shininess does not blow the whole surface out.
      // sqrt() of the old factor keeps a sharp glint without a 3x overexposure.
      final norm = math.sqrt((m.shininess + 8.0) / 88.0);
      final spec = (specTerm * norm * key.intensity).clamp(0.0, 1.5);
      r += key.color.r * spec;
      g += key.color.g * spec;
      b += key.color.b * spec;
    }

    // ---- thin-film iridescence ------------------------------------------
    //
    // Interference between the light reflected off the top of a thin film and the
    // light reflected off its bottom. The *path difference* scales with the angle
    // of incidence, which is why soap bubbles and beetle shells sweep through the
    // spectrum as they turn. Approximated by driving a hue from (thickness,
    // n·v) and adding it on the Fresnel-weighted reflection.
    if (m.iridescence > 0.001) {
      final thickness = m.filmThickness;
      // Effective optical path grows as the surface turns away from the eye.
      final phase = (thickness * 6.0) + (1.0 - nDotVraw(n, viewDir)) * thickness * 9.0;
      // Three offset cosines approximate the R/G/B interference peaks.
      double band(double shift) => 0.5 + 0.5 * math.cos(phase + shift);
      final irR = band(0.0);
      final irG = band(2.094); // 2π/3
      final irB = band(4.189); // 4π/3
      final k = m.iridescence * (0.20 + 0.80 * fresnelRawOf(n, viewDir)) * 0.9;
      r += irR * k;
      g += irG * k;
      b += irB * k;
    }

    // ---- cloth sheen ------------------------------------------------------
    //
    // Velvet and satin return a soft, broad reflection at grazing angles that is
    // brighter than the true specular lobe. Adding it is what makes fabric feel
    // soft rather than lacquered.
    if (m.sheen > 0.001) {
      final sheenK = math.pow(1.0 - nDotVraw(n, viewDir), 2.2).toDouble() * m.sheen;
      r += m.sheenColor.r * sheenK;
      g += m.sheenColor.g * sheenK;
      b += m.sheenColor.b * sheenK;
    }

    // ---- transmission -----------------------------------------------------
    //
    // A clear material passes light through instead of reflecting it back, so its
    // diffuse response is suppressed and it takes on the colour of the transmitted
    // light. Applied after the reflection terms so glass keeps its bright rim and
    // specular while losing its body colour.
    if (m.transmission > 0.001) {
      final k = m.transmission.clamp(0.0, 1.0);
      // Suppress the opaque body...
      r *= (1.0 - k * 0.65);
      g *= (1.0 - k * 0.65);
      b *= (1.0 - k * 0.65);
      // ...and add transmitted light, strongest where the surface faces the eye
      // (thinnest path) and tinted by the material.
      final through = k * (0.35 + 0.65 * nDotVraw(n, viewDir)) * (amb + keyE * 0.85);
      r += m.transmissionColor.r * through;
      g += m.transmissionColor.g * through;
      b += m.transmissionColor.b * through;
    }

    // ---- Fresnel rim light ----------------------------------------------
    final rimK = fresnelTerm * m.fresnel;
    if (rimK > 0.001) {
      final rim = m.rimColor ?? const Color(0xFFFFFFFF);
      r += rim.r * rimK * 0.30;
      g += rim.g * rimK * 0.30;
      b += rim.b * rimK * 0.30;
    }

    // ---- emissive --------------------------------------------------------
    if (m.emissive > 0) {
      r += albedo.r * m.emissive;
      g += albedo.g * m.emissive;
      b += albedo.b * m.emissive;
    }

    // ---- exposure --------------------------------------------------------
    r *= m.exposure;
    g *= m.exposure;
    b *= m.exposure;

    r = math.max(0.0, r);
    g = math.max(0.0, g);
    b = math.max(0.0, b);

    // ---- luminance-preserving tone map ----------------------------------
    // Tone-mapping each channel independently shifts the hue toward grey (a
    // bright red channel is compressed harder than a dark blue one). Scaling all
    // three by the tone-mapped luminance keeps the material's colour intact —
    // this is what makes gold stay gold instead of turning cream.
    const lr = 0.2126, lg = 0.7152, lb = 0.0722;
    final lum = lr * r + lg * g + lb * b;
    if (lum > 1e-5) {
      final mapped = lum / (1.0 + lum); // Reinhard on luminance
      final k = mapped / lum;
      r *= k;
      g *= k;
      b *= k;
    }

    // A touch of saturation recovery: the tone map squeezes highlights toward
    // white, which reads as plastic. Push chroma back around the luminance.
    final finalLum = lr * r + lg * g + lb * b;
    const chroma = 1.12;
    r = finalLum + (r - finalLum) * chroma;
    g = finalLum + (g - finalLum) * chroma;
    b = finalLum + (b - finalLum) * chroma;

    return Color.fromARGB(
      255,
      (r.clamp(0.0, 1.0) * 255).round(),
      (g.clamp(0.0, 1.0) * 255).round(),
      (b.clamp(0.0, 1.0) * 255).round(),
    );
  }

  /// Draws a blurred convex hull of the projected geometry as an additive glow.
  void _drawSilhouetteGlow(
    Canvas canvas,
    Size size,
    List<_Face> faces,
    Color color,
    double alpha,
  ) {
    if (faces.isEmpty || alpha <= 0.01) return;

    // Collect the distinct projected points (the three corners of each face).
    final points = <Offset>[];
    for (final f in faces) {
      points
        ..add(f.a)
        ..add(f.b)
        ..add(f.c);
    }
    if (points.length < 3) return;

    // Andrew's monotone chain convex hull.
    points.sort((p, q) => p.dx == q.dx ? p.dy.compareTo(q.dy) : p.dx.compareTo(q.dx));
    double cross(Offset o, Offset a, Offset b) =>
        (a.dx - o.dx) * (b.dy - o.dy) - (a.dy - o.dy) * (b.dx - o.dx);

    final lower = <Offset>[];
    for (final pt in points) {
      while (lower.length >= 2 && cross(lower[lower.length - 2], lower.last, pt) <= 0) {
        lower.removeLast();
      }
      lower.add(pt);
    }
    final upper = <Offset>[];
    for (final pt in points.reversed) {
      while (upper.length >= 2 && cross(upper[upper.length - 2], upper.last, pt) <= 0) {
        upper.removeLast();
      }
      upper.add(pt);
    }
    final hull = <Offset>[...lower.take(lower.length - 1), ...upper.take(upper.length - 1)];
    if (hull.length < 3) return;

    final path = Path()..moveTo(hull.first.dx, hull.first.dy);
    for (var i = 1; i < hull.length; i++) {
      path.lineTo(hull[i].dx, hull[i].dy);
    }
    path.close();

    canvas.drawPath(
      path,
      Paint()
        ..color = color.withValues(alpha: alpha)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, math.max(4.0, size.width * 0.020))
        ..blendMode = BlendMode.plus,
    );
  }

  int _argb(Color c, double opacity) {
    final alpha = ((c.a * opacity).clamp(0.0, 1.0) * 255).round();
    final r = (c.r * 255).round();
    final g = (c.g * 255).round();
    final b = (c.b * 255).round();
    return (alpha << 24) | (r << 16) | (g << 8) | b;
  }
}

class _Face {
  _Face(this.a, this.b, this.c, this.cA, this.cB, this.cC, this.depth);

  final Offset a;
  final Offset b;
  final Offset c;
  final Color cA;
  final Color cB;
  final Color cC;
  final double depth;
}

/// Soft radial glow behind a 3D object.
void drawGlowBehind(Canvas canvas, Offset center, double radius, Color color, double alpha) {
  if (alpha <= 0.01 || radius <= 0) return;
  canvas.drawCircle(
    center,
    radius,
    Paint()
      ..shader = ui.Gradient.radial(
        center,
        radius,
        [
          color.withValues(alpha: alpha),
          color.withValues(alpha: alpha * 0.30),
          color.withValues(alpha: 0),
        ],
        const [0.0, 0.45, 1.0],
      )
      ..blendMode = BlendMode.plus,
  );
}
