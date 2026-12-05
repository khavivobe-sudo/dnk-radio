import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

const double kVfxFadeInMs = 500;
const double kVfxFadeOutMs = 800;
const double kVfxVignetteRadius = 0.76;

double smoothstep(double a, double b, double x) {
  final t = ((x - a) / (b - a)).clamp(0.0, 1.0);
  return t * t * (3 - 2 * t);
}

/// Temporal envelope: 0 at t=0 and t=1, 500 ms in / 800 ms out.
double vfxEnvelope(double t, int durationMs) {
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
  if (a <= 0.003) return;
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

/// Big soft radial glow ellipse.
void softGlow(Canvas c, Offset o, double rx, double ry, Color col, double a,
    {BlendMode mode = BlendMode.plus}) {
  if (a <= 0.003) return;
  c.save();
  c.translate(o.dx, o.dy);
  c.scale(1, ry / rx);
  final r = Rect.fromCircle(center: Offset.zero, radius: rx);
  final paint = Paint()
    ..blendMode = mode
    ..shader = ui.Gradient.radial(Offset.zero, rx, [
      withA(col, a),
      withA(col, a * 0.55),
      withA(col, a * 0.2),
      withA(col, a * 0.05),
      withA(col, 0),
    ], [
      0,
      0.18,
      0.45,
      0.75,
      1
    ]);
  c.drawRect(r, paint);
  c.restore();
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
/// Paints [scene] then applies envelope fade and elliptical vignette.
abstract class VfxScene {
  void paint(Canvas canvas, Size size, double t);

  /// Elliptical vignette radius (normalised). Art-plate scenes are already
  /// edge-feathered so they use a wider radius (corners/edges still 0).
  double get vignetteRadius => kVfxVignetteRadius;
}

class VfxPainter extends CustomPainter {
  VfxPainter({
    required this.scene,
    required this.progress,
    required this.durationMs,
  }) : super(repaint: progress);

  final VfxScene scene;
  final Animation<double> progress;
  final int durationMs;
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
    if (size.isEmpty) return;
    final t = progress.value.clamp(0.0, 1.0);
    final env = vfxEnvelope(t, durationMs);
    if (env <= 0.001) return;
    final rect = Offset.zero & size;
    canvas.saveLayer(rect, _layer..color = withA(const Color(0xFFFFFFFF), env));
    scene.paint(canvas, size, t);
    // vignette: erase towards edges
    canvas.save();
    canvas.translate(size.width / 2, size.height / 2);
    canvas.scale(size.width / 2, size.height / 2);
    final mask = _mask;
    canvas.drawRect(const Rect.fromLTRB(-1.2, -1.2, 1.2, 1.2), mask);
    canvas.restore();
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant VfxPainter old) =>
      old.scene != scene || old.durationMs != durationMs;
}

