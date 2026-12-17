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
/// live rings, Top 1 shimmer badges, and featured live strip posters.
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
/// icon, warm tag tint, and decorative illustration motif) for every live radio
/// category.
class LobbyTopicVisual {
  const LobbyTopicVisual({
    required this.icon,
    required this.bgStops,
    required this.glowPrimary,
    required this.glowSecondary,
    required this.chipAccent,
    required this.tagFill,
    required this.motif,
  });

  final IconData icon;
  final List<Color> bgStops;
  final Color glowPrimary;
  final Color glowSecondary;
  final Color chipAccent;
  final Color tagFill;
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
    bgStops: [Color(0xFF3E1B4B), Color(0xFF21112E), Color(0xFF422126)],
    glowPrimary: Color(0xFFF3BF68),
    glowSecondary: Color(0xFFFF72A8),
    chipAccent: Color(0xFFFFE09E),
    tagFill: Color(0xFFB38628),
    motif: LobbyArtMotif.prismVelvet,
  );

  static const Map<String, LobbyTopicVisual> _byCode = {
    'bolero': LobbyTopicVisual(
      icon: Icons.favorite_rounded,
      bgStops: [Color(0xFF561836), Color(0xFF281024), Color(0xFF4E2616)],
      glowPrimary: Color(0xFFFFB262),
      glowSecondary: Color(0xFFFF5E8E),
      chipAccent: Color(0xFFFFD8A4),
      tagFill: Color(0xFFC2812D),
      motif: LobbyArtMotif.boleroLanterns,
    ),
    'tam_su': LobbyTopicVisual(
      icon: Icons.nightlight_round,
      bgStops: [Color(0xFF1E2258), Color(0xFF1D143B), Color(0xFF3F2046)],
      glowPrimary: Color(0xFFA7CEFF),
      glowSecondary: Color(0xFFFFC074),
      chipAccent: Color(0xFFFFE5A8),
      tagFill: Color(0xFFB58C29),
      motif: LobbyArtMotif.moonlitSea,
    ),
    'acoustic': LobbyTopicVisual(
      icon: Icons.music_note_rounded,
      bgStops: [Color(0xFF522814), Color(0xFF241320), Color(0xFF462415)],
      glowPrimary: Color(0xFFFFC96E),
      glowSecondary: Color(0xFFF0804E),
      chipAccent: Color(0xFFFFE2A8),
      tagFill: Color(0xFFC48629),
      motif: LobbyArtMotif.acousticStrings,
    ),
    'nhac_co_phong': LobbyTopicVisual(
      icon: Icons.temple_buddhist_rounded,
      bgStops: [Color(0xFF124144), Color(0xFF152033), Color(0xFF3A281A)],
      glowPrimary: Color(0xFF84EBD2),
      glowSecondary: Color(0xFFF0C674),
      chipAccent: Color(0xFFAEF6E4),
      tagFill: Color(0xFF2A8A76),
      motif: LobbyArtMotif.ancientPeaks,
    ),
    'chua_lanh': LobbyTopicVisual(
      icon: Icons.spa_rounded,
      bgStops: [Color(0xFF15433E), Color(0xFF191E38), Color(0xFF342244)],
      glowPrimary: Color(0xFF82F0D6),
      glowSecondary: Color(0xFFD6A8FF),
      chipAccent: Color(0xFFB8FBE8),
      tagFill: Color(0xFFA7922B),
      motif: LobbyArtMotif.sereneAurora,
    ),
    'ke_chuyen_ma': LobbyTopicVisual(
      icon: Icons.auto_stories_rounded,
      bgStops: [Color(0xFF3A1B5C), Color(0xFF16102B), Color(0xFF2E1844)],
      glowPrimary: Color(0xFFC998FF),
      glowSecondary: Color(0xFF7CB2FF),
      chipAccent: Color(0xFFE2CAFF),
      tagFill: Color(0xFF7B4CA8),
      motif: LobbyArtMotif.mysticTwilight,
    ),
    'chill': LobbyTopicVisual(
      icon: Icons.headphones_rounded,
      bgStops: [Color(0xFF1A3264), Color(0xFF1A173B), Color(0xFF3E224C)],
      glowPrimary: Color(0xFF82C2FF),
      glowSecondary: Color(0xFFFFB673),
      chipAccent: Color(0xFFB8DCFF),
      tagFill: Color(0xFF9F842F),
      motif: LobbyArtMotif.lofiWindow,
    ),
    'hoc_bai': LobbyTopicVisual(
      icon: Icons.menu_book_rounded,
      bgStops: [Color(0xFF473315), Color(0xFF211A34), Color(0xFF392B19)],
      glowPrimary: Color(0xFFFFD178),
      glowSecondary: Color(0xFF92BCFF),
      chipAccent: Color(0xFFFFE4A6),
      tagFill: Color(0xFFB88E2B),
      motif: LobbyArtMotif.lofiWindow,
    ),
    'lgbt': LobbyTopicVisual(
      icon: Icons.diversity_1_rounded,
      bgStops: [Color(0xFF541C4C), Color(0xFF24153D), Color(0xFF452136)],
      glowPrimary: Color(0xFFFF84C0),
      glowSecondary: Color(0xFF8CD9FF),
      chipAccent: Color(0xFFFFC0DF),
      tagFill: Color(0xFFB8548B),
      motif: LobbyArtMotif.prismVelvet,
    ),
    'khac': _fallback,
  };

  static LobbyTopicVisual of(String? rawTopic) {
    final canonical = LiveCategories.byCode(rawTopic)?.code ??
        (rawTopic ?? '').trim().toLowerCase();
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

/// Photo-first full-bleed luxury backdrop for lobby room cards and featured
/// live posters.
///
/// * When the DJ attached a room cover photo (`room.coverUrl` / `dj.coverUrl`),
///   renders it crisp and vibrant full-bleed (`BoxFit.cover`, `cacheWidth: 640`,
///   ZERO heavy blur!) with a smooth left-to-right dark-velvet scrim so the
///   photo shines clearly across center/right while text pops sharply on left.
/// * When no cover photo is set (or while loading), paints a lush, decorative
///   topic illustration with glowing lanterns, moonlit waves, blossom petals,
///   and delicate ornamental golden-rose corner filigree — ZERO `MaskFilter.blur`
///   and ZERO `BackdropFilter`.
class LobbyRoomBackdrop extends StatelessWidget {
  const LobbyRoomBackdrop({
    super.key,
    required this.room,
    this.isTop1 = false,
    this.featuredPoster = false,
    this.cleanCover = false,
    this.cacheWidth = 640,
  });

  final Room room;
  final bool isTop1;
  final bool featuredPoster;
  final bool cleanCover;
  final int cacheWidth;

  @override
  Widget build(BuildContext context) {
    final visual = LobbyTopicVisuals.of(room.topic);
    final resolvedUrl = resolveRoomBackdropUrl(context, room);
    final seed = room.id.hashCode ^ (room.title.hashCode * 31);

    final Widget decorativeIllustration = CustomPaint(
      painter: _LobbyDecorativeArtPainter(
        visual: visual,
        seed: seed,
        isTop1: isTop1,
        featuredPoster: featuredPoster,
      ),
      child: const SizedBox.expand(),
    );

    final Widget cornerFiligree = IgnorePointer(
      child: CustomPaint(
        painter: _OrnamentalCornerFiligreePainter(
          accent: isTop1 ? DnkColors.goldGlow : visual.chipAccent,
          isTop1: isTop1,
        ),
        child: const SizedBox.expand(),
      ),
    );

    if (resolvedUrl == null || resolvedUrl.isEmpty) {
      return Stack(
        fit: StackFit.expand,
        children: [
          decorativeIllustration,
          if (!cleanCover)
            _PhotoEditorialScrim(
              hasPhoto: false,
              isTop1: isTop1,
              featuredPoster: featuredPoster,
            ),
          if (!cleanCover) cornerFiligree,
        ],
      );
    }

    final Widget photoLayer;
    if (resolvedUrl.startsWith('asset://')) {
      photoLayer = Image.asset(
        resolvedUrl.substring('asset://'.length),
        fit: BoxFit.cover,
        alignment: Alignment.center,
        cacheWidth: cacheWidth,
        filterQuality: FilterQuality.medium,
        errorBuilder: (_, _, _) => decorativeIllustration,
      );
    } else {
      photoLayer = CachedNetworkImage(
        imageUrl: resolvedUrl,
        fit: BoxFit.cover,
        alignment: Alignment.center,
        memCacheWidth: cacheWidth,
        fadeInDuration: const Duration(milliseconds: 160),
        placeholder: (_, _) => decorativeIllustration,
        errorWidget: (_, _, _) => decorativeIllustration,
      );
    }

    return Stack(
      fit: StackFit.expand,
      children: [
        decorativeIllustration,
        photoLayer,
        if (cleanCover)
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Color(0x2806040C),
                  Colors.transparent,
                  Color(0x5506040C),
                ],
                stops: [0.0, 0.5, 1.0],
              ),
            ),
          )
        else ...[
          _PhotoEditorialScrim(
            hasPhoto: true,
            isTop1: isTop1,
            featuredPoster: featuredPoster,
          ),
          cornerFiligree,
        ],
      ],
    );
  }
}

class _PhotoEditorialScrim extends StatelessWidget {
  const _PhotoEditorialScrim({
    required this.hasPhoto,
    required this.isTop1,
    required this.featuredPoster,
  });

  final bool hasPhoto;
  final bool isTop1;
  final bool featuredPoster;

  @override
  Widget build(BuildContext context) {
    if (featuredPoster) {
      return Stack(
        fit: StackFit.expand,
        children: [
          // Keep upper 58% of the poster photo crystal-clear and luminous; fade
          // smoothly into rich dark velvet ONLY across the bottom caption band.
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  const Color(0xFF0A0612).withValues(alpha: hasPhoto ? 0.24 : 0.08),
                  Colors.transparent,
                  const Color(0xFF0C0716).withValues(alpha: hasPhoto ? 0.56 : 0.36),
                  const Color(0xFF090611).withValues(alpha: hasPhoto ? 0.92 : 0.84),
                ],
                stops: const [0.0, 0.38, 0.72, 1.0],
              ),
            ),
          ),
          const _TopGlassSheen(),
        ],
      );
    }

    return Stack(
      fit: StackFit.expand,
      children: [
        // Photo-first left-to-right scrim: crisp readable velvet behind avatar &
        // title on left, transitioning quickly to clear vibrant photo on right!
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.centerLeft,
              end: Alignment.centerRight,
              colors: hasPhoto
                  ? [
                      const Color(0xFF0B0714).withValues(alpha: 0.72),
                      const Color(0xFF0D0817).withValues(alpha: 0.42),
                      const Color(0xFF0D0817).withValues(alpha: 0.14),
                      const Color(0xFF0D0817).withValues(alpha: 0.24),
                    ]
                  : [
                      const Color(0xFF0D0817).withValues(alpha: 0.38),
                      const Color(0xFF0E0919).withValues(alpha: 0.14),
                      Colors.transparent,
                      const Color(0xFF0D0817).withValues(alpha: 0.12),
                    ],
              stops: const [0.0, 0.46, 0.78, 1.0],
            ),
          ),
        ),
        // Subtle bottom grounding tint so sparkling stats pop with zero glare
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                const Color(0xFF0A0612).withValues(alpha: hasPhoto ? 0.14 : 0.04),
                Colors.transparent,
                const Color(0xFF090611).withValues(alpha: hasPhoto ? 0.48 : 0.34),
              ],
              stops: const [0.0, 0.56, 1.0],
            ),
          ),
        ),
        if (isTop1)
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(
                center: const Alignment(0.94, -0.90),
                radius: 1.0,
                colors: [
                  DnkColors.goldGlow.withValues(alpha: hasPhoto ? 0.18 : 0.28),
                  DnkColors.gold.withValues(alpha: 0.05),
                  Colors.transparent,
                ],
                stops: const [0.0, 0.44, 1.0],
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
              Colors.white.withValues(alpha: 0.24),
              DnkColors.goldGlow.withValues(alpha: 0.30),
              Colors.white.withValues(alpha: 0.0),
            ],
            stops: const [0.0, 0.28, 0.72, 1.0],
          ),
        ),
      ),
    );
  }
}

/// Delicate hand-crafted golden-rose ornamental corner flourishes and diamond
/// star glints framing every live card like a boutique jewel box.
class _OrnamentalCornerFiligreePainter extends CustomPainter {
  const _OrnamentalCornerFiligreePainter({
    required this.accent,
    required this.isTop1,
  });

  final Color accent;
  final bool isTop1;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final alpha = isTop1 ? 0.44 : 0.24;
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = isTop1 ? 1.05 : 0.85
      ..strokeCap = StrokeCap.round
      ..color = accent.withValues(alpha: alpha);

    // Top-right curved botanical corner flourish
    final tr = Path()
      ..moveTo(w - 28, 6)
      ..quadraticBezierTo(w - 9, 6, w - 6, 24);
    canvas.drawPath(tr, stroke);
    final trInner = Path()
      ..moveTo(w - 20, 10)
      ..quadraticBezierTo(w - 11, 10, w - 10, 18);
    canvas.drawPath(
      trInner,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.65
        ..strokeCap = StrokeCap.round
        ..color = accent.withValues(alpha: alpha * 0.65),
    );

    // Bottom-left gentle mirrored flourish
    final bl = Path()
      ..moveTo(6, h - 22)
      ..quadraticBezierTo(6, h - 7, 24, h - 6);
    canvas.drawPath(bl, stroke);

    // Tiny 4-point starlight diamond glint near top-right flourish
    _drawStarGlint(
      canvas,
      Offset(w - 14, 14),
      isTop1 ? 3.8 : 2.8,
      accent.withValues(alpha: isTop1 ? 0.72 : 0.42),
    );
  }

  void _drawStarGlint(Canvas canvas, Offset c, double r, Color color) {
    final p = Path()
      ..moveTo(c.dx, c.dy - r)
      ..quadraticBezierTo(c.dx, c.dy, c.dx + r, c.dy)
      ..quadraticBezierTo(c.dx, c.dy, c.dx, c.dy + r)
      ..quadraticBezierTo(c.dx, c.dy, c.dx - r, c.dy)
      ..quadraticBezierTo(c.dx, c.dy, c.dx, c.dy - r)
      ..close();
    canvas.drawPath(p, Paint()..color = color);
  }

  @override
  bool shouldRepaint(covariant _OrnamentalCornerFiligreePainter old) =>
      old.accent != accent || old.isTop1 != isTop1;
}

/// Rich, lush decorative topic illustration rendered whenever a room has no
/// custom cover photo. Uses pure multi-stop gradients and crisp vector artwork
/// (ZERO `MaskFilter.blur`, ZERO `BackdropFilter`) for silky 60 FPS scrolling.
class _LobbyDecorativeArtPainter extends CustomPainter {
  const _LobbyDecorativeArtPainter({
    required this.visual,
    required this.seed,
    required this.isTop1,
    required this.featuredPoster,
  });

  final LobbyTopicVisual visual;
  final int seed;
  final bool isTop1;
  final bool featuredPoster;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final w = size.width;
    final h = size.height;

    // 1. Rich luminous twilight canvas base
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: visual.bgStops,
          stops: const [0.0, 0.50, 1.0],
        ).createShader(rect),
    );

    // 2. Sweeping diagonal golden-hour silk atmosphere beam
    final beam = Path()
      ..moveTo(w * 0.34, 0)
      ..lineTo(w * 0.74, 0)
      ..lineTo(w * 0.56, h)
      ..lineTo(w * 0.16, h)
      ..close();
    canvas.drawPath(
      beam,
      Paint()
        ..blendMode = BlendMode.plus
        ..shader = LinearGradient(
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
          colors: [
            visual.glowPrimary.withValues(alpha: 0.16),
            visual.glowSecondary.withValues(alpha: 0.06),
            Colors.transparent,
          ],
        ).createShader(rect),
    );

    // 3. Primary radiant focal bloom (upper-right)
    final focalA = Offset(
      w * (featuredPoster ? 0.72 : 0.80),
      h * (featuredPoster ? 0.26 : 0.24),
    );
    final radiusA = math.max(w, h) * 0.76;
    canvas.drawCircle(
      focalA,
      radiusA,
      Paint()
        ..blendMode = BlendMode.plus
        ..shader = ui.Gradient.radial(
          focalA,
          radiusA,
          [
            visual.glowPrimary.withValues(alpha: isTop1 ? 0.42 : 0.34),
            visual.glowPrimary.withValues(alpha: 0.12),
            Colors.transparent,
          ],
          const [0.0, 0.48, 1.0],
        ),
    );

    // 4. Secondary counter-bloom (lower-center warmth)
    final focalB = Offset(w * 0.52, h * 0.96);
    final radiusB = math.max(w, h) * 0.56;
    canvas.drawCircle(
      focalB,
      radiusB,
      Paint()
        ..blendMode = BlendMode.plus
        ..shader = ui.Gradient.radial(
          focalB,
          radiusB,
          [
            visual.glowSecondary.withValues(alpha: 0.28),
            visual.glowSecondary.withValues(alpha: 0.08),
            Colors.transparent,
          ],
          const [0.0, 0.52, 1.0],
        ),
    );

    // 5. Lush topic-specific decorated stage illustration
    _paintMotif(canvas, size);

    // 6. Floating translucent blossom petals & warm bokeh orbs
    final rnd = math.Random(seed);
    final orbPaint = Paint()..blendMode = BlendMode.plus;
    for (var i = 0; i < 8; i++) {
      final ox = w * (0.40 + rnd.nextDouble() * 0.56);
      final oy = h * (0.08 + rnd.nextDouble() * 0.82);
      final or = 6.0 + rnd.nextDouble() * 16.0;
      final col = i.isEven ? visual.glowPrimary : visual.glowSecondary;
      orbPaint.shader = ui.Gradient.radial(
        Offset(ox, oy),
        or,
        [
          col.withValues(alpha: 0.20),
          col.withValues(alpha: 0.06),
          Colors.transparent,
        ],
        const [0.0, 0.55, 1.0],
      );
      canvas.drawCircle(Offset(ox, oy), or, orbPaint);
    }

    // Crisp micro-stars + 4-point sparkles
    final starPaint = Paint()..blendMode = BlendMode.plus;
    for (var i = 0; i < 16; i++) {
      final sx = w * (0.08 + rnd.nextDouble() * 0.88);
      final sy = h * (0.06 + rnd.nextDouble() * 0.72);
      final sr = 0.7 + rnd.nextDouble() * 1.25;
      final alpha = 0.28 + rnd.nextDouble() * 0.52;
      if (i % 5 == 0) {
        _drawSparkle(
          canvas,
          Offset(sx, sy),
          sr * 3.0,
          const Color(0xFFFFF6DE).withValues(alpha: alpha),
        );
      } else {
        starPaint.color = const Color(0xFFFFF4DC).withValues(alpha: alpha);
        canvas.drawCircle(Offset(sx, sy), sr, starPaint);
      }
    }
  }

  void _drawSparkle(Canvas canvas, Offset c, double r, Color color) {
    final p = Path()
      ..moveTo(c.dx, c.dy - r)
      ..quadraticBezierTo(c.dx, c.dy, c.dx + r, c.dy)
      ..quadraticBezierTo(c.dx, c.dy, c.dx, c.dy + r)
      ..quadraticBezierTo(c.dx, c.dy, c.dx - r, c.dy)
      ..quadraticBezierTo(c.dx, c.dy, c.dx, c.dy - r)
      ..close();
    canvas.drawPath(p, Paint()..color = color);
  }

  void _drawLantern(Canvas canvas, Offset center, double scale, bool hanging) {
    if (hanging) {
      canvas.drawLine(
        Offset(center.dx, 0),
        Offset(center.dx, center.dy - 14 * scale),
        Paint()
          ..strokeWidth = 0.95
          ..color = DnkColors.goldBright.withValues(alpha: 0.45),
      );
    }
    canvas.drawCircle(
      center,
      30 * scale,
      Paint()
        ..blendMode = BlendMode.plus
        ..shader = ui.Gradient.radial(
          center,
          30 * scale,
          [
            const Color(0xFFFFD484).withValues(alpha: 0.42),
            const Color(0xFFFF6D8F).withValues(alpha: 0.14),
            Colors.transparent,
          ],
          const [0.0, 0.50, 1.0],
        ),
    );
    final body = Rect.fromCenter(
      center: center,
      width: 17 * scale,
      height: 22 * scale,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(body, Radius.circular(8.5 * scale)),
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFFFFF2C6), Color(0xFFF0A254), Color(0xFFB83E54)],
        ).createShader(body),
    );
    // Gold caps & delicate silk tassel
    final capPaint = Paint()..color = const Color(0xFF422218);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset(center.dx, body.top),
          width: 9 * scale,
          height: 2.6 * scale,
        ),
        const Radius.circular(2),
      ),
      capPaint,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset(center.dx, body.bottom),
          width: 8 * scale,
          height: 2.4 * scale,
        ),
        const Radius.circular(2),
      ),
      capPaint,
    );
    canvas.drawLine(
      Offset(center.dx, body.bottom + 1.5 * scale),
      Offset(center.dx, body.bottom + 9 * scale),
      Paint()
        ..strokeWidth = 1.1 * scale
        ..strokeCap = StrokeCap.round
        ..color = DnkColors.goldBright.withValues(alpha: 0.72),
    );
  }

  void _drawPetal(Canvas canvas, Offset c, double r, double angle, Color color) {
    canvas.save();
    canvas.translate(c.dx, c.dy);
    canvas.rotate(angle);
    final p = Path()
      ..moveTo(0, -r)
      ..cubicTo(r * 0.9, -r * 0.4, r * 0.8, r * 0.6, 0, r)
      ..cubicTo(-r * 0.8, r * 0.6, -r * 0.9, -r * 0.4, 0, -r)
      ..close();
    canvas.drawPath(p, Paint()..color = color);
    canvas.restore();
  }

  void _paintMotif(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final w = size.width;
    final h = size.height;

    switch (visual.motif) {
      case LobbyArtMotif.boleroLanterns:
        // Flowing golden melody waves
        final wavePaint = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.25
          ..color = DnkColors.goldBright.withValues(alpha: 0.24);
        for (var i = 0; i < 3; i++) {
          final p = Path();
          final yBase = h * (0.56 + i * 0.13);
          p.moveTo(w * 0.28, yBase);
          p.cubicTo(
            w * 0.50,
            yBase - 20 + i * 6,
            w * 0.76,
            yBase + 18 - i * 4,
            w + 10,
            yBase - 6,
          );
          canvas.drawPath(p, wavePaint);
        }
        // Pair of glowing Hội An silk lanterns at staggered depths
        _drawLantern(canvas, Offset(w * 0.84, h * 0.36), 1.05, true);
        _drawLantern(canvas, Offset(w * 0.68, h * 0.26), 0.72, true);
        // Drifting warm rose petals
        _drawPetal(canvas, Offset(w * 0.56, h * 0.62), 5.0, 0.5, const Color(0xFFFFA8C2).withValues(alpha: 0.44));
        _drawPetal(canvas, Offset(w * 0.76, h * 0.74), 4.2, -0.4, const Color(0xFFFFD0A0).withValues(alpha: 0.42));
        _drawPetal(canvas, Offset(w * 0.90, h * 0.68), 3.6, 0.9, const Color(0xFFFF88AC).withValues(alpha: 0.36));
        break;

      case LobbyArtMotif.moonlitSea:
        // Layered translucent twilight cloud ribbons
        final cloudPaint = Paint()
          ..blendMode = BlendMode.plus
          ..shader = LinearGradient(
            colors: [
              Colors.transparent,
              const Color(0xFFB4A0FF).withValues(alpha: 0.16),
              const Color(0xFFFFC884).withValues(alpha: 0.14),
              Colors.transparent,
            ],
          ).createShader(Rect.fromLTWH(w * 0.2, h * 0.18, w * 0.8, h * 0.5));
        final cloud = Path()
          ..moveTo(w * 0.28, h * 0.52)
          ..cubicTo(w * 0.46, h * 0.36, w * 0.68, h * 0.58, w + 8, h * 0.40)
          ..lineTo(w + 8, h * 0.60)
          ..cubicTo(w * 0.70, h * 0.72, w * 0.48, h * 0.54, w * 0.28, h * 0.64)
          ..close();
        canvas.drawPath(cloud, cloudPaint);

        // Distant calm horizon sea silhouette + glowing starlit wave shimmer
        final sea = Path()
          ..moveTo(0, h * 0.74)
          ..quadraticBezierTo(w * 0.48, h * 0.68, w, h * 0.73)
          ..lineTo(w, h)
          ..lineTo(0, h)
          ..close();
        canvas.drawPath(
          sea,
          Paint()
            ..shader = LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                const Color(0xFF1A1E44).withValues(alpha: 0.58),
                const Color(0xFF0D0D24).withValues(alpha: 0.78),
              ],
            ).createShader(Rect.fromLTWH(0, h * 0.68, w, h * 0.32)),
        );

        // Luminous transparent crescent moon
        final mc = Offset(w * 0.82, h * 0.28);
        canvas.drawCircle(
          mc,
          36,
          Paint()
            ..blendMode = BlendMode.plus
            ..shader = ui.Gradient.radial(
              mc,
              36,
              [
                const Color(0xFFD6EAFF).withValues(alpha: 0.44),
                const Color(0xFFA2C4FF).withValues(alpha: 0.14),
                Colors.transparent,
              ],
              const [0.0, 0.50, 1.0],
            ),
        );
        final moonOuter = Path()
          ..addOval(Rect.fromCircle(center: mc, radius: 13.5));
        final moonCut = Path()
          ..addOval(Rect.fromCircle(center: mc.translate(5.5, -2.4), radius: 11.8));
        canvas.drawPath(
          Path.combine(PathOperation.difference, moonOuter, moonCut),
          Paint()
            ..shader = const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFFFFFFFF), Color(0xFFD9ECFF), Color(0xFFFFE6B4)],
            ).createShader(Rect.fromCircle(center: mc, radius: 14)),
        );

        // Shimmering moonbeam wave reflections + floating golden sky lantern
        final ripple = Paint()
          ..strokeCap = StrokeCap.round
          ..strokeWidth = 1.4;
        for (var i = 0; i < 4; i++) {
          final ry = h * (0.75 + i * 0.06);
          final rw = 52.0 - i * 9.0;
          ripple.color = const Color(0xFFE6F2FF).withValues(alpha: 0.34 - i * 0.06);
          canvas.drawLine(
            Offset(mc.dx - rw * 0.5, ry),
            Offset(mc.dx + rw * 0.5, ry),
            ripple,
          );
        }
        _drawLantern(canvas, Offset(w * 0.62, h * 0.44), 0.66, false);
        _drawLantern(canvas, Offset(w * 0.92, h * 0.54), 0.52, false);
        break;

      case LobbyArtMotif.acousticStrings:
        // Warm amber stage spotlight cone from top-right
        final spot = Path()
          ..moveTo(w * 0.78, 0)
          ..lineTo(w + 10, 0)
          ..lineTo(w * 0.76, h)
          ..lineTo(w * 0.36, h)
          ..close();
        canvas.drawPath(
          spot,
          Paint()
            ..blendMode = BlendMode.plus
            ..shader = LinearGradient(
              begin: Alignment.topRight,
              end: Alignment.bottomLeft,
              colors: [
                const Color(0xFFFFD890).withValues(alpha: 0.24),
                const Color(0xFFE8864A).withValues(alpha: 0.08),
                Colors.transparent,
              ],
            ).createShader(rect),
        );
        // Concentric warm acoustic soundhole rings + golden guitar strings
        final ac = Offset(w * 0.86, h * 0.52);
        final ringPaint = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.25;
        for (var i = 0; i < 4; i++) {
          ringPaint.color = DnkColors.goldBright.withValues(alpha: 0.28 - i * 0.05);
          canvas.drawCircle(ac, 18.0 + i * 16.0, ringPaint);
        }
        final strPaint = Paint()
          ..strokeWidth = 0.85
          ..color = const Color(0xFFFFE5B0).withValues(alpha: 0.22);
        for (var i = 0; i < 4; i++) {
          final offset = (i - 1.5) * 6.5;
          canvas.drawLine(
            Offset(w * 0.42, h + offset),
            Offset(w + 10, h * 0.08 + offset),
            strPaint,
          );
        }
        break;

      case LobbyArtMotif.ancientPeaks:
        // Glowing jade full moon + drifting auspicious golden cloud + misty peaks
        final pc = Offset(w * 0.79, h * 0.28);
        canvas.drawCircle(
          pc,
          30,
          Paint()
            ..blendMode = BlendMode.plus
            ..shader = ui.Gradient.radial(
              pc,
              30,
              [
                const Color(0xFFB4F9E6).withValues(alpha: 0.36),
                const Color(0xFF7CE6CE).withValues(alpha: 0.12),
                Colors.transparent,
              ],
              const [0.0, 0.52, 1.0],
            ),
        );
        canvas.drawCircle(
          pc,
          12,
          Paint()..color = const Color(0xFFEDFFF9).withValues(alpha: 0.72),
        );
        final mtn1 = Path()
          ..moveTo(w * 0.32, h)
          ..quadraticBezierTo(w * 0.52, h * 0.42, w * 0.72, h * 0.70)
          ..quadraticBezierTo(w * 0.87, h * 0.36, w + 6, h * 0.66)
          ..lineTo(w + 6, h)
          ..close();
        canvas.drawPath(
          mtn1,
          Paint()..color = const Color(0xFF0B2429).withValues(alpha: 0.62),
        );
        final mtn2 = Path()
          ..moveTo(w * 0.50, h)
          ..quadraticBezierTo(w * 0.72, h * 0.54, w * 0.89, h * 0.74)
          ..quadraticBezierTo(w * 0.98, h * 0.58, w + 6, h * 0.78)
          ..lineTo(w + 6, h)
          ..close();
        canvas.drawPath(
          mtn2,
          Paint()..color = const Color(0xFF09181F).withValues(alpha: 0.78),
        );
        _drawPetal(canvas, Offset(w * 0.64, h * 0.38), 4.6, 0.6, const Color(0xFFFFC8D8).withValues(alpha: 0.52));
        _drawPetal(canvas, Offset(w * 0.88, h * 0.48), 4.0, -0.5, const Color(0xFFFFE2C8).withValues(alpha: 0.46));
        break;

      case LobbyArtMotif.sereneAurora:
        // Sweeping emerald-lavender aurora curtain + lotus pond shimmer
        final ribbon = Path()
          ..moveTo(w * 0.22, h * 0.10)
          ..cubicTo(w * 0.52, h * 0.44, w * 0.72, h * 0.04, w + 10, h * 0.42)
          ..lineTo(w + 10, h * 0.66)
          ..cubicTo(w * 0.72, h * 0.28, w * 0.52, h * 0.64, w * 0.22, h * 0.32)
          ..close();
        canvas.drawPath(
          ribbon,
          Paint()
            ..blendMode = BlendMode.plus
            ..shader = LinearGradient(
              colors: [
                Colors.transparent,
                visual.glowPrimary.withValues(alpha: 0.24),
                visual.glowSecondary.withValues(alpha: 0.20),
                Colors.transparent,
              ],
            ).createShader(Rect.fromLTWH(w * 0.2, 0, w * 0.8, h)),
        );
        final pondRing = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.0
          ..color = visual.glowPrimary.withValues(alpha: 0.24);
        canvas.drawOval(
          Rect.fromCenter(center: Offset(w * 0.78, h * 0.78), width: 64, height: 18),
          pondRing,
        );
        canvas.drawOval(
          Rect.fromCenter(center: Offset(w * 0.78, h * 0.78), width: 38, height: 10),
          pondRing,
        );
        _drawPetal(canvas, Offset(w * 0.78, h * 0.74), 5.0, 0.2, const Color(0xFFFFBCD6).withValues(alpha: 0.52));
        _drawPetal(canvas, Offset(w * 0.68, h * 0.48), 4.2, -0.6, const Color(0xFFB4F9E6).withValues(alpha: 0.45));
        break;

      case LobbyArtMotif.mysticTwilight:
        final ec = Offset(w * 0.83, h * 0.30);
        canvas.drawCircle(
          ec,
          28,
          Paint()
            ..blendMode = BlendMode.plus
            ..shader = ui.Gradient.radial(
              ec,
              28,
              [
                const Color(0xFFD5B4FF).withValues(alpha: 0.32),
                Colors.transparent,
              ],
            ),
        );
        final mysticOuter = Path()
          ..addOval(Rect.fromCircle(center: ec, radius: 13.0));
        final mysticCut = Path()
          ..addOval(Rect.fromCircle(center: ec.translate(-5.2, -2.0), radius: 11.4));
        canvas.drawPath(
          Path.combine(PathOperation.difference, mysticOuter, mysticCut),
          Paint()..color = const Color(0xFFECE2FF).withValues(alpha: 0.80),
        );
        final wisp = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..color = const Color(0xFFC9A2FF).withValues(alpha: 0.24);
        canvas.drawArc(
          Rect.fromCenter(center: Offset(w * 0.76, h * 0.68), width: w * 0.56, height: h * 0.68),
          math.pi * 1.05,
          math.pi * 0.68,
          false,
          wisp,
        );
        break;

      case LobbyArtMotif.lofiWindow:
        // Signature DNK golden arched window streaming warm twilight rays
        final archW = featuredPoster ? 72.0 : 62.0;
        final archH = h * 0.78;
        final archLeft = w - archW - 14;
        final archTop = h * 0.14;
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
                visual.glowSecondary.withValues(alpha: 0.28),
                visual.glowPrimary.withValues(alpha: 0.10),
                Colors.transparent,
              ],
            ).createShader(Rect.fromLTWH(archLeft, archTop, archW, archH)),
        );
        canvas.drawPath(
          arch,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.15
            ..color = DnkColors.goldBright.withValues(alpha: 0.34),
        );
        _drawPetal(canvas, Offset(w * 0.62, h * 0.34), 4.6, 0.5, const Color(0xFFFFD6B4).withValues(alpha: 0.45));
        _drawPetal(canvas, Offset(w * 0.70, h * 0.66), 4.0, -0.4, const Color(0xFFA8D4FF).withValues(alpha: 0.42));
        break;

      case LobbyArtMotif.prismVelvet:
        final arcPaint = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.4;
        for (var i = 0; i < 3; i++) {
          arcPaint.color = (i == 1 ? visual.glowSecondary : visual.glowPrimary)
              .withValues(alpha: 0.28 - i * 0.05);
          canvas.drawArc(
            Rect.fromCircle(center: Offset(w * 0.90, h * 0.50), radius: 28.0 + i * 20.0),
            math.pi * 0.65,
            math.pi * 0.75,
            false,
            arcPaint,
          );
        }
        _drawPetal(canvas, Offset(w * 0.68, h * 0.36), 5.0, 0.4, const Color(0xFFFFB2D8).withValues(alpha: 0.46));
        _drawPetal(canvas, Offset(w * 0.80, h * 0.68), 4.2, -0.5, const Color(0xFFFFE0A0).withValues(alpha: 0.44));
        break;
    }
  }

  @override
  bool shouldRepaint(covariant _LobbyDecorativeArtPainter old) =>
      old.visual != visual ||
      old.seed != seed ||
      old.isTop1 != isTop1 ||
      old.featuredPoster != featuredPoster;
}
