import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/models/models.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/common.dart';
import 'mic_level_bar.dart';
import 'speaking_ring.dart';

/// One of the three co-host seats under the DJ stage.
///
/// The seat has three visual states that map 1:1 to the API contract:
///  * `empty`     → dashed gold circle with a “+”, tap to request the seat,
///  * `requested` → pulsing hourglass ring (the DJ sees a badge count),
///  * `occupied`  → avatar + mic status + speaking glow; tap for the profile.
class SeatView extends StatelessWidget {
  const SeatView({
    super.key,
    required this.seat,
    required this.isMe,
    required this.isDjViewer,
    this.speaking = false,
    this.level = 0,
    this.requestCount = 0,
    this.width = 92,
    this.compact = false,
    this.onTap,
    this.onLongPress,
  });

  final Seat seat;
  final bool isMe;
  final bool isDjViewer;
  final bool speaking;

  /// Real smoothed audio level 0..1 for this seat (from the level monitor).
  /// 0 keeps the previous boolean-only behaviour.
  final double level;
  final int requestCount;
  final double width;
  final bool compact;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final child = SizedBox(
      width: width,
      child: GestureDetector(
        onTap: onTap,
        onLongPress: onLongPress,
        behavior: HitTestBehavior.opaque,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _buildDisc(),
            // Live level meter: collapses to zero height while the seat is
            // silent, so idle seats keep exactly the layout they had.
            if (level > MicLevelBar.hideBelow && seat.isOccupied) ...[
              const SizedBox(height: 3),
              MicLevelBar(level: level, width: 30, height: 3.5),
            ],
            const SizedBox(height: 6),
            _buildLabel(),
          ],
        ),
      ),
    );
    if (isMe) {
      return Container(
        padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
        decoration: BoxDecoration(
          color: DnkColors.gold.withValues(alpha: 0.06),
          borderRadius: BorderRadius.circular(DnkRadius.md),
        ),
        child: child,
      );
    }
    return child;
  }

  Widget _buildDisc() {
    if (seat.isOccupied && seat.user != null) return _occupied();
    if (seat.isLocked) return _locked();
    if (seat.isRequested) return _requested();
    return _empty();
  }

  Widget _occupied() {
    final user = seat.user!;
    final muted = seat.isMuted;
    final hostMuted = seat.hostMuted;
    final ringSize = compact ? 54.0 : 66.0;
    final avatarSize = compact ? 44.0 : 54.0;
    return Stack(
      clipBehavior: Clip.none,
      alignment: Alignment.center,
      children: [
        SpeakingRing(
          dimension: ringSize,
          strokeWidth: 2,
          speaking: speaking && !muted,
          level: muted ? 0 : level,
          child: DnkAvatar(
            imageUrl: user.avatarUrl,
            initials: user.initials,
            size: avatarSize,
            borderColor: DnkColors.border,
          ),
        ),
        Positioned(
          bottom: -1,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
            decoration: BoxDecoration(
              color: hostMuted
                  ? DnkColors.danger
                  : (muted ? DnkColors.surface3 : DnkColors.gold),
              borderRadius: BorderRadius.circular(DnkRadius.pill),
              border: Border.all(color: DnkColors.ink, width: 1.5),
            ),
            child: Icon(
              hostMuted
                  ? Icons.voice_over_off_rounded
                  : (muted ? Icons.mic_off_rounded : Icons.mic_rounded),
              size: 10,
              color: hostMuted
                  ? Colors.white
                  : (muted ? DnkColors.textTertiary : DnkColors.textOnGold),
            ),
          ),
        ),
      ],
    );
  }

  Widget _locked() {
    final ringSize = compact ? 54.0 : 66.0;
    final innerSize = compact ? 38.0 : 44.0;
    return SizedBox(
      width: ringSize,
      height: ringSize,
      child: CustomPaint(
        painter: _DashedCirclePainter(),
        child: Center(
          child: Container(
            width: innerSize,
            height: innerSize,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: DnkColors.surface3.withValues(alpha: 0.72),
              border: Border.all(color: DnkColors.borderSoft),
            ),
            child: Icon(
              Icons.lock_rounded,
              size: compact ? 16 : 18,
              color: DnkColors.textTertiary,
            ),
          ),
        ),
      ),
    );
  }

  Widget _requested() {
    final ringSize = compact ? 54.0 : 66.0;
    final innerSize = compact ? 44.0 : 54.0;
    return _PulsingDashedRing(
      size: ringSize,
      requestCount: requestCount,
      child: Container(
        width: innerSize,
        height: innerSize,
        decoration: const BoxDecoration(shape: BoxShape.circle, color: DnkColors.surface2),
        child: Icon(Icons.hourglass_top_rounded, size: compact ? 17 : 20, color: DnkColors.gold),
      ),
    );
  }

  Widget _empty() {
    final ringSize = compact ? 54.0 : 66.0;
    final innerSize = compact ? 38.0 : 44.0;
    return SizedBox(
      width: ringSize,
      height: ringSize,
      child: CustomPaint(
        painter: _DashedCirclePainter(),
        child: Center(
          child: Container(
            width: innerSize,
            height: innerSize,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: DnkColors.surface2.withValues(alpha: 0.6),
            ),
            child: Icon(
              isDjViewer ? Icons.person_add_alt_1_rounded : Icons.add_rounded,
              size: compact ? 17 : 20,
              color: DnkColors.gold.withValues(alpha: 0.85),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildLabel() {
    String label;
    Color color = DnkColors.textTertiary;
    if (seat.isOccupied && seat.user != null) {
      label = seat.user!.displayName;
      color = isMe ? DnkColors.goldBright : DnkColors.textSecondary;
    } else if (seat.isLocked) {
      label = isDjViewer ? 'Mở khoá #${seat.index + 1}' : 'Đã khoá';
      color = DnkColors.textTertiary;
    } else if (seat.isRequested) {
      label = isDjViewer && requestCount > 0 ? '$requestCount yêu cầu' : 'Đang chờ';
      color = DnkColors.gold;
    } else {
      label = compact
          ? 'Ghế #${seat.index + 1}'
          : (isDjViewer ? 'Mời lên ghế' : 'Xin lên ghế');
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontFamily: 'BeVietnamPro',
            fontSize: 10.5,
            fontWeight: isMe ? FontWeight.w700 : FontWeight.w500,
            color: color,
            height: 1.2,
          ),
        ),
        if (seat.isOccupied && seat.user != null && seat.user!.isAdmin) ...[
          const SizedBox(height: 2),
          RoleBadge(role: seat.user!.role, fontSize: 7),
        ],
      ],
    );
  }
}

/// The row of three seats with a subtle arched-window lintel above it.
class SeatRow extends StatelessWidget {
  const SeatRow({
    super.key,
    required this.seats,
    required this.myId,
    required this.isDjViewer,
    this.mySeatIndex = -1,
    this.speakingUserIds = const <String>{},
    this.peerLevels = const <String, double>{},
    this.requestCounts = const <int, int>{},
    required this.onSeatTap,
    this.onSeatLongPress,
    this.pendingRequestCount = 0,
  });

  final List<Seat> seats;
  final String myId;
  final bool isDjViewer;
  final int mySeatIndex;
  final Set<String> speakingUserIds;

  /// Per-user audio levels (task-19 monitor). Missing entries fall back to
  /// the binary [speakingUserIds] behaviour.
  final Map<String, double> peerLevels;
  final Map<int, int> requestCounts;
  final void Function(Seat seat)? onSeatTap;
  final void Function(Seat seat)? onSeatLongPress;
  final int pendingRequestCount;

  @override
  Widget build(BuildContext context) {
    final byIndex = <int, Seat>{for (final seat in seats) seat.index: seat};
    var maxIndex = 2;
    for (final s in seats) {
      if (s.index > maxIndex) maxIndex = s.index;
    }
    final totalSeats = (maxIndex + 1).clamp(3, 8);
    final multiSeat = totalSeats > 3;

    final children = List<Widget>.generate(totalSeats, (index) {
      final seat = byIndex[index] ?? Seat(index: index, state: 'empty');
      final user = seat.user;
      final isMe = user != null && user.id == myId;
      final speaking = user != null && speakingUserIds.contains(user.id);
      final requests = requestCounts[index] ?? 0;
      return SeatView(
        seat: seat,
        isMe: isMe,
        isDjViewer: isDjViewer,
        speaking: speaking,
        level: user == null ? 0 : (peerLevels[user.id] ?? 0),
        requestCount: requests,
        width: multiSeat ? 74 : 92,
        compact: multiSeat,
        onTap: onSeatTap == null ? null : () => onSeatTap!(seat),
        onLongPress: onSeatLongPress == null ? null : () => onSeatLongPress!(seat),
      );
    });

    if (!multiSeat) {
      return Row(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final item in children)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: item,
            ),
        ],
      );
    }

    // 4 / 6 / 8 Guest Seats: crisp 2-row studio grid (4 columns for 4/8, 3 columns for 6)
    final cols = totalSeats == 6 ? 3 : 4;
    final rowWidth = cols * 82.0;
    return SizedBox(
      width: rowWidth,
      child: Wrap(
        alignment: WrapAlignment.center,
        spacing: 6,
        runSpacing: 8,
        children: children,
      ),
    );
  }
}

class _PulsingDashedRing extends StatefulWidget {
  const _PulsingDashedRing({required this.size, required this.child, this.requestCount = 0});

  final double size;
  final Widget child;
  final int requestCount;

  @override
  State<_PulsingDashedRing> createState() => _PulsingDashedRingState();
}

class _PulsingDashedRingState extends State<_PulsingDashedRing> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: widget.size,
      height: widget.size,
      child: AnimatedBuilder(
        animation: _c,
        builder: (context, child) => Stack(
          alignment: Alignment.center,
          children: [
            CustomPaint(
              size: Size.square(widget.size),
              painter: _PulsingRingPainter(t: _c.value),
            ),
            child!,
            if (widget.requestCount > 0)
              Positioned(
                right: 0,
                top: 0,
                child: Container(
                  padding: const EdgeInsets.all(4),
                  decoration: const BoxDecoration(color: DnkColors.live, shape: BoxShape.circle),
                  constraints: const BoxConstraints(minWidth: 16, minHeight: 16),
                  child: Text(
                    '${widget.requestCount}',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontFamily: 'BeVietnamPro',
                      fontSize: 8.5,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                      height: 1.1,
                    ),
                  ),
                ),
              ),
          ],
        ),
        child: widget.child,
      ),
    );
  }
}

class _PulsingRingPainter extends CustomPainter {
  _PulsingRingPainter({required this.t});
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.shortestSide / 2 - 2;
    final glow = Tween<double>(begin: 0.12, end: 0.42).transform(t);
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2
        ..color = DnkColors.gold.withValues(alpha: glow)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
    );
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..color = DnkColors.gold.withValues(alpha: 0.35 + glow * 0.6),
    );
    // Little orbiting spark.
    final angle = t * math.pi * 2;
    canvas.drawCircle(
      Offset(center.dx + math.cos(angle) * radius, center.dy + math.sin(angle) * radius),
      2.2,
      Paint()..color = DnkColors.goldGlow.withValues(alpha: 0.85),
    );
  }

  @override
  bool shouldRepaint(covariant _PulsingRingPainter old) => old.t != t;
}

class _DashedCirclePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.shortestSide / 2 - 2;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.3
      ..color = DnkColors.gold.withValues(alpha: 0.45);
    const dash = 5.0;
    const gap = 4.2;
    final circumference = 2 * math.pi * radius;
    final count = (circumference / (dash + gap)).floor();
    for (var i = 0; i < count; i++) {
      final start = (i * (dash + gap)) / radius;
      final sweep = dash / radius;
      canvas.drawArc(Rect.fromCircle(center: center, radius: radius), start, sweep, false, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _DashedCirclePainter oldDelegate) => false;
}