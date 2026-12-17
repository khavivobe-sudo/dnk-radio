import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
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

/// Visually distinct Featured Live Showcase Strip (`Sân khấu nổi bật`) at the
/// top of the Lobby.
///
/// * When 2+ rooms are live: renders a horizontal rail of **vertical editorial
///   hero posters** (152×196 dp) so the showcase has an unmistakably distinct
///   magazine silhouette compared to the horizontal photo-first list cards
///   below.
/// * When exactly 1 room is live: renders a balanced **full-width Spotlight
///   banner** (zero empty right-side black void!).
/// * Zero `MaskFilter.blur`, zero `BackdropFilter`, `RepaintBoundary`-wrapped,
///   with clean `cacheWidth` decode limits for locked 60 FPS mobile scrolling.
class LobbyFeaturedLiveStrip extends StatelessWidget {
  const LobbyFeaturedLiveStrip({
    super.key,
    required this.rooms,
    required this.onOpenRoom,
  });

  final List<Room> rooms;
  final ValueChanged<Room> onOpenRoom;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: LivePresence.instance,
      builder: (context, _) {
        final active = rooms
            .where((r) => !LivePresence.instance.isRoomEnded(r.id))
            .take(8)
            .toList(growable: false);
        if (active.isEmpty) return const SizedBox.shrink();

        final reduce = _reduceMotion(context);
        return Padding(
          key: const ValueKey<String>('lobby-featured-live-strip'),
          padding: const EdgeInsets.only(top: 4, bottom: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              // Editorial strip eyebrow header (100% overflow-safe even under Ahem/large font scale)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 9),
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
                          colors: [Color(0xFF42152C), Color(0xFF261026)],
                        ),
                        border: Border.all(
                          color: DnkColors.live.withValues(alpha: 0.56),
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
                              color: Color(0xFFFFA0B8),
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
                        color: const Color(0xFF1A1326).withValues(alpha: 0.88),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: DnkColors.gold.withValues(alpha: 0.34),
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

              if (active.length == 1)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  child: _SingleRoomSpotlightPoster(
                    room: active.first,
                    onTap: () => onOpenRoom(active.first),
                  ),
                )
              else
                SizedBox(
                  height: 204,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    physics: const BouncingScrollPhysics(),
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    itemCount: active.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 10),
                    itemBuilder: (context, index) {
                      final room = active[index];
                      return _HeroPosterCard(
                        room: room,
                        rank: index + 1,
                        onTap: () => onOpenRoom(room),
                      );
                    },
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

/// Distinct portrait editorial hero poster card (152×192 dp) used when 2+ live
/// rooms are active — gives the top Featured Strip a rich magazine rhythm that
/// contrasts cleanly with the horizontal photo-first list cards below.
class _HeroPosterCard extends StatelessWidget {
  const _HeroPosterCard({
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
    final seated = room.seats
        .where((s) => !s.isLocked && s.isOccupied && s.user != null)
        .take(3)
        .toList(growable: false);

    return Semantics(
      button: true,
      excludeSemantics: true,
      label:
          'Sân khấu nổi bật #$rank: ${room.title}, DJ ${room.dj?.displayName ?? 'DJ'}, ${room.listenerCount} người đang nghe.',
      child: PressableScale(
        onTap: onTap,
        scale: 0.975,
        child: RepaintBoundary(
          child: Container(
            width: 168,
            height: 204,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(22),
              gradient: _isHero
                  ? const LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        Color(0xFFFFF5C8),
                        Color(0xFFECB854),
                        Color(0xFFFF7AA4),
                        Color(0xFFC88030),
                      ],
                    )
                  : LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        visual.chipAccent.withValues(alpha: 0.62),
                        const Color(0xFFE988BA).withValues(alpha: 0.36),
                        DnkColors.gold.withValues(alpha: 0.32),
                      ],
                    ),
              boxShadow: [
                BoxShadow(
                  color: (_isHero ? DnkColors.gold : Colors.black)
                      .withValues(alpha: _isHero ? 0.24 : 0.38),
                  blurRadius: _isHero ? 14 : 10,
                  offset: const Offset(0, 5),
                ),
              ],
            ),
            padding: EdgeInsets.all(_isHero ? 1.4 : 1.05),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(_isHero ? 20.6 : 20.95),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  // 1. Full-bleed crystal-clear DJ photo OR rich decorative topic art
                  LobbyRoomBackdrop(
                    room: room,
                    isTop1: _isHero,
                    featuredPoster: true,
                    cacheWidth: 480,
                  ),

                  // 2. Foreground poster overlay
                  Padding(
                    padding: const EdgeInsets.fromLTRB(9, 9, 9, 10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Top bar: LIVE equalizer pill + listener count (overflow-proof under wide fonts)
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Flexible(
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: Alignment.centerLeft,
                                child: _GlowingLiveWavePill(
                                  animate: !reduce,
                                  isHero: _isHero,
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerRight,
                              child: _FrostedListenerChip(
                                count: room.listenerCount,
                              ),
                            ),
                          ],
                        ),

                        const SizedBox(height: 6),

                        // Spotlight stage live speaker avatar stack + animated audio visualizer
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            if (seated.isNotEmpty)
                              _StageAvatarStack(seated: seated)
                            else
                              const SizedBox.shrink(),
                            _StageAudioVisualizerBars(
                              animate: !reduce,
                              color: _isHero
                                  ? const Color(0xFFFFE588)
                                  : visual.chipAccent,
                            ),
                          ],
                        ),

                        const Spacer(),

                        // Circular DJ Avatar perched cleanly over lower photo edge + Topic chip
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            _StripDjAvatar(
                              user: room.dj,
                              size: 36,
                              isHero: _isHero,
                              animate: !reduce,
                            ),
                            const SizedBox(width: 6),
                            if (topic.isNotEmpty)
                              Expanded(
                                child: Align(
                                  alignment: Alignment.bottomLeft,
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 6,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: visual.tagFill.withValues(alpha: 0.66),
                                      borderRadius: BorderRadius.circular(6),
                                      border: Border.all(
                                        color: const Color(0xFFFFEAB8)
                                            .withValues(alpha: 0.38),
                                        width: 0.65,
                                      ),
                                    ),
                                    child: Text(
                                      LiveCategories.labelOf(topic),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontFamily: 'BeVietnamPro',
                                        fontSize: 8.8,
                                        fontWeight: FontWeight.w700,
                                        color: Color(0xFFFFF8E4),
                                        height: 1.05,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 6),

                        // Crisp 2-line poster headline
                        Text(
                          room.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: 'BeVietnamPro',
                            fontSize: 12.6,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.15,
                            height: 1.16,
                            color: _isHero
                                ? const Color(0xFFFFF9EA)
                                : Colors.white,
                            shadows: const [
                              Shadow(
                                color: Color(0xCC06030C),
                                blurRadius: 6,
                                offset: Offset(0, 1),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 4),

                        // DJ name + compact VIP badge
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                room.dj?.displayName ?? 'DJ',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontFamily: 'BeVietnamPro',
                                  fontSize: 10.6,
                                  fontWeight: FontWeight.w600,
                                  color: Color(0xFFE7DBEE),
                                ),
                              ),
                            ),
                            if (vipTier > 0) ...[
                              const SizedBox(width: 4),
                              FittedBox(
                                fit: BoxFit.scaleDown,
                                child: VipBadge(level: vipTier, compact: true),
                              ),
                            ],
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

/// Full-width Spotlight Banner used when only 1 live room is active (eliminates
/// the empty right-side void when a single room is on air).
class _SingleRoomSpotlightPoster extends StatelessWidget {
  const _SingleRoomSpotlightPoster({
    required this.room,
    required this.onTap,
  });

  final Room room;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final reduce = _reduceMotion(context);
    final topic = (room.topic ?? '').trim();
    final visual = LobbyTopicVisuals.of(topic);
    final vipTier = room.dj?.vipTier ?? 0;
    final seated = room.seats
        .where((s) => !s.isLocked && s.isOccupied && s.user != null)
        .take(3)
        .toList(growable: false);

    return Semantics(
      button: true,
      excludeSemantics: true,
      label:
          'Sân khấu nổi bật #1: ${room.title}, DJ ${room.dj?.displayName ?? 'DJ'}, ${room.listenerCount} người đang nghe.',
      child: PressableScale(
        onTap: onTap,
        scale: 0.985,
        child: RepaintBoundary(
          child: Container(
            height: 148,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(22),
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Color(0xFFFFF5C8),
                  Color(0xFFECB854),
                  Color(0xFFFF7AA4),
                  Color(0xFFC88030),
                ],
              ),
              boxShadow: [
                BoxShadow(
                  color: DnkColors.gold.withValues(alpha: 0.24),
                  blurRadius: 16,
                  offset: const Offset(0, 5),
                ),
              ],
            ),
            padding: const EdgeInsets.all(1.4),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(20.6),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  LobbyRoomBackdrop(
                    room: room,
                    isTop1: true,
                    featuredPoster: true,
                    cacheWidth: 640,
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(13, 11, 13, 11),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            _GlowingLiveWavePill(
                              animate: !reduce,
                              isHero: true,
                            ),
                            if (topic.isNotEmpty) ...[
                              const SizedBox(width: 7),
                              Flexible(
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 7.5,
                                    vertical: 2.5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: visual.tagFill.withValues(alpha: 0.64),
                                    borderRadius: BorderRadius.circular(6),
                                    border: Border.all(
                                      color: const Color(0xFFFFEAB8)
                                          .withValues(alpha: 0.40),
                                      width: 0.7,
                                    ),
                                  ),
                                  child: Text(
                                    LiveCategories.labelOf(topic),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontFamily: 'BeVietnamPro',
                                      fontSize: 9.6,
                                      fontWeight: FontWeight.w700,
                                      color: Color(0xFFFFF8E4),
                                      height: 1.05,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                            const Spacer(),
                            _StageAudioVisualizerBars(
                              animate: !reduce,
                              color: const Color(0xFFFFE68C),
                            ),
                            const SizedBox(width: 7),
                            if (seated.isNotEmpty) ...[
                              _StageAvatarStack(seated: seated),
                              const SizedBox(width: 6),
                            ],
                            _FrostedListenerChip(count: room.listenerCount),
                          ],
                        ),
                        const Spacer(),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            _StripDjAvatar(
                              user: room.dj,
                              size: 46,
                              isHero: true,
                              animate: !reduce,
                            ),
                            const SizedBox(width: 11),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    room.title,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontFamily: 'BeVietnamPro',
                                      fontSize: 14.8,
                                      fontWeight: FontWeight.w800,
                                      height: 1.18,
                                      color: Color(0xFFFFFAEC),
                                      shadows: [
                                        Shadow(
                                          color: Color(0xCC06030C),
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
                                            fontSize: 11.8,
                                            fontWeight: FontWeight.w600,
                                            color: Color(0xFFEDE3F4),
                                          ),
                                        ),
                                      ),
                                      if (vipTier > 0) ...[
                                        const SizedBox(width: 5),
                                        VipBadge(level: vipTier, compact: true),
                                      ],
                                    ],
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 6.5,
                              ),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(999),
                                gradient: const LinearGradient(
                                  begin: Alignment.topLeft,
                                  end: Alignment.bottomRight,
                                  colors: [
                                    Color(0xFFFFF3C6),
                                    Color(0xFFE8B755),
                                    Color(0xFFC27E2E),
                                  ],
                                ),
                                border: Border.all(
                                  color: const Color(0xFFFFF8DF)
                                      .withValues(alpha: 0.88),
                                  width: 0.9,
                                ),
                              ),
                              child: const Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.headphones_rounded,
                                    size: 13.5,
                                    color: DnkColors.textOnGold,
                                  ),
                                  SizedBox(width: 4),
                                  Text(
                                    'Nghe ngay',
                                    style: TextStyle(
                                      fontFamily: 'BeVietnamPro',
                                      fontSize: 11,
                                      fontWeight: FontWeight.w800,
                                      color: DnkColors.textOnGold,
                                      height: 1.05,
                                    ),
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
  });

  final bool animate;
  final bool isHero;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(999),
        gradient: isHero
            ? const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFFFF527A), Color(0xFFE01B49), Color(0xFFB3143F)],
              )
            : const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFFE83E6A), Color(0xFFB81B46)],
              ),
        border: Border.all(
          color: const Color(0xFFFFC8D8).withValues(alpha: isHero ? 0.76 : 0.48),
          width: 0.75,
        ),
        boxShadow: [
          BoxShadow(
            color: DnkColors.live.withValues(alpha: 0.44),
            blurRadius: 8,
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          WaveEqualizer(
            height: 7.5,
            barCount: 3,
            barWidth: 1.5,
            gap: 1.3,
            color: Colors.white,
            animate: animate,
          ),
          const SizedBox(width: 4),
          Text(
            isHero ? 'LIVE #1' : 'LIVE',
            style: const TextStyle(
              fontFamily: 'BeVietnamPro',
              fontSize: 8.6,
              fontWeight: FontWeight.w900,
              letterSpacing: 0.55,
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
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: const Color(0xFF0C0716).withValues(alpha: 0.72),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: DnkColors.goldBright.withValues(alpha: 0.36),
          width: 0.75,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            Icons.headphones_rounded,
            size: 10.5,
            color: DnkColors.goldBright,
          ),
          const SizedBox(width: 3),
          Text(
            _compactCount(count),
            style: const TextStyle(
              fontFamily: 'BeVietnamPro',
              fontSize: 9.8,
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
    required this.size,
    required this.isHero,
    required this.animate,
  });

  final User? user;
  final double size;
  final bool isHero;
  final bool animate;

  @override
  Widget build(BuildContext context) {
    final outer = size + 7;
    final avatarUrl = _resolveAvatarUrl(context, user?.avatarUrl);
    final isAsset = avatarUrl != null && avatarUrl.startsWith('asset://');
    final isNetwork = avatarUrl != null && !isAsset;
    final initials = user?.initials ?? 'DJ';

    return SizedBox(
      width: outer,
      height: outer,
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
          DnkAvatar(
            imageUrl: null,
            initials: initials,
            size: size,
            ring: isHero,
            borderColor: DnkColors.ink,
          ),
          if (isAsset)
            SizedBox(
              width: size - 2,
              height: size - 2,
              child: ClipOval(
                child: Image.asset(
                  avatarUrl.substring('asset://'.length),
                  cacheWidth: 140,
                  cacheHeight: 140,
                  fit: BoxFit.cover,
                ),
              ),
            )
          else if (isNetwork)
            SizedBox(
              width: size - 2,
              height: size - 2,
              child: ClipOval(
                child: CachedNetworkImage(
                  imageUrl: avatarUrl,
                  memCacheWidth: 140,
                  memCacheHeight: 140,
                  fit: BoxFit.cover,
                  fadeInDuration: const Duration(milliseconds: 140),
                  errorWidget: (_, _, _) => const SizedBox.shrink(),
                ),
              ),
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
        ..strokeWidth = isHero ? 2.1 : 1.85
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
                  Color(0xFFFF4068),
                  Color(0xFFFF88AC),
                  Color(0xFFF2C86E),
                  Color(0xFFFF4068),
                ],
        ).createShader(Rect.fromCircle(center: c, radius: r)),
    );
  }

  @override
  bool shouldRepaint(covariant _StripAvatarRingPainter old) =>
      old.phase != phase || old.isHero != isHero;
}

class _StageAudioVisualizerBars extends StatelessWidget {
  const _StageAudioVisualizerBars({
    required this.animate,
    required this.color,
  });

  final bool animate;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      decoration: BoxDecoration(
        color: const Color(0xFF0C0716).withValues(alpha: 0.65),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: color.withValues(alpha: 0.34),
          width: 0.7,
        ),
      ),
      child: SizedBox(
        width: 22,
        height: 12,
        child: RepaintBoundary(
          child: animate
              ? AnimatedBuilder(
                  animation: LobbyAmbientClock.instance,
                  builder: (_, _) => CustomPaint(
                    painter: _StageVisualizerPainter(
                      phase: LobbyAmbientClock.instance.value,
                      color: color,
                    ),
                  ),
                )
              : CustomPaint(
                  painter: _StageVisualizerPainter(
                    phase: 0.28,
                    color: color,
                  ),
                ),
        ),
      ),
    );
  }
}

class _StageVisualizerPainter extends CustomPainter {
  const _StageVisualizerPainter({
    required this.phase,
    required this.color,
  });

  final double phase;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    const bars = 5;
    const barW = 2.2;
    final gap = (size.width - bars * barW) / (bars - 1);
    final p = Paint()
      ..shader = LinearGradient(
        begin: Alignment.bottomCenter,
        end: Alignment.topCenter,
        colors: [color, const Color(0xFFFF7AA8)],
      ).createShader(Offset.zero & size);

    for (var i = 0; i < bars; i++) {
      final wave = 0.25 +
          0.75 *
              (0.5 +
                  0.5 *
                      math.sin(phase * math.pi * 4.0 + i * 1.15));
      final h = math.max(3.0, size.height * wave);
      final x = i * (barW + gap);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x, size.height - h, barW, h),
          const Radius.circular(1.2),
        ),
        p,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _StageVisualizerPainter old) =>
      old.phase != phase || old.color != color;
}

class _StageAvatarStack extends StatelessWidget {
  const _StageAvatarStack({required this.seated});

  final List<Seat> seated;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(3, 2, 5, 2),
      decoration: BoxDecoration(
        color: const Color(0xFF0C0716).withValues(alpha: 0.65),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: DnkColors.goldBright.withValues(alpha: 0.28),
          width: 0.7,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: 11.5 * seated.length + 7,
            height: 18,
            child: Stack(
              children: [
                for (var i = 0; i < seated.length; i++)
                  Positioned(
                    left: i * 10.5,
                    child: _StageSeatDot(
                      rawUrl: seated[i].user?.avatarUrl,
                      initials: seated[i].user?.initials ?? '?',
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 2),
          const Icon(
            Icons.mic_rounded,
            size: 10,
            color: DnkColors.goldBright,
          ),
        ],
      ),
    );
  }
}

class _StageSeatDot extends StatelessWidget {
  const _StageSeatDot({required this.rawUrl, required this.initials});

  final String? rawUrl;
  final String initials;

  @override
  Widget build(BuildContext context) {
    final resolved = _resolveAvatarUrl(context, rawUrl);
    final isAsset = resolved != null && resolved.startsWith('asset://');
    final avatar = DnkAvatar(
      imageUrl: isAsset ? null : resolved,
      initials: initials,
      size: 17,
      borderColor: const Color(0xFF140D20),
    );
    if (!isAsset) return avatar;
    return SizedBox(
      width: 17,
      height: 17,
      child: Stack(
        fit: StackFit.expand,
        children: [
          avatar,
          Padding(
            padding: const EdgeInsets.all(1),
            child: ClipOval(
              child: Image.asset(
                resolved.substring('asset://'.length),
                cacheWidth: 64,
                fit: BoxFit.cover,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
