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

bool _reduceMotion(BuildContext context) =>
    MediaQuery.maybeDisableAnimationsOf(context) ?? false;

String? _resolveAvatarUrl(BuildContext context, String? raw) {
  final trimmed = (raw ?? '').trim();
  if (trimmed.isEmpty) return null;
  try {
    return context.api.absoluteUrl(trimmed);
  } catch (_) {
    return trimmed;
  }
}

/// Clean, compact lobby live-room card featuring a prominent circular DJ Host
/// Avatar (`DnkAvatar`) framed by an animated golden/crimson live ring and
/// subtle equalizer dot, plus luxury rank badges (`TOP 1` with glowing mini
/// bouquet + floating heart emblem, `TOP 2` silver-rose, `TOP 3` bronze-gold,
/// and `#4+` pills). Built to remain 100% overflow-free down to 360 dp phones.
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
        return Semantics(
          button: true,
          excludeSemantics: true,
          label:
              '${rankLabel}Phòng Live: ${room.title}. DJ ${room.dj?.displayName ?? 'DJ'}. ${room.listenerCount} người đang nghe.',
          child: PressableScale(
            onTap: onTap,
            scale: 0.985,
            child: RepaintBoundary(
              child: featured ? _featured(context) : _compact(context),
            ),
          ),
        );
      },
    );
  }

  BoxDecoration get _frame {
    final borderColor = switch (rank) {
      1 => DnkColors.goldBright.withValues(alpha: 0.68),
      2 => const Color(0xFFE6CADB).withValues(alpha: 0.44),
      3 => const Color(0xFFDF9F68).withValues(alpha: 0.44),
      _ => DnkColors.gold.withValues(alpha: featured ? 0.42 : 0.22),
    };

    return BoxDecoration(
      borderRadius: BorderRadius.circular(18),
      gradient: _isTop1
          ? const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                Color(0xFF281D2E),
                Color(0xFF1C1423),
                Color(0xFF241A18),
              ],
            )
          : LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                DnkColors.surface2.withValues(alpha: 0.88),
                DnkColors.surface.withValues(alpha: 0.92),
              ],
            ),
      border: Border.all(
        color: borderColor,
        width: _isTop1 ? 1.25 : 0.95,
      ),
      boxShadow: _isTop1
          ? [
              BoxShadow(
                color: DnkColors.gold.withValues(alpha: 0.20),
                blurRadius: 16,
                offset: const Offset(0, 4),
              ),
            ]
          : featured
              ? [
                  BoxShadow(
                    color: DnkColors.gold.withValues(alpha: 0.14),
                    blurRadius: 16,
                    offset: const Offset(0, 5),
                  ),
                ]
              : null,
    );
  }

  TextStyle _t(
    double s, {
    FontWeight w = FontWeight.w500,
    Color c = DnkColors.textPrimary,
    double? h,
  }) =>
      TextStyle(
        fontFamily: 'BeVietnamPro',
        fontSize: s,
        fontWeight: w,
        color: c,
        height: h,
      );

  Widget _featured(BuildContext context) {
    final topic = (room.topic ?? '').trim();
    return Container(
      decoration: _frame,
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              _DjLiveAvatar(
                user: room.dj,
                size: 62,
                isTop1: _isTop1,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        if (rank != null && rank! > 0) ...[
                          _RankBadge(rank: rank!),
                          const SizedBox(width: 6),
                        ],
                        const Spacer(),
                        _listeners(),
                      ],
                    ),
                    const SizedBox(height: 5),
                    Text(
                      room.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: _t(15.5, w: FontWeight.w800, h: 1.18),
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            room.dj?.displayName ?? 'DJ',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: _t(12, w: FontWeight.w600, c: DnkColors.textSecondary),
                          ),
                        ),
                        if (topic.isNotEmpty) ...[
                          const SizedBox(width: 6),
                          Flexible(child: _topicChip(topic)),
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
    );
  }

  Widget _compact(BuildContext context) {
    final topic = (room.topic ?? '').trim();
    return Container(
      decoration: _frame,
      padding: const EdgeInsets.fromLTRB(10, 7.5, 10, 7.5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          // Prominent circular DJ Host Avatar with animated live ring + equalizer dot
          _DjLiveAvatar(
            user: room.dj,
            size: 50,
            isTop1: _isTop1,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                // Row 1: Room title + corner Rank Badge (or listener pill if unranked)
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
                          h: 1.18,
                          c: _isTop1
                              ? const Color(0xFFFFF6DE)
                              : DnkColors.textPrimary,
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

                // Row 2: Host DJ name + Topic chip + Listeners count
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
                        style: _t(11.2, w: FontWeight.w600, c: DnkColors.textSecondary),
                      ),
                    ),
                    if (topic.isNotEmpty) ...[
                      const SizedBox(width: 5),
                      Flexible(
                        flex: 3,
                        child: _topicChip(topic),
                      ),
                    ],
                    if (rank != null && rank! > 0) ...[
                      const SizedBox(width: 5),
                      _listeners(),
                    ],
                  ],
                ),
                const SizedBox(height: 4.5),

                // Row 3: Seated guests + Heart/Gift counters + Vào phòng CTA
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
                    _enterButton(),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _topicChip(String topic) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 6.5, vertical: 1.5),
        decoration: BoxDecoration(
          color: DnkColors.gold.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: DnkColors.gold.withValues(alpha: 0.34),
            width: 0.6,
          ),
        ),
        child: Text(
          LiveCategories.labelOf(topic),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: _t(9.5, w: FontWeight.w700, c: DnkColors.goldBright),
        ),
      );

  Widget _listeners() => Container(
        padding: const EdgeInsets.symmetric(horizontal: 6.5, vertical: 2),
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.36),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: DnkColors.gold.withValues(alpha: 0.22),
            width: 0.6,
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
            const SizedBox(width: 3),
            Text(
              '${room.listenerCount}',
              style: _t(10.5, w: FontWeight.w800, c: DnkColors.goldBright),
            ),
          ],
        ),
      );

  /// Seated avatars (up to 3) and one dot per mic seat: filled = occupied.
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
                    child: DnkAvatar(
                      imageUrl: _resolveAvatarUrl(context, seated[i].user?.avatarUrl),
                      initials: seated[i].user?.initials ?? '?',
                      size: 18,
                      borderColor: DnkColors.surface2,
                    ),
                  ),
              ],
            ),
          ),
        const SizedBox(width: 4),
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
                  color: s.isOccupied ? DnkColors.gold : Colors.transparent,
                  border: Border.all(
                    color: s.isOccupied
                        ? DnkColors.gold
                        : DnkColors.textTertiary.withValues(alpha: 0.55),
                    width: 0.9,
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
            const Icon(Icons.favorite_rounded, size: 11, color: DnkColors.heart),
            const SizedBox(width: 2.5),
            Text(_k(room.likeTotal), style: _t(10.5, c: DnkColors.textSecondary)),
          ],
          if (room.giftDiamondTotal > 0) ...[
            const SizedBox(width: 7),
            const Icon(
              Icons.card_giftcard_rounded,
              size: 11,
              color: DnkColors.goldBright,
            ),
            const SizedBox(width: 2.5),
            Text(
              _k(room.giftDiamondTotal),
              style: _t(10.5, c: DnkColors.textSecondary),
            ),
          ],
        ],
      );

  String _k(int n) => n >= 1000 ? '${(n / 1000).toStringAsFixed(1)}K' : '$n';

  Widget _enterButton({bool fullWidth = false}) => Container(
        alignment: Alignment.center,
        padding: EdgeInsets.symmetric(
          horizontal: fullWidth ? 0 : 10,
          vertical: fullWidth ? 8 : 4.5,
        ),
        decoration: BoxDecoration(
          gradient: _isTop1
              ? const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    Color(0xFFFFEAB0),
                    Color(0xFFE7B655),
                    Color(0xFFC48231),
                  ],
                )
              : DnkColors.goldGradient,
          borderRadius: BorderRadius.circular(18),
          boxShadow: [
            BoxShadow(
              color: DnkColors.gold.withValues(alpha: _isTop1 ? 0.38 : 0.25),
              blurRadius: 8,
            ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.play_arrow_rounded,
              size: 14,
              color: DnkColors.textOnGold,
            ),
            const SizedBox(width: 2),
            Text(
              'Vào phòng',
              style: _t(11, w: FontWeight.w800, c: DnkColors.textOnGold),
            ),
          ],
        ),
      );
}

// =============================================================================
// Prominent Circular DJ Host Avatar + Animated Golden/Crimson Live Ring
// =============================================================================

class _DjLiveAvatar extends StatefulWidget {
  const _DjLiveAvatar({
    required this.user,
    required this.size,
    required this.isTop1,
  });

  final User? user;
  final double size;
  final bool isTop1;

  @override
  State<_DjLiveAvatar> createState() => _DjLiveAvatarState();
}

class _DjLiveAvatarState extends State<_DjLiveAvatar>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ring = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2800),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_reduceMotion(context)) {
      _ring.stop();
      _ring.value = 0.25;
    } else if (!_ring.isAnimating) {
      _ring.repeat();
    }
  }

  @override
  void dispose() {
    _ring.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final outerSize = widget.size + 8;
    final avatarUrl = _resolveAvatarUrl(context, widget.user?.avatarUrl);
    final initials = widget.user?.initials ?? 'DJ';
    final animate = !_reduceMotion(context);

    return SizedBox(
      width: outerSize,
      height: outerSize + 4,
      child: Stack(
        alignment: Alignment.topCenter,
        clipBehavior: Clip.none,
        children: [
          // Animated golden/crimson live ring framing DnkAvatar
          SizedBox(
            width: outerSize,
            height: outerSize,
            child: CustomPaint(
              painter: _LiveAvatarRingPainter(
                clock: _ring,
                isTop1: widget.isTop1,
              ),
              child: Center(
                child: DnkAvatar(
                  imageUrl: avatarUrl,
                  initials: initials,
                  size: widget.size,
                  ring: widget.isTop1,
                  borderColor: widget.isTop1
                      ? DnkColors.goldBright.withValues(alpha: 0.72)
                      : DnkColors.ink,
                ),
              ),
            ),
          ),

          // Subtle live equalizer dot pill nestled cleanly on lower rim
          Positioned(
            bottom: 0,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 5.5, vertical: 2),
              decoration: BoxDecoration(
                color: const Color(0xFF140D1C),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: widget.isTop1
                      ? DnkColors.goldBright.withValues(alpha: 0.85)
                      : DnkColors.live.withValues(alpha: 0.85),
                  width: 1.0,
                ),
                boxShadow: [
                  BoxShadow(
                    color: (widget.isTop1 ? DnkColors.gold : DnkColors.live)
                        .withValues(alpha: 0.40),
                    blurRadius: 6,
                  ),
                ],
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  PulsingLiveDot(
                    size: 4.5,
                    color: widget.isTop1 ? DnkColors.goldBright : DnkColors.live,
                  ),
                  const SizedBox(width: 3),
                  WaveEqualizer(
                    height: 7.5,
                    barCount: 3,
                    barWidth: 1.7,
                    gap: 1.3,
                    color: widget.isTop1 ? DnkColors.goldBright : const Color(0xFFFF6B8B),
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
  _LiveAvatarRingPainter({
    required this.clock,
    required this.isTop1,
  }) : super(repaint: clock);

  final Animation<double> clock;
  final bool isTop1;

  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width * 0.5, size.height * 0.5);
    final r = size.shortestSide * 0.5 - 1.4;
    final t = clock.value;
    final breath = 0.5 + 0.5 * math.sin(t * math.pi * 2.0);

    // Subtle soft ambient glow ring (radial gradient, zero MaskFilter blur)
    canvas.drawCircle(
      c,
      r + 3.2,
      Paint()
        ..shader = ui.Gradient.radial(
          c,
          r + 3.4,
          [
            Colors.transparent,
            (isTop1 ? DnkColors.goldBright : DnkColors.live)
                .withValues(alpha: 0.14 + 0.12 * breath),
            Colors.transparent,
          ],
          const [0.70, 0.88, 1.0],
        ),
    );

    // Rotating luminous sweep ring
    final ringPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = isTop1 ? 2.4 : 2.1
      ..shader = SweepGradient(
        startAngle: 0,
        endAngle: math.pi * 2.0,
        transform: GradientRotation(t * math.pi * 2.0),
        colors: isTop1
            ? const [
                Color(0xFFFFF4C8),
                Color(0xFFE9B954),
                Color(0xFFFF5E86),
                Color(0xFFD49638),
                Color(0xFFFFF4C8),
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
      old.isTop1 != isTop1;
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
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(10),
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Color(0xFFF9EAF2),
              Color(0xFFDDC1D4),
              Color(0xFFB596AE),
            ],
          ),
          border: Border.all(
            color: const Color(0xFFFFF4FA).withValues(alpha: 0.72),
            width: 0.7,
          ),
        ),
        child: const Text(
          'TOP 2',
          style: TextStyle(
            fontFamily: 'BeVietnamPro',
            fontSize: 9,
            fontWeight: FontWeight.w900,
            letterSpacing: 0.35,
            color: Color(0xFF281426),
          ),
        ),
      );
    }
    if (rank == 3) {
      return Container(
        key: const ValueKey<String>('lobby-rank-badge-3'),
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(10),
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Color(0xFFF6D2A7),
              Color(0xFFD69558),
              Color(0xFFAA6934),
            ],
          ),
          border: Border.all(
            color: const Color(0xFFFFE7C6).withValues(alpha: 0.65),
            width: 0.7,
          ),
        ),
        child: const Text(
          'TOP 3',
          style: TextStyle(
            fontFamily: 'BeVietnamPro',
            fontSize: 9,
            fontWeight: FontWeight.w900,
            letterSpacing: 0.35,
            color: Color(0xFF2B1506),
          ),
        ),
      );
    }

    return Container(
      key: ValueKey<String>('lobby-rank-badge-$rank'),
      padding: const EdgeInsets.symmetric(horizontal: 6.5, vertical: 2),
      decoration: BoxDecoration(
        color: DnkColors.surface3.withValues(alpha: 0.9),
        borderRadius: BorderRadius.circular(9),
        border: Border.all(
          color: DnkColors.gold.withValues(alpha: 0.35),
          width: 0.7,
        ),
      ),
      child: Text(
        '#$rank',
        style: const TextStyle(
          fontFamily: 'BeVietnamPro',
          fontSize: 9.5,
          fontWeight: FontWeight.w800,
          color: DnkColors.goldBright,
        ),
      ),
    );
  }
}

/// Top 1 luxury champagne-gold shimmer badge featuring a bespoke custom-painted
/// mini glowing bouquet + floating ruby heart emblem.
class _TopOneBouquetBadge extends StatefulWidget {
  const _TopOneBouquetBadge();

  @override
  State<_TopOneBouquetBadge> createState() => _TopOneBouquetBadgeState();
}

class _TopOneBouquetBadgeState extends State<_TopOneBouquetBadge>
    with SingleTickerProviderStateMixin {
  late final AnimationController _shimmer = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2600),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_reduceMotion(context)) {
      _shimmer.stop();
      _shimmer.value = 0.45;
    } else if (!_shimmer.isAnimating) {
      _shimmer.repeat();
    }
  }

  @override
  void dispose() {
    _shimmer.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'TOP 1 Hoa và Tim nổi bật',
      child: AnimatedBuilder(
        animation: _shimmer,
        builder: (context, child) {
          final t = _shimmer.value;
          final sweep = -0.6 + t * 2.2;
          return Container(
            key: const ValueKey<String>('lobby-rank-badge-1'),
            padding: const EdgeInsets.fromLTRB(5.5, 2.5, 7, 2.5),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(11),
              gradient: LinearGradient(
                begin: Alignment(sweep - 0.8, -1),
                end: Alignment(sweep + 0.8, 1),
                colors: const [
                  Color(0xFFD79B3C),
                  Color(0xFFFFF4C4),
                  Color(0xFFF3CA6C),
                  Color(0xFFC8872E),
                ],
                stops: const [0.0, 0.42, 0.62, 1.0],
              ),
              border: Border.all(
                color: const Color(0xFFFFF7D8),
                width: 0.9,
              ),
              boxShadow: [
                BoxShadow(
                  color: DnkColors.goldBright.withValues(alpha: 0.42),
                  blurRadius: 8,
                ),
              ],
            ),
            child: child,
          );
        },
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 17,
              height: 15,
              child: CustomPaint(
                painter: _BouquetHeartEmblemPainter(clock: _shimmer),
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
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Custom-painted miniature glowing floral bouquet wrapped in cream-gold silk
/// with a tiny floating crimson-rose heart and starlight glint.
class _BouquetHeartEmblemPainter extends CustomPainter {
  _BouquetHeartEmblemPainter({required this.clock}) : super(repaint: clock);

  final Animation<double> clock;

  @override
  void paint(Canvas canvas, Size size) {
    final t = clock.value;
    final floatY = math.sin(t * math.pi * 2.0) * 0.9;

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
    // Highlight dots on blossoms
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
  bool shouldRepaint(covariant _BouquetHeartEmblemPainter old) => false;
}
