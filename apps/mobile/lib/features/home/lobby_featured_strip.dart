import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../core/app_services.dart';
import '../../core/models/models.dart';
import '../../core/state/live_presence_state.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/common.dart';
import '../common/motion.dart';
import '../live/live_pro_api.dart';
import '../vip/vip_badge.dart';
import 'lobby_backdrop_art.dart';

bool _reduceMotion(BuildContext context) =>
    MediaQuery.maybeDisableAnimationsOf(context) ?? false;

String? _resolveAvatarUrl(BuildContext context, String? raw) {
  final trimmed = (raw ?? '').trim();
  if (trimmed.isEmpty) return null;
  if (trimmed.startsWith('asset://')) return trimmed;
  try {
    return context.api.absoluteUrl(trimmed);
  } catch (_) {
    return trimmed;
  }
}

String _compactCount(int n) {
  if (n >= 1000000) return '${(n / 1000000).toStringAsFixed(1)}M';
  if (n >= 1000) return '${(n / 1000).toStringAsFixed(1)}K';
  return '$n';
}

/// Flagship horizontal live showcase strip at the top of the Lobby.
///
/// Renders active live rooms as cinematic editorial cards with smooth horizontal
/// snapping, full-bleed cover/painterly twilight backdrops, crisp animated live
/// equalizer pills, glowing DJ avatar rings, VIP badges, and live listener
/// counts. Zero `MaskFilter.blur`, zero `BackdropFilter`, wrapped in
/// `RepaintBoundary` for steady 60 FPS scrolling.
class LobbyFeaturedLiveStrip extends StatefulWidget {
  const LobbyFeaturedLiveStrip({
    super.key,
    required this.rooms,
    required this.onOpenRoom,
  });

  final List<Room> rooms;
  final ValueChanged<Room> onOpenRoom;

  @override
  State<LobbyFeaturedLiveStrip> createState() => _LobbyFeaturedLiveStripState();
}

class _LobbyFeaturedLiveStripState extends State<LobbyFeaturedLiveStrip> {
  PageController? _pageController;
  double _lastFraction = -1;
  final ValueNotifier<int> _activePage = ValueNotifier<int>(0);

  PageController _controllerFor(double width) {
    final targetFraction = width < 375 ? 0.80 : (width > 420 ? 0.74 : 0.77);
    if (_pageController == null || (_lastFraction - targetFraction).abs() > 0.01) {
      final initial = _activePage.value
          .clamp(0, math.max(0, widget.rooms.length - 1))
          .toInt();
      _pageController?.dispose();
      _pageController = PageController(
        viewportFraction: targetFraction,
        initialPage: initial,
      );
      _lastFraction = targetFraction;
    }
    return _pageController!;
  }

  @override
  void dispose() {
    _pageController?.dispose();
    _activePage.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: LivePresence.instance,
      builder: (context, _) {
        final active = widget.rooms
            .where((r) => !LivePresence.instance.isRoomEnded(r.id))
            .take(8)
            .toList(growable: false);
        if (active.isEmpty) return const SizedBox.shrink();

        final reduce = _reduceMotion(context);
        return Padding(
          key: const ValueKey<String>('lobby-featured-live-strip'),
          padding: const EdgeInsets.only(top: 4, bottom: 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              // Editorial strip eyebrow header
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 2.5,
                      ),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(999),
                        gradient: const LinearGradient(
                          colors: [Color(0xFF3A1426), Color(0xFF241023)],
                        ),
                        border: Border.all(
                          color: DnkColors.live.withValues(alpha: 0.52),
                          width: 0.8,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          PulsingLiveDot(
                            size: 5,
                            color: DnkColors.live,
                          ),
                          const SizedBox(width: 4.5),
                          const Text(
                            'ON AIR',
                            style: TextStyle(
                              fontFamily: 'BeVietnamPro',
                              fontSize: 8.8,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 1.0,
                              color: Color(0xFFFF9DB4),
                              height: 1.05,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: LayoutBuilder(
                        builder: (context, c) => Row(
                          children: [
                            ConstrainedBox(
                              constraints: BoxConstraints(maxWidth: c.maxWidth),
                              child: const Text(
                                'Sân khấu nổi bật',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontFamily: 'BeVietnamPro',
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: -0.15,
                                  color: Color(0xFFFFF4DF),
                                ),
                              ),
                            ),
                            Expanded(
                              child: Container(
                                margin: const EdgeInsets.only(left: 10),
                                height: 1,
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    colors: [
                                      DnkColors.gold.withValues(alpha: 0.48),
                                      DnkColors.gold.withValues(alpha: 0.0),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7.5,
                        vertical: 2.5,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFF1A1326).withValues(alpha: 0.85),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: DnkColors.gold.withValues(alpha: 0.30),
                          width: 0.75,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          WaveEqualizer(
                            height: 8.5,
                            barCount: 3,
                            barWidth: 1.6,
                            gap: 1.4,
                            color: DnkColors.goldBright,
                            animate: !reduce,
                          ),
                          const SizedBox(width: 4.5),
                          Text(
                            '${active.length} live',
                            style: const TextStyle(
                              fontFamily: 'BeVietnamPro',
                              fontSize: 9.8,
                              fontWeight: FontWeight.w700,
                              color: DnkColors.goldBright,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),

              // Smooth snapping horizontal editorial cards
              LayoutBuilder(
                builder: (context, constraints) {
                  final controller = _controllerFor(constraints.maxWidth);
                  return SizedBox(
                    height: 154,
                    child: PageView.builder(
                      controller: controller,
                      padEnds: false,
                      physics: const BouncingScrollPhysics(
                        parent: PageScrollPhysics(),
                      ),
                      itemCount: active.length,
                      onPageChanged: (index) => _activePage.value = index,
                      itemBuilder: (context, index) {
                        final room = active[index];
                        return Padding(
                          padding: EdgeInsets.only(
                            left: index == 0 ? 14 : 5,
                            right: index == active.length - 1 ? 14 : 5,
                          ),
                          child: _FeaturedLiveCard(
                            room: room,
                            rank: index + 1,
                            onTap: () => widget.onOpenRoom(room),
                          ),
                        );
                      },
                    ),
                  );
                },
              ),

              // Sleek champagne-gold snap progress indicator
              if (active.length > 1) ...[
                const SizedBox(height: 8),
                ValueListenableBuilder<int>(
                  valueListenable: _activePage,
                  builder: (context, current, _) {
                    final clamped = current.clamp(0, active.length - 1);
                    return Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        for (var i = 0; i < active.length; i++)
                          AnimatedContainer(
                            duration: const Duration(milliseconds: 220),
                            curve: Curves.easeOutCubic,
                            margin: const EdgeInsets.symmetric(horizontal: 2.5),
                            width: i == clamped ? 18 : 5,
                            height: 4,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(999),
                              gradient: i == clamped
                                  ? const LinearGradient(
                                      colors: [
                                        Color(0xFFFFF0BE),
                                        DnkColors.gold,
                                      ],
                                    )
                                  : null,
                              color: i == clamped
                                  ? null
                                  : DnkColors.gold.withValues(alpha: 0.24),
                            ),
                          ),
                      ],
                    );
                  },
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}

class _FeaturedLiveCard extends StatelessWidget {
  const _FeaturedLiveCard({
    required this.room,
    required this.rank,
    required this.onTap,
  });

  final Room room;
  final int rank;
  final VoidCallback onTap;

  bool get _isHero => rank == 1;

  @override
  Widget build(BuildContext context) {
    final reduce = _reduceMotion(context);
    final topic = (room.topic ?? '').trim();
    final visual = LobbyTopicVisuals.of(topic);
    final vipTier = room.dj?.vipTier ?? 0;

    return Semantics(
      button: true,
      excludeSemantics: true,
      label:
          'Sân khấu nổi bật #$rank: ${room.title}, DJ ${room.dj?.displayName ?? 'DJ'}, ${room.listenerCount} người đang nghe.',
      child: PressableScale(
        onTap: onTap,
        scale: 0.98,
        child: RepaintBoundary(
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(22),
              gradient: _isHero
                  ? const LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        Color(0xFFFFF1BD),
                        Color(0xFFE3AE52),
                        Color(0xFF9F5D2B),
                        Color(0xFFF1C675),
                      ],
                    )
                  : LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        visual.chipAccent.withValues(alpha: 0.56),
                        DnkColors.gold.withValues(alpha: 0.22),
                        visual.glowSecondary.withValues(alpha: 0.36),
                      ],
                    ),
              boxShadow: [
                BoxShadow(
                  color: (_isHero ? DnkColors.gold : Colors.black)
                      .withValues(alpha: _isHero ? 0.24 : 0.38),
                  blurRadius: _isHero ? 16 : 12,
                  offset: const Offset(0, 5),
                ),
              ],
            ),
            padding: EdgeInsets.all(_isHero ? 1.35 : 1.0),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(_isHero ? 20.6 : 21.0),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  // 1. Full-bleed DJ cover photo OR bespoke ambient topic artwork
                  LobbyRoomBackdrop(
                    room: room,
                    isTop1: _isHero,
                    featuredStrip: true,
                  ),

                  // 2. Foreground editorial overlay
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 10, 12, 11),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Top bar: Glowing animated LIVE equalizer pill + listener count
                        Row(
                          children: [
                            _GlowingLiveWavePill(
                              animate: !reduce,
                              isHero: _isHero,
                              rank: rank,
                            ),
                            const Spacer(),
                            _FrostedListenerChip(count: room.listenerCount),
                          ],
                        ),

                        const Spacer(),

                        // Topic tag pill
                        if (topic.isNotEmpty) ...[
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7.5,
                              vertical: 2.5,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFF100A1B).withValues(alpha: 0.72),
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(
                                color: visual.chipAccent.withValues(alpha: 0.42),
                                width: 0.7,
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  visual.icon,
                                  size: 10,
                                  color: visual.chipAccent,
                                ),
                                const SizedBox(width: 4),
                                Flexible(
                                  child: Text(
                                    LiveCategories.labelOf(topic),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontFamily: 'BeVietnamPro',
                                      fontSize: 9.2,
                                      fontWeight: FontWeight.w700,
                                      color: visual.chipAccent,
                                      height: 1.05,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 6),
                        ],

                        // Bottom DJ + Title row
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            _StripDjAvatar(
                              user: room.dj,
                              isHero: _isHero,
                              animate: !reduce,
                            ),
                            const SizedBox(width: 9),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    room.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontFamily: 'BeVietnamPro',
                                      fontSize: 13.8,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: -0.15,
                                      height: 1.15,
                                      color: _isHero
                                          ? const Color(0xFFFFF8E8)
                                          : DnkColors.textPrimary,
                                      shadows: const [
                                        Shadow(
                                          color: Color(0xAA06030C),
                                          blurRadius: 6,
                                          offset: Offset(0, 1),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(height: 3),
                                  Row(
                                    children: [
                                      Flexible(
                                        child: Text(
                                          room.dj?.displayName ?? 'DJ',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontFamily: 'BeVietnamPro',
                                            fontSize: 11,
                                            fontWeight: FontWeight.w600,
                                            color: Color(0xFFE3D7EC),
                                          ),
                                        ),
                                      ),
                                      if (vipTier > 0) ...[
                                        const SizedBox(width: 5),
                                        VipBadge(level: vipTier, compact: true),
                                      ],
                                      if (room.likeTotal > 0) ...[
                                        const SizedBox(width: 6),
                                        const Icon(
                                          Icons.favorite_rounded,
                                          size: 10,
                                          color: DnkColors.heart,
                                        ),
                                        const SizedBox(width: 2),
                                        Text(
                                          _compactCount(room.likeTotal),
                                          style: const TextStyle(
                                            fontFamily: 'BeVietnamPro',
                                            fontSize: 10,
                                            fontWeight: FontWeight.w700,
                                            color: Color(0xFFD9C9E3),
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _GlowingLiveWavePill extends StatelessWidget {
  const _GlowingLiveWavePill({
    required this.animate,
    required this.isHero,
    required this.rank,
  });

  final bool animate;
  final bool isHero;
  final int rank;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(999),
        gradient: isHero
            ? const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFFFF5E85), Color(0xFFE62250), Color(0xFFB81845)],
              )
            : const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFFE8406C), Color(0xFFB91D48)],
              ),
        border: Border.all(
          color: const Color(0xFFFFC5D6).withValues(alpha: isHero ? 0.72 : 0.45),
          width: 0.75,
        ),
        boxShadow: [
          BoxShadow(
            color: DnkColors.live.withValues(alpha: 0.42),
            blurRadius: 10,
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          WaveEqualizer(
            height: 8.5,
            barCount: 3,
            barWidth: 1.7,
            gap: 1.4,
            color: Colors.white,
            animate: animate,
          ),
          const SizedBox(width: 4.5),
          Text(
            isHero ? 'LIVE · #1' : 'LIVE',
            style: const TextStyle(
              fontFamily: 'BeVietnamPro',
              fontSize: 9.0,
              fontWeight: FontWeight.w900,
              letterSpacing: 0.7,
              color: Colors.white,
              height: 1.05,
            ),
          ),
        ],
      ),
    );
  }
}

class _FrostedListenerChip extends StatelessWidget {
  const _FrostedListenerChip({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
      decoration: BoxDecoration(
        color: const Color(0xFF0C0716).withValues(alpha: 0.76),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: DnkColors.goldBright.withValues(alpha: 0.34),
          width: 0.75,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            Icons.headphones_rounded,
            size: 11,
            color: DnkColors.goldBright,
          ),
          const SizedBox(width: 3.5),
          Text(
            _compactCount(count),
            style: const TextStyle(
              fontFamily: 'BeVietnamPro',
              fontSize: 10.2,
              fontWeight: FontWeight.w800,
              color: Color(0xFFFFF2D4),
              height: 1.05,
            ),
          ),
        ],
      ),
    );
  }
}

class _StripDjAvatar extends StatelessWidget {
  const _StripDjAvatar({
    required this.user,
    required this.isHero,
    required this.animate,
  });

  final User? user;
  final bool isHero;
  final bool animate;

  @override
  Widget build(BuildContext context) {
    final avatarUrl = _resolveAvatarUrl(context, user?.avatarUrl);
    final initials = user?.initials ?? 'DJ';

    return SizedBox(
      width: 44,
      height: 44,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Positioned.fill(
            child: RepaintBoundary(
              child: animate
                  ? AnimatedBuilder(
                      animation: LobbyAmbientClock.instance,
                      builder: (_, _) => CustomPaint(
                        painter: _StripAvatarRingPainter(
                          phase: LobbyAmbientClock.instance.value,
                          isHero: isHero,
                        ),
                      ),
                    )
                  : CustomPaint(
                      painter: _StripAvatarRingPainter(
                        phase: 0.25,
                        isHero: isHero,
                      ),
                    ),
            ),
          ),
          if (avatarUrl != null && avatarUrl.startsWith('asset://'))
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: DnkColors.ink, width: 1.4),
              ),
              child: ClipOval(
                child: Image.asset(
                  avatarUrl.substring('asset://'.length),
                  fit: BoxFit.cover,
                ),
              ),
            )
          else
            DnkAvatar(
              imageUrl: avatarUrl,
              initials: initials,
              size: 36,
              ring: isHero,
              borderColor: DnkColors.ink,
            ),
        ],
      ),
    );
  }
}

class _StripAvatarRingPainter extends CustomPainter {
  const _StripAvatarRingPainter({
    required this.phase,
    required this.isHero,
  });

  final double phase;
  final bool isHero;

  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width * 0.5, size.height * 0.5);
    final r = size.shortestSide * 0.5 - 1.4;
    final breath = 0.5 + 0.5 * math.sin(phase * math.pi * 2.0);

    canvas.drawCircle(
      c,
      r + 2.4,
      Paint()
        ..shader = ui.Gradient.radial(
          c,
          r + 2.6,
          [
            Colors.transparent,
            (isHero ? DnkColors.goldBright : DnkColors.live)
                .withValues(alpha: 0.16 + 0.12 * breath),
            Colors.transparent,
          ],
          const [0.68, 0.88, 1.0],
        ),
    );

    canvas.drawCircle(
      c,
      r,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = isHero ? 2.1 : 1.8
        ..shader = SweepGradient(
          transform: GradientRotation(phase * math.pi * 2.0),
          colors: isHero
              ? const [
                  Color(0xFFFFF5CC),
                  Color(0xFFE9B954),
                  Color(0xFFFF5A86),
                  Color(0xFFD69436),
                  Color(0xFFFFF5CC),
                ]
              : const [
                  Color(0xFFFF466E),
                  Color(0xFFFF986A),
                  Color(0xFFF0C46C),
                  Color(0xFFFF466E),
                ],
        ).createShader(Rect.fromCircle(center: c, radius: r)),
    );
  }

  @override
  bool shouldRepaint(covariant _StripAvatarRingPainter old) =>
      old.phase != phase || old.isHero != isHero;
}
