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

String _compactNumber(int n) {
  if (n >= 1000000) return '${(n / 1000000).toStringAsFixed(1)}M';
  if (n >= 1000) return '${(n / 1000).toStringAsFixed(1)}K';
  return '$n';
}

/// Flagship twilight-gold & velvet-glass live-room card for the DNK Radio Lobby.
///
/// * Full-bleed rich backdrop inside every card: prominently displays the DJ's
///   real `room.coverUrl` (or `room.dj?.coverUrl`) when set, or a curated
///   topic-specific ambient radio-night painterly illustration when unset,
///   blended with a smooth editorial directional scrim for effortless contrast.
/// * Prestige rank treatments: radiant champagne-gold `TOP 1` (with shimmering
///   custom-painted bouquet + ruby heart emblem), pearl-rose `TOP 2`, burnished
///   bronze-gold `TOP 3`, and sleek obsidian-gold `#4+` pills.
/// * Prominent circular DJ host avatar (`DnkAvatar`) inside a rotating live
///   ring + animated equalizer badge, VIP badge, live listener pill, speaker
///   mini-avatars + mic seat dots, hearts & gifts totals, and an elevated pill
///   CTA (`Vào nghe`).
/// * Zero `MaskFilter.blur`, zero `BackdropFilter`, wrapped in `RepaintBoundary`,
///   and 100% overflow-free across 360 dp, 390 dp, and 430 dp viewports.
class LobbyRoomCard extends StatelessWidget {
  const LobbyRoomCard({
    super.key,
    required this.room,
    required this.onTap,
    this.featured = false,
    this.rank,
  });

  final Room room;
  final VoidCallback onTap;
  final bool featured;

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
        final useUltraCompact = !featured && viewportHeight < 280;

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
                  : (useUltraCompact
                      ? _ultraCompactCard(context)
                      : _flagshipCard(context)),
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

  /// Metallic gradient outer rim + ambient elevation shadow calibrated by rank.
  Widget _luxuryShell({
    required Widget child,
    double radius = 22,
  }) {
    final visual = LobbyTopicVisuals.of(room.topic);
    final double rimWidth = switch (rank) {
      1 => 1.45,
      2 => 1.15,
      3 => 1.10,
      _ => featured ? 1.2 : 0.95,
    };

    final LinearGradient rimGradient = switch (rank) {
      1 => const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color(0xFFFFF7D2),
            Color(0xFFE9BA56),
            Color(0xFFFF7A9D),
            Color(0xFFC8832C),
            Color(0xFFFFF0B8),
          ],
          stops: [0.0, 0.28, 0.56, 0.80, 1.0],
        ),
      2 => const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color(0xFFFFEFF8),
            Color(0xFFDAB6D1),
            Color(0xFF93739D),
            Color(0xFFF3D9EA),
          ],
        ),
      3 => const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color(0xFFFFE5C2),
            Color(0xFFDC9859),
            Color(0xFF985826),
            Color(0xFFF1C089),
          ],
        ),
      _ => LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            visual.chipAccent.withValues(alpha: 0.44),
            DnkColors.gold.withValues(alpha: 0.22),
            visual.glowSecondary.withValues(alpha: 0.28),
          ],
        ),
    };

    final List<BoxShadow> shadows = switch (rank) {
      1 => [
          BoxShadow(
            color: DnkColors.gold.withValues(alpha: 0.24),
            blurRadius: 18,
            offset: const Offset(0, 5),
          ),
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.42),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      2 => [
          BoxShadow(
            color: const Color(0xFFE5B8D8).withValues(alpha: 0.14),
            blurRadius: 14,
            offset: const Offset(0, 4),
          ),
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.36),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      3 => [
          BoxShadow(
            color: const Color(0xFFDE9B5C).withValues(alpha: 0.14),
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
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.34),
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
              ),
            ),
            child,
          ],
        ),
      ),
    );
  }

  /// Primary flagship vertical Lobby room card (~144 dp height).
  Widget _flagshipCard(BuildContext context) {
    final topic = (room.topic ?? '').trim();
    final vipTier = room.dj?.vipTier ?? 0;

    return _luxuryShell(
      radius: 22,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Row 1: Rank prestige badge + Topic pill (left) · Live listener count pill (right)
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                if (rank != null && rank! > 0) ...[
                  _RankBadge(rank: rank!),
                  const SizedBox(width: 6),
                ],
                Expanded(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: topic.isNotEmpty
                        ? _topicChip(topic)
                        : const SizedBox.shrink(),
                  ),
                ),
                const SizedBox(width: 6),
                _listeners(showPulse: true),
              ],
            ),
            const SizedBox(height: 9),

            // Row 2: Prominent Circular DJ Live Avatar + Editorial Room Title & DJ Identity
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                _DjLiveAvatar(
                  user: room.dj,
                  size: 50,
                  isTop1: _isTop1,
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
                        style: _t(
                          14.6,
                          w: FontWeight.w800,
                          h: 1.18,
                          ls: -0.15,
                          c: _isTop1
                              ? const Color(0xFFFFF8E6)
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
                      const SizedBox(height: 4.5),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Icon(
                            Icons.mic_rounded,
                            size: 12,
                            color: _isTop1
                                ? DnkColors.goldBright
                                : DnkColors.gold,
                          ),
                          const SizedBox(width: 3.5),
                          Flexible(
                            child: Text(
                              room.dj?.displayName ?? 'DJ',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: _t(
                                11.6,
                                w: FontWeight.w600,
                                c: const Color(0xFFE7DBEE),
                              ),
                            ),
                          ),
                          if (vipTier > 0) ...[
                            const SizedBox(width: 5.5),
                            VipBadge(level: vipTier, compact: true),
                          ],
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 9),

            // Hairline velvet-gold divider
            Container(
              height: 0.7,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    Colors.transparent,
                    (_isTop1 ? DnkColors.goldBright : DnkColors.gold)
                        .withValues(alpha: _isTop1 ? 0.36 : 0.22),
                    Colors.transparent,
                  ],
                ),
              ),
            ),
            const SizedBox(height: 7.5),

            // Row 3: Live Speaker Seats + Hearts & Gifts (left) · Elevated Pill CTA (right)
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: Row(
                    children: [
                      Flexible(
                        flex: 3,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: _seatsBlock(context),
                        ),
                      ),
                      if (room.likeTotal > 0 || room.giftDiamondTotal > 0) ...[
                        const SizedBox(width: 8),
                        Flexible(
                          flex: 3,
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: _counters(),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                _enterButton(),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// Expanded spotlight variant when `featured: true`.
  Widget _featuredCard(BuildContext context) {
    final topic = (room.topic ?? '').trim();
    final vipTier = room.dj?.vipTier ?? 0;

    return _luxuryShell(
      radius: 24,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                if (rank != null && rank! > 0) ...[
                  _RankBadge(rank: rank!),
                  const SizedBox(width: 6),
                ],
                Expanded(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: topic.isNotEmpty
                        ? _topicChip(topic)
                        : const SizedBox.shrink(),
                  ),
                ),
                const SizedBox(width: 6),
                _listeners(showPulse: true),
              ],
            ),
            const SizedBox(height: 11),
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                _DjLiveAvatar(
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
                          16,
                          w: FontWeight.w800,
                          h: 1.18,
                          c: _isTop1
                              ? const Color(0xFFFFF8E6)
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
                      const SizedBox(height: 5),
                      Row(
                        children: [
                          Icon(
                            Icons.mic_rounded,
                            size: 12.5,
                            color: DnkColors.goldBright,
                          ),
                          const SizedBox(width: 4),
                          Flexible(
                            child: Text(
                              room.dj?.displayName ?? 'DJ',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: _t(
                                12.2,
                                w: FontWeight.w600,
                                c: const Color(0xFFE7DBEE),
                              ),
                            ),
                          ),
                          if (vipTier > 0) ...[
                            const SizedBox(width: 6),
                            VipBadge(level: vipTier, compact: true),
                          ],
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: _seatsBlock(context),
                  ),
                ),
                const Spacer(),
                _counters(),
              ],
            ),
            const SizedBox(height: 10),
            _enterButton(fullWidth: true),
          ],
        ),
      ),
    );
  }

  /// Ultra-compact adaptive luxury layout (~88 dp tall) used automatically only
  /// inside height-constrained preview boxes (`viewportHeight < 280`).
  Widget _ultraCompactCard(BuildContext context) {
    final topic = (room.topic ?? '').trim();
    final vipTier = room.dj?.vipTier ?? 0;

    return _luxuryShell(
      radius: 19,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 7, 10, 7),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            _DjLiveAvatar(
              user: room.dj,
              size: 48,
              isTop1: _isTop1,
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
                                ? const Color(0xFFFFF8E6)
                                : DnkColors.textPrimary,
                            shadows: const [
                              Shadow(
                                color: Color(0x9906030C),
                                blurRadius: 4,
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      if (rank != null && rank! > 0)
                        _RankBadge(rank: rank!)
                      else
                        _listeners(),
                    ],
                  ),
                  const SizedBox(height: 3.5),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Icon(
                        Icons.mic_rounded,
                        size: 11.5,
                        color: _isTop1 ? DnkColors.goldBright : DnkColors.gold,
                      ),
                      const SizedBox(width: 3),
                      Flexible(
                        flex: 3,
                        child: Text(
                          room.dj?.displayName ?? 'DJ',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: _t(11.2, w: FontWeight.w600, c: const Color(0xFFE4D8EC)),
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
                          child: _topicChip(topic, compact: true),
                        ),
                      ],
                      if (rank != null && rank! > 0) ...[
                        const SizedBox(width: 5),
                        _listeners(),
                      ],
                    ],
                  ),
                  const SizedBox(height: 4.5),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(
                        child: Row(
                          children: [
                            Flexible(
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: Alignment.centerLeft,
                                child: _seatsBlock(context),
                              ),
                            ),
                            if (room.likeTotal > 0 || room.giftDiamondTotal > 0) ...[
                              const SizedBox(width: 6),
                              Flexible(
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  alignment: Alignment.centerLeft,
                                  child: _counters(),
                                ),
                              ),
                            ],
                          ],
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

  Widget _topicChip(String topic, {bool compact = false}) {
    final visual = LobbyTopicVisuals.of(topic);
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 6.5 : 8,
        vertical: compact ? 1.8 : 2.8,
      ),
      decoration: BoxDecoration(
        color: const Color(0xFF0E0818).withValues(alpha: 0.72),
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
            size: compact ? 9.5 : 10.5,
            color: visual.chipAccent,
          ),
          const SizedBox(width: 3.5),
          Flexible(
            child: Text(
              LiveCategories.labelOf(topic),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: _t(
                compact ? 9.2 : 9.8,
                w: FontWeight.w700,
                c: visual.chipAccent,
                h: 1.05,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _listeners({bool showPulse = false}) => Container(
        padding: EdgeInsets.symmetric(
          horizontal: showPulse ? 8 : 6.5,
          vertical: showPulse ? 3 : 2,
        ),
        decoration: BoxDecoration(
          color: const Color(0xFF0C0716).withValues(alpha: 0.78),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: (_isTop1 ? DnkColors.goldBright : DnkColors.gold)
                .withValues(alpha: _isTop1 ? 0.46 : 0.28),
            width: 0.75,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (showPulse) ...[
              PulsingLiveDot(
                size: 4.5,
                color: _isTop1 ? DnkColors.goldBright : DnkColors.live,
              ),
              const SizedBox(width: 4.5),
            ],
            const Icon(
              Icons.headphones_rounded,
              size: 11,
              color: DnkColors.goldBright,
            ),
            const SizedBox(width: 3),
            Text(
              _compactNumber(room.listenerCount),
              style: _t(
                10.4,
                w: FontWeight.w800,
                c: const Color(0xFFFFF3D6),
                h: 1.05,
              ),
            ),
          ],
        ),
      );

  /// Seated avatars (up to 3) and one luminous dot per mic seat.
  Widget _seatsBlock(BuildContext context) {
    final seats = room.seats.where((s) => !s.isLocked).toList(growable: false);
    if (seats.isEmpty) return const SizedBox.shrink();
    final seated = seats
        .where((s) => s.isOccupied && s.user != null)
        .take(3)
        .toList(growable: false);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (seated.isNotEmpty)
          SizedBox(
            width: 14.0 * seated.length + 7,
            height: 20,
            child: Stack(
              children: [
                for (var i = 0; i < seated.length; i++)
                  Positioned(
                    left: i * 13.0,
                    child: _SafeSeatAvatar(
                      rawUrl: seated[i].user?.avatarUrl,
                      initials: seated[i].user?.initials ?? '?',
                    ),
                  ),
              ],
            ),
          ),
        if (seated.isNotEmpty) const SizedBox(width: 5),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final s in seats.take(6))
              Container(
                width: 5.5,
                height: 5.5,
                margin: const EdgeInsets.only(right: 2.5),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: s.isOccupied
                      ? (_isTop1 ? DnkColors.goldBright : DnkColors.gold)
                      : const Color(0xFF0E0818).withValues(alpha: 0.55),
                  border: Border.all(
                    color: s.isOccupied
                        ? DnkColors.goldGlow
                        : const Color(0xFFD5C4E0).withValues(alpha: 0.42),
                    width: 0.85,
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }

  Widget _counters() => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (room.likeTotal > 0) ...[
            const Icon(Icons.favorite_rounded, size: 11.5, color: DnkColors.heart),
            const SizedBox(width: 3),
            Text(
              _compactNumber(room.likeTotal),
              style: _t(10.6, w: FontWeight.w700, c: const Color(0xFFE7DBEE)),
            ),
          ],
          if (room.giftDiamondTotal > 0) ...[
            if (room.likeTotal > 0) const SizedBox(width: 8),
            const Icon(
              Icons.card_giftcard_rounded,
              size: 11.5,
              color: DnkColors.goldBright,
            ),
            const SizedBox(width: 3),
            Text(
              _compactNumber(room.giftDiamondTotal),
              style: _t(10.6, w: FontWeight.w700, c: const Color(0xFFFFE5B0)),
            ),
          ],
        ],
      );

  /// Elevated luxury pill CTA:
  /// * TOP 1 (or featured): gleaming metallic champagne-gold jewel button.
  /// * TOP 2+: sculpted velvet-obsidian pill with champagne-gold rim & luminous
  ///   gold play glyph for crisp hierarchy without repetitive yellow blocks.
  Widget _enterButton({bool fullWidth = false, bool compact = false}) {
    final bool goldFill = _isTop1 || fullWidth;
    return Container(
      alignment: Alignment.center,
      padding: EdgeInsets.symmetric(
        horizontal: fullWidth ? 0 : (compact ? 10 : 12),
        vertical: fullWidth ? 8.5 : (compact ? 4.5 : 5.5),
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
                  const Color(0xFF2B1D39).withValues(alpha: 0.92),
                  const Color(0xFF170F24).withValues(alpha: 0.94),
                ],
              ),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: goldFill
              ? const Color(0xFFFFF8DF).withValues(alpha: 0.85)
              : DnkColors.goldBright.withValues(alpha: 0.56),
          width: goldFill ? 0.9 : 0.95,
        ),
        boxShadow: [
          BoxShadow(
            color: DnkColors.gold.withValues(alpha: goldFill ? 0.36 : 0.16),
            blurRadius: goldFill ? 12 : 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.play_arrow_rounded,
            size: compact ? 13.5 : 14.5,
            color: goldFill ? DnkColors.textOnGold : DnkColors.goldBright,
          ),
          const SizedBox(width: 2.5),
          Text(
            'Vào nghe',
            style: _t(
              compact ? 10.6 : 11.2,
              w: FontWeight.w800,
              c: goldFill ? DnkColors.textOnGold : const Color(0xFFFFF2D4),
              h: 1.05,
            ),
          ),
        ],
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
// Prominent Circular DJ Host Avatar + Rotating Luminous Live Ring
// =============================================================================

class _DjLiveAvatar extends StatelessWidget {
  const _DjLiveAvatar({
    required this.user,
    required this.size,
    required this.isTop1,
  });

  final User? user;
  final double size;
  final bool isTop1;

  @override
  Widget build(BuildContext context) {
    final outerSize = size + 8;
    final avatarUrl = _resolveAvatarUrl(context, user?.avatarUrl);
    final isAsset = avatarUrl != null && avatarUrl.startsWith('asset://');
    final initials = user?.initials ?? 'DJ';
    final animate = !_reduceMotion(context);

    return SizedBox(
      width: outerSize,
      height: outerSize + 4,
      child: Stack(
        alignment: Alignment.topCenter,
        clipBehavior: Clip.none,
        children: [
          SizedBox(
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
                DnkAvatar(
                  imageUrl: isAsset ? null : avatarUrl,
                  initials: initials,
                  size: size,
                  ring: isTop1,
                  borderColor: isTop1
                      ? DnkColors.goldBright.withValues(alpha: 0.78)
                      : const Color(0xFF140D1F),
                ),
                if (isAsset)
                  SizedBox(
                    width: size - 2,
                    height: size - 2,
                    child: ClipOval(
                      child: Image.asset(
                        avatarUrl.substring('asset://'.length),
                        fit: BoxFit.cover,
                      ),
                    ),
                  ),
              ],
            ),
          ),

          // Sleek live equalizer capsule nestled cleanly on lower rim
          Positioned(
            bottom: 0,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: const Color(0xFF120A1D),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: isTop1
                      ? DnkColors.goldBright.withValues(alpha: 0.90)
                      : DnkColors.live.withValues(alpha: 0.88),
                  width: 0.95,
                ),
                boxShadow: [
                  BoxShadow(
                    color: (isTop1 ? DnkColors.gold : DnkColors.live)
                        .withValues(alpha: 0.42),
                    blurRadius: 6,
                  ),
                ],
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  PulsingLiveDot(
                    size: 4.5,
                    color: isTop1 ? DnkColors.goldBright : DnkColors.live,
                  ),
                  const SizedBox(width: 3),
                  WaveEqualizer(
                    height: 7.5,
                    barCount: 3,
                    barWidth: 1.7,
                    gap: 1.3,
                    color: isTop1
                        ? DnkColors.goldBright
                        : const Color(0xFFFF6D8E),
                    animate: animate,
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
                .withValues(alpha: 0.16 + 0.12 * breath),
            Colors.transparent,
          ],
          const [0.68, 0.88, 1.0],
        ),
    );

    // Rotating luminous sweep ring
    final ringPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = isTop1 ? 2.4 : 2.1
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
                Color(0xFFFF3B5C),
                Color(0xFFFF8866),
                Color(0xFFE6B65A),
                Color(0xFFFF3B5C),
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
        padding: const EdgeInsets.symmetric(horizontal: 7.5, vertical: 2.6),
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
            width: 0.8,
          ),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFFE5BEDB).withValues(alpha: 0.30),
              blurRadius: 8,
            ),
          ],
        ),
        child: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.auto_awesome_rounded,
              size: 10,
              color: Color(0xFF441F3E),
            ),
            SizedBox(width: 3),
            Text(
              'TOP 2',
              style: TextStyle(
                fontFamily: 'BeVietnamPro',
                fontSize: 9.2,
                fontWeight: FontWeight.w900,
                letterSpacing: 0.35,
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
        padding: const EdgeInsets.symmetric(horizontal: 7.5, vertical: 2.6),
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
            width: 0.8,
          ),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFFDF9E61).withValues(alpha: 0.30),
              blurRadius: 8,
            ),
          ],
        ),
        child: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.local_fire_department_rounded,
              size: 10,
              color: Color(0xFF4A2208),
            ),
            SizedBox(width: 2.5),
            Text(
              'TOP 3',
              style: TextStyle(
                fontFamily: 'BeVietnamPro',
                fontSize: 9.2,
                fontWeight: FontWeight.w900,
                letterSpacing: 0.35,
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
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.4),
      decoration: BoxDecoration(
        color: const Color(0xFF0E0819).withValues(alpha: 0.78),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: DnkColors.gold.withValues(alpha: 0.42),
          width: 0.75,
        ),
      ),
      child: Text(
        '#$rank',
        style: const TextStyle(
          fontFamily: 'BeVietnamPro',
          fontSize: 9.5,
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
      padding: const EdgeInsets.fromLTRB(6, 2.6, 8, 2.6),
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
          width: 0.95,
        ),
        boxShadow: [
          BoxShadow(
            color: DnkColors.goldBright.withValues(alpha: 0.46),
            blurRadius: 10,
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: 17,
            height: 15,
            child: CustomPaint(
              painter: _BouquetHeartEmblemPainter(phase: phase),
            ),
          ),
          const SizedBox(width: 3),
          const Text(
            'TOP 1',
            style: TextStyle(
              fontFamily: 'BeVietnamPro',
              fontSize: 9.2,
              fontWeight: FontWeight.w900,
              letterSpacing: 0.4,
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

    // 1. Soft luminous golden glow behind the bouquet
    canvas.drawCircle(
      const Offset(7.0, 7.5),
      7.2,
      Paint()
        ..shader = ui.Gradient.radial(
          const Offset(7.0, 7.5),
          7.2,
          [
            const Color(0xFFFFF9DC).withValues(alpha: 0.72),
            Colors.transparent,
          ],
        ),
    );

    // 2. Tiny bouquet wrapper cone (ivory-champagne paper)
    final cone = Path()
      ..moveTo(3.2, 7.4)
      ..lineTo(9.8, 7.4)
      ..lineTo(6.5, 14.0)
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

    // Tiny crimson bow tied around the bouquet stem
    canvas.drawLine(
      const Offset(5.0, 10.6),
      const Offset(8.0, 10.6),
      Paint()
        ..strokeWidth = 1.25
        ..strokeCap = StrokeCap.round
        ..color = const Color(0xFFD62849),
    );

    // 3. Delicate emerald leaves tucked behind the blossoms
    final leafPaint = Paint()..color = const Color(0xFF2B7A4B);
    canvas.drawOval(
      Rect.fromCenter(center: const Offset(3.4, 6.4), width: 3.4, height: 1.9),
      leafPaint,
    );
    canvas.drawOval(
      Rect.fromCenter(center: const Offset(9.6, 6.4), width: 3.4, height: 1.9),
      leafPaint,
    );

    // 4. Cluster of miniature rose, peach & ivory blossoms
    canvas.drawCircle(const Offset(4.5, 5.4), 2.0, Paint()..color = const Color(0xFFFF6D8A));
    canvas.drawCircle(const Offset(8.5, 5.5), 1.9, Paint()..color = const Color(0xFFFF9A72));
    canvas.drawCircle(const Offset(6.5, 4.2), 2.1, Paint()..color = const Color(0xFFFF3E64));
    canvas.drawCircle(const Offset(6.5, 6.4), 1.7, Paint()..color = const Color(0xFFFFF0C8));
    canvas.drawCircle(const Offset(6.1, 3.8), 0.6, Paint()..color = const Color(0xFFFFDDE6));
    canvas.drawCircle(const Offset(4.2, 5.0), 0.5, Paint()..color = const Color(0xFFFFE5EC));

    // 5. Floating glowing ruby-rose heart hovering beside-top-right of bouquet
    final hc = Offset(13.2, 4.6 + floatY);
    canvas.drawCircle(
      hc,
      4.0,
      Paint()
        ..shader = ui.Gradient.radial(
          hc,
          4.0,
          [
            const Color(0xFFFF4D73).withValues(alpha: 0.45),
            Colors.transparent,
          ],
        ),
    );
    final heart = Path()
      ..moveTo(hc.dx, hc.dy + 2.6)
      ..cubicTo(hc.dx - 3.6, hc.dy + 0.5, hc.dx - 3.4, hc.dy - 2.3, hc.dx - 1.5, hc.dy - 2.3)
      ..cubicTo(hc.dx - 0.5, hc.dy - 2.3, hc.dx, hc.dy - 1.5, hc.dx, hc.dy - 1.0)
      ..cubicTo(hc.dx, hc.dy - 1.5, hc.dx + 0.5, hc.dy - 2.3, hc.dx + 1.5, hc.dy - 2.3)
      ..cubicTo(hc.dx + 3.4, hc.dy - 2.3, hc.dx + 3.6, hc.dy + 0.5, hc.dx, hc.dy + 2.6)
      ..close();
    canvas.drawPath(heart, Paint()..color = const Color(0xFFE61E4D));
    canvas.drawCircle(
      hc.translate(-1.0, -1.0),
      0.65,
      Paint()..color = const Color(0xFFFFDCE5),
    );
  }

  @override
  bool shouldRepaint(covariant _BouquetHeartEmblemPainter old) =>
      old.phase != phase;
}
