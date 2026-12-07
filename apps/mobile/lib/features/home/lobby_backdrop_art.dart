import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../../core/app_services.dart';
import '../../core/models/models.dart';
import '../../core/theme/app_colors.dart';
import '../live/live_pro_api.dart';

/// Single shared low-overhead animation clock for ALL visible lobby room cards,
/// live rings, Top 1 shimmer badges, and featured live strip cards.
///
/// Auto-starts on first listener and auto-disposes its [Ticker] the instant all
/// lobby widgets unmount (zero background cost, clean widget-test teardown).
class LobbyAmbientClock extends ChangeNotifier {
  LobbyAmbientClock._();

  static final LobbyAmbientClock instance = LobbyAmbientClock._();

  Ticker? _ticker;
  double _value = 0.0;

  /// Normalized looping phase in `[0.0, 1.0)` over a 3.2-second cycle.
  double get value => _value;

  @override
  void addListener(VoidCallback listener) {
    super.addListener(listener);
    _ensureRunning();
  }

  @override
  void removeListener(VoidCallback listener) {
    super.removeListener(listener);
    if (!hasListeners) {
      _ticker?.stop();
      _ticker?.dispose();
      _ticker = null;
    }
  }

  void _ensureRunning() {
    if (_ticker != null) return;
    _ticker = Ticker((elapsed) {
      _value = (elapsed.inMilliseconds % 3200) / 3200.0;
      notifyListeners();
    })
      ..start();
  }
}

/// Curated visual theme (twilight base gradient, radiant accent bloom, topic
/// icon, and ambient art motif) for every live radio category.
class LobbyTopicVisual {
  const LobbyTopicVisual({
    required this.icon,
    required this.bgStops,
    required this.glowPrimary,
    required this.glowSecondary,
    required this.chipAccent,
    required this.motif,
  });

  final IconData icon;
  final List<Color> bgStops;
  final Color glowPrimary;
  final Color glowSecondary;
  final Color chipAccent;
  final LobbyArtMotif motif;
}

enum LobbyArtMotif {
  boleroLanterns,
  moonlitSea,
  acousticStrings,
  ancientPeaks,
  sereneAurora,
  mysticTwilight,
  lofiWindow,
  prismVelvet,
}

abstract final class LobbyTopicVisuals {
  static const LobbyTopicVisual _fallback = LobbyTopicVisual(
    icon: Icons.radio_rounded,
    bgStops: [Color(0xFF2E173B), Color(0xFF180E24), Color(0xFF2C191F)],
    glowPrimary: Color(0xFFE8B45E),
    glowSecondary: Color(0xFFE06498),
    chipAccent: Color(0xFFF3CE8A),
    motif: LobbyArtMotif.prismVelvet,
  );

  static const Map<String, LobbyTopicVisual> _byCode = {
    'bolero': LobbyTopicVisual(
      icon: Icons.favorite_rounded,
      bgStops: [Color(0xFF47152D), Color(0xFF200E20), Color(0xFF3E1F14)],
      glowPrimary: Color(0xFFFFA85C),
      glowSecondary: Color(0xFFFF5C8A),
      chipAccent: Color(0xFFFFC888),
      motif: LobbyArtMotif.boleroLanterns,
    ),
    'tam_su': LobbyTopicVisual(
      icon: Icons.nightlight_round,
      bgStops: [Color(0xFF181944), Color(0xFF160F2A), Color(0xFF2E1A32)],
      glowPrimary: Color(0xFF9AC5FF),
      glowSecondary: Color(0xFFE6B662),
      chipAccent: Color(0xFFCDE2FF),
      motif: LobbyArtMotif.moonlitSea,
    ),
    'acoustic': LobbyTopicVisual(
      icon: Icons.music_note_rounded,
      bgStops: [Color(0xFF442212), Color(0xFF1D111C), Color(0xFF351D13)],
      glowPrimary: Color(0xFFFFC168),
      glowSecondary: Color(0xFFE87A4A),
      chipAccent: Color(0xFFFFD898),
      motif: LobbyArtMotif.acousticStrings,
    ),
    'nhac_co_phong': LobbyTopicVisual(
      icon: Icons.temple_buddhist_rounded,
      bgStops: [Color(0xFF103437), Color(0xFF121927), Color(0xFF2D2118)],
      glowPrimary: Color(0xFF7FE3CA),
      glowSecondary: Color(0xFFE8BE6E),
      chipAccent: Color(0xFF9EF0DA),
      motif: LobbyArtMotif.ancientPeaks,
    ),
    'chua_lanh': LobbyTopicVisual(
      icon: Icons.spa_rounded,
      bgStops: [Color(0xFF133633), Color(0xFF14182B), Color(0xFF261C34)],
      glowPrimary: Color(0xFF7CE6CE),
      glowSecondary: Color(0xFFC79BFF),
      chipAccent: Color(0xFFA7F5E1),
      motif: LobbyArtMotif.sereneAurora,
    ),
    'ke_chuyen_ma': LobbyTopicVisual(
      icon: Icons.auto_stories_rounded,
      bgStops: [Color(0xFF2E1648), Color(0xFF110C1F), Color(0xFF221432)],
      glowPrimary: Color(0xFFC08BFF),
      glowSecondary: Color(0xFF74A5FF),
      chipAccent: Color(0xFFD9BCFF),
      motif: LobbyArtMotif.mysticTwilight,
    ),
    'chill': LobbyTopicVisual(
      icon: Icons.headphones_rounded,
      bgStops: [Color(0xFF15274D), Color(0xFF13132B), Color(0xFF2B1C3A)],
      glowPrimary: Color(0xFF7AB8FF),
      glowSecondary: Color(0xFFFFAE6B),
      chipAccent: Color(0xFFA8D2FF),
      motif: LobbyArtMotif.lofiWindow,
    ),
    'hoc_bai': LobbyTopicVisual(
      icon: Icons.menu_book_rounded,
      bgStops: [Color(0xFF3A2B12), Color(0xFF191526), Color(0xFF2A2116)],
      glowPrimary: Color(0xFFF6C96E),
      glowSecondary: Color(0xFF8AB4FF),
      chipAccent: Color(0xFFFFDE96),
      motif: LobbyArtMotif.lofiWindow,
    ),
    'lgbt': LobbyTopicVisual(
      icon: Icons.diversity_1_rounded,
      bgStops: [Color(0xFF42183E), Color(0xFF1C122D), Color(0xFF341C2B)],
      glowPrimary: Color(0xFFFF7CB8),
      glowSecondary: Color(0xFF8CD7FF),
      chipAccent: Color(0xFFFFB2D8),
      motif: LobbyArtMotif.prismVelvet,
    ),
    'khac': _fallback,
  };

  static LobbyTopicVisual of(String? rawTopic) {
    final canonical = LiveCategories.byCode(rawTopic)?.code ?? (rawTopic ?? '').trim().toLowerCase();
    return _byCode[canonical] ?? _fallback;
  }

  static IconData iconOf(String? rawTopic) => of(rawTopic).icon;
}

/// Resolves a room's primary cover image URL (`room.coverUrl` first, then
/// `room.dj?.coverUrl` when set). Returns null when neither is populated.
String? resolveRoomBackdropUrl(BuildContext context, Room room) {
  final primary = (room.coverUrl ?? '').trim();
  final raw = primary.isNotEmpty ? primary : (room.dj?.coverUrl ?? '').trim();
  if (raw.isEmpty) return null;
  if (raw.startsWith('asset://')) return raw;
  try {
    return context.api.absoluteUrl(raw);
  } catch (_) {
    return raw;
  }
}

/// Full-bleed luxury backdrop for lobby room cards and featured live strips.
///
/// Prominently renders the DJ's real `coverUrl` when set, blended with a smooth
/// editorial directional scrim so cover art glows vividly while foreground text
/// maintains effortless contrast. When no cover image is set (or while loading),
/// paints a curated topic-specific twilight radio-night illustration with ZERO
/// `MaskFilter.blur` and ZERO `BackdropFilter`.
class LobbyRoomBackdrop extends StatelessWidget {
  const LobbyRoomBackdrop({
    super.key,
    required this.room,
    this.isTop1 = false,
    this.featuredStrip = false,
  });

  final Room room;
  final bool isTop1;
  final bool featuredStrip;

  @override
  Widget build(BuildContext context) {
    final visual = LobbyTopicVisuals.of(room.topic);
    final resolvedUrl = resolveRoomBackdropUrl(context, room);
    final seed = room.id.hashCode ^ (room.title.hashCode * 31);

    final Widget painterlyFallback = CustomPaint(
      painter: _LobbyAmbientArtPainter(
        visual: visual,
        seed: seed,
        isTop1: isTop1,
        featuredStrip: featuredStrip,
      ),
      child: const SizedBox.expand(),
    );

    if (resolvedUrl == null || resolvedUrl.isEmpty) {
      return Stack(
        fit: StackFit.expand,
        children: [
          painterlyFallback,
          _EditorialScrim(
            hasPhoto: false,
            isTop1: isTop1,
            featuredStrip: featuredStrip,
          ),
        ],
      );
    }

    final Widget photoLayer;
    if (resolvedUrl.startsWith('asset://')) {
      photoLayer = Image.asset(
        resolvedUrl.substring('asset://'.length),
        fit: BoxFit.cover,
        alignment: Alignment.center,
        filterQuality: FilterQuality.medium,
        errorBuilder: (_, _, _) => painterlyFallback,
      );
    } else {
      photoLayer = CachedNetworkImage(
        imageUrl: resolvedUrl,
        fit: BoxFit.cover,
        alignment: Alignment.center,
        fadeInDuration: const Duration(milliseconds: 180),
        placeholder: (_, _) => painterlyFallback,
        errorWidget: (_, _, _) => painterlyFallback,
      );
    }

    return Stack(
      fit: StackFit.expand,
      children: [
        painterlyFallback,
        photoLayer,
        _EditorialScrim(
          hasPhoto: true,
          isTop1: isTop1,
          featuredStrip: featuredStrip,
        ),
      ],
    );
  }
}

class _EditorialScrim extends StatelessWidget {
  const _EditorialScrim({
    required this.hasPhoto,
    required this.isTop1,
    required this.featuredStrip,
  });

  final bool hasPhoto;
  final bool isTop1;
  final bool featuredStrip;

  @override
  Widget build(BuildContext context) {
    if (featuredStrip) {
      return Stack(
        fit: StackFit.expand,
        children: [
          // Smooth cinema top + bottom velvet scrim keeping mid-frame photo bright & clear
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  const Color(0xFF0A0612).withValues(alpha: hasPhoto ? 0.42 : 0.16),
                  Colors.transparent,
                  const Color(0xFF0D0816).withValues(alpha: hasPhoto ? 0.66 : 0.46),
                  const Color(0xFF090610).withValues(alpha: hasPhoto ? 0.94 : 0.88),
                ],
                stops: const [0.0, 0.34, 0.72, 1.0],
              ),
            ),
          ),
          // Top specular velvet-glass sheen hairline
          const _TopGlassSheen(),
        ],
      );
    }

    return Stack(
      fit: StackFit.expand,
      children: [
        // Directional editorial scrim: rich readable velvet on left, vivid clear art on right
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.centerLeft,
              end: Alignment.centerRight,
              colors: hasPhoto
                  ? [
                      const Color(0xFF0E0918).withValues(alpha: 0.84),
                      const Color(0xFF120B1F).withValues(alpha: 0.62),
                      const Color(0xFF120B1F).withValues(alpha: 0.24),
                    ]
                  : [
                      const Color(0xFF0E0918).withValues(alpha: 0.46),
                      const Color(0xFF120B1F).withValues(alpha: 0.18),
                      Colors.transparent,
                    ],
              stops: const [0.0, 0.56, 1.0],
            ),
          ),
        ),
        // Bottom grounding veil so seat dots, metrics, and CTA pop effortlessly
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                const Color(0xFF0D0816).withValues(alpha: hasPhoto ? 0.22 : 0.06),
                Colors.transparent,
                const Color(0xFF0A0612).withValues(alpha: hasPhoto ? 0.80 : 0.58),
              ],
              stops: const [0.0, 0.48, 1.0],
            ),
          ),
        ),
        if (isTop1)
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(
                center: const Alignment(0.92, -0.88),
                radius: 1.05,
                colors: [
                  DnkColors.goldGlow.withValues(alpha: hasPhoto ? 0.20 : 0.26),
                  DnkColors.gold.withValues(alpha: 0.06),
                  Colors.transparent,
                ],
                stops: const [0.0, 0.45, 1.0],
              ),
            ),
          ),
        const _TopGlassSheen(),
      ],
    );
  }
}

class _TopGlassSheen extends StatelessWidget {
  const _TopGlassSheen();

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.topCenter,
      child: Container(
        height: 1.2,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: [
              Colors.white.withValues(alpha: 0.0),
              Colors.white.withValues(alpha: 0.22),
              DnkColors.goldGlow.withValues(alpha: 0.26),
              Colors.white.withValues(alpha: 0.0),
            ],
            stops: const [0.0, 0.30, 0.70, 1.0],
          ),
        ),
      ),
    );
  }
}

/// Bespoke zero-blur painterly ambient radio-night backdrop rendered per topic.
///
/// Uses multi-stop radial/linear gradients and clean vector silhouettes (ZERO
/// `MaskFilter.blur`, ZERO `BackdropFilter`) for silky 60 FPS scrolling.
class _LobbyAmbientArtPainter extends CustomPainter {
  const _LobbyAmbientArtPainter({
    required this.visual,
    required this.seed,
    required this.isTop1,
    required this.featuredStrip,
  });

  final LobbyTopicVisual visual;
  final int seed;
  final bool isTop1;
  final bool featuredStrip;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final w = size.width;
    final h = size.height;

    // 1. Deep velvet twilight canvas base
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: visual.bgStops,
          stops: const [0.0, 0.54, 1.0],
        ).createShader(rect),
    );

    // 2. Primary radiant stage glow (upper-right focal bloom)
    final focalA = Offset(
      w * (featuredStrip ? 0.76 : 0.84),
      h * (featuredStrip ? 0.28 : 0.22),
    );
    final radiusA = math.max(w, h) * 0.72;
    canvas.drawCircle(
      focalA,
      radiusA,
      Paint()
        ..blendMode = BlendMode.plus
        ..shader = ui.Gradient.radial(
          focalA,
          radiusA,
          [
            visual.glowPrimary.withValues(alpha: isTop1 ? 0.34 : 0.26),
            visual.glowPrimary.withValues(alpha: 0.09),
            Colors.transparent,
          ],
          const [0.0, 0.48, 1.0],
        ),
    );

    // 3. Secondary counter-glow (lower-left warmth)
    final focalB = Offset(w * 0.14, h * 0.92);
    final radiusB = math.max(w, h) * 0.52;
    canvas.drawCircle(
      focalB,
      radiusB,
      Paint()
        ..blendMode = BlendMode.plus
        ..shader = ui.Gradient.radial(
          focalB,
          radiusB,
          [
            visual.glowSecondary.withValues(alpha: 0.20),
            visual.glowSecondary.withValues(alpha: 0.05),
            Colors.transparent,
          ],
          const [0.0, 0.52, 1.0],
        ),
    );

    // 4. Topic-specific ambient illustration motif
    _paintMotif(canvas, size);

    // 5. Delicate starlight / golden bokeh motes (deterministic per room)
    final rnd = math.Random(seed);
    final orbPaint = Paint()..blendMode = BlendMode.plus;
    for (var i = 0; i < 6; i++) {
      final ox = w * (0.46 + rnd.nextDouble() * 0.50);
      final oy = h * (0.12 + rnd.nextDouble() * 0.76);
      final or = 5.0 + rnd.nextDouble() * 14.0;
      final col = i.isEven ? visual.glowPrimary : visual.glowSecondary;
      orbPaint.shader = ui.Gradient.radial(
        Offset(ox, oy),
        or,
        [
          col.withValues(alpha: 0.14),
          col.withValues(alpha: 0.04),
          Colors.transparent,
        ],
        const [0.0, 0.55, 1.0],
      );
      canvas.drawCircle(Offset(ox, oy), or, orbPaint);
    }

    // Crisp micro-stars
    final starPaint = Paint()..blendMode = BlendMode.plus;
    for (var i = 0; i < 12; i++) {
      final sx = w * (0.06 + rnd.nextDouble() * 0.90);
      final sy = h * (0.08 + rnd.nextDouble() * 0.65);
      final sr = 0.65 + rnd.nextDouble() * 1.15;
      starPaint.color = const Color(0xFFFFF4DC).withValues(
        alpha: 0.22 + rnd.nextDouble() * 0.42,
      );
      canvas.drawCircle(Offset(sx, sy), sr, starPaint);
    }
  }

  void _paintMotif(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    switch (visual.motif) {
      case LobbyArtMotif.boleroLanterns:
        // Flowing golden radio-melody waves + warm glowing velvet lantern silhouette
        final wavePaint = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.15
          ..color = DnkColors.goldBright.withValues(alpha: 0.18);
        for (var i = 0; i < 3; i++) {
          final p = Path();
          final yBase = h * (0.58 + i * 0.12);
          p.moveTo(w * 0.35, yBase);
          p.cubicTo(
            w * 0.55,
            yBase - 18 + i * 5,
            w * 0.76,
            yBase + 16 - i * 4,
            w + 8,
            yBase - 6,
          );
          canvas.drawPath(p, wavePaint);
        }
        // Hanging glowing golden-rose lantern on upper-right
        final lc = Offset(w * 0.86, h * 0.38);
        canvas.drawLine(
          Offset(lc.dx, 0),
          Offset(lc.dx, lc.dy - 14),
          Paint()
            ..strokeWidth = 0.9
            ..color = DnkColors.gold.withValues(alpha: 0.36),
        );
        canvas.drawCircle(
          lc,
          28,
          Paint()
            ..blendMode = BlendMode.plus
            ..shader = ui.Gradient.radial(
              lc,
              28,
              [
                const Color(0xFFFFC870).withValues(alpha: 0.36),
                const Color(0xFFFF6E8A).withValues(alpha: 0.12),
                Colors.transparent,
              ],
              const [0.0, 0.5, 1.0],
            ),
        );
        final lanternRect = Rect.fromCenter(center: lc, width: 16, height: 22);
        canvas.drawRRect(
          RRect.fromRectAndRadius(lanternRect, const Radius.circular(8)),
          Paint()
            ..shader = const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0xFFFFEAB5), Color(0xFFE9964C), Color(0xFFA83E4C)],
            ).createShader(lanternRect),
        );
        break;

      case LobbyArtMotif.moonlitSea:
        // True transparent luminous crescent moon + shimmering twilight sea ripples
        final mc = Offset(w * 0.84, h * 0.32);
        canvas.drawCircle(
          mc,
          34,
          Paint()
            ..blendMode = BlendMode.plus
            ..shader = ui.Gradient.radial(
              mc,
              34,
              [
                DnkColors.moon.withValues(alpha: 0.36),
                DnkColors.moon.withValues(alpha: 0.10),
                Colors.transparent,
              ],
              const [0.0, 0.52, 1.0],
            ),
        );
        final moonOuter = Path()
          ..addOval(Rect.fromCircle(center: mc, radius: 12.2));
        final moonCut = Path()
          ..addOval(Rect.fromCircle(center: mc.translate(5.2, -2.2), radius: 10.8));
        final crescent = Path.combine(PathOperation.difference, moonOuter, moonCut);
        canvas.drawPath(
          crescent,
          Paint()
            ..shader = const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFFFFFFFF), Color(0xFFD5E9FF), Color(0xFFF6DFB0)],
            ).createShader(Rect.fromCircle(center: mc, radius: 13)),
        );
        final ripple = Paint()
          ..strokeCap = StrokeCap.round
          ..strokeWidth = 1.25;
        for (var i = 0; i < 4; i++) {
          final ry = h * (0.66 + i * 0.075);
          final rw = 42.0 - i * 7.0;
          ripple.color = DnkColors.moon.withValues(alpha: 0.24 - i * 0.04);
          canvas.drawLine(
            Offset(mc.dx - rw * 0.5, ry),
            Offset(mc.dx + rw * 0.5, ry),
            ripple,
          );
        }
        break;

      case LobbyArtMotif.acousticStrings:
        // Concentric warm acoustic soundhole rings + sweeping guitar strings
        final ac = Offset(w * 0.88, h * 0.54);
        final ringPaint = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.1;
        for (var i = 0; i < 4; i++) {
          ringPaint.color = DnkColors.goldBright.withValues(alpha: 0.22 - i * 0.04);
          canvas.drawCircle(ac, 18.0 + i * 16.0, ringPaint);
        }
        final strPaint = Paint()
          ..strokeWidth = 0.75
          ..color = const Color(0xFFFFE1A8).withValues(alpha: 0.16);
        for (var i = 0; i < 4; i++) {
          final offset = (i - 1.5) * 6.5;
          canvas.drawLine(
            Offset(w * 0.45, h + offset),
            Offset(w + 10, h * 0.12 + offset),
            strPaint,
          );
        }
        break;

      case LobbyArtMotif.ancientPeaks:
        // Layered misty Vietnamese mountain ink ridges + jade moon halo
        final pc = Offset(w * 0.80, h * 0.30);
        canvas.drawCircle(
          pc,
          24,
          Paint()
            ..blendMode = BlendMode.plus
            ..shader = ui.Gradient.radial(
              pc,
              24,
              [
                const Color(0xFFA7F4DE).withValues(alpha: 0.28),
                Colors.transparent,
              ],
            ),
        );
        canvas.drawCircle(
          pc,
          10,
          Paint()..color = const Color(0xFFE7FFF7).withValues(alpha: 0.55),
        );
        final mtn1 = Path()
          ..moveTo(w * 0.38, h)
          ..quadraticBezierTo(w * 0.56, h * 0.46, w * 0.74, h * 0.72)
          ..quadraticBezierTo(w * 0.88, h * 0.40, w + 6, h * 0.68)
          ..lineTo(w + 6, h)
          ..close();
        canvas.drawPath(
          mtn1,
          Paint()..color = const Color(0xFF0A1D22).withValues(alpha: 0.58),
        );
        final mtn2 = Path()
          ..moveTo(w * 0.54, h)
          ..quadraticBezierTo(w * 0.74, h * 0.56, w * 0.90, h * 0.76)
          ..quadraticBezierTo(w * 0.98, h * 0.62, w + 6, h * 0.80)
          ..lineTo(w + 6, h)
          ..close();
        canvas.drawPath(
          mtn2,
          Paint()..color = const Color(0xFF09141A).withValues(alpha: 0.74),
        );
        break;

      case LobbyArtMotif.sereneAurora:
        // Graceful aurora light ribbon + concentric water circles
        final ribbon = Path()
          ..moveTo(w * 0.24, h * 0.12)
          ..cubicTo(w * 0.52, h * 0.42, w * 0.72, h * 0.06, w + 10, h * 0.44)
          ..lineTo(w + 10, h * 0.64)
          ..cubicTo(w * 0.72, h * 0.26, w * 0.52, h * 0.62, w * 0.24, h * 0.30)
          ..close();
        canvas.drawPath(
          ribbon,
          Paint()
            ..blendMode = BlendMode.plus
            ..shader = LinearGradient(
              colors: [
                Colors.transparent,
                visual.glowPrimary.withValues(alpha: 0.16),
                visual.glowSecondary.withValues(alpha: 0.14),
                Colors.transparent,
              ],
            ).createShader(Rect.fromLTWH(w * 0.2, 0, w * 0.8, h)),
        );
        break;

      case LobbyArtMotif.mysticTwilight:
        // True transparent mystic crescent + violet-gold wisp arcs
        final ec = Offset(w * 0.84, h * 0.34);
        final mysticOuter = Path()
          ..addOval(Rect.fromCircle(center: ec, radius: 12.5));
        final mysticCut = Path()
          ..addOval(Rect.fromCircle(center: ec.translate(-5.2, -2.0), radius: 11.2));
        final mysticCrescent =
            Path.combine(PathOperation.difference, mysticOuter, mysticCut);
        canvas.drawPath(
          mysticCrescent,
          Paint()..color = const Color(0xFFE7DAFF).withValues(alpha: 0.72),
        );
        final wisp = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.4
          ..color = const Color(0xFFC59BFF).withValues(alpha: 0.18);
        canvas.drawArc(
          Rect.fromCenter(center: Offset(w * 0.78, h * 0.68), width: w * 0.58, height: h * 0.7),
          math.pi * 1.05,
          math.pi * 0.68,
          false,
          wisp,
        );
        break;

      case LobbyArtMotif.lofiWindow:
        // Signature DNK subtle golden arch silhouette + subtle equalizer skyline
        final archW = featuredStrip ? 74.0 : 62.0;
        final archH = h * 0.78;
        final archLeft = w - archW - 14;
        final archTop = h * 0.16;
        final r = archW * 0.5;
        final arch = Path()
          ..moveTo(archLeft, archTop + archH)
          ..lineTo(archLeft, archTop + r)
          ..arcToPoint(Offset(archLeft + archW, archTop + r), radius: Radius.circular(r))
          ..lineTo(archLeft + archW, archTop + archH)
          ..close();
        canvas.drawPath(
          arch,
          Paint()
            ..shader = LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                visual.glowSecondary.withValues(alpha: 0.18),
                visual.glowPrimary.withValues(alpha: 0.06),
                Colors.transparent,
              ],
            ).createShader(Rect.fromLTWH(archLeft, archTop, archW, archH)),
        );
        canvas.drawPath(
          arch,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.0
            ..color = DnkColors.goldBright.withValues(alpha: 0.24),
        );
        break;

      case LobbyArtMotif.prismVelvet:
        // Sweeping luminous golden-rose velvet sound arcs
        final arcPaint = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.25;
        for (var i = 0; i < 3; i++) {
          arcPaint.color = (i == 1 ? visual.glowSecondary : visual.glowPrimary)
              .withValues(alpha: 0.20 - i * 0.04);
          canvas.drawArc(
            Rect.fromCircle(center: Offset(w * 0.92, h * 0.50), radius: 28.0 + i * 20.0),
            math.pi * 0.65,
            math.pi * 0.75,
            false,
            arcPaint,
          );
        }
        break;
    }
  }

  @override
  bool shouldRepaint(covariant _LobbyAmbientArtPainter old) =>
      old.visual != visual ||
      old.seed != seed ||
      old.isTop1 != isTop1 ||
      old.featuredStrip != featuredStrip;
}
