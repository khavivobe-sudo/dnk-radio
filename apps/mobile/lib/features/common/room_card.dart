import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';

import '../../core/app_services.dart';
import '../../core/models/models.dart';
import '../../core/state/live_presence_state.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/brand.dart';
import '../../core/widgets/common.dart';
import 'motion.dart';
import 'ui.dart';
import 'room_card_arch.dart';

// Re-export the arch primitives: they used to live in this file, and other
// features (home/, search/) import them through it. Keeping the export here
// means the public surface is unchanged by the 2026-11 refactor.
export 'room_card_arch.dart';

// ============================================================================
// DNK Radio — arched-window card system
//
// The brand motif is an antique arched window with warm copper light spilling
// through it (the illustration on dunukha.store). This file contains the full
// geometry / paint / motion kit for that motif, plus the Home lobby card, the
// "follow live" medallion and the Top-Live podium card built on top of it.
//
// Everything is painted with pure `CustomPainter` code: no new packages, no
// `saveLayer` in hot paths, arch `Path`s cached per size, and every animated
// layer lives inside its own `RepaintBoundary`.
// ============================================================================


// ============================================================================
// Small live indicators (shared with Search / Admin through dnk_ui.dart)
// ============================================================================

/// Pulsing "LIVE" badge with the room's elapsed time.
class LiveBadge extends StatelessWidget {
  const LiveBadge({
    super.key,
    this.startedAt,
    this.label = 'LIVE',
    this.dense = false,
  });

  final DateTime? startedAt;
  final String label;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: dense ? 7 : 9,
        vertical: dense ? 3 : 4,
      ),
      decoration: BoxDecoration(
        gradient: DnkColors.liveGradient,
        borderRadius: BorderRadius.circular(DnkRadius.pill),
        boxShadow: [
          BoxShadow(
            color: DnkColors.live.withValues(alpha: 0.32),
            blurRadius: 12,
            spreadRadius: 1,
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          LiveDot(size: dense ? 5.5 : 6.5),
          const SizedBox(width: 4),
          Text(
            label,
            style: TextStyle(
              fontFamily: 'BeVietnamPro',
              fontSize: dense ? 9 : 10,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.6,
              color: Colors.white,
            ),
          ),
          if (startedAt != null) ...[
            const SizedBox(width: 5),
            LiveElapsed(
              startedAt: startedAt!,
              style: TextStyle(
                fontFamily: 'BeVietnamPro',
                fontSize: dense ? 9 : 10,
                fontWeight: FontWeight.w600,
                color: Colors.white.withValues(alpha: 0.92),
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Live clock that ticks once per second (used on room cards / room lists).
class LiveElapsed extends StatefulWidget {
  const LiveElapsed({
    super.key,
    required this.startedAt,
    this.style,
    this.prefix = '',
  });

  final DateTime startedAt;
  final TextStyle? style;
  final String prefix;

  @override
  State<LiveElapsed> createState() => _LiveElapsedState();
}

class _LiveElapsedState extends State<LiveElapsed> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Text(
      '${widget.prefix}${formatElapsed(widget.startedAt)}',
      style:
          widget.style ??
          const TextStyle(
            fontFamily: 'BeVietnamPro',
            fontSize: 11,
            color: DnkColors.textTertiary,
            fontFeatures: [FontFeature.tabularFigures()],
          ),
    );
  }
}

// ============================================================================
// The signature landscape live-room card
// ============================================================================

/// A wide, arched window into a live room — the Home lobby's signature card.
///
/// Landscape 16:10, an elliptical crown ([ArchWindow]), warm light behind
/// upper glass, a painted gold frame and a slow light sweep. Only four visual
/// elements live inside: the LIVE pill, the listener count, the title + DJ row
/// and the equaliser / likes group.
///
/// Put it in a `SliverList`/`ListView` with 16 px gaps and 20 px side padding;
/// wrap it in [FadeSlideIn] with the list index for the staggered entrance.
class ArchedWindowCard extends StatelessWidget {
  const ArchedWindowCard({
    super.key,
    required this.room,
    this.onTap,
    this.index = 0,
  });

  /// Landscape aperture ratio — wider than the old square grid cards.
  static const double aspectRatio = 16 / 10;

  final Room room;
  final VoidCallback? onTap;

  /// Position in the list; drives the light-sweep phase so cards don't flash
  /// in unison.
  final int index;

  @override
  Widget build(BuildContext context) {
    // Rebuild when the registry learns the room ended, so a card for a finished
    // stream drops out without waiting for the page's next fetch.
    return AnimatedBuilder(
      animation: LivePresence.instance,
      builder: (context, _) {
        if (LivePresence.instance.isRoomEnded(room.id)) {
          return const SizedBox.shrink();
        }
        return _buildCard(context);
      },
    );
  }

  Widget _buildCard(BuildContext context) {
    final djName = room.dj?.displayName ?? 'DJ';
    return Semantics(
      button: true,
      excludeSemantics: true,
      label:
          'Phòng Live: ${room.title}. DJ $djName. '
          '${room.listenerCount} người đang nghe.',
      child: PressableScale(
        onTap: onTap,
        scale: 0.975,
        child: RepaintBoundary(
          child: AspectRatio(
            aspectRatio: aspectRatio,
            child: LayoutBuilder(
              builder: (context, constraints) {
                final size = constraints.biggest;
                final head = ArchWindow.headFor(size.width);
                return Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Positioned.fill(
                      child: ClipPath(
                        clipper: ArchWindowClipper(head: head),
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            _Cover(room: room),
                            const _Scrim(),
                            IgnorePointer(
                              child: CustomPaint(
                                painter: ArchGlowPainter(head: head),
                              ),
                            ),
                            _CardContent(room: room, size: size, head: head),
                          ],
                        ),
                      ),
                    ),
                    Positioned.fill(
                      child: IgnorePointer(
                        child: CustomPaint(
                          painter: ArchFramePainter(head: head),
                        ),
                      ),
                    ),
                    Positioned.fill(
                      child: ArchLightSweep(
                        head: head,
                        phase: (index % 6) * 0.163,
                        intensity: 1,
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _Cover extends StatelessWidget {
  const _Cover({required this.room});

  final Room room;

  @override
  Widget build(BuildContext context) {
    final url = (room.coverUrl ?? '').trim();
    if (url.isEmpty) return _GeneratedWindowCover(seed: room.id);
    return RemoteImage(
      url: url,
      fit: BoxFit.cover,
      fallbackIcon: Icons.graphic_eq_rounded,
    );
  }
}

/// A warm, deterministic placeholder painted from the room id — used when a
/// room has no cover art yet so the lobby never shows an empty grey box.
class _GeneratedWindowCover extends StatelessWidget {
  const _GeneratedWindowCover({required this.seed});

  final String seed;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      painter: _GeneratedCoverPainter(seed: seed.hashCode),
      child: const SizedBox.expand(),
    );
  }
}

class _GeneratedCoverPainter extends CustomPainter {
  const _GeneratedCoverPainter({required this.seed});

  final int seed;

  @override
  void paint(Canvas canvas, Size size) {
    final rnd = math.Random(seed);
    final rect = Offset.zero & size;

    // Plum glass.
    canvas.drawRect(
      rect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [DnkColors.surface3, DnkColors.surface2, DnkColors.ink2],
        ).createShader(rect),
    );

    // Warm light pooling behind the crown.
    final bloom = Rect.fromCenter(
      center: Offset(
        size.width * (0.3 + rnd.nextDouble() * 0.4),
        size.height * 0.27,
      ),
      width: size.width * 1.35,
      height: size.height * 1.5,
    );
    canvas.drawRect(
      rect,
      Paint()
        ..blendMode = BlendMode.plus
        ..shader = RadialGradient(
          colors: [
            DnkColors.goldGlow.withValues(
              alpha: 0.10 + rnd.nextDouble() * 0.06,
            ),
            DnkColors.copper.withValues(alpha: 0.05),
            const Color(0x00000000),
          ],
          stops: const [0.0, 0.45, 1.0],
        ).createShader(bloom),
    );

    // A suggestion of the glass frame inside the card's own arch.
    final inner = Rect.fromLTWH(
      size.width * 0.055,
      size.height * 0.02,
      size.width * 0.89,
      size.height * 0.88,
    );
    canvas.drawPath(
      ArchWindow.path(
        inner.size,
        head: inner.width * 0.30,
        bottom: 10,
      ).shift(inner.topLeft),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = DnkColors.gold.withValues(alpha: 0.11),
    );

    // Three slow "sound waves" drifting through the glass (the dunukha.store
    // window illustration uses the same motif behind its copy).
    final phase = rnd.nextDouble() * math.pi * 2;
    _wave(
      canvas,
      size,
      y: size.height * 0.40,
      amplitude: 5.5,
      phase: phase,
      alpha: 0.20,
    );
    _wave(
      canvas,
      size,
      y: size.height * 0.49,
      amplitude: 4.2,
      phase: phase + 1.1,
      alpha: 0.13,
    );
    _wave(
      canvas,
      size,
      y: size.height * 0.58,
      amplitude: 3.2,
      phase: phase + 2.2,
      alpha: 0.08,
    );

    // Frozen motes in the light.
    final mote = Paint()..color = DnkColors.goldGlow.withValues(alpha: 0.18);
    for (var i = 0; i < 9; i++) {
      canvas.drawCircle(
        Offset(
          size.width * rnd.nextDouble(),
          size.height * (0.1 + rnd.nextDouble() * 0.6),
        ),
        0.7 + rnd.nextDouble() * 1.1,
        mote,
      );
    }
  }

  void _wave(
    Canvas canvas,
    Size size, {
    required double y,
    required double amplitude,
    required double phase,
    required double alpha,
  }) {
    final start = size.width * 0.10;
    final span = size.width * 0.80;
    final segment = span / 4;
    final path = Path()..moveTo(start, y);
    for (var i = 0; i < 4; i++) {
      final x = start + i * segment;
      final dir = (i + (phase ~/ 1.6)).isEven ? -1.0 : 1.0;
      path.cubicTo(
        x + segment * 0.35,
        y + amplitude * dir,
        x + segment * 0.65,
        y - amplitude * dir,
        x + segment,
        y,
      );
    }
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.3
        ..strokeCap = StrokeCap.round
        ..color = DnkColors.gold.withValues(alpha: alpha),
    );
  }

  @override
  bool shouldRepaint(covariant _GeneratedCoverPainter old) => old.seed != seed;
}

/// Dark scrim: keeps the pill row readable at the crown and the title legible
/// against the cover at the bottom.
class _Scrim extends StatelessWidget {
  const _Scrim();

  @override
  Widget build(BuildContext context) {
    return const IgnorePointer(
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Color(0x38000000),
              Color(0x08000000),
              Color(0x40000000),
              Color(0xEC08060A),
              Color(0xF808060A),
            ],
            stops: [0.0, 0.30, 0.55, 0.85, 1.0],
          ),
        ),
      ),
    );
  }
}

class _CardContent extends StatelessWidget {
  const _CardContent({
    required this.room,
    required this.size,
    required this.head,
  });

  final Room room;
  final Size size;
  final double head;

  @override
  Widget build(BuildContext context) {
    final dj = room.dj;
    final horizontal = math.max(16.0, size.width * 0.05);
    // Content starts below the arch curve so the pill row is never clipped.
    final top = ArchWindow.edgeY(size.width, horizontal, head: head) + 3;
    final titleSize = (size.width * 0.047).clamp(15.0, 18.0);

    return Padding(
      padding: EdgeInsets.fromLTRB(horizontal, top, horizontal, 15),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              _LiveSignal(startedAt: room.startedAt, live: LivePresence.instance.isRoomLive(room)),
              const Spacer(),
              _ListenerCount(count: room.listenerCount),
            ],
          ),
          const Spacer(),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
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
                        fontSize: titleSize,
                        fontWeight: FontWeight.w700,
                        height: 1.22,
                        letterSpacing: -0.2,
                        color: DnkColors.textPrimary,
                        shadows: const [
                          Shadow(
                            color: Color(0x88000000),
                            blurRadius: 8,
                            offset: Offset(0, 1),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 7),
                    Row(
                      children: [
                        DnkAvatar(
                          imageUrl: context.api.absoluteUrl(dj?.avatarUrl),
                          initials: dj?.initials ?? 'DJ',
                          size: 28,
                          borderColor: DnkColors.gold.withValues(alpha: 0.5),
                        ),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            dj?.displayName ?? 'DJ',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontFamily: 'BeVietnamPro',
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                              color: DnkColors.textSecondary,
                            ),
                          ),
                        ),
                        if (dj != null && dj.isAdmin) ...[
                          const SizedBox(width: 6),
                          RoleBadge(role: dj.role, fontSize: 8),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                mainAxisSize: MainAxisSize.min,
                children: [
                  WaveEqualizer(
                    playing: LivePresence.instance.isRoomLive(room),
                    color: DnkColors.gold.withValues(alpha: 0.92),
                    height: 13,
                    barCount: 4,
                    barWidth: 2.2,
                    gap: 2.4,
                  ),
                  const SizedBox(height: 7),
                  _LikeTally(count: room.likeTotal),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Translucent glass pill used for the meta row.
class _GlassPill extends StatelessWidget {
  const _GlassPill({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4.5),
      decoration: BoxDecoration(
        color: const Color(0xB308060A),
        borderRadius: BorderRadius.circular(DnkRadius.pill),
        border: Border.all(color: Colors.white.withValues(alpha: 0.10)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.22),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: child,
    );
  }
}

class _LiveSignal extends StatelessWidget {
  const _LiveSignal({required this.live, this.startedAt});

  final bool live;
  final DateTime? startedAt;

  @override
  Widget build(BuildContext context) {
    return _GlassPill(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          PulsingLiveDot(
            size: 5.5,
            color: live ? DnkColors.live : DnkColors.textTertiary,
          ),
          const SizedBox(width: 5),
          Text(
            live ? 'LIVE' : 'OFF',
            style: const TextStyle(
              fontFamily: 'BeVietnamPro',
              fontSize: 9.5,
              fontWeight: FontWeight.w800,
              letterSpacing: 1.0,
              height: 1.1,
              color: Colors.white,
            ),
          ),
          if (live && startedAt != null) ...[
            Container(
              width: 1,
              height: 9,
              margin: const EdgeInsets.symmetric(horizontal: 6),
              color: Colors.white.withValues(alpha: 0.22),
            ),
            LiveElapsed(
              startedAt: startedAt!,
              style: TextStyle(
                fontFamily: 'BeVietnamPro',
                fontSize: 9.5,
                fontWeight: FontWeight.w600,
                height: 1.1,
                color: Colors.white.withValues(alpha: 0.80),
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _ListenerCount extends StatelessWidget {
  const _ListenerCount({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    return _GlassPill(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.person_rounded,
            size: 12,
            color: Colors.white.withValues(alpha: 0.82),
          ),
          const SizedBox(width: 3),
          CountUpText(
            value: count,
            style: const TextStyle(
              fontFamily: 'BeVietnamPro',
              fontSize: 10,
              fontWeight: FontWeight.w700,
              height: 1.1,
              color: Colors.white,
            ),
          ),
        ],
      ),
    );
  }
}

class _LikeTally extends StatelessWidget {
  const _LikeTally({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Icon(Icons.favorite_rounded, size: 12, color: DnkColors.heart),
        const SizedBox(width: 4),
        CountUpText(
          value: count,
          style: TextStyle(
            fontFamily: 'BeVietnamPro',
            fontSize: 10.5,
            fontWeight: FontWeight.w600,
            height: 1.1,
            color: Colors.white.withValues(alpha: 0.86),
          ),
        ),
      ],
    );
  }
}

// ============================================================================
// Follow-live medallion
// ============================================================================

/// A followed DJ who is live, presented as a tiny lit window: a circular
/// portrait seated inside an arched gold frame, with a pulsing lamp at the
/// crown and the display name beneath.
class ArchRingAvatar extends StatelessWidget {
  const ArchRingAvatar({
    super.key,
    required this.name,
    this.imageUrl,
    this.initials = '?',
    this.size = 62,
    this.live = true,
    this.onTap,
    this.animate = true,
  });

  final String name;
  final String? imageUrl;
  final String initials;
  final double size;
  final bool live;
  final VoidCallback? onTap;
  final bool animate;

  @override
  Widget build(BuildContext context) {
    final w = size;
    final h = size * 1.16;
    final head = w / 2;
    final avatar = size * 0.62;

    return SizedBox(
      width: size + 12,
      child: Semantics(
        button: true,
        excludeSemantics: true,
        label: live ? '$name đang phát sóng' : name,
        child: PressableScale(
          onTap: onTap,
          scale: 0.94,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              RepaintBoundary(
                child: SizedBox(
                  width: w,
                  height: h,
                  child: Stack(
                    clipBehavior: Clip.none,
                    alignment: Alignment.bottomCenter,
                    children: [
                      // window glass + warm interior light
                      Positioned.fill(
                        child: ClipPath(
                          clipper: ArchWindowClipper(head: head, bottom: 8),
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              const DecoratedBox(
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    begin: Alignment.topCenter,
                                    end: Alignment.bottomCenter,
                                    colors: [
                                      Color(0x991B1524),
                                      Color(0x660D0A12),
                                    ],
                                  ),
                                ),
                              ),
                              IgnorePointer(
                                child: CustomPaint(
                                  painter: ArchGlowPainter(
                                    head: head,
                                    intensity: 1.35,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      Positioned.fill(
                        child: IgnorePointer(
                          child: CustomPaint(
                            painter: ArchFramePainter(
                              head: head,
                              bottom: 8,
                              frameOpacity: 0.50,
                              crownOpacity: 0.65,
                              shadow: false,
                              transom: false,
                            ),
                          ),
                        ),
                      ),
                      Positioned(
                        bottom: h * 0.075,
                        child: DnkAvatar(
                          imageUrl: imageUrl,
                          initials: initials,
                          size: avatar,
                          borderColor: DnkColors.gold.withValues(alpha: 0.55),
                        ),
                      ),
                      if (live)
                        Positioned(
                          top: math.max(3, head * 0.14),
                          child: PulsingLiveDot(size: 5, animate: animate),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 7),
              Text(
                name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontFamily: 'BeVietnamPro',
                  fontSize: 10.5,
                  fontWeight: FontWeight.w500,
                  color: DnkColors.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ============================================================================
// Ranking rows (Search / Admin lists)
// ============================================================================

/// Horizontal room row used in rankings and admin lists.
class RoomListRow extends StatelessWidget {
  const RoomListRow({
    super.key,
    required this.room,
    this.onTap,
    this.trailing,
    this.leading,
    this.subtitle,
    this.padding = const EdgeInsets.symmetric(
      horizontal: DnkSpacing.lg,
      vertical: 8,
    ),
  });

  final Room room;
  final VoidCallback? onTap;
  final Widget? trailing;
  final Widget? leading;
  final String? subtitle;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final content = Padding(
      padding: padding,
      child: Row(
        children: [
          if (leading != null) ...[leading!, const SizedBox(width: 10)],
          RemoteImage(
            url: room.coverUrl,
            width: 56,
            height: 56,
            radius: BorderRadius.circular(DnkRadius.sm),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  room.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontFamily: 'BeVietnamPro',
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: DnkColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  subtitle ??
                      '${room.dj?.displayName ?? 'DJ'} · ${formatCount(room.listenerCount)} đang nghe',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontFamily: 'BeVietnamPro',
                    fontSize: 11.5,
                    color: DnkColors.textTertiary,
                  ),
                ),
              ],
            ),
          ),
          if (trailing != null) ...[const SizedBox(width: 10), trailing!],
        ],
      ),
    );
    if (onTap == null) return content;
    return PressableScale(onTap: onTap, scale: 0.985, child: content);
  }
}

// ============================================================================
// Top-Live podium card
// ============================================================================

/// Podium card used by the Home "Top Live" leaderboard: the same arched window,
/// portrait orientation, with a slow shimmer on the champion card.
class PodiumCard extends StatelessWidget {
  const PodiumCard({
    super.key,
    required this.entry,
    required this.size,
    this.onTap,
  });

  final LeaderboardEntry entry;
  final double size;
  final VoidCallback? onTap;

  static const List<Color> _gold = [Color(0xFFFFE7B0), DnkColors.gold];
  static const List<Color> _silver = [Color(0xFFE7ECF3), Color(0xFF9FB0C4)];
  static const List<Color> _bronze = [Color(0xFFE7B48A), Color(0xFFA96B3C)];

  @override
  Widget build(BuildContext context) {
    final first = entry.rank == 1;
    final rankGradient = entry.rank == 1
        ? _gold
        : (entry.rank == 2 ? _silver : _bronze);
    final frameColor = entry.rank == 1
        ? DnkColors.goldBright
        : (entry.rank == 2 ? const Color(0xFFB9CADB) : const Color(0xFFC08A5A));
    final cardH = size * 1.16;
    final head = size * 0.5;

    return PressableScale(
      onTap: onTap,
      scale: 0.97,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (first)
            const Padding(
              padding: EdgeInsets.only(bottom: 2),
              child: Icon(
                Icons.workspace_premium_rounded,
                size: 14,
                color: DnkColors.goldBright,
              ),
            ),
          Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.center,
            children: [
              RepaintBoundary(
                child: SizedBox(
                  width: size,
                  height: cardH,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Positioned.fill(
                        child: ClipPath(
                          clipper: ArchWindowClipper(head: head, bottom: 10),
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              RemoteImage(
                                url: entry.room.coverUrl,
                                fallbackIcon: Icons.graphic_eq_rounded,
                              ),
                              const _Scrim(),
                              IgnorePointer(
                                child: CustomPaint(
                                  painter: ArchGlowPainter(
                                    head: head,
                                    intensity: first ? 1.5 : 1.1,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      Positioned.fill(
                        child: IgnorePointer(
                          child: CustomPaint(
                            painter: ArchFramePainter(
                              head: head,
                              bottom: 10,
                              frameColor: frameColor,
                              crownColor: first
                                  ? DnkColors.goldGlow
                                  : Color.lerp(
                                          frameColor,
                                          Colors.white,
                                          0.55,
                                        ) ??
                                        frameColor,
                              frameOpacity: first ? 0.60 : 0.36,
                              crownOpacity: first ? 0.75 : 0.45,
                            ),
                          ),
                        ),
                      ),
                      if (first)
                        Positioned.fill(
                          child: ArchLightSweep(
                            head: head,
                            period: const Duration(milliseconds: 9200),
                            intensity: 1.35,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              Positioned(
                bottom: -9,
                child: Container(
                  width: 20,
                  height: 20,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: LinearGradient(colors: rankGradient),
                    border: Border.all(color: DnkColors.ink, width: 1.5),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    '${entry.rank}',
                    style: const TextStyle(
                      fontFamily: 'BeVietnamPro',
                      fontSize: 9.5,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF2A1B05),
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          SizedBox(
            width: size + 26,
            child: Text(
              entry.room.dj?.displayName ?? entry.room.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: 'BeVietnamPro',
                fontSize: first ? 11.5 : 10.5,
                fontWeight: FontWeight.w600,
                color: DnkColors.textPrimary,
              ),
            ),
          ),
          const SizedBox(height: 1),
          CountUpText(
            value: entry.score,
            suffix: ' điểm',
            style: TextStyle(
              fontFamily: 'BeVietnamPro',
              fontSize: 9.5,
              fontWeight: FontWeight.w600,
              color: first ? DnkColors.goldBright : DnkColors.textTertiary,
            ),
          ),
        ],
      ),
    );
  }
}

// ============================================================================
// Compact "live now" row — the dense Home lobby list
// ============================================================================

/// Height of the compact live-now row (dp).
const double kArchedRowHeight = 92;

/// A dense, landscape live-room row for the Home "Phòng Live đang mở" list.
///
/// The arched-window language stays — gold hairline, a lit top edge, warm
/// interior light — but compressed into a 92 dp row: a 104×72 cover on the left
/// (LIVE badge + wave equaliser overlaid), title + DJ in the middle, listener /
/// like counters on the right.
///
/// Feedback: [PressableScale] press + haptic on tap, and a gold sheen that
/// follows the finger while the row is swiped horizontally ([SwipeSheen]).
class ArchedListRow extends StatelessWidget {
  const ArchedListRow({
    super.key,
    required this.room,
    this.onTap,
    this.index = 0,
  });

  /// Compact row height (dp) — the Home list uses 10 dp gaps.
  static const double height = kArchedRowHeight;
  static const double coverWidth = 104;
  static const double coverHeight = 72;

  /// Subtle arch hint: soft top corners, tighter bottom corners.
  static const BorderRadius shape = BorderRadius.only(
    topLeft: Radius.circular(18),
    topRight: Radius.circular(18),
    bottomLeft: Radius.circular(12),
    bottomRight: Radius.circular(12),
  );

  final Room room;
  final VoidCallback? onTap;

  /// Position in the list; staggers the entrance and the sheen phase.
  final int index;

  @override
  Widget build(BuildContext context) {
    final dj = room.dj;
    return Semantics(
      button: true,
      excludeSemantics: true,
      label:
          'Phòng Live: ${room.title}. DJ ${dj?.displayName ?? 'DJ'}. '
          '${room.listenerCount} người đang nghe.',
      child: SwipeSheen(
        borderRadius: shape,
        child: PressableScale(
          onTap: onTap,
          scale: 0.985,
          child: RepaintBoundary(
            child: SizedBox(
              height: height,
              child: Stack(
                children: [
                  Positioned.fill(child: _RowSurface(shape: shape)),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(10, 10, 12, 10),
                    child: Row(
                      children: [
                        _RowCover(room: room),
                        const SizedBox(width: 11),
                        Expanded(child: _RowInfo(room: room)),
                        const SizedBox(width: 8),
                        _RowStats(room: room),
                      ],
                    ),
                  ),
                  Positioned.fill(
                    child: IgnorePointer(
                      child: CustomPaint(
                        painter: _RowFramePainter(shape: shape),
                      ),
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

class _RowSurface extends StatelessWidget {
  const _RowSurface({required this.shape});

  final BorderRadius shape;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: shape,
      child: const Stack(
        fit: StackFit.expand,
        children: [
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Color(0xFF1E1729),
                  Color(0xFF171120),
                  Color(0xFF110C17),
                ],
                stops: [0.0, 0.55, 1.0],
              ),
            ),
          ),
          // warm light falling on the top-left of the frame
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(
                center: Alignment(-0.9, -1.1),
                radius: 1.3,
                colors: [Color(0x1FD4A24C), Color(0x00000000)],
                stops: [0.0, 1.0],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _RowFramePainter extends CustomPainter {
  const _RowFramePainter({required this.shape});

  final BorderRadius shape;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final rrect = shape.toRRect(rect).deflate(0.5);
    canvas.drawRRect(
      rrect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            DnkColors.gold.withValues(alpha: 0.34),
            DnkColors.gold.withValues(alpha: 0.08),
          ],
        ).createShader(rect),
    );
    // lit top edge — the compressed "window crown" highlight
    final top = Rect.fromCenter(
      center: Offset(size.width / 2, 0.6),
      width: size.width * 0.86,
      height: 1.6,
    );
    canvas.drawRect(
      top,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: [
            const Color(0x00FFE7B0),
            DnkColors.goldBright.withValues(alpha: 0.30),
            const Color(0x00FFE7B0),
          ],
          stops: const [0.0, 0.5, 1.0],
        ).createShader(top),
    );
  }

  @override
  bool shouldRepaint(covariant _RowFramePainter old) => old.shape != shape;
}

class _RowCover extends StatelessWidget {
  const _RowCover({required this.room});

  final Room room;

  @override
  Widget build(BuildContext context) {
    final url = (room.coverUrl ?? '').trim();
    final Widget cover = url.isEmpty
        ? _GeneratedWindowCover(seed: room.id)
        : RemoteImage(
            url: url,
            fit: BoxFit.cover,
            fallbackIcon: Icons.graphic_eq_rounded,
          );
    return SizedBox(
      width: ArchedListRow.coverWidth,
      height: ArchedListRow.coverHeight,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: cover,
            ),
          ),
          Positioned.fill(
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.10),
                  ),
                ),
              ),
            ),
          ),
          if (room.isLive && room.startedAt != null)
            Positioned(
              left: 5,
              bottom: 5,
              child: _RowLiveBadge(startedAt: room.startedAt),
            ),
          if (room.isLive)
            const Positioned(right: 5, top: 5, child: _RowEqualizer()),
        ],
      ),
    );
  }
}

class _RowLiveBadge extends StatelessWidget {
  const _RowLiveBadge({this.startedAt});

  final DateTime? startedAt;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(5, 2.5, 6, 2.5),
      decoration: BoxDecoration(
        color: const Color(0xCC08060A),
        borderRadius: BorderRadius.circular(7),
        border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const PulsingLiveDot(size: 4),
          const SizedBox(width: 4),
          const Text(
            'LIVE',
            style: TextStyle(
              fontFamily: 'BeVietnamPro',
              fontSize: 8,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.8,
              height: 1.1,
              color: Colors.white,
            ),
          ),
          if (startedAt != null) ...[
            const SizedBox(width: 4),
            LiveElapsed(
              startedAt: startedAt!,
              style: TextStyle(
                fontFamily: 'BeVietnamPro',
                fontSize: 8,
                fontWeight: FontWeight.w600,
                height: 1.1,
                color: Colors.white.withValues(alpha: 0.72),
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _RowEqualizer extends StatelessWidget {
  const _RowEqualizer();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
      decoration: BoxDecoration(
        color: const Color(0xAA08060A),
        borderRadius: BorderRadius.circular(5),
      ),
      child: WaveEqualizer(
        color: DnkColors.goldBright.withValues(alpha: 0.92),
        height: 10,
        barCount: 4,
        barWidth: 2,
        gap: 1.8,
      ),
    );
  }
}

class _RowInfo extends StatelessWidget {
  const _RowInfo({required this.room});

  final Room room;

  @override
  Widget build(BuildContext context) {
    final dj = room.dj;
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          room.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            fontFamily: 'BeVietnamPro',
            fontSize: 15,
            fontWeight: FontWeight.w600,
            height: 1.24,
            letterSpacing: -0.2,
            color: DnkColors.textPrimary,
          ),
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            DnkAvatar(
              imageUrl: context.api.absoluteUrl(dj?.avatarUrl),
              initials: dj?.initials ?? 'DJ',
              size: 20,
              borderColor: DnkColors.gold.withValues(alpha: 0.45),
            ),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                dj?.displayName ?? 'DJ',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontFamily: 'BeVietnamPro',
                  fontSize: 11.5,
                  fontWeight: FontWeight.w500,
                  color: DnkColors.textSecondary,
                ),
              ),
            ),
            if (dj != null && dj.isAdmin) ...[
              const SizedBox(width: 5),
              _RowAdminBadge(role: dj.role),
            ],
          ],
        ),
      ],
    );
  }
}

/// Tiny brass admin marker for the compact row: crown for super admins, shield
/// for admins — one glyph wide so the DJ name keeps its space.
class _RowAdminBadge extends StatelessWidget {
  const _RowAdminBadge({required this.role});

  final String role;

  @override
  Widget build(BuildContext context) {
    final superAdmin = role == 'superadmin';
    return Container(
      width: 16,
      height: 16,
      decoration: BoxDecoration(
        gradient: superAdmin
            ? const LinearGradient(colors: [Color(0xFFFFE7B0), DnkColors.gold])
            : null,
        color: superAdmin ? null : DnkColors.surface3,
        borderRadius: BorderRadius.circular(4),
        border: Border.all(
          color: DnkColors.gold.withValues(alpha: superAdmin ? 0.0 : 0.55),
        ),
      ),
      child: Icon(
        superAdmin ? Icons.workspace_premium_rounded : Icons.shield_rounded,
        size: 10,
        color: superAdmin ? DnkColors.textOnGold : DnkColors.gold,
      ),
    );
  }
}

class _RowStats extends StatelessWidget {
  const _RowStats({required this.room});

  final Room room;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        _RowStat(
          icon: Icons.person_rounded,
          value: room.listenerCount,
          iconColor: DnkColors.textTertiary,
        ),
        const SizedBox(height: 7),
        _RowStat(
          icon: Icons.favorite_rounded,
          value: room.likeTotal,
          iconColor: DnkColors.heart.withValues(alpha: 0.9),
          iconSize: 11.5,
        ),
      ],
    );
  }
}

class _RowStat extends StatelessWidget {
  const _RowStat({
    required this.icon,
    required this.value,
    required this.iconColor,
    this.iconSize = 12,
  });

  final IconData icon;
  final int value;
  final Color iconColor;
  final double iconSize;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: iconSize, color: iconColor),
        const SizedBox(width: 4),
        CountUpText(
          value: value,
          style: const TextStyle(
            fontFamily: 'BeVietnamPro',
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
            height: 1.1,
            color: DnkColors.textPrimary,
            fontFeatures: [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }
}

/// Horizontal-swipe feedback layer: a soft gold sheen follows the finger and
/// fades away when the gesture ends.
///
/// Only horizontal drags are claimed — taps, vertical scrolling and the child's
/// own gestures keep working. Cheap: the sheen is one small `CustomPaint` that
/// repaints only while the finger moves / fades.
class SwipeSheen extends StatefulWidget {
  const SwipeSheen({
    super.key,
    required this.child,
    this.borderRadius = BorderRadius.zero,
    this.enabled = true,
  });

  final Widget child;
  final BorderRadius borderRadius;
  final bool enabled;

  @override
  State<SwipeSheen> createState() => _SwipeSheenState();
}

class _SwipeSheenState extends State<SwipeSheen>
    with SingleTickerProviderStateMixin {
  final ValueNotifier<double> _x = ValueNotifier<double>(0);
  final ValueNotifier<double> _strength = ValueNotifier<double>(0);
  late final AnimationController _fade = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 320),
  );
  bool _dragging = false;

  @override
  void initState() {
    super.initState();
    _fade.addListener(_onFade);
  }

  void _onFade() => _strength.value = (1 - _fade.value).clamp(0.0, 1.0);

  @override
  void dispose() {
    _fade
      ..removeListener(_onFade)
      ..dispose();
    _x.dispose();
    _strength.dispose();
    super.dispose();
  }

  void _begin(DragStartDetails details) {
    _dragging = true;
    _fade.stop();
    _x.value = details.localPosition.dx;
    _strength.value = 1;
    Haptics.tap();
  }

  void _update(DragUpdateDetails details) {
    if (_dragging) _x.value = details.localPosition.dx;
  }

  void _end() {
    if (!_dragging) return;
    _dragging = false;
    if (reduceMotion(context)) {
      _strength.value = 0;
    } else {
      _fade.forward(from: 0);
    }
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onHorizontalDragStart: widget.enabled ? _begin : null,
      onHorizontalDragUpdate: widget.enabled ? _update : null,
      onHorizontalDragEnd: widget.enabled ? (_) => _end() : null,
      onHorizontalDragCancel: widget.enabled ? _end : null,
      child: Stack(
        children: [
          widget.child,
          if (widget.enabled)
            Positioned.fill(
              child: IgnorePointer(
                child: RepaintBoundary(
                  child: CustomPaint(
                    painter: _SheenPainter(
                      x: _x,
                      strength: _strength,
                      borderRadius: widget.borderRadius,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _SheenPainter extends CustomPainter {
  _SheenPainter({
    required this.x,
    required this.strength,
    required this.borderRadius,
  }) : super(repaint: Listenable.merge(<Listenable>[x, strength]));

  final ValueListenable<double> x;
  final ValueListenable<double> strength;
  final BorderRadius borderRadius;

  @override
  void paint(Canvas canvas, Size size) {
    final s = strength.value;
    if (s <= 0.01 || size.isEmpty) return;
    final rect = Offset.zero & size;
    final focus = Offset(x.value.clamp(0.0, size.width), size.height / 2);

    canvas.save();
    canvas.clipRRect(borderRadius.toRRect(rect));
    // soft halo around the finger
    final halo = Rect.fromCircle(center: focus, radius: size.height * 1.25);
    canvas.drawRect(
      rect,
      Paint()
        ..blendMode = BlendMode.plus
        ..shader = RadialGradient(
          colors: [
            DnkColors.goldGlow.withValues(alpha: 0.16 * s),
            const Color(0x00000000),
          ],
        ).createShader(halo),
    );
    // light band travelling with the finger
    final band = Rect.fromCenter(
      center: focus,
      width: 56,
      height: size.height * 1.6,
    );
    canvas.drawRect(
      rect,
      Paint()
        ..blendMode = BlendMode.plus
        ..shader = LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: [
            const Color(0x00000000),
            DnkColors.gold.withValues(alpha: 0.11 * s),
            const Color(0x00000000),
          ],
          stops: const [0.0, 0.5, 1.0],
        ).createShader(band),
    );
    // bright leading edge
    canvas.drawLine(
      Offset(focus.dx, 8),
      Offset(focus.dx, size.height - 8),
      Paint()
        ..strokeWidth = 1.2
        ..color = DnkColors.goldBright.withValues(alpha: 0.22 * s),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _SheenPainter old) =>
      old.x != x ||
      old.strength != strength ||
      old.borderRadius != borderRadius;
}
