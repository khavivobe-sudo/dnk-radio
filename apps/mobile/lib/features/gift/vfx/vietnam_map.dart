/// Silhouette of Việt Nam (the "S" shape) as lantern anchor points, smooth
/// coastline curves, North-to-South spine, and Hoàng Sa / Trường Sa clusters
/// for the 1,000-xu VIP gift finale.
///
/// Points are (longitude, latitude) pairs walking clockwise from the north-west
/// border, down the east coast to Cà Mau, and back up the west border.
library;

import 'dart:ui' show Offset, Path;

class VietnamMap {
  const VietnamMap._();

  /// (lon, lat) outline, clockwise from the north-west.
  static const List<(double, double)> outlineLonLat = <(double, double)>[
    (102.15, 22.40), (103.00, 22.55), (104.00, 22.80), (105.00, 23.30), (105.80, 23.05),
    (106.70, 22.90), (107.50, 22.40), (108.00, 21.55), (107.05, 20.95), (106.70, 20.25),
    (106.05, 19.80), (105.70, 19.00), (105.80, 18.30), (106.40, 17.70), (107.20, 16.60),
    (108.00, 16.10), (108.80, 15.30), (109.20, 13.90), (109.30, 12.80), (109.20, 11.90),
    (108.90, 11.20), (107.90, 10.70), (107.10, 10.40), (106.80, 10.00), (106.50, 9.50),
    (106.00, 9.10), (105.40, 8.80), (104.80, 8.60), (104.80, 9.30), (105.10, 9.90),
    (105.00, 10.50), (105.80, 10.90), (106.30, 11.60), (106.60, 12.00), (107.40, 12.40),
    (107.60, 13.50), (107.50, 14.50), (107.10, 15.40), (106.70, 16.20), (106.00, 16.90),
    (105.20, 17.80), (104.60, 18.50), (104.00, 19.40), (104.00, 20.30), (103.20, 20.80),
    (102.50, 21.60),
  ];

  /// Hà Nội, Đà Nẵng, and TP. Hồ Chí Minh as radiant beacon anchors (lon, lat).
  static const List<(double, double)> cities = <(double, double)>[
    (105.85, 21.03), // Hà Nội
    (108.20, 16.05), // Đà Nẵng
    (106.70, 10.78), // TP. Hồ Chí Minh
  ];

  /// North-to-South S-curve spine linking Hà Nội -> Đà Nẵng -> TP. Hồ Chí Minh.
  static const List<(double, double)> spineLonLat = <(double, double)>[
    (105.85, 21.03), // Hà Nội
    (105.78, 19.80), // Thanh Hóa
    (105.68, 18.67), // Vinh
    (106.55, 17.48), // Quảng Bình
    (107.59, 16.46), // Huế
    (108.20, 16.05), // Đà Nẵng
    (108.82, 14.95), // Quảng Ngãi
    (109.02, 13.78), // Quy Nhơn
    (108.95, 12.45), // Nha Trang
    (108.00, 11.40), // Đà Lạt / Phan Thiết
    (106.70, 10.78), // TP. Hồ Chí Minh
  ];

  static const double _minLon = 102.0, _maxLon = 109.5, _minLat = 8.5, _maxLat = 23.5;

  /// Aspect ratio (width / height) of the map box, ~0.5: the S is tall and narrow.
  static const double aspect = (_maxLon - _minLon) / (_maxLat - _minLat);

  /// Normalised 0..1 point, y pointing DOWN (north at 0).
  static Offset norm(double lon, double lat) =>
      Offset((lon - _minLon) / (_maxLon - _minLon), 1 - (lat - _minLat) / (_maxLat - _minLat));

  static List<Offset> outline() => [for (final p in outlineLonLat) norm(p.$1, p.$2)];

  static List<Offset> cityPoints() => [for (final p in cities) norm(p.$1, p.$2)];

  static List<Offset> spinePoints() => [for (final p in spineLonLat) norm(p.$1, p.$2)];

  /// Smooth closed quadratic-midpoint spline path in unit map coordinates (0..1).
  static Path smoothOutlinePath() {
    final pts = outline();
    final n = pts.length;
    final p = Path();
    final firstMid = Offset.lerp(pts[n - 1], pts[0], 0.5)!;
    p.moveTo(firstMid.dx, firstMid.dy);
    for (var i = 0; i < n; i++) {
      final curr = pts[i];
      final next = pts[(i + 1) % n];
      final mid = Offset.lerp(curr, next, 0.5)!;
      p.quadraticBezierTo(curr.dx, curr.dy, mid.dx, mid.dy);
    }
    return p..close();
  }

  /// Smooth open quadratic spline along the Hà Nội -> Đà Nẵng -> TP.HCM spine.
  static Path spinePath() {
    final pts = spinePoints();
    final p = Path()..moveTo(pts.first.dx, pts.first.dy);
    for (var i = 1; i < pts.length - 1; i++) {
      final mid = Offset.lerp(pts[i], pts[i + 1], 0.5)!;
      p.quadraticBezierTo(pts[i].dx, pts[i].dy, mid.dx, mid.dy);
    }
    p.lineTo(pts.last.dx, pts.last.dy);
    return p;
  }

  /// Hoàng Sa and Trường Sa centres in normalised map coordinates.
  static const Offset hoangSaCenter = Offset(1.225, 0.485);
  static const Offset truongSaCenter = Offset(1.288, 0.812);

  /// Hoàng Sa and Trường Sa archipelagos as warm lantern clusters east of the
  /// coast (x > 1 in map space, comfortably inside the safe canvas).
  static List<Offset> islandClusters() => const <Offset>[
        // Hoàng Sa
        Offset(1.215, 0.468),
        Offset(1.252, 0.484),
        Offset(1.198, 0.498),
        Offset(1.236, 0.506),
        // Trường Sa
        Offset(1.275, 0.788),
        Offset(1.318, 0.796),
        Offset(1.255, 0.818),
        Offset(1.298, 0.828),
        Offset(1.330, 0.838),
      ];

  static bool _pointInPoly(Offset pt, List<Offset> poly) {
    var inside = false;
    for (var i = 0, j = poly.length - 1; i < poly.length; j = i++) {
      final xi = poly[i].dx, yi = poly[i].dy;
      final xj = poly[j].dx, yj = poly[j].dy;
      final hit = ((yi > pt.dy) != (yj > pt.dy)) &&
          (pt.dx < (xj - xi) * (pt.dy - yi) / (yj - yi) + xi);
      if (hit) inside = !inside;
    }
    return inside;
  }

  static double _detHash(int n) {
    var x = (n * 374761393 + 668265263) & 0x7fffffff;
    x = ((x ^ (x >> 13)) * 1274126177) & 0x7fffffff;
    x = x ^ (x >> 16);
    return (x & 0xffff) / 65535.0;
  }

  /// [count] points evenly spaced along the outline (arc-length) plus organic
  /// staggered interior points so hundreds of lanterns read effortlessly as a
  /// radiant, continuous S-shaped body with zero mechanical grid rows.
  static List<Offset> sample({int count = 176, int fillRows = 42}) {
    final poly = outline();
    final pts = <Offset>[];
    // Perimeter arc-length resampling.
    final seg = <double>[];
    var total = 0.0;
    for (var i = 0; i < poly.length; i++) {
      final a = poly[i], b = poly[(i + 1) % poly.length];
      final d = (b - a).distance;
      seg.add(d);
      total += d;
    }
    final step = total / count;
    var carry = 0.0;
    for (var i = 0; i < poly.length; i++) {
      final a = poly[i], b = poly[(i + 1) % poly.length];
      final d = seg[i];
      var t = carry;
      while (t < d) {
        pts.add(Offset.lerp(a, b, t / d)!);
        t += step;
      }
      carry = t - d;
    }
    // Staggered organic interior fill (honeycomb + subtle deterministic jitter).
    var seed = 101;
    for (var r = 1; r < fillRows; r++) {
      final y = r / fillRows;
      final xs = <double>[];
      for (var i = 0; i < poly.length; i++) {
        final a = poly[i], b = poly[(i + 1) % poly.length];
        if ((a.dy <= y && b.dy > y) || (b.dy <= y && a.dy > y)) {
          xs.add(a.dx + (y - a.dy) / (b.dy - a.dy) * (b.dx - a.dx));
        }
      }
      xs.sort();
      final rowShift = r.isEven ? 0.5 : 0.0;
      for (var k = 0; k + 1 < xs.length; k += 2) {
        final w = xs[k + 1] - xs[k];
        const spacing = 0.044;
        final n = (w / spacing).floor();
        if (n <= 1) {
          if (w > 0.028) {
            final cand = Offset(
              (xs[k] + xs[k + 1]) * 0.5 + (_detHash(seed++) - 0.5) * 0.008,
              y + (_detHash(seed++) - 0.5) * 0.008,
            );
            if (_pointInPoly(cand, poly)) pts.add(cand);
          }
          continue;
        }
        for (var j = 1; j < n; j++) {
          final frac = ((j + rowShift * 0.45) / n).clamp(0.08, 0.92);
          final cand = Offset(
            xs[k] + w * frac + (_detHash(seed++) - 0.5) * 0.012,
            y + (_detHash(seed++) - 0.5) * 0.011,
          );
          if (_pointInPoly(cand, poly)) {
            pts.add(cand);
          } else {
            pts.add(Offset(xs[k] + w * j / n, y));
          }
        }
      }
    }
    return pts;
  }
}
