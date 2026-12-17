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

String _compactNumber(int n) {
  if (n >= 1000000) return '${(n / 1000000).toStringAsFixed(1)}M';
  if (n >= 1000) return '${(n / 1000).toStringAsFixed(1)}K';
  return '$n';
}

bool _isNewlyOpened(Room room) {
  final started = room.startedAt;
  if (started == null) return false;
  final age = DateTime.now().difference(started);
  return age.inMinutes >= 0 && age.inMinutes < 15;
}

/// Photo-first decorative live-room card for the DNK Radio Lobby.
///
/// * Full-bleed crisp DJ cover photo (`room.coverUrl` / `dj.coverUrl`,
///   `BoxFit.cover`, `cacheWidth: 640`, ZERO blur!) behind a smooth left-to-right
///   editorial dark-velvet scrim so the photo shines vibrantly while foreground
///   text stays razor-sharp. Rooms without a custom photo display a lush,
///   decorative topic illustration + delicate ornamental corner filigree.
/// * Small circular DJ avatar frame (`ô tròn nhỏ`) on the left side showing the
///   DJ's real `avatarUrl` (or golden monogram), encircled by an animated LIVE
///   ring with an integrated vibrant red `LIVE` badge.
/// * Balanced photo-first info hierarchy: warm translucent gold topic tag,
///   prestige rank emblem (`TOP 1` bouquet+heart, `TOP 2`, `TOP 3`, `#4+`),
///   crisp bold room title, DJ name + VIP badge, sparkling compact stats row
///   (`★` stars/likes · `💎` diamonds · `👤` listeners/capacity), bright emerald
///   `Mới` badge on newly opened rooms (`< 15m`), and a sleek compact CTA.
/// * Zero `MaskFilter.blur`, zero `BackdropFilter`, wrapped in `RepaintBoundary`,
///   and 100% overflow-free across 360 dp–560 dp viewports.
class LobbyRoomCard extends StatelessWidget {
  const LobbyRoomCard({
    super.key,
    required this.room,
    required this.onTap,
    this.featured = false,
    this.grid = false,
    this.rank,
  });

  final Room room;
  final VoidCallback onTap;
  final bool featured;
  final bool grid;

  /// 1-based live ranking position in the lobby (`1`, `2`, `3`, `4`...).
  /// When null, no rank badge is shown.
  final int? rank;

  bool get _isTop1 => rank == 1;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: LivePresence.instance,
      builder: (context, _) {
        if (LivePresence.instance.isRoomEnded(room.id)) {
          return const SizedBox.shrink();
        }
        final rankLabel =
            rank != null && rank! > 0 ? 'Hạng $rank. ' : '';
        final viewportHeight = MediaQuery.sizeOf(context).height;
        final useUltraCompact = !featured && !grid && viewportHeight < 280;

        return Semantics(
          button: true,
          excludeSemantics: true,
          label:
              '${rankLabel}Phòng Live: ${room.title}. DJ ${room.dj?.displayName ?? 'DJ'}. ${room.listenerCount} người đang nghe.',
          child: PressableScale(
            onTap: onTap,
            scale: 0.985,
            child: RepaintBoundary(
              child: featured
                  ? _featuredCard(context)
                  : (grid
                      ? _gridPosterCard(context)
                      : (useUltraCompact
                          ? _ultraCompactCard(context)
                          : _photoFirstCard(context))),
            ),
          ),
        );
      },
    );
  }

  TextStyle _t(
    double s, {
    FontWeight w = FontWeight.w500,
    Color c = DnkColors.textPrimary,
    double? h,
    double? ls,
    List<Shadow>? shadows,
  }) =>
      TextStyle(
        fontFamily: 'BeVietnamPro',
        fontSize: s,
        fontWeight: w,
        color: c,
        height: h,
        letterSpacing: ls,
        shadows: shadows,
      );

  /// Luminous golden-rose metallic outer rim + ambient shadow calibrated by
  /// rank and freshness.
  Widget _decorativeShell({
    required Widget child,
    double radius = 20,
  }) {
    final isNew = _isNewlyOpened(room);
    final visual = LobbyTopicVisuals.of(room.topic);

    final double rimWidth = switch (rank) {
      1 => 1.55,
      2 => 1.25,
      3 => 1.15,
      _ => isNew ? 1.30 : (featured ? 1.25 : 1.0),
    };

    final LinearGradient rimGradient = switch (rank) {
      1 => const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color(0xFFFFF7D2),
            Color(0xFFF0BE5A),
            Color(0xFFFF7BA6),
            Color(0xFFD68D3B),
            Color(0xFFFFF0BC),
          ],
          stops: [0.0, 0.26, 0.54, 0.80, 1.0],
        ),
      2 => const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color(0xFFFFD8EC),
            Color(0xFFF28EC4),
            Color(0xFFBA84BA),
            Color(0xFFFFE4F2),
          ],
        ),
      3 => const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color(0xFFFFE5C2),
            Color(0xFFE59D5D),
            Color(0xFFAE6232),
            Color(0xFFF6C690),
          ],
        ),
      _ => isNew
          ? const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                Color(0xFFFFB2D4),
                Color(0xFFF57BB8),
                Color(0xFF6FE6A6),
                Color(0xFFFFD2E6),
              ],
            )
          : LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                visual.chipAccent.withValues(alpha: 0.52),
                const Color(0xFFE88CB8).withValues(alpha: 0.34),
                DnkColors.gold.withValues(alpha: 0.30),
              ],
            ),
    };

    final List<BoxShadow> shadows = switch (rank) {
      1 => [
          BoxShadow(
            color: DnkColors.gold.withValues(alpha: 0.24),
            blurRadius: 16,
            offset: const Offset(0, 5),
          ),
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.42),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      2 => [
          BoxShadow(
            color: const Color(0xFFF08AC0).withValues(alpha: 0.18),
            blurRadius: 14,
            offset: const Offset(0, 4),
          ),
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.36),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      _ => [
          if (isNew)
            BoxShadow(
              color: const Color(0xFFF07CB6).withValues(alpha: 0.16),
              blurRadius: 12,
              offset: const Offset(0, 4),
            ),
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.36),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
    };

    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        gradient: rimGradient,
        boxShadow: shadows,
      ),
      padding: EdgeInsets.all(rimWidth),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius - rimWidth),
        child: Stack(
          children: [
            Positioned.fill(
              child: LobbyRoomBackdrop(
                room: room,
                isTop1: _isTop1,
                cacheWidth: 640,
              ),
            ),
            child,
          ],
        ),
      ),
    );
  }

  /// Primary photo-first live room card (~126 dp height):
  /// 2-column layout (`[2:3 Cover Art + DJ LIVE Frame] + [Content Stack]`):
  /// * Row 1: Warm translucent gold topic pill + Rank emblem (left) · Emerald
  ///   `Mới` badge or speaker stack (right)
  /// * Row 2: Full-width crisp bold room title
  /// * Row 3: DJ name + compact VIP badge + live pulsing mic-seat indicator (`X/Y ghế`)
  /// * Row 4: Sparkling stats (`★ · 💎 · 👤`) on left + compact `Vào nghe` CTA
  Widget _photoFirstCard(BuildContext context) {
    final topic = (room.topic ?? '').trim();
    final vipTier = room.dj?.vipTier ?? 0;
    final isNew = _isNewlyOpened(room);
    final seated = room.seats
        .where((s) => !s.isLocked && s.isOccupied && s.user != null)
        .take(3)
        .toList(growable: false);
    final openSeats = room.seats.where((s) => !s.isLocked).length;
    final totalSeats = openSeats > 0 ? openSeats : 8;
    final occupiedSeats =
        room.seats.where((s) => !s.isLocked && s.isOccupied).length;

    return _decorativeShell(
      radius: 20,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 10, 11.5, 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            // Left: Crisp 2:3 framed cover art + pulsing LIVE badge + circular DJ frame
            _CoverThumbWithDj(
              room: room,
              isTop1: _isTop1,
            ),
            const SizedBox(width: 11),

            // Right (full remaining width): Topic/Rank/Mới · Title · DJ/VIP/Mic · Stats + CTA
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Row 1: Warm gold topic tag + Rank emblem (left) · `Mới` or mini speakers (right)
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (topic.isNotEmpty) ...[
                              Flexible(child: _warmTopicTag(topic)),
                              if (rank != null && rank! > 0)
                                const SizedBox(width: 6),
                            ],
                            if (rank != null && rank! > 0)
                              _RankBadge(rank: rank!),
                          ],
                        ),
                      ),
                      if (isNew) ...[
                        const SizedBox(width: 6),
                        const _NewRoomPill(),
                      ] else if (seated.isNotEmpty) ...[
                        const SizedBox(width: 6),
                        _compactSeatedStack(context, seated),
                      ],
                    ],
                  ),
                  const SizedBox(height: 5.5),

                  // Row 2: Full-width crisp bold Room Title over vibrant photo
                  Text(
                    room.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: _t(
                      15.0,
                      w: FontWeight.w800,
                      h: 1.18,
                      ls: -0.2,
                      c: _isTop1 ? const Color(0xFFFFFAEC) : Colors.white,
                      shadows: const [
                        Shadow(
                          color: Color(0xD605020A),
                          blurRadius: 8,
                          offset: Offset(0, 1.5),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 3.5),

                  // Row 3: DJ Display Name + Host VIP Badge + Live Pulsing Mic-Seat Pill (`X/8 ghế`)
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Flexible(
                        child: Text(
                          room.dj?.displayName ?? 'DJ',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: _t(
                            12.0,
                            w: FontWeight.w600,
                            c: const Color(0xFFEDE4F4),
                            shadows: const [
                              Shadow(
                                color: Color(0xBB05020A),
                                blurRadius: 6,
                                offset: Offset(0, 1),
                              ),
                            ],
                          ),
                        ),
                      ),
                      if (vipTier > 0) ...[
                        const SizedBox(width: 5),
                        VipBadge(level: vipTier, compact: true),
                      ],
                      const SizedBox(width: 6),
                      _LiveMicSeatPill(
                        occupied: occupiedSeats,
                        total: totalSeats,
                      ),
                    ],
                  ),
                  const SizedBox(height: 6.5),

                  // Row 4: Sparkling stats (`★ · 💎 · 👤`) on left + sleek compact CTA on right
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: _sparklingStatsRow(),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      _enterButton(compact: true),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 2:3 vertical luxury poster card for the Grid view mode.
  Widget _gridPosterCard(BuildContext context) {
    final topic = (room.topic ?? '').trim();
    final vipTier = room.dj?.vipTier ?? 0;
    final isNew = _isNewlyOpened(room);
    final openSeats = room.seats.where((s) => !s.isLocked).length;
    final totalSeats = openSeats > 0 ? openSeats : 8;
    final occupiedSeats =
        room.seats.where((s) => !s.isLocked && s.isOccupied).length;
    final capacityLabel = room.maxListeners > 0 && room.maxListeners <= 50
        ? '${room.listenerCount}/${room.maxListeners}'
        : _compactNumber(room.listenerCount);

    return _decorativeShell(
      radius: 20,
      child: Stack(
        fit: StackFit.expand,
        children: [
          LobbyRoomBackdrop(
            room: room,
            isTop1: _isTop1,
            featuredPoster: true,
            cacheWidth: 420,
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(9, 9, 9, 9),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    _MiniLiveTag(),
                    const Spacer(),
                    if (isNew)
                      const _NewRoomPill()
                    else if (rank != null && rank! > 0)
                      _RankBadge(rank: rank!),
                  ],
                ),
                const Spacer(),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    _CircularDjLiveFrame(
                      user: room.dj,
                      size: 32,
                      isTop1: _isTop1,
                      compactBadge: true,
                    ),
                    const SizedBox(width: 6),
                    if (topic.isNotEmpty)
                      Expanded(
                        child: Align(
                          alignment: Alignment.bottomLeft,
                          child: _warmTopicTag(topic, compact: true),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  room.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: _t(
                    13.2,
                    w: FontWeight.w800,
                    h: 1.15,
                    c: _isTop1 ? const Color(0xFFFFFAEC) : Colors.white,
                    shadows: const [
                      Shadow(
                        color: Color(0xD605020A),
                        blurRadius: 6,
                        offset: Offset(0, 1),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 3.5),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        room.dj?.displayName ?? 'DJ',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: _t(
                          11.0,
                          w: FontWeight.w600,
                          c: const Color(0xFFEDE4F4),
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
                const SizedBox(height: 6),
                Row(
                  children: [
                    _LiveMicSeatPill(
                      occupied: occupiedSeats,
                      total: totalSeats,
                      compact: true,
                    ),
                    const Spacer(),
                    Icon(
                      Icons.person_rounded,
                      size: 11.5,
                      color: const Color(0xFFF0E8F6),
                    ),
                    const SizedBox(width: 2.5),
                    Text(
                      capacityLabel,
                      style: _t(
                        10.6,
                        w: FontWeight.w700,
                        c: const Color(0xFFF3ECF8),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Expanded spotlight variant when `featured: true`.
  Widget _featuredCard(BuildContext context) {
    final topic = (room.topic ?? '').trim();
    final vipTier = room.dj?.vipTier ?? 0;
    final isNew = _isNewlyOpened(room);

    return _decorativeShell(
      radius: 22,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                if (topic.isNotEmpty) ...[
                  Flexible(child: _warmTopicTag(topic)),
                  if (rank != null && rank! > 0) const SizedBox(width: 6),
                ],
                if (rank != null && rank! > 0) _RankBadge(rank: rank!),
                const Spacer(),
                if (isNew) const _NewRoomPill(),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                _CircularDjLiveFrame(
                  user: room.dj,
                  size: 60,
                  isTop1: _isTop1,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        room.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: _t(
                          16.2,
                          w: FontWeight.w800,
                          h: 1.18,
                          c: Colors.white,
                          shadows: const [
                            Shadow(
                              color: Color(0xD605020A),
                              blurRadius: 8,
                              offset: Offset(0, 1.5),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              room.dj?.displayName ?? 'DJ',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: _t(
                                12.4,
                                w: FontWeight.w600,
                                c: const Color(0xFFEDE4F4),
                              ),
                            ),
                          ),
                          if (vipTier > 0) ...[
                            const SizedBox(width: 6),
                            VipBadge(level: vipTier, compact: true),
                          ],
                        ],
                      ),
                      const SizedBox(height: 6),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: _sparklingStatsRow(),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 11),
            _enterButton(fullWidth: true),
          ],
        ),
      ),
    );
  }

  /// Ultra-compact adaptive photo-first layout (~88 dp tall) used automatically
  /// ONLY inside tight preview strips (`viewportHeight < 280`).
  Widget _ultraCompactCard(BuildContext context) {
    final topic = (room.topic ?? '').trim();
    final vipTier = room.dj?.vipTier ?? 0;

    return _decorativeShell(
      radius: 18,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 6.5, 10, 6.5),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            _CircularDjLiveFrame(
              user: room.dj,
              size: 46,
              isTop1: _isTop1,
              compactBadge: true,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(
                        child: Text(
                          room.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: _t(
                            13.2,
                            w: FontWeight.w800,
                            h: 1.15,
                            c: _isTop1
                                ? const Color(0xFFFFFAEC)
                                : Colors.white,
                            shadows: const [
                              Shadow(
                                color: Color(0xC005020A),
                                blurRadius: 5,
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      if (rank != null && rank! > 0) _RankBadge(rank: rank!),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Flexible(
                        flex: 3,
                        child: Text(
                          room.dj?.displayName ?? 'DJ',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: _t(
                            11.2,
                            w: FontWeight.w600,
                            c: const Color(0xFFEDE4F4),
                          ),
                        ),
                      ),
                      if (vipTier > 0) ...[
                        const SizedBox(width: 4),
                        VipBadge(level: vipTier, compact: true),
                      ],
                      if (topic.isNotEmpty) ...[
                        const SizedBox(width: 5),
                        Flexible(
                          flex: 3,
                          child: _warmTopicTag(topic, compact: true),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 4),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: _sparklingStatsRow(compact: true),
                        ),
                      ),
                      const SizedBox(width: 6),
                      _enterButton(compact: true),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Warm translucent gold/amber topic tag pill (inspired by crisp editorial
  /// live radio tags, zero clutter, razor-sharp over any cover photo).
  Widget _warmTopicTag(String topic, {bool compact = false}) {
    final visual = LobbyTopicVisuals.of(topic);
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 6.5 : 8,
        vertical: compact ? 2 : 3,
      ),
      decoration: BoxDecoration(
        color: visual.tagFill.withValues(alpha: 0.62),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(
          color: const Color(0xFFFFEAB8).withValues(alpha: 0.36),
          width: 0.7,
        ),
      ),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              visual.icon,
              size: compact ? 9.5 : 10.5,
              color: const Color(0xFFFFF4D2),
            ),
            const SizedBox(width: 3.5),
            Text(
              LiveCategories.labelOf(topic),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: _t(
                compact ? 9.4 : 10.2,
                w: FontWeight.w700,
                c: const Color(0xFFFFF8E4),
                h: 1.05,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Sparkling compact stats row:
  /// `★` hearts/stars · `💎` diamonds · `👤` listeners/seats (e.g., `7/10`).
  Widget _sparklingStatsRow({bool compact = false}) {
    final starValue = room.likeTotal > 0 ? room.likeTotal : room.score;
    final capacityLabel = room.maxListeners > 0 && room.maxListeners <= 50
        ? '${room.listenerCount}/${room.maxListeners}'
        : _compactNumber(room.listenerCount);

    final statShadow = const [
      Shadow(
        color: Color(0xCC06030C),
        blurRadius: 5,
        offset: Offset(0, 1),
      ),
    ];
    final fontSize = compact ? 10.8 : 11.8;
    final iconSize = compact ? 12.0 : 13.5;

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        // ★ Likes / Stars
        Icon(
          Icons.star_rounded,
          size: iconSize + 1,
          color: const Color(0xFFFFD64D),
        ),
        const SizedBox(width: 2.5),
        Text(
          _compactNumber(starValue),
          style: _t(
            fontSize,
            w: FontWeight.w800,
            c: const Color(0xFFFFE57F),
            shadows: statShadow,
          ),
        ),

        // 💎 Gift Diamonds (shown whenever > 0)
        if (room.giftDiamondTotal > 0) ...[
          const SizedBox(width: 9),
          Icon(
            Icons.diamond_rounded,
            size: iconSize - 0.5,
            color: const Color(0xFF3FE4FF),
          ),
          const SizedBox(width: 2.5),
          Text(
            _compactNumber(room.giftDiamondTotal),
            style: _t(
              fontSize,
              w: FontWeight.w800,
              c: const Color(0xFF7CEEFF),
              shadows: statShadow,
            ),
          ),
        ],

        // 👤 Listeners / capacity (e.g. 7/10 or 348)
        const SizedBox(width: 9),
        Icon(
          Icons.person_rounded,
          size: iconSize,
          color: const Color(0xFFF0E8F6),
        ),
        const SizedBox(width: 2.5),
        Text(
          capacityLabel,
          style: _t(
            fontSize,
            w: FontWeight.w700,
            c: const Color(0xFFF3ECF8),
            shadows: statShadow,
          ),
        ),
      ],
    );
  }

  Widget _compactSeatedStack(BuildContext context, List<Seat> seated) {
    return SizedBox(
      width: 13.0 * seated.length + 7,
      height: 20,
      child: Stack(
        children: [
          for (var i = 0; i < seated.length; i++)
            Positioned(
              left: i * 12.0,
              child: _SafeSeatAvatar(
                rawUrl: seated[i].user?.avatarUrl,
                initials: seated[i].user?.initials ?? '?',
              ),
            ),
        ],
      ),
    );
  }

  /// Sleek compact pill CTA that keeps the right side of the cover photo open.
  Widget _enterButton({bool fullWidth = false, bool compact = false}) {
    final bool goldFill = _isTop1 || fullWidth;
    return Container(
      alignment: Alignment.center,
      padding: EdgeInsets.symmetric(
        horizontal: fullWidth ? 0 : (compact ? 9.5 : 12),
        vertical: fullWidth ? 8.5 : (compact ? 4.8 : 5.5),
      ),
      decoration: BoxDecoration(
        gradient: goldFill
            ? const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Color(0xFFFFF3C6),
                  Color(0xFFE8B755),
                  Color(0xFFC27E2E),
                ],
              )
            : LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  const Color(0xFF191026).withValues(alpha: 0.78),
                  const Color(0xFF0E0818).withValues(alpha: 0.84),
                ],
              ),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: goldFill
              ? const Color(0xFFFFF8DF).withValues(alpha: 0.88)
              : DnkColors.goldBright.withValues(alpha: 0.56),
          width: 0.9,
        ),
        boxShadow: [
          BoxShadow(
            color: (goldFill ? DnkColors.gold : Colors.black)
                .withValues(alpha: goldFill ? 0.34 : 0.30),
            blurRadius: goldFill ? 10 : 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.play_arrow_rounded,
            size: compact ? 13 : 14.5,
            color: goldFill ? DnkColors.textOnGold : DnkColors.goldBright,
          ),
          const SizedBox(width: 2),
          Text(
            'Vào nghe',
            style: _t(
              compact ? 10.4 : 11.2,
              w: FontWeight.w800,
              c: goldFill ? DnkColors.textOnGold : const Color(0xFFFFF3D8),
              h: 1.05,
            ),
          ),
        ],
      ),
    );
  }
}

/// Bright emerald `Mới` pill shown on newly opened rooms (`< 15m`).
class _NewRoomPill extends StatelessWidget {
  const _NewRoomPill();

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const ValueKey<String>('lobby-room-new-badge'),
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3.5),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(8),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF47DF75), Color(0xFF1EB052)],
        ),
        border: Border.all(
          color: const Color(0xFFC8FFD8).withValues(alpha: 0.65),
          width: 0.8,
        ),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF28C962).withValues(alpha: 0.36),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: const Text(
        'Mới',
        style: TextStyle(
          fontFamily: 'BeVietnamPro',
          fontSize: 10.4,
          fontWeight: FontWeight.w800,
          color: Colors.white,
          height: 1.05,
        ),
      ),
    );
  }
}

class _SafeSeatAvatar extends StatelessWidget {
  const _SafeSeatAvatar({required this.rawUrl, required this.initials});

  final String? rawUrl;
  final String initials;

  @override
  Widget build(BuildContext context) {
    final resolved = _resolveAvatarUrl(context, rawUrl);
    final isAsset = resolved != null && resolved.startsWith('asset://');
    final avatar = DnkAvatar(
      imageUrl: isAsset ? null : resolved,
      initials: initials,
      size: 19,
      borderColor: const Color(0xFF150E22),
    );
    if (!isAsset) return avatar;
    return SizedBox(
      width: 19,
      height: 19,
      child: Stack(
        fit: StackFit.expand,
        children: [
          avatar,
          Padding(
            padding: const EdgeInsets.all(1),
            child: ClipOval(
              child: Image.asset(
                resolved.substring('asset://'.length),
                cacheWidth: 80,
                fit: BoxFit.cover,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// =============================================================================
// Small Circular DJ Avatar Frame (`ô tròn nhỏ`) + Glowing LIVE Ring + Red LIVE
// =============================================================================

class _CircularDjLiveFrame extends StatelessWidget {
  const _CircularDjLiveFrame({
    required this.user,
    required this.size,
    required this.isTop1,
    this.compactBadge = false,
  });

  final User? user;
  final double size;
  final bool isTop1;
  final bool compactBadge;

  @override
  Widget build(BuildContext context) {
    final outerSize = size + 8;
    final avatarUrl = _resolveAvatarUrl(context, user?.avatarUrl);
    final isAsset = avatarUrl != null && avatarUrl.startsWith('asset://');
    final isNetwork = avatarUrl != null && !isAsset;
    final initials = user?.initials ?? 'DJ';
    final animate = !_reduceMotion(context);

    return SizedBox(
      width: outerSize,
      height: outerSize + 8,
      child: Stack(
        alignment: Alignment.center,
        clipBehavior: Clip.none,
        children: [
          // Circular DJ avatar + animated glowing LIVE ring (RepaintBoundary isolated)
          Positioned(
            top: 0,
            child: SizedBox(
              width: outerSize,
              height: outerSize,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Positioned.fill(
                    child: RepaintBoundary(
                      child: animate
                          ? AnimatedBuilder(
                              animation: LobbyAmbientClock.instance,
                              builder: (_, _) => CustomPaint(
                                painter: _LiveAvatarRingPainter(
                                  phase: LobbyAmbientClock.instance.value,
                                  isTop1: isTop1,
                                ),
                              ),
                            )
                          : CustomPaint(
                              painter: _LiveAvatarRingPainter(
                                phase: 0.25,
                                isTop1: isTop1,
                              ),
                            ),
                    ),
                  ),
                  // Keep DnkAvatar directly in tree for consistent branding & fallback
                  DnkAvatar(
                    imageUrl: null,
                    initials: initials,
                    size: size,
                    ring: isTop1,
                    borderColor: isTop1
                        ? DnkColors.goldBright.withValues(alpha: 0.85)
                        : const Color(0xFF150D22),
                  ),
                  if (isAsset)
                    SizedBox(
                      width: size - 2,
                      height: size - 2,
                      child: ClipOval(
                        child: Image.asset(
                          avatarUrl.substring('asset://'.length),
                          cacheWidth: 160,
                          cacheHeight: 160,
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
                          memCacheWidth: 160,
                          memCacheHeight: 160,
                          fit: BoxFit.cover,
                          fadeInDuration: const Duration(milliseconds: 140),
                          errorWidget: (_, _, _) => const SizedBox.shrink(),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),

          // Compact vibrant red LIVE badge cleanly integrated onto the circular frame
          Positioned(
            bottom: 0,
            child: Container(
              padding: EdgeInsets.symmetric(
                horizontal: compactBadge ? 5.5 : 6.5,
                vertical: compactBadge ? 1.5 : 2,
              ),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(999),
                gradient: const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [Color(0xFFFF4668), Color(0xFFD9113B)],
                ),
                border: Border.all(
                  color: Colors.white.withValues(alpha: 0.88),
                  width: 1.0,
                ),
                boxShadow: [
                  BoxShadow(
                    color: const Color(0xFFFF244E).withValues(alpha: 0.55),
                    blurRadius: 8,
                  ),
                ],
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  PulsingLiveDot(
                    size: compactBadge ? 3.5 : 4.0,
                    color: Colors.white,
                  ),
                  const SizedBox(width: 3),
                  Text(
                    'LIVE',
                    style: TextStyle(
                      fontFamily: 'BeVietnamPro',
                      fontSize: compactBadge ? 7.6 : 8.2,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 0.55,
                      color: Colors.white,
                      height: 1.05,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _LiveAvatarRingPainter extends CustomPainter {
  const _LiveAvatarRingPainter({
    required this.phase,
    required this.isTop1,
  });

  final double phase;
  final bool isTop1;

  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width * 0.5, size.height * 0.5);
    final r = size.shortestSide * 0.5 - 1.4;
    final breath = 0.5 + 0.5 * math.sin(phase * math.pi * 2.0);

    // Soft ambient radial halo (ZERO MaskFilter.blur)
    canvas.drawCircle(
      c,
      r + 3.4,
      Paint()
        ..shader = ui.Gradient.radial(
          c,
          r + 3.6,
          [
            Colors.transparent,
            (isTop1 ? DnkColors.goldBright : DnkColors.live)
                .withValues(alpha: 0.18 + 0.14 * breath),
            Colors.transparent,
          ],
          const [0.68, 0.88, 1.0],
        ),
    );

    // Rotating luminous sweep ring
    final ringPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = isTop1 ? 2.4 : 2.15
      ..shader = SweepGradient(
        startAngle: 0,
        endAngle: math.pi * 2.0,
        transform: GradientRotation(phase * math.pi * 2.0),
        colors: isTop1
            ? const [
                Color(0xFFFFF5CC),
                Color(0xFFE9B954),
                Color(0xFFFF5E86),
                Color(0xFFD49638),
                Color(0xFFFFF5CC),
              ]
            : const [
                Color(0xFFFF385C),
                Color(0xFFFF82A8),
                Color(0xFFF3C66E),
                Color(0xFFFF385C),
              ],
      ).createShader(Rect.fromCircle(center: c, radius: r));
    canvas.drawCircle(c, r, ringPaint);
  }

  @override
  bool shouldRepaint(covariant _LiveAvatarRingPainter old) =>
      old.phase != phase || old.isTop1 != isTop1;
}

// =============================================================================
// Luxury Rank Badges: TOP 1 (Glowing Mini Bouquet + Heart), TOP 2, TOP 3, #4+
// =============================================================================

class _RankBadge extends StatelessWidget {
  const _RankBadge({required this.rank});

  final int rank;

  @override
  Widget build(BuildContext context) {
    if (rank == 1) {
      return const _TopOneBouquetBadge();
    }
    if (rank == 2) {
      return Container(
        key: const ValueKey<String>('lobby-rank-badge-2'),
        padding: const EdgeInsets.symmetric(horizontal: 6.5, vertical: 2.2),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(999),
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Color(0xFFFFF2F9),
              Color(0xFFE0C2D8),
              Color(0xFFB391AC),
            ],
          ),
          border: Border.all(
            color: const Color(0xFFFFF6FC).withValues(alpha: 0.85),
            width: 0.75,
          ),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFFE5BEDB).withValues(alpha: 0.30),
              blurRadius: 6,
            ),
          ],
        ),
        child: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.auto_awesome_rounded,
              size: 9.5,
              color: Color(0xFF441F3E),
            ),
            SizedBox(width: 2.5),
            Text(
              'TOP 2',
              style: TextStyle(
                fontFamily: 'BeVietnamPro',
                fontSize: 8.8,
                fontWeight: FontWeight.w900,
                letterSpacing: 0.3,
                color: Color(0xFF2A1428),
                height: 1.05,
              ),
            ),
          ],
        ),
      );
    }
    if (rank == 3) {
      return Container(
        key: const ValueKey<String>('lobby-rank-badge-3'),
        padding: const EdgeInsets.symmetric(horizontal: 6.5, vertical: 2.2),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(999),
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Color(0xFFFBE0BA),
              Color(0xFFDC9B5D),
              Color(0xFFA96531),
            ],
          ),
          border: Border.all(
            color: const Color(0xFFFFECD2).withValues(alpha: 0.78),
            width: 0.75,
          ),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFFDF9E61).withValues(alpha: 0.30),
              blurRadius: 6,
            ),
          ],
        ),
        child: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.local_fire_department_rounded,
              size: 9.5,
              color: Color(0xFF4A2208),
            ),
            SizedBox(width: 2),
            Text(
              'TOP 3',
              style: TextStyle(
                fontFamily: 'BeVietnamPro',
                fontSize: 8.8,
                fontWeight: FontWeight.w900,
                letterSpacing: 0.3,
                color: Color(0xFF2B1506),
                height: 1.05,
              ),
            ),
          ],
        ),
      );
    }

    return Container(
      key: ValueKey<String>('lobby-rank-badge-$rank'),
      padding: const EdgeInsets.symmetric(horizontal: 6.5, vertical: 2),
      decoration: BoxDecoration(
        color: const Color(0xFF0E0819).withValues(alpha: 0.76),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: DnkColors.gold.withValues(alpha: 0.44),
          width: 0.75,
        ),
      ),
      child: Text(
        '#$rank',
        style: const TextStyle(
          fontFamily: 'BeVietnamPro',
          fontSize: 9.0,
          fontWeight: FontWeight.w800,
          color: DnkColors.goldBright,
          height: 1.05,
        ),
      ),
    );
  }
}

/// Top 1 luxury champagne-gold shimmer badge featuring a bespoke custom-painted
/// mini glowing bouquet + floating ruby heart emblem.
class _TopOneBouquetBadge extends StatelessWidget {
  const _TopOneBouquetBadge();

  Widget _buildPill(double phase) {
    final sweep = -0.6 + phase * 2.2;
    return Container(
      key: const ValueKey<String>('lobby-rank-badge-1'),
      padding: const EdgeInsets.fromLTRB(5.5, 2.2, 7.5, 2.2),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(999),
        gradient: LinearGradient(
          begin: Alignment(sweep - 0.8, -1),
          end: Alignment(sweep + 0.8, 1),
          colors: const [
            Color(0xFFD79B3C),
            Color(0xFFFFF6CE),
            Color(0xFFF3CA6C),
            Color(0xFFC8872E),
          ],
          stops: const [0.0, 0.42, 0.62, 1.0],
        ),
        border: Border.all(
          color: const Color(0xFFFFF9DF),
          width: 0.9,
        ),
        boxShadow: [
          BoxShadow(
            color: DnkColors.goldBright.withValues(alpha: 0.46),
            blurRadius: 8,
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: 16,
            height: 14,
            child: CustomPaint(
              painter: _BouquetHeartEmblemPainter(phase: phase),
            ),
          ),
          const SizedBox(width: 2.5),
          const Text(
            'TOP 1',
            style: TextStyle(
              fontFamily: 'BeVietnamPro',
              fontSize: 8.8,
              fontWeight: FontWeight.w900,
              letterSpacing: 0.35,
              color: Color(0xFF2B1603),
              height: 1.05,
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final reduce = _reduceMotion(context);
    return Semantics(
      label: 'TOP 1 Hoa và Tim nổi bật',
      child: RepaintBoundary(
        child: reduce
            ? _buildPill(0.42)
            : AnimatedBuilder(
                animation: LobbyAmbientClock.instance,
                builder: (_, _) => _buildPill(LobbyAmbientClock.instance.value),
              ),
      ),
    );
  }
}

/// Custom-painted miniature glowing floral bouquet wrapped in cream-gold silk
/// with a tiny floating crimson-rose heart and starlight glint.
class _BouquetHeartEmblemPainter extends CustomPainter {
  const _BouquetHeartEmblemPainter({required this.phase});

  final double phase;

  @override
  void paint(Canvas canvas, Size size) {
    final floatY = math.sin(phase * math.pi * 2.0) * 0.9;

    canvas.drawCircle(
      const Offset(6.5, 7.0),
      6.8,
      Paint()
        ..shader = ui.Gradient.radial(
          const Offset(6.5, 7.0),
          6.8,
          [
            const Color(0xFFFFF9DC).withValues(alpha: 0.72),
            Colors.transparent,
          ],
        ),
    );

    final cone = Path()
      ..moveTo(3.0, 7.0)
      ..lineTo(9.4, 7.0)
      ..lineTo(6.2, 13.4)
      ..close();
    canvas.drawPath(
      cone,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFFFFFBF0), Color(0xFFE7C485)],
        ).createShader(const Rect.fromLTWH(3, 7, 7, 7)),
    );
    canvas.drawPath(
      cone,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.55
        ..color = const Color(0xFF9A611C),
    );

    canvas.drawLine(
      const Offset(4.8, 10.2),
      const Offset(7.6, 10.2),
      Paint()
        ..strokeWidth = 1.2
        ..strokeCap = StrokeCap.round
        ..color = const Color(0xFFD62849),
    );

    final leafPaint = Paint()..color = const Color(0xFF2B7A4B);
    canvas.drawOval(
      Rect.fromCenter(center: const Offset(3.2, 6.0), width: 3.2, height: 1.8),
      leafPaint,
    );
    canvas.drawOval(
      Rect.fromCenter(center: const Offset(9.2, 6.0), width: 3.2, height: 1.8),
      leafPaint,
    );

    canvas.drawCircle(const Offset(4.3, 5.1), 1.9, Paint()..color = const Color(0xFFFF6D8A));
    canvas.drawCircle(const Offset(8.1, 5.2), 1.8, Paint()..color = const Color(0xFFFF9A72));
    canvas.drawCircle(const Offset(6.2, 3.9), 2.0, Paint()..color = const Color(0xFFFF3E64));
    canvas.drawCircle(const Offset(6.2, 6.0), 1.6, Paint()..color = const Color(0xFFFFF0C8));
    canvas.drawCircle(const Offset(5.8, 3.5), 0.55, Paint()..color = const Color(0xFFFFDDE6));

    final hc = Offset(12.6, 4.4 + floatY);
    canvas.drawCircle(
      hc,
      3.8,
      Paint()
        ..shader = ui.Gradient.radial(
          hc,
          3.8,
          [
            const Color(0xFFFF4D73).withValues(alpha: 0.45),
            Colors.transparent,
          ],
        ),
    );
    final heart = Path()
      ..moveTo(hc.dx, hc.dy + 2.5)
      ..cubicTo(hc.dx - 3.4, hc.dy + 0.4, hc.dx - 3.2, hc.dy - 2.2, hc.dx - 1.4, hc.dy - 2.2)
      ..cubicTo(hc.dx - 0.5, hc.dy - 2.2, hc.dx, hc.dy - 1.4, hc.dx, hc.dy - 0.9)
      ..cubicTo(hc.dx, hc.dy - 1.4, hc.dx + 0.5, hc.dy - 2.2, hc.dx + 1.4, hc.dy - 2.2)
      ..cubicTo(hc.dx + 3.2, hc.dy - 2.2, hc.dx + 3.4, hc.dy + 0.4, hc.dx, hc.dy + 2.5)
      ..close();
    canvas.drawPath(heart, Paint()..color = const Color(0xFFE61E4D));
    canvas.drawCircle(
      hc.translate(-0.9, -0.9),
      0.6,
      Paint()..color = const Color(0xFFFFDCE5),
    );
  }

  @override
  bool shouldRepaint(covariant _BouquetHeartEmblemPainter old) =>
      old.phase != phase;
}

/// Framed 2:3 portrait cover art thumbnail with pulsing LIVE badge and
/// circular DJ avatar tucked cleanly at the bottom-right corner.
class _CoverThumbWithDj extends StatelessWidget {
  const _CoverThumbWithDj({
    required this.room,
    required this.isTop1,
  });

  final Room room;
  final bool isTop1;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 72,
      height: 98,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isTop1
              ? DnkColors.goldBright.withValues(alpha: 0.85)
              : DnkColors.gold.withValues(alpha: 0.38),
          width: isTop1 ? 1.25 : 0.95,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.45),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(13),
        child: Stack(
          fit: StackFit.expand,
          children: [
            LobbyRoomBackdrop(
              room: room,
              isTop1: isTop1,
              cleanCover: true,
              cacheWidth: 320,
            ),
            const Positioned(
              top: 5,
              left: 5,
              child: _MiniLiveTag(),
            ),
            Positioned(
              right: 4,
              bottom: 4,
              child: _CircularDjLiveFrame(
                user: room.dj,
                size: 28,
                isTop1: isTop1,
                compactBadge: true,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MiniLiveTag extends StatelessWidget {
  const _MiniLiveTag();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5.5, vertical: 2),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(999),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFFFF4668), Color(0xFFD9113B)],
        ),
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.72),
          width: 0.75,
        ),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFFFF244E).withValues(alpha: 0.48),
            blurRadius: 6,
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const PulsingLiveDot(size: 3.5, color: Colors.white),
          const SizedBox(width: 3),
          const Text(
            'LIVE',
            style: TextStyle(
              fontFamily: 'BeVietnamPro',
              fontSize: 7.4,
              fontWeight: FontWeight.w900,
              letterSpacing: 0.5,
              color: Colors.white,
              height: 1.05,
            ),
          ),
        ],
      ),
    );
  }
}

/// Live pulsing mic-seat indicator pill (`X/8 ghế`).
class _LiveMicSeatPill extends StatelessWidget {
  const _LiveMicSeatPill({
    required this.occupied,
    required this.total,
    this.compact = false,
  });

  final int occupied;
  final int total;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final active = occupied > 0;
    final accent = active ? DnkColors.goldBright : DnkColors.textSecondary;
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 5.5 : 6.5,
        vertical: compact ? 1.8 : 2.2,
      ),
      decoration: BoxDecoration(
        color: const Color(0xFF100A1B).withValues(alpha: 0.78),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: (active ? DnkColors.goldBright : DnkColors.border)
              .withValues(alpha: active ? 0.45 : 0.65),
          width: 0.75,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          PulsingLiveDot(
            size: compact ? 3.5 : 4.0,
            color: active ? DnkColors.success : DnkColors.gold,
          ),
          const SizedBox(width: 3.5),
          Icon(
            Icons.mic_rounded,
            size: compact ? 9.5 : 10.5,
            color: accent,
          ),
          const SizedBox(width: 2),
          Text(
            '$occupied/$total ghế',
            style: TextStyle(
              fontFamily: 'BeVietnamPro',
              fontSize: compact ? 9.0 : 9.6,
              fontWeight: FontWeight.w700,
              color: accent,
              height: 1.05,
            ),
          ),
        ],
      ),
    );
  }
}
