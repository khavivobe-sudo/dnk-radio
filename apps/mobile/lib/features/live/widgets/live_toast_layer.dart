import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';

/// Top-of-room toast that surfaces live events the chat list cannot carry.
///
/// Three producers feed it (see `LiveRoomController.liveToasts`):
///  * `room:gift_banner`  — someone sent a gift (the big effect covers the stage;
///    this line names the sender and the receiver, which the effect does not);
///  * `room:milestone`    — the room crossed a 10 000 💎 mark this session;
///  * `room:toast`        — a seat was taken/freed or a mic toggled.
///
/// Design rules that matter for a live room:
///  * never block a tap — the whole overlay is `IgnorePointer`;
///  * never stack more than three lines: a burst of 20 hearts must not cover the
///    stage, so the queue is bounded and old entries are dropped;
///  * respect reduced motion (fade only, no slide);
///  * each row lives ~4 s then fades itself out.
class LiveToastLayer extends StatefulWidget {
  const LiveToastLayer({
    super.key,
    required this.toasts,
    this.maxVisible = 3,
  });

  /// Newest-first stream of toast events.
  final Stream<LiveToastEvent> toasts;

  /// Hard cap on simultaneously visible rows.
  final int maxVisible;

  @override
  State<LiveToastLayer> createState() => _LiveToastLayerState();
}

class _LiveToastLayerState extends State<LiveToastLayer> {
  final List<_ToastEntry> _visible = <_ToastEntry>[];
  StreamSubscription<LiveToastEvent>? _sub;
  int _nextId = 0;

  @override
  void initState() {
    super.initState();
    _bind();
  }

  @override
  void didUpdateWidget(covariant LiveToastLayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.toasts != widget.toasts) _bind();
  }

  void _bind() {
    _sub?.cancel();
    _sub = widget.toasts.listen(_push);
  }

  void _push(LiveToastEvent event) {
    if (!mounted) return;
    final entry = _ToastEntry(id: _nextId++, event: event);
    setState(() {
      _visible.insert(0, entry);
      while (_visible.length > widget.maxVisible) {
        final dropped = _visible.removeLast();
        dropped.timer?.cancel();
      }
    });
    entry.timer = Timer(const Duration(milliseconds: 4200), () {
      if (!mounted) return;
      setState(() => _visible.removeWhere((e) => e.id == entry.id));
      entry.timer?.cancel();
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    for (final entry in _visible) {
      entry.timer?.cancel();
    }
    _visible.clear();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_visible.isEmpty) return const SizedBox.shrink();
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return IgnorePointer(
      child: Align(
        alignment: Alignment.topCenter,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final entry in _visible)
                Padding(
                  key: ValueKey<int>(entry.id),
                  padding: const EdgeInsets.only(bottom: 6),
                  child: _ToastCard(event: entry.event, reduceMotion: reduce),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ToastEntry {
  _ToastEntry({required this.id, required this.event});

  final int id;
  final LiveToastEvent event;
  Timer? timer;
}

/// Animated card for one toast.
class _ToastCard extends StatefulWidget {
  const _ToastCard({required this.event, required this.reduceMotion});

  final LiveToastEvent event;
  final bool reduceMotion;

  @override
  State<_ToastCard> createState() => _ToastCardState();
}

class _ToastCardState extends State<_ToastCard> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    // Short on purpose: a toast that takes 400 ms to arrive is already stale in a
    // live room.
    duration: Duration(milliseconds: widget.reduceMotion ? 120 : 260),
  )..forward();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final event = widget.event;
    final tint = event.tint;
    return AnimatedBuilder(
      animation: _c,
      builder: (context, child) {
        final v = Curves.easeOutCubic.transform(_c.value);
        final scale = widget.reduceMotion ? 1.0 : 0.94 + 0.06 * v;
        // Slight horizontal drift gives the arrival direction without a big
        // motion (which would fight with the gift effect behind it).
        final dx = widget.reduceMotion ? 0.0 : (1 - v) * -12;
        return Opacity(
          opacity: v.clamp(0.0, 1.0),
          child: Transform.translate(
            offset: Offset(dx, 0),
            child: Transform.scale(scale: scale, child: child),
          ),
        );
      },
      child: Container(
        constraints: const BoxConstraints(maxWidth: 420),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          gradient: LinearGradient(
            colors: [
              tint.withValues(alpha: 0.26),
              const Color(0xE60B0810),
            ],
            begin: Alignment.centerLeft,
            end: Alignment.centerRight,
          ),
          border: Border.all(color: tint.withValues(alpha: 0.55), width: 1),
          boxShadow: [
            BoxShadow(
              color: tint.withValues(alpha: 0.20),
              blurRadius: 18,
              spreadRadius: 1,
            ),
            const BoxShadow(
              color: Color(0x88000000),
              blurRadius: 12,
              offset: Offset(0, 4),
            ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _Badge(event: event),
            const SizedBox(width: 9),
            Flexible(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    event.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontFamily: 'BeVietnamPro',
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: DnkColors.textPrimary,
                      height: 1.15,
                    ),
                  ),
                  if (event.subtitle != null && event.subtitle!.isNotEmpty) ...[
                    const SizedBox(height: 1),
                    Text(
                      event.subtitle!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: 'BeVietnamPro',
                        fontSize: 10.5,
                        color: tint.withValues(alpha: 0.95),
                        height: 1.2,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge({required this.event});

  final LiveToastEvent event;

  @override
  Widget build(BuildContext context) {
    // A gift toast shows its emoji; system toasts show a glyph. Keeping a fixed
    // 26 px box means the text column never shifts as different toasts arrive.
    final content = event.emoji ?? event.glyph;
    return Container(
      width: 26,
      height: 26,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: event.tint.withValues(alpha: 0.22),
        border: Border.all(color: event.tint.withValues(alpha: 0.6)),
      ),
      child: content != null
          ? Text(content, style: const TextStyle(fontSize: 13))
          : Icon(event.icon, size: 14, color: event.tint),
    );
  }
}

/// Kinds of live toast the room can show.
enum LiveToastKind { gift, milestone, legendary, seat, mic, system }

/// Icon for each toast kind. Defined here (not in the controller) so the
/// controller can stay free of Material icon constants and the widget layer owns
/// every presentation decision.
IconData liveToastIcon(LiveToastKind kind) {
  switch (kind) {
    case LiveToastKind.gift:
      return Icons.card_giftcard_rounded;
    case LiveToastKind.milestone:
      return Icons.workspace_premium_rounded;
    case LiveToastKind.legendary:
      return Icons.auto_awesome_rounded;
    case LiveToastKind.seat:
      return Icons.event_seat_rounded;
    case LiveToastKind.mic:
      return Icons.mic_rounded;
    case LiveToastKind.system:
      return Icons.info_outline_rounded;
  }
}

/// One toast to display. Immutable so the widget layer stays dumb.
class LiveToastEvent {
  const LiveToastEvent({
    required this.kind,
    required this.title,
    this.subtitle,
    this.emoji,
    this.glyph,
    this.icon = Icons.auto_awesome_rounded,
  });

  final LiveToastKind kind;
  final String title;
  final String? subtitle;
  final String? emoji;

  /// Pre-rendered text glyph (an emoji) when [emoji] is not appropriate.
  final String? glyph;
  final IconData icon;

  Color get tint {
    switch (kind) {
      case LiveToastKind.gift:
        return DnkColors.gold;
      case LiveToastKind.milestone:
        return const Color(0xFF6FD9FF);
      case LiveToastKind.legendary:
        return const Color(0xFFFF9E4A);
      case LiveToastKind.seat:
        return const Color(0xFF8CE8B0);
      case LiveToastKind.mic:
        return const Color(0xFFB99BFF);
      case LiveToastKind.system:
        return DnkColors.textSecondary;
    }
  }
}

/// Pulsing "LIVE" dot used by the room header and the toast of the same feature.
/// Kept here because the toast layer is the only place that needs a 1 s pulse.
class LivePulseDot extends StatefulWidget {
  const LivePulseDot({super.key, this.size = 7, this.color = DnkColors.gold});

  final double size;
  final Color color;

  @override
  State<LivePulseDot> createState() => _LivePulseDotState();
}

class _LivePulseDotState extends State<LivePulseDot> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  )..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (reduce) {
      return _dot(1.0, 0.9);
    }
    return AnimatedBuilder(
      animation: _c,
      builder: (context, _) {
        final t = _c.value;
        // Two pulses per cycle so the dot reads as a heartbeat, not a slow blink.
        final pulse = (math.sin(t * math.pi * 2 * 2) * 0.5 + 0.5);
        return _dot(1.0 + 0.9 * pulse, 0.45 + 0.55 * pulse);
      },
    );
  }

  Widget _dot(double haloScale, double haloAlpha) {
    return SizedBox(
      width: widget.size * 2.6,
      height: widget.size * 2.6,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Container(
            width: widget.size * haloScale,
            height: widget.size * haloScale,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: widget.color.withValues(alpha: 0.22 * haloAlpha),
            ),
          ),
          Container(
            width: widget.size,
            height: widget.size,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: widget.color,
            ),
          ),
        ],
      ),
    );
  }
}
