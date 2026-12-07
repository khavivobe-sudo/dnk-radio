/// Silhouette of Việt Nam (the iconic "S" shape) as lantern anchor points,
/// Catmull-Rom smooth coastline curves, Đảo Phú Quốc, North-to-South silk
/// spine, and Hoàng Sa / Trường Sa clusters for the 1,000-xu VIP gift finale.
///
/// Points are (longitude, latitude) pairs walking clockwise from A Pa Chải
/// (north-west) across Lũng Cú and Móng Cái, down the East Sea coast past
/// Vịnh Hạ Long, Huế, Đà Nẵng, Quy Nhơn, Mũi Điện, Nha Trang, Vũng Tàu to
/// Mũi Cà Mau, then up via Hà Tiên, Tây Nguyên, Trường Sơn, and Điện Biên.
library;

import 'dart:ui' show Offset, Path;

class VietnamMap {
  const VietnamMap._();

  /// Refined geographically faithful & sculptural (lon, lat) S-shape outline,
  /// clockwise from A Pa Chải (NW). Tuned for an iconic, graceful, smooth
  /// calligraphic S-curve with proud Hà Giang crown, sweeping Vịnh Bắc Bộ,
  /// slender Central waist, lush Eastern belly, and rounded Mekong Delta -> Cà Mau.
  static const List<(double, double)> outlineLonLat = <(double, double)>[
    // Northern Fan: A Pa Chải -> Lào Cai -> Hà Giang (Lũng Cú) -> Cao Bằng -> Móng Cái
    (102.25, 22.35),
    (103.05, 22.62),
    (103.92, 22.78),
    (104.68, 22.98),
    (105.28, 23.38), // Lũng Cú, Hà Giang (northernmost crown)
    (105.92, 23.02),
    (106.64, 22.84), // Cao Bằng
    (107.22, 22.24), // Lạng Sơn
    (107.72, 21.84),
    (108.06, 21.48), // Móng Cái
    // Gulf of Tonkin (Vịnh Hạ Long -> Hải Phòng -> Thanh Hóa -> Vinh)
    (107.36, 20.98), // Vịnh Hạ Long
    (106.78, 20.62), // Hải Phòng
    (106.48, 20.12), // Nam Định
    (105.90, 19.68), // Thanh Hóa
    (105.68, 18.88), // Nghệ An (Vinh)
    // Central Coast curving SE (Hà Tĩnh -> Quảng Bình -> Huế -> Đà Nẵng)
    (106.12, 18.18), // Hà Tĩnh
    (106.66, 17.48), // Quảng Bình
    (107.20, 16.88), // Quảng Trị
    (107.78, 16.38), // Thừa Thiên Huế
    (108.32, 16.06), // Đà Nẵng (Sơn Trà)
    // Eastern S-Belly (Quảng Nam -> Quy Nhơn -> Mũi Điện -> Nha Trang -> Phan Thiết)
    (108.88, 15.16), // Quảng Ngãi
    (109.26, 14.05), // Quy Nhơn
    (109.46, 12.88), // Mũi Điện, Phú Yên (easternmost cape)
    (109.26, 12.02), // Nha Trang / Cam Ranh
    (109.00, 11.38), // Phan Rang
    (108.22, 10.88), // Phan Thiết / Mũi Né
    (107.32, 10.42), // Vũng Tàu
    // Mekong Delta & Mũi Cà Mau (graceful rounded sweep down to the southern cape)
    (106.82, 10.14), // Cần Giờ
    (106.56, 9.72), // Bến Tre / Trà Vinh
    (106.12, 9.32), // Sóc Trăng
    (105.62, 9.02), // Bạc Liêu
    (105.14, 8.74), // Cà Mau East
    (104.76, 8.60), // Mũi Cà Mau (southernmost cape)
    // Gulf of Thailand West Coast (smooth gentle curve via U Minh -> Rạch Giá -> Hà Tiên)
    (104.78, 9.18),
    (104.96, 9.74), // Rạch Giá Bay (soft shallow cove, zero harsh fishtail!)
    (104.78, 10.22), // Hà Tiên gentle shoulder
    // Western Border (An Giang -> Tây Ninh -> Tây Nguyên -> Trường Sơn -> Sơn La -> Điện Biên)
    (105.28, 10.72), // An Giang / Đồng Tháp
    (105.84, 11.02),
    (106.06, 11.54), // Tây Ninh
    (106.66, 12.08), // Bình Phước
    (107.46, 12.50), // Đắk Nông
    (107.66, 13.42), // Đắk Lắk
    (107.56, 14.45), // Gia Lai
    (107.48, 15.20), // Kon Tum
    (107.22, 15.74), // Quảng Nam West
    (106.62, 16.44), // Quảng Trị West
    (105.86, 17.34), // Quảng Bình slender waist
    (105.16, 18.22), // Hà Tĩnh West
    (104.58, 19.08), // Nghệ An West (smooth flowing curve into North)
    (104.38, 19.95), // Thanh Hóa / Hòa Bình
    (103.68, 20.72), // Sơn La
    (102.86, 21.24), // Điện Biên
    (102.42, 21.82),
  ];

  /// Đảo Phú Quốc (graceful teardrop island off Hà Tiên in the Gulf of Thailand).
  static const List<(double, double)> phuQuocLonLat = <(double, double)>[
    (104.06, 10.36),
    (104.22, 10.30),
    (104.24, 10.08),
    (104.16, 9.90),
    (104.06, 10.02),
    (104.02, 10.22),
  ];

  /// Hà Nội, Đà Nẵng, and TP. Hồ Chí Minh as radiant beacon anchors (lon, lat).
  static const List<(double, double)> cities = <(double, double)>[
    (105.85, 21.03), // Hà Nội
    (108.22, 16.06), // Đà Nẵng
    (106.70, 10.78), // TP. Hồ Chí Minh
  ];

  /// North-to-South S-curve golden silk vein linking Hà Nội -> Huế -> Đà Nẵng -> Nha Trang -> TP.HCM.
  static const List<(double, double)> spineLonLat = <(double, double)>[
    (105.85, 21.03), // Hà Nội
    (105.78, 19.82), // Thanh Hóa
    (105.64, 18.70), // Vinh
    (106.42, 17.52), // Quảng Bình
    (107.56, 16.46), // Huế
    (108.22, 16.06), // Đà Nẵng
    (108.80, 14.95), // Quảng Ngãi
    (109.04, 13.78), // Quy Nhơn
    (109.06, 12.48), // Nha Trang
    (108.16, 11.38), // Đà Lạt / Phan Thiết
    (106.70, 10.78), // TP. Hồ Chí Minh
  ];

  static const double _minLon = 102.0, _maxLon = 109.6, _minLat = 8.45, _maxLat = 23.55;

  /// Aspect ratio (width / height) of the map box (~0.503): the S is tall and proud.
  static const double aspect = (_maxLon - _minLon) / (_maxLat - _minLat);

  /// Normalised 0..1 point, y pointing DOWN (north at 0).
  static Offset norm(double lon, double lat) =>
      Offset((lon - _minLon) / (_maxLon - _minLon), 1 - (lat - _minLat) / (_maxLat - _minLat));

  static List<Offset> outline() => [for (final p in outlineLonLat) norm(p.$1, p.$2)];

  static List<Offset> phuQuocOutline() => [for (final p in phuQuocLonLat) norm(p.$1, p.$2)];

  static List<Offset> cityPoints() => [for (final p in cities) norm(p.$1, p.$2)];

  static List<Offset> spinePoints() => [for (final p in spineLonLat) norm(p.$1, p.$2)];

  /// Smooth closed interpolating Catmull-Rom -> Cubic Bézier path so every
  /// landmark cape (Lũng Cú, Móng Cái, Mũi Điện, Cà Mau, Hà Tiên, A Pa Chải)
  /// is preserved with buttery C1 organic curvature.
  static Path _catmullRomClosed(List<Offset> pts, {double tension = 0.165}) {
    final n = pts.length;
    final p = Path()..moveTo(pts[0].dx, pts[0].dy);
    for (var i = 0; i < n; i++) {
      final p0 = pts[(i - 1 + n) % n];
      final p1 = pts[i];
      final p2 = pts[(i + 1) % n];
      final p3 = pts[(i + 2) % n];
      final cp1 = p1 + (p2 - p0) * tension;
      final cp2 = p2 - (p3 - p1) * tension;
      p.cubicTo(cp1.dx, cp1.dy, cp2.dx, cp2.dy, p2.dx, p2.dy);
    }
    return p..close();
  }

  /// Smooth closed coastline path in unit map coordinates (0..1).
  static Path smoothOutlinePath() => _catmullRomClosed(outline());

  /// Smooth closed path for Đảo Phú Quốc in unit map coordinates.
  static Path phuQuocPath() => _catmullRomClosed(phuQuocOutline(), tension: 0.18);

  /// Smooth open Catmull-Rom cubic spline along the North-to-South golden silk vein.
  static Path spinePath() {
    final pts = spinePoints();
    final n = pts.length;
    final p = Path()..moveTo(pts.first.dx, pts.first.dy);
    const tension = 0.18;
    for (var i = 0; i < n - 1; i++) {
      final p0 = i == 0 ? pts[0] : pts[i - 1];
      final p1 = pts[i];
      final p2 = pts[i + 1];
      final p3 = i + 2 >= n ? pts[n - 1] : pts[i + 2];
      final cp1 = p1 + (p2 - p0) * tension;
      final cp2 = p2 - (p3 - p1) * tension;
      p.cubicTo(cp1.dx, cp1.dy, cp2.dx, cp2.dy, p2.dx, p2.dy);
    }
    return p;
  }

  /// Hoàng Sa and Trường Sa centres in normalised map coordinates.
  static const Offset hoangSaCenter = Offset(1.225, 0.480);
  static const Offset truongSaCenter = Offset(1.275, 0.805);

  /// Hoàng Sa and Trường Sa archipelagos as warm lantern clusters east of the
  /// coast (x > 1 in map space, comfortably inside the safe canvas).
  static List<Offset> islandClusters() => const <Offset>[
        // Hoàng Sa (5 luminous islands)
        Offset(1.210, 0.460),
        Offset(1.250, 0.474),
        Offset(1.192, 0.488),
        Offset(1.232, 0.494),
        Offset(1.262, 0.498),
        // Trường Sa (6 luminous islands)
        Offset(1.262, 0.778),
        Offset(1.304, 0.786),
        Offset(1.242, 0.804),
        Offset(1.284, 0.812),
        Offset(1.320, 0.822),
        Offset(1.268, 0.834),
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
    if (count <= 0 || total <= 1e-9) return pts;
    final step = total / count;
    var carry = 0.0;
    for (var i = 0; i < poly.length; i++) {
      final a = poly[i], b = poly[(i + 1) % poly.length];
      final d = seg[i];
      if (d <= 1e-9) continue;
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
          if (w > 0.024) {
            final cand = Offset(
              (xs[k] + xs[k + 1]) * 0.5 + (_detHash(seed++) - 0.5) * 0.007,
              y + (_detHash(seed++) - 0.5) * 0.007,
            );
            if (_pointInPoly(cand, poly)) pts.add(cand);
          }
          continue;
        }
        for (var j = 1; j < n; j++) {
          final frac = ((j + rowShift * 0.45) / n).clamp(0.08, 0.92);
          final cand = Offset(
            xs[k] + w * frac + (_detHash(seed++) - 0.5) * 0.011,
            y + (_detHash(seed++) - 0.5) * 0.010,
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
