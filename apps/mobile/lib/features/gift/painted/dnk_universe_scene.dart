import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'painted_gift_scene.dart';

/// DNK Radio Flagship Luxury Gift — 60 FPS Transparent Vector Scene (`dnk_universe`)
/// used by:
///  * `GiftDegradationMode.reduced` ("Mượt" — zero video decode, crisp vector 60 FPS
///    rotating DNK soundwave rings + pearl-white Sound-Cruiser + badge asset)
///  * Shop `"Xem thử"` live Safe-Zone modal preview
///  * Web / software fallback if hardware video decode is unavailable.
///
/// Respects the exact 8.0s 4-act timeline and stays 100% inside the 9:16 Safe Zone
/// (`frameToSafeZone = true`, `transparentBackdrop = true`, clean `alpha = 0` at t=0 & t=1).
class DnkUniverseVectorScene extends PaintedGiftScene {
  const DnkUniverseVectorScene();

  static const String badgeAssetPath = 'assets/gift-video/dnk_universe_badge.png';
  static const String iconAssetPath = 'assets/gift-video/dnk_universe_icon.webp';

  @override
  String get code => 'dnk_universe';

  @override
  String get name => 'DNK Universe';

  @override
  int get durationMs => 8000;

  @override
  int get drawBudget => 54;

  @override
  bool get transparentBackdrop => true;

  @override
  bool get frameToSafeZone => true;

  @override
  void paint(Canvas canvas, Size size, double t, PaintedDetail detail) {
    final env = PaintedGiftScene.opacity(t);
    if (env <= 0.005 || size.isEmpty) return;

    final w = size.width;
    final h = size.height;
    final s = math.min(w, h);
    final center = Offset(w * 0.50, h * 0.44);
    final sec = t * 8.0;

    // Closing diamond contraction (7.2s - 8.0s -> smoothly shrinks to stardust point)
    final shrink = sec > 7.25
        ? 1.0 - 0.78 * Curves.easeInCubic.transform(((sec - 7.25) / 0.75).clamp(0.0, 1.0))
        : 1.0;
    final entry = Curves.easeOutBack.transform((t / 0.18).clamp(0.0, 1.0));
    final planetR = s * 0.21 * entry * shrink;

    // 1. Ambient cosmic indigo-cyan glow bloom
    if (planetR > 1.0) {
      canvas.drawCircle(
        center,
        planetR * 2.1,
        Paint()
          ..shader = ui.Gradient.radial(
            center,
            planetR * 2.1,
            [
              Color.fromRGBO(0, 240, 255, 0.34 * env),
              Color.fromRGBO(138, 43, 226, 0.24 * env),
              const Color(0x00070B1E),
            ],
            const [0.0, 0.55, 1.0],
          ),
      );
    }

    // 2. Back half of rotating Saturn neon equalizer rings
    _drawSaturnRings(canvas, center, planetR, sec, env, front: false, detail: detail);

    // 3. Translucent Cosmic Glass Planet
    if (planetR > 1.0) {
      final planetRect = Rect.fromCircle(center: center, radius: planetR);
      canvas.drawCircle(
        center,
        planetR,
        Paint()
          ..shader = ui.Gradient.radial(
            center + Offset(-planetR * 0.32, -planetR * 0.34),
            planetR * 1.45,
            [
              Color.fromRGBO(186, 245, 255, 0.92 * env),
              Color.fromRGBO(106, 72, 232, 0.88 * env),
              Color.fromRGBO(14, 24, 66, 0.94 * env),
            ],
            const [0.0, 0.48, 1.0],
          ),
      );
      // Specular glass crescent highlight
      canvas.drawArc(
        planetRect.deflate(planetR * 0.08),
        -math.pi * 0.88,
        math.pi * 0.48,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = math.max(1.5, s * 0.012)
          ..color = Colors.white.withValues(alpha: 0.52 * env),
      );
    }

    // 4. Sculpted glowing metallic "DNK" core inside Safe Zone
    if (sec >= 1.8 && planetR > 6.0) {
      final badgeAlpha = Curves.easeOutCubic
              .transform(((sec - 1.8) / 0.55).clamp(0.0, 1.0)) *
          env;
      final fontSize = (planetR * 0.72).clamp(16.0, 72.0);
      final tp = TextPainter(
        text: TextSpan(
          text: 'DNK',
          style: TextStyle(
            fontFamily: 'BeVietnamPro',
            fontSize: fontSize,
            fontWeight: FontWeight.w900,
            letterSpacing: fontSize * 0.08,
            color: Color.fromRGBO(245, 196, 81, badgeAlpha),
            shadows: [
              Shadow(
                color: Color.fromRGBO(0, 240, 255, 0.85 * badgeAlpha),
                blurRadius: 16,
              ),
              Shadow(
                color: Color.fromRGBO(7, 11, 30, 0.85 * badgeAlpha),
                offset: const Offset(0, 2),
                blurRadius: 6,
              ),
            ],
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(
        canvas,
        Offset(center.dx - tp.width / 2, center.dy - tp.height / 2),
      );
    }

    // 5. Front half of rotating Saturn neon soundwave rings + equalizer ticks
    _drawSaturnRings(canvas, center, planetR, sec, env, front: true, detail: detail);

    // 6. Sleek pearl-white & liquid-gold Sound-Cruiser orbiting with silky light-ribbon
    final orbitAng = -math.pi * 0.78 + t * math.pi * 2.1;
    final orbitRx = planetR * 1.48;
    final orbitRy = planetR * 0.62;
    _drawCruiserAndRibbon(canvas, center, orbitRx, orbitRy, orbitAng, s * shrink, env);

    // 7. Shockwave pulse in Act 4 (6.4s - 7.4s)
    if (sec >= 6.40 && sec <= 7.45) {
      final rp = ((sec - 6.40) / 1.05).clamp(0.0, 1.0);
      final ringR = s * (0.14 + 0.32 * Curves.easeOutCubic.transform(rp));
      final ra = (1.0 - rp) * 0.90 * env;
      canvas.drawCircle(
        center,
        ringR,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3.2 * (1.0 - rp * 0.5)
          ..color = Color.fromRGBO(0, 240, 255, ra),
      );
    }

    // 8. Orbiting twinkling stardust within Safe Zone
    final sparkCount = detail.scaled(12, 20, 28);
    final rng = SceneRng(code);
    for (var i = 0; i < sparkCount; i++) {
      final sx = 0.08 + rng.next() * 0.84;
      final sy = 0.10 + rng.next() * 0.72;
      final ph = rng.next() * math.pi * 2;
      final sr = 2.0 + rng.next() * 3.8;
      final blink = (0.3 + 0.7 * math.max(0.0, math.sin(sec * 5.2 + ph))) * env;
      final col = i % 3 == 0
          ? const Color(0xFF00F0FF)
          : (i % 3 == 1 ? const Color(0xFFF5C451) : const Color(0xFFC084FC));
      _drawSpark(
        canvas,
        Offset(sx * w, (sy - t * 0.08).clamp(0.08, 0.88) * h),
        sr * shrink,
        sec * 2.4 + ph,
        col,
        blink,
      );
    }
  }

  void _drawSaturnRings(
    Canvas canvas,
    Offset center,
    double planetR,
    double sec,
    double env, {
    required bool front,
    required PaintedDetail detail,
  }) {
    if (planetR <= 2.0) return;
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(-0.34 + math.sin(sec * 1.4) * 0.04);

    final startA = front ? 0.0 : math.pi;
    final sweepA = math.pi;

    // Outer Cyan Neon Ring
    final outerRect = Rect.fromCenter(
      center: Offset.zero,
      width: planetR * 3.35,
      height: planetR * 1.05,
    );
    canvas.drawArc(
      outerRect,
      startA,
      sweepA,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(2.0, planetR * 0.07)
        ..strokeCap = StrokeCap.round
        ..color = Color.fromRGBO(0, 240, 255, (front ? 0.92 : 0.45) * env),
    );

    // Inner Brushed Liquid-Gold Ring
    final innerRect = Rect.fromCenter(
      center: Offset.zero,
      width: planetR * 2.82,
      height: planetR * 0.84,
    );
    canvas.drawArc(
      innerRect,
      startA,
      sweepA,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1.8, planetR * 0.09)
        ..strokeCap = StrokeCap.round
        ..color = Color.fromRGBO(245, 196, 81, (front ? 0.94 : 0.42) * env),
    );

    // Animated rotating audio equalizer pulse ticks along the Saturn ring
    final bars = detail.scaled(16, 24, 32);
    final eqPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round
      ..color = Color.fromRGBO(0, 240, 255, (front ? 0.85 : 0.35) * env);
    for (var i = 0; i < bars; i++) {
      final a = (i / bars) * math.pi * 2 + sec * 0.9;
      final sinA = math.sin(a);
      if (front && sinA < 0) continue;
      if (!front && sinA >= 0) continue;
      final pulse = 1.0 + 0.08 * math.sin(i * 1.7 + sec * 9.0);
      final rx = planetR * 1.68;
      final ry = planetR * 0.52;
      final p0 = Offset(math.cos(a) * rx, math.sin(a) * ry);
      final p1 = Offset(math.cos(a) * rx * pulse, math.sin(a) * ry * pulse - 3.0);
      canvas.drawLine(p0, p1, eqPaint);
    }

    canvas.restore();
  }

  void _drawCruiserAndRibbon(
    Canvas canvas,
    Offset center,
    double rx,
    double ry,
    double ang,
    double s,
    double env,
  ) {
    if (rx <= 4.0) return;
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(-0.28);

    // Silky cyan-violet-gold light-ribbon trail behind spacecraft
    final trailPath = Path();
    const steps = 18;
    for (var i = 0; i <= steps; i++) {
      final a = ang - (1.0 - i / steps) * 1.35;
      final pt = Offset(math.cos(a) * rx, math.sin(a) * ry);
      if (i == 0) {
        trailPath.moveTo(pt.dx, pt.dy);
      } else {
        trailPath.lineTo(pt.dx, pt.dy);
      }
    }
    canvas.drawPath(
      trailPath,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(2.0, s * 0.016)
        ..strokeCap = StrokeCap.round
        ..shader = ui.Gradient.linear(
          Offset(math.cos(ang - 1.35) * rx, math.sin(ang - 1.35) * ry),
          Offset(math.cos(ang) * rx, math.sin(ang) * ry),
          [
            Color.fromRGBO(138, 43, 226, 0.0 * env),
            Color.fromRGBO(0, 240, 255, 0.72 * env),
            Color.fromRGBO(245, 196, 81, 0.92 * env),
          ],
          const [0.0, 0.5, 1.0],
        ),
    );

    // Pearl-white & gold streamlined Sound-Cruiser spacecraft
    final shipPos = Offset(math.cos(ang) * rx, math.sin(ang) * ry);
    final tangentAng = math.atan2(math.cos(ang) * ry, -math.sin(ang) * rx);
    final sl = (s * 0.055).clamp(6.0, 24.0);
    canvas.save();
    canvas.translate(shipPos.dx, shipPos.dy);
    canvas.rotate(tangentAng);
    final hull = Path()
      ..moveTo(sl * 1.3, 0)
      ..lineTo(-sl * 0.65, -sl * 0.45)
      ..lineTo(-sl * 0.40, 0)
      ..lineTo(-sl * 0.65, sl * 0.45)
      ..close();
    canvas.drawPath(hull, Paint()..color = Colors.white.withValues(alpha: env));
    canvas.drawPath(
      hull,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..color = Color.fromRGBO(245, 196, 81, env),
    );
    canvas.drawCircle(
      Offset(sl * 0.25, 0),
      sl * 0.16,
      Paint()..color = Color.fromRGBO(0, 240, 255, env),
    );
    canvas.restore();
    canvas.restore();
  }

  void _drawSpark(Canvas canvas, Offset c, double r, double rot, Color col, double alpha) {
    if (alpha <= 0.02 || r <= 0.4) return;
    canvas.save();
    canvas.translate(c.dx, c.dy);
    canvas.rotate(rot);
    final p = Path();
    for (var i = 0; i < 8; i++) {
      final a = (i * math.pi) / 4;
      final rr = i.isEven ? r : r * 0.22;
      final pt = Offset(math.cos(a) * rr, math.sin(a) * rr);
      if (i == 0) {
        p.moveTo(pt.dx, pt.dy);
      } else {
        p.lineTo(pt.dx, pt.dy);
      }
    }
    p.close();
    canvas.drawPath(p, Paint()..color = col.withValues(alpha: alpha));
    canvas.restore();
  }
}
