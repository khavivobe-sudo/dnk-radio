import 'dart:async';
import 'dart:collection';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show ValueListenable, kIsWeb, kProfileMode, kReleaseMode;
import 'package:flutter/widgets.dart';

const double kVfxFadeInMs = 500;
const double kVfxFadeOutMs = 800;
const double kVfxVignetteRadius = 0.76;

double smoothstep(double a, double b, double x) {
  if (!x.isFinite) return 0.0;
  final span = b - a;
  if (span.abs() < 1e-9) return x >= b ? 1.0 : 0.0;
  final t = ((x - a) / span).clamp(0.0, 1.0);
  return t * t * (3 - 2 * t);
}

/// Temporal envelope: 0 at t=0 and t=1, 500 ms in / 800 ms out.
double vfxEnvelope(double t, int durationMs) {
  if (!t.isFinite) return 0.0;
  final d = durationMs <= 0 ? 1.0 : durationMs.toDouble();
  final tin = (t * d / kVfxFadeInMs).clamp(0.0, 1.0);
  final tout = ((1 - t) * d / kVfxFadeOutMs).clamp(0.0, 1.0);
  return smoothstep(0, 1, tin) * smoothstep(0, 1, tout);
}

/// Spec vignette: alpha = 1 - smoothstep(0.76*0.65, 0.76, dist), dist measured
/// from the centre in normalised (-1..1) elliptical space.
double vfxVignetteAlpha(Offset p, Size size) {
  if (size.isEmpty) return 0;
  final dx = (p.dx / size.width - 0.5) * 2;
  final dy = (p.dy / size.height - 0.5) * 2;
  final d = math.sqrt(dx * dx + dy * dy);
  return 1 - smoothstep(kVfxVignetteRadius * 0.65, kVfxVignetteRadius, d);
}

/// Deterministic hash noise 0..1.
double hash(int n) {
  var x = (n * 374761393 + 668265263) & 0x7fffffff;
  x = ((x ^ (x >> 13)) * 1274126177) & 0x7fffffff;
  x = x ^ (x >> 16);
  return (x & 0xffff) / 65535.0;
}

double lerp(double a, double b, double t) => a + (b - a) * t;

Color mix(Color a, Color b, double t) => Color.lerp(a, b, t)!;

Color withA(Color c, double a) => c.withValues(alpha: a.clamp(0.0, 1.0));

final Paint _p = Paint();
final Paint _sp = Paint();

/// Soft additive glow dot built from stacked circles (no shader/blur alloc).
void glowDot(Canvas c, Offset o, double r, Color col, double a) {
  if (a <= 0.003 || r <= 0) return;
  _p.blendMode = BlendMode.plus;
  _p.maskFilter = null;
  _p.shader = null;
  _p.color = withA(col, a * 0.10);
  c.drawCircle(o, r * 3.2, _p);
  _p.color = withA(col, a * 0.22);
  c.drawCircle(o, r * 1.8, _p);
  _p.color = withA(col, a * 0.55);
  c.drawCircle(o, r, _p);
  _p.color = withA(const Color(0xFFFFFFFF), a * 0.9);
  c.drawCircle(o, r * 0.42, _p);
}

/// Additive streak with gradient tail (tail -> head).
void streak(Canvas c, Offset tail, Offset head, double w, Color col, double a) {
  if (a <= 0.003 || w <= 0 || !tail.isFinite || !head.isFinite) return;
  if ((head - tail).distanceSquared < 1e-6) return;
  final paint = _sp
    ..blendMode = BlendMode.plus
    ..strokeCap = StrokeCap.round
    ..strokeWidth = w
    ..shader = ui.Gradient.linear(tail, head, [
      withA(col, 0),
      withA(col, a * 0.5),
      withA(const Color(0xFFFFFFFF), a),
    ], [
      0,
      0.6,
      1
    ]);
  c.drawLine(tail, head, paint);
}

void star4(Canvas c, Offset o, double r, Color col, double a) {
  if (a <= 0.003) return;
  final paint = _sp
    ..blendMode = BlendMode.plus
    ..strokeCap = StrokeCap.round
    ..shader = null
    ..strokeWidth = math.max(0.6, r * 0.14)
    ..color = withA(col, a);
  c.drawLine(o.translate(-r, 0), o.translate(r, 0), paint);
  c.drawLine(o.translate(0, -r), o.translate(0, r), paint);
  glowDot(c, o, r * 0.22, col, a);
}

/// Big soft radial glow ellipse backed by the pre-baked radial glow sprite
/// (zero per-call `Paint` or `ui.Gradient.radial` allocation).
void softGlow(Canvas c, Offset o, double rx, double ry, Color col, double a,
    {BlendMode mode = BlendMode.plus}) {
  if (a <= 0.003 ||
      rx <= 0.01 ||
      ry <= 0.01 ||
      !rx.isFinite ||
      !ry.isFinite ||
      !o.isFinite) {
    return;
  }
  final img = VfxGlowSprites.ensure();
  if (img != null) {
    final dst = Rect.fromCenter(center: o, width: rx * 2, height: ry * 2);
    c.drawImageRect(
      img,
      VfxGlowSprites.radialSrc,
      dst,
      pooledPaint()
        ..blendMode = mode
        ..filterQuality = FilterQuality.low
        ..colorFilter = ColorFilter.mode(withA(col, a), BlendMode.modulate),
    );
    return;
  }
  c.save();
  c.translate(o.dx, o.dy);
  c.scale(1, ry / rx);
  final r = Rect.fromCircle(center: Offset.zero, radius: rx);
  final paint = pooledPaint()
    ..blendMode = mode
    ..shader = ui.Gradient.radial(Offset.zero, rx, [
      withA(col, a),
      withA(col, a * 0.55),
      withA(col, a * 0.2),
      withA(col, a * 0.05),
      withA(col, 0),
    ], const [
      0,
      0.18,
      0.45,
      0.75,
      1
    ]);
  c.drawRect(r, paint);
  c.restore();
}

/// Shared 512×64 (8-tile, 128 KB) pre-baked sprite atlas for zero-blur,
/// zero-allocation GPU particle batching (`drawRawAtlas`) and fast radial glows:
/// - Tile 0 (0..64):     silky radial glow (`softGlow`, halos, light pools)
/// - Tile 1 (64..128):   hot teardrop ember / fire spark
/// - Tile 2 (128..192):  crisp 4-point diamond star glint
/// - Tile 3 (192..256):  soft organic smoke / mountain-mist cloud puff
/// - Tile 4 (256..320):  glowing firefly / hoa đăng lantern orb
/// - Tile 5 (320..384):  sculpted sakura / rose petal
/// - Tile 6 (384..448):  soft translucent bokeh / raindrop ripple ring
/// - Tile 7 (448..512):  crystal heart sparkle
class VfxGlowSprites {
  VfxGlowSprites._();

  static const Rect radialSrc = Rect.fromLTWH(0, 0, 64, 64);
  static const int tileRadial = 0;
  static const int tileEmber = 1;
  static const int tileStar = 2;
  static const int tileMist = 3;
  static const int tileOrb = 4;
  static const int tilePetal = 5;
  static const int tileRing = 6;
  static const int tileHeart = 7;

  static ui.Image? _atlas;
  static bool _tried = false;

  static ui.Image? ensure() {
    if (_atlas != null || _tried) return _atlas;
    _tried = true;
    try {
      final rec = ui.PictureRecorder();
      final c = Canvas(rec, const Rect.fromLTWH(0, 0, 512, 64));

      // Tile 0 (0..64): Ultra-smooth radial glow matching softGlow falloff
      const c0 = Offset(32, 32);
      c.drawCircle(
        c0,
        32,
        Paint()
          ..shader = ui.Gradient.radial(c0, 32, const [
            Color(0xFFFFFFFF),
            Color(0x8CFFFFFF),
            Color(0x33FFFFFF),
            Color(0x0DFFFFFF),
            Color(0x00FFFFFF),
          ], const [0.0, 0.18, 0.45, 0.75, 1.0]),
      );

      // Tile 1 (64..128): Glowing ember spark (soft aura + bright elongated teardrop)
      const c1 = Offset(96, 32);
      c.drawCircle(
        c1,
        30,
        Paint()
          ..shader = ui.Gradient.radial(c1, 30, const [
            Color(0xE6FFFFFF),
            Color(0x66FFFFFF),
            Color(0x18FFFFFF),
            Color(0x00FFFFFF),
          ], const [0.0, 0.25, 0.60, 1.0]),
      );
      final drop = Path()
        ..moveTo(96, 17)
        ..cubicTo(101.5, 25, 102.5, 35, 96, 44)
        ..cubicTo(89.5, 35, 90.5, 25, 96, 17)
        ..close();
      c.drawPath(drop, Paint()..color = const Color(0xFFFFFFFF));

      // Tile 2 (128..192): Sleek delicate 4-point diamond star flare + silky glow core
      const c2 = Offset(160, 32);
      c.drawCircle(
        c2,
        28,
        Paint()
          ..shader = ui.Gradient.radial(c2, 28, const [
            Color(0xF0FFFFFF),
            Color(0x66FFFFFF),
            Color(0x18FFFFFF),
            Color(0x00FFFFFF),
          ], const [0.0, 0.24, 0.56, 1.0]),
      );
      final star = Path()
        ..moveTo(160, 5)
        ..quadraticBezierTo(160.8, 30.8, 187, 32)
        ..quadraticBezierTo(160.8, 33.2, 160, 59)
        ..quadraticBezierTo(159.2, 33.2, 133, 32)
        ..quadraticBezierTo(159.2, 30.8, 160, 5)
        ..close();
      c.drawPath(star, Paint()..color = const Color(0xFFFFFFFF));
      c.drawCircle(c2, 3.2, Paint()..color = const Color(0xFFFFFFFF));

      // Tile 3 (192..256): Soft organic mist / smoke / cloud puff (multi-lobe radial)
      const lobes = [
        (224.0, 32.0, 26.0, 0.58),
        (214.0, 34.0, 20.0, 0.42),
        (235.0, 33.0, 21.0, 0.42),
        (223.0, 25.0, 18.0, 0.36),
      ];
      for (final l in lobes) {
        final center = Offset(l.$1, l.$2);
        c.drawCircle(
          center,
          l.$3,
          Paint()
            ..shader = ui.Gradient.radial(center, l.$3, [
              withA(const Color(0xFFFFFFFF), l.$4),
              withA(const Color(0xFFFFFFFF), l.$4 * 0.45),
              const Color(0x00FFFFFF),
            ], const [0.0, 0.52, 1.0]),
        );
      }

      // Tile 4 (256..320): Glowing firefly / lantern orb (crisp warm core + halo)
      const c4 = Offset(288, 32);
      c.drawCircle(
        c4,
        30,
        Paint()
          ..shader = ui.Gradient.radial(c4, 30, const [
            Color(0xFFFFFFFF),
            Color(0xB8FFFFFF),
            Color(0x38FFFFFF),
            Color(0x00FFFFFF),
          ], const [0.0, 0.24, 0.58, 1.0]),
      );
      c.drawCircle(c4, 7.5, Paint()..color = const Color(0xFFFFFFFF));

      // Tile 5 (320..384): Sculpted sakura / rose petal
      const c5 = Offset(352, 32);
      c.drawCircle(
        c5,
        24,
        Paint()
          ..shader = ui.Gradient.radial(c5, 24, const [
            Color(0x44FFFFFF),
            Color(0x00FFFFFF),
          ]),
      );
      final petal = Path()
        ..moveTo(352, 10)
        ..cubicTo(371, 18, 370, 44, 352, 54)
        ..cubicTo(334, 44, 333, 18, 352, 10)
        ..close();
      c.drawPath(petal, Paint()..color = const Color(0xEEFFFFFF));

      // Tile 6 (384..448): Translucent bokeh / water ripple ring
      const c6 = Offset(416, 32);
      c.drawCircle(
        c6,
        25,
        Paint()
          ..shader = ui.Gradient.radial(c6, 25, const [
            Color(0x18FFFFFF),
            Color(0x40FFFFFF),
            Color(0xAAFFFFFF),
            Color(0x00FFFFFF),
          ], const [0.0, 0.62, 0.84, 1.0]),
      );

      // Tile 7 (448..512): Crystal heart sparkle
      const c7 = Offset(480, 32);
      c.drawCircle(
        c7,
        26,
        Paint()
          ..shader = ui.Gradient.radial(c7, 26, const [
            Color(0x66FFFFFF),
            Color(0x18FFFFFF),
            Color(0x00FFFFFF),
          ], const [0.0, 0.50, 1.0]),
      );
      final heart = Path()
        ..moveTo(480, 46)
        ..cubicTo(458, 34, 458, 16, 471, 16)
        ..cubicTo(476, 16, 480, 20, 480, 23)
        ..cubicTo(480, 20, 484, 16, 489, 16)
        ..cubicTo(502, 16, 502, 34, 480, 46)
        ..close();
      c.drawPath(heart, Paint()..color = const Color(0xFFFFFFFF));

      final pic = rec.endRecording();
      _atlas = pic.toImageSync(512, 64);
      pic.dispose();
    } catch (_) {
      _atlas = null;
    }
    return _atlas;
  }
}

/// Preallocated, zero-allocation particle batch that submits up to [capacity]
/// sprites from [VfxGlowSprites] in ONE GPU `drawRawAtlas` call.
class SpriteBatch {
  SpriteBatch(this.capacity)
      : _xf = Float32List(capacity * 4),
        _rect = Float32List(capacity * 4),
        _col = Int32List(capacity);

  final int capacity;
  final Float32List _xf;
  final Float32List _rect;
  final Int32List _col;
  int _count = 0;

  int get count => _count;

  void clear() => _count = 0;

  void add(
    double x,
    double y,
    double radius,
    int argb,
    double alpha, {
    int tile = VfxGlowSprites.tileRadial,
    double rotation = 0.0,
  }) {
    if (_count >= capacity || alpha <= 0.003 || radius <= 0.05) return;
    final k = _count++;
    final s = radius * 2.0 / 64.0;
    final cs = rotation == 0.0 ? s : s * math.cos(rotation);
    final sn = rotation == 0.0 ? 0.0 : s * math.sin(rotation);
    final i = k * 4;
    _xf[i] = cs;
    _xf[i + 1] = sn;
    _xf[i + 2] = x - cs * 32.0 + sn * 32.0;
    _xf[i + 3] = y - sn * 32.0 - cs * 32.0;
    final left = (tile * 64).toDouble();
    _rect[i] = left;
    _rect[i + 1] = 0.0;
    _rect[i + 2] = left + 64.0;
    _rect[i + 3] = 64.0;
    final a = (alpha.clamp(0.0, 1.0) * 255.0).round();
    _col[k] = (a << 24) | (argb & 0x00FFFFFF);
  }

  void addColor(
    double x,
    double y,
    double radius,
    Color color,
    double alpha, {
    int tile = VfxGlowSprites.tileRadial,
    double rotation = 0.0,
  }) {
    add(x, y, radius, color.toARGB32(), alpha, tile: tile, rotation: rotation);
  }

  void flush(Canvas canvas, {BlendMode blendMode = BlendMode.plus}) {
    final n = _count;
    if (n <= 0) return;
    final img = VfxGlowSprites.ensure();
    if (img == null) return;
    canvas.drawRawAtlas(
      img,
      Float32List.sublistView(_xf, 0, n * 4),
      Float32List.sublistView(_rect, 0, n * 4),
      Int32List.sublistView(_col, 0, n),
      BlendMode.modulate,
      null,
      pooledPaint()
        ..blendMode = blendMode
        ..filterQuality = FilterQuality.low,
    );
  }
}

// ---- allocation-free Paint / MaskFilter pools (visuals identical to `Paint()`) ----
final List<Paint> _ring = List<Paint>.generate(16, (_) => Paint());
int _ringAt = 0;

/// A reset, default-state [Paint] from a 16-slot ring. Use it exactly like
/// `Paint()` for a paint that is consumed immediately by a draw call.
Paint pooledPaint() {
  final p = _ring[_ringAt];
  _ringAt = (_ringAt + 1) & 15;
  return p
    ..color = const Color(0xFF000000)
    ..blendMode = BlendMode.srcOver
    ..style = PaintingStyle.fill
    ..strokeWidth = 0
    ..strokeCap = StrokeCap.butt
    ..strokeJoin = StrokeJoin.miter
    ..strokeMiterLimit = 4
    ..shader = null
    ..maskFilter = null
    ..colorFilter = null
    ..imageFilter = null
    ..filterQuality = FilterQuality.none
    ..invertColors = false;
}

final Map<int, MaskFilter> _blurs = <int, MaskFilter>{};

/// Cached `MaskFilter.blur(BlurStyle.normal, sigma)` (sigma quantised to 0.01).
MaskFilter blurMask(double sigma) =>
    _blurs.putIfAbsent((sigma * 100).round(), () => MaskFilter.blur(BlurStyle.normal, sigma));
/// Runtime personalization + spatial seat coordinates passed into [VfxScene].
class VfxSceneContext {
  const VfxSceneContext({
    this.senderName = 'Bạn',
    this.receiverName = 'DJ',
    this.senderAvatarUrl,
    this.receiverAvatarUrl,
    this.senderInitials = 'B',
    this.receiverInitials = 'DJ',
    this.roomName = 'Phòng Live',
    this.senderOffset,
    this.receiverOffset,
    this.comboCount = 1,
    this.audioLevel = 0.0,
  });

  final String senderName;
  final String receiverName;
  final String? senderAvatarUrl;
  final String? receiverAvatarUrl;
  final String senderInitials;
  final String receiverInitials;
  final String roomName;
  final Offset? senderOffset;
  final Offset? receiverOffset;
  final int comboCount;
  final double audioLevel;

  VfxSceneContext withAudioLevel(double level) => VfxSceneContext(
        senderName: senderName,
        receiverName: receiverName,
        senderAvatarUrl: senderAvatarUrl,
        receiverAvatarUrl: receiverAvatarUrl,
        senderInitials: senderInitials,
        receiverInitials: receiverInitials,
        roomName: roomName,
        senderOffset: senderOffset,
        receiverOffset: receiverOffset,
        comboCount: comboCount,
        audioLevel: level.clamp(0.0, 1.0),
      );

  String shortSender([int max = 14]) => _truncateName(senderName, max);
  String shortReceiver([int max = 14]) => _truncateName(receiverName, max);
  String shortRoom([int max = 18]) => _truncateName(roomName, max);

  static String _truncateName(String raw, int max) {
    final s = raw.trim();
    if (s.isEmpty) return 'Bạn';
    if (s.length <= max) return s;
    return '${s.substring(0, max - 1)}…';
  }
}

/// Bounded LRU cache of pre-baked static scenic backdrop plates (max 3 plates)
/// so switching across 20 gifts never leaks > ~3.5 MB GPU texture RAM on 3 GB phones.
class VfxPlateLruCache {
  VfxPlateLruCache._();
  static const int maxPlates = 3;
  static final LinkedHashMap<String, ({ui.Image img, int w, int h})> _plates =
      LinkedHashMap<String, ({ui.Image img, int w, int h})>();
  static final Set<String> _bakingWeb = <String>{};

  static (int, int) targetDims(Size size, {int maxMobileW = 360, int maxMobileH = 640, int maxWebW = 260, int maxWebH = 460}) {
    final maxW = (kIsWeb ? maxWebW : maxMobileW).toDouble();
    final maxH = (kIsWeb ? maxWebH : maxMobileH).toDouble();
    final aspect = size.width / math.max(1.0, size.height);
    int w;
    int h;
    if (maxW / maxH > aspect) {
      h = maxH.round();
      w = (h * aspect).round().clamp(120, maxW.round());
    } else {
      w = maxW.round();
      h = (w / math.max(0.25, aspect)).round().clamp(140, maxH.round());
    }
    return (w, h);
  }

  static ui.Image? peek(String key, Size size) {
    if (size.isEmpty || !size.isFinite) return null;
    final hit = _plates.remove(key);
    if (hit == null) return null;
    final dims = targetDims(size);
    if (hit.w == dims.$1 && hit.h == dims.$2) {
      _plates[key] = hit; // refresh LRU
      return hit.img;
    }
    _plates[key] = hit;
    return hit.img;
  }

  static void scheduleWebBake(String key, Size size, void Function(Canvas c, double w, double h) drawer) {
    if (_bakingWeb.contains(key) || size.isEmpty || !size.isFinite) return;
    final dims = targetDims(size);
    final existing = _plates[key];
    if (existing != null && existing.w == dims.$1 && existing.h == dims.$2) return;
    _bakingWeb.add(key);
    Timer(const Duration(milliseconds: 16), () {
      try {
        ensure(key, size, drawer);
      } finally {
        _bakingWeb.remove(key);
      }
    });
  }

  static ui.Image? ensure(String key, Size size, void Function(Canvas c, double w, double h) drawer) {
    if (size.isEmpty || !size.isFinite || size.shortestSide < 4.0) return null;
    final dims = targetDims(size);
    final hit = _plates.remove(key);
    if (hit != null && hit.w == dims.$1 && hit.h == dims.$2) {
      _plates[key] = hit;
      return hit.img;
    }
    hit?.img.dispose();
    try {
      final bw = dims.$1;
      final bh = dims.$2;
      final rec = ui.PictureRecorder();
      final bounds = Rect.fromLTWH(0, 0, bw.toDouble(), bh.toDouble());
      final c = Canvas(rec, bounds);
      c.saveLayer(bounds, Paint());
      drawer(c, bw.toDouble(), bh.toDouble());
      // Pre-bake soft elliptical edge feathering ONCE into cached plate.
      c.save();
      c.translate(bw * 0.5, bh * 0.5);
      c.scale(bw * 0.5, bh * 0.5);
      c.drawRect(
        const Rect.fromLTRB(-1.2, -1.2, 1.2, 1.2),
        Paint()
          ..blendMode = BlendMode.dstOut
          ..shader = ui.Gradient.radial(
            Offset.zero,
            1.0,
            const [
              Color(0x00000000),
              Color(0x00000000),
              Color(0x4C000000),
              Color(0xCC000000),
              Color(0xFF000000),
            ],
            const [0.0, 0.72, 0.85, 0.94, 1.0],
          ),
      );
      c.restore();
      c.restore();
      final pic = rec.endRecording();
      final img = pic.toImageSync(bw, bh);
      pic.dispose();
      _plates[key] = (img: img, w: bw, h: bh);
      while (_plates.length > maxPlates) {
        final oldestKey = _plates.keys.first;
        final evicted = _plates.remove(oldestKey);
        evicted?.img.dispose();
      }
      return img;
    } catch (_) {
      return null;
    }
  }

  static void clear() {
    for (final v in _plates.values) {
      v.img.dispose();
    }
    _plates.clear();
  }
}

/// Non-blocking 96×96 avatar image resolver for dual-avatar gift medallions.
class VfxAvatarCache {
  VfxAvatarCache._();
  static const int _maxEntries = 12;
  static final LinkedHashMap<String, ui.Image> _cache = LinkedHashMap<String, ui.Image>();
  static final Set<String> _inflight = <String>{};

  static ui.Image? resolve(String? url) {
    final clean = (url ?? '').trim();
    if (clean.isEmpty || (!clean.startsWith('http://') && !clean.startsWith('https://'))) {
      return null;
    }
    final hit = _cache.remove(clean);
    if (hit != null) {
      _cache[clean] = hit;
      return hit;
    }
    if (_inflight.contains(clean)) return null;
    _inflight.add(clean);
    try {
      final provider = ResizeImage(NetworkImage(clean), width: 96, height: 96);
      final stream = provider.resolve(ImageConfiguration.empty);
      late ImageStreamListener listener;
      listener = ImageStreamListener(
        (info, _) {
          stream.removeListener(listener);
          _inflight.remove(clean);
          _cache[clean] = info.image;
          while (_cache.length > _maxEntries) {
            _cache.remove(_cache.keys.first);
          }
        },
        onError: (_, _) {
          stream.removeListener(listener);
          _inflight.remove(clean);
        },
      );
      stream.addListener(listener);
    } catch (_) {
      _inflight.remove(clean);
    }
    return null;
  }
}

/// Draws a glowing circular avatar medallion (real photo if cached, stylized monogram fallback).
void paintAvatarMedallion(
  Canvas c,
  Offset center,
  double radius, {
  String? avatarUrl,
  required String initials,
  required Color rimColor,
  Color bgColor = const Color(0xFF281C44),
  double alpha = 1.0,
}) {
  if (alpha <= 0.01 || radius <= 1.0 || !center.isFinite) return;
  softGlow(c, center, radius * 1.9, radius * 1.9, rimColor, 0.35 * alpha);
  final rect = Rect.fromCircle(center: center, radius: radius);
  final clip = Path()..addOval(rect);
  c.save();
  c.clipPath(clip);
  final img = VfxAvatarCache.resolve(avatarUrl);
  if (img != null) {
    c.drawImageRect(
      img,
      Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble()),
      rect,
      pooledPaint()
        ..filterQuality = FilterQuality.low
        ..color = withA(const Color(0xFFFFFFFF), alpha),
    );
  } else {
    c.drawRect(
      rect,
      pooledPaint()
        ..shader = ui.Gradient.linear(
          rect.topLeft,
          rect.bottomRight,
          [withA(Color.lerp(bgColor, rimColor, 0.35)!, alpha), withA(bgColor, alpha)],
        ),
    );
    final label = (initials.trim().isEmpty ? '?' : initials.trim().toUpperCase());
    final pb = ui.ParagraphBuilder(ui.ParagraphStyle(textAlign: TextAlign.center))
      ..pushStyle(ui.TextStyle(
        fontFamily: 'BeVietnamPro',
        color: withA(const Color(0xFFFFF8E8), alpha),
        fontSize: radius * 0.82,
        fontWeight: FontWeight.w800,
      ))
      ..addText(label.length > 2 ? label.substring(0, 2) : label);
    final para = pb.build()..layout(ui.ParagraphConstraints(width: radius * 2));
    c.drawParagraph(para, Offset(center.dx - radius, center.dy - para.height * 0.5));
  }
  c.restore();
  c.drawCircle(
    center,
    radius,
    pooledPaint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(1.5, radius * 0.11)
      ..color = withA(rimColor, alpha * 0.92),
  );
}

/// Builds a pre-shaped Vietnamese calligraphy / subtitle paragraph once.
ui.Paragraph buildVfxParagraph(
  String text, {
  required double maxWidth,
  required double fontSize,
  Color color = const Color(0xFFFFF7E6),
  Color shadowColor = const Color(0xCC241028),
  Color glowColor = const Color(0x99FFD27A),
  String fontFamily = 'BeVietnamPro',
  FontWeight weight = FontWeight.w700,
  FontStyle style = FontStyle.normal,
}) {
  final pb = ui.ParagraphBuilder(ui.ParagraphStyle(textAlign: TextAlign.center, maxLines: 2, ellipsis: '…'))
    ..pushStyle(ui.TextStyle(
      fontFamily: fontFamily,
      color: color,
      fontSize: fontSize,
      fontWeight: weight,
      fontStyle: style,
      shadows: [
        Shadow(color: shadowColor, offset: const Offset(0, 1.5), blurRadius: 3.0),
        Shadow(color: glowColor, blurRadius: 8.0),
      ],
    ))
    ..addText(text);
  return pb.build()..layout(ui.ParagraphConstraints(width: math.max(40.0, maxWidth)));
}

/// Paints [scene] then applies envelope fade and elliptical vignette.
abstract class VfxScene {
  void paint(Canvas canvas, Size size, double t);

  /// Extended paint hook providing personalized dual-avatar + spatial coordinates.
  void paintWithContext(Canvas canvas, Size size, double t, VfxSceneContext? ctx) {
    paint(canvas, size, t);
  }

  /// Elliptical vignette radius (normalised). Art-plate scenes are already
  /// edge-feathered so they use a wider radius (corners/edges still 0).
  double get vignetteRadius => kVfxVignetteRadius;
}

class VfxPainter extends CustomPainter {
  VfxPainter({
    required this.scene,
    required this.progress,
    required this.durationMs,
    this.sceneContext,
    this.audioLevelListenable,
  }) : super(
          repaint: audioLevelListenable == null
              ? progress
              : Listenable.merge(<Listenable>[progress, audioLevelListenable]),
        );

  final VfxScene scene;
  final Animation<double> progress;
  final int durationMs;
  final VfxSceneContext? sceneContext;
  final ValueListenable<double>? audioLevelListenable;
  final Paint _layer = Paint();
  late final Paint _mask = _makeMask();

  Paint _makeMask() => Paint()
    ..blendMode = BlendMode.dstOut
    ..shader = ui.Gradient.radial(Offset.zero, scene.vignetteRadius, const [
      Color(0x00000000),
      Color(0x00000000),
      Color(0x59000000),
      Color(0xBF000000),
      Color(0xFF000000),
    ], const [0, 0.65, 0.8, 0.92, 1]);

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty || !size.isFinite || size.shortestSide < 4.0) return;
    final rawT = progress.value;
    if (!rawT.isFinite) return;
    final t = rawT.clamp(0.0, 1.0);
    final env = vfxEnvelope(t, durationMs);
    if (env <= 0.001) return;
    final effectiveCtx = (audioLevelListenable != null && sceneContext != null)
        ? sceneContext!.withAudioLevel(audioLevelListenable!.value)
        : (audioLevelListenable != null
            ? VfxSceneContext(audioLevel: audioLevelListenable!.value.clamp(0.0, 1.0))
            : sceneContext);
    final bypassSteadySaveLayer = kIsWeb || kReleaseMode || kProfileMode;
    if (bypassSteadySaveLayer && env >= 0.985) {
      scene.paintWithContext(canvas, size, t, effectiveCtx);
      return;
    }
    final rect = Offset.zero & size;
    canvas.saveLayer(rect, _layer..color = withA(const Color(0xFFFFFFFF), env));
    scene.paintWithContext(canvas, size, t, effectiveCtx);
    if (!bypassSteadySaveLayer) {
      // vignette: erase towards edges
      canvas.save();
      canvas.translate(size.width / 2, size.height / 2);
      canvas.scale(size.width / 2, size.height / 2);
      final mask = _mask;
      canvas.drawRect(const Rect.fromLTRB(-1.2, -1.2, 1.2, 1.2), mask);
      canvas.restore();
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant VfxPainter old) =>
      old.scene != scene ||
      old.durationMs != durationMs ||
      old.sceneContext != sceneContext ||
      old.audioLevelListenable != audioLevelListenable;
}

