import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../settings/report_page.dart' show showQuickReportSheet;
import 'floating_reactions.dart';

/// The emoji row that sits above the chat composer in the live room.
///
/// Tapping an emoji fires [onTap] immediately — the page spawns a *local*
/// particle (so the tap feels instant) and emits the socket event for everyone
/// else. The server deliberately excludes the sender from the broadcast, so the
/// local spawn is the only thing the tap author ever sees; never wait for the
/// echo.
class LiveReactionBar extends StatefulWidget {
  const LiveReactionBar({
    super.key,
    required this.onTap,
    this.emojis = kLiveReactionEmojis,
    this.enabled = true,
    this.compact = false,
  });

  /// Called with the emoji the user tapped.
  final void Function(String emoji) onTap;

  final List<String> emojis;

  /// False while the socket/room is not ready — the row greys out rather than
  /// silently dropping taps.
  final bool enabled;

  final bool compact;

  @override
  State<LiveReactionBar> createState() => _LiveReactionBarState();
}

class _LiveReactionBarState extends State<LiveReactionBar> {
  /// Per-emoji tap burst used for the little press animation.
  final Map<String, int> _bursts = <String, int>{};

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final size = widget.compact ? 30.0 : 34.0;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      physics: const BouncingScrollPhysics(),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final emoji in widget.emojis)
            Padding(
              padding: EdgeInsets.symmetric(horizontal: widget.compact ? 1.5 : 2.5),
              child: _ReactionChip(
                emoji: emoji,
                size: size,
                burst: _bursts[emoji] ?? 0,
                enabled: widget.enabled,
                reduceMotion: reduceMotion,
                onTap: () {
                  if (!widget.enabled) return;
                  setState(() => _bursts[emoji] = (_bursts[emoji] ?? 0) + 1);
                  widget.onTap(emoji);
                },
              ),
            ),
        ],
      ),
    );
  }
}

class _ReactionChip extends StatelessWidget {
  const _ReactionChip({
    required this.emoji,
    required this.size,
    required this.burst,
    required this.enabled,
    required this.reduceMotion,
    required this.onTap,
  });

  final String emoji;
  final double size;
  final int burst;
  final bool enabled;
  final bool reduceMotion;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final chip = Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: DnkColors.ink.withValues(alpha: enabled ? 0.52 : 0.30),
        border: Border.all(
          color: enabled
              ? DnkColors.gold.withValues(alpha: 0.34)
              : DnkColors.borderSoft.withValues(alpha: 0.6),
        ),
      ),
      child: Opacity(
        opacity: enabled ? 1 : 0.45,
        child: Text(emoji, style: TextStyle(fontSize: size * 0.52, height: 1)),
      ),
    );
    // Re-keying on the burst restarts the pop animation on every tap.
    if (reduceMotion) {
      return GestureDetector(onTap: onTap, behavior: HitTestBehavior.opaque, child: chip);
    }
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: TweenAnimationBuilder<double>(
        key: ValueKey<int>(burst),
        tween: Tween<double>(begin: 0, end: 1),
        duration: const Duration(milliseconds: 320),
        curve: Curves.easeOutBack,
        builder: (context, value, child) {
          // 0 → 1 with a slight overshoot, settling back to 1.
          final scale = 1.0 + 0.22 * math.sin(value * math.pi);
          return Transform.scale(scale: scale, child: child);
        },
        child: chip,
      ),
    );
  }
}

/// A 5-bar waveform that replaces the old static speaking ring.
///
/// Real audio levels are not available on the receiving side (the RTC stats give
/// jitter, not a per-peer volume envelope), so the bars are driven by a smooth
/// pseudo-noise rather than a flat sine: `organic()`-style layering on two
/// frequencies makes neighbouring bars move out of phase, which is what reads as
/// a voice rather than as a loading spinner.
class SpeakingWaveform extends StatefulWidget {
  const SpeakingWaveform({
    super.key,
    this.speaking = false,
    this.connected = true,
    this.barCount = 5,
    this.height = 22,
    this.color = DnkColors.goldBright,
  });

  final bool speaking;
  final bool connected;
  final int barCount;
  final double height;
  final Color color;

  @override
  State<SpeakingWaveform> createState() => _SpeakingWaveformState();
}

class _SpeakingWaveformState extends State<SpeakingWaveform>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: widget.speaking ? 760 : 1500),
  );

  void _syncTicker() {
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final shouldRun = widget.connected && !reduceMotion;
    if (!shouldRun) {
      if (_c.isAnimating) _c.stop();
      return;
    }
    if (!_c.isAnimating) {
      _c.repeat();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncTicker();
  }

  @override
  void didUpdateWidget(covariant SpeakingWaveform oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.speaking != oldWidget.speaking) {
      _c.duration = Duration(milliseconds: widget.speaking ? 760 : 1500);
      if (_c.isAnimating) _c.repeat();
    }
    if (widget.connected != oldWidget.connected) {
      _syncTicker();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.connected) {
      return SizedBox(
        height: widget.height,
        child: Center(
          child: Container(
            width: widget.height * 0.9,
            height: 2,
            color: DnkColors.border,
          ),
        ),
      );
    }
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (reduceMotion) {
      // Static but honest: a flat row of mid-height bars, no fake motion.
      return SizedBox(
        height: widget.height,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            for (var i = 0; i < widget.barCount; i++)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 1.4),
                child: Container(
                  width: 3,
                  height: widget.height * 0.42,
                  decoration: BoxDecoration(
                    color: widget.speaking
                        ? widget.color.withValues(alpha: 0.7)
                        : DnkColors.textTertiary.withValues(alpha: 0.5),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
          ],
        ),
      );
    }
    return SizedBox(
      height: widget.height,
      child: AnimatedBuilder(
        animation: _c,
        builder: (context, _) {
          final t = _c.value;
          return Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              for (var i = 0; i < widget.barCount; i++)
                _bar(i, t),
            ],
          );
        },
      ),
    );
  }

  Widget _bar(int index, double t) {
    // Two out-of-phase layers ⇒ neighbours never peak together.
    final phase = index * 1.35;
    final primary = math.sin(t * math.pi * 2 + phase);
    final secondary = math.sin(t * math.pi * 2 * 2.37 + phase * 1.7);
    final energy = widget.speaking ? 1.0 : 0.34;
    final level = ((0.5 + 0.5 * (primary * 0.66 + secondary * 0.34)) * energy).clamp(0.10, 1.0);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 1.4),
      child: Container(
        width: 3,
        height: widget.height * (0.24 + 0.76 * level),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.bottomCenter,
            end: Alignment.topCenter,
            colors: [
              widget.color.withValues(alpha: 0.55 * (0.4 + level)),
              widget.color.withValues(alpha: 0.95),
            ],
          ),
          borderRadius: BorderRadius.circular(2),
          boxShadow: widget.speaking
              ? [
                  BoxShadow(
                    color: widget.color.withValues(alpha: 0.35 * level),
                    blurRadius: 5,
                    spreadRadius: 0.4,
                  ),
                ]
              : null,
        ),
      ),
    );
  }
}

/// Header countdown: "còn 4:32" until the server force-ends the room.
///
/// Reads `Room.expiresAtMs` (the v3.5.1 5-hour cap). A null expiry — old backend
/// or an already-ended room — renders nothing at all rather than a misleading
/// 00:00. Below one minute the pill turns red and pulses, because "sắp hết" is
/// actionable information for the DJ.
class LiveRoomCountdown extends StatefulWidget {
  const LiveRoomCountdown({
    super.key,
    required this.expiresAtMs,
    this.nowMs,
    this.warnUnderMs = 60 * 1000,
  });

  /// Unix-ms deadline from the server; null = no countdown.
  final int? expiresAtMs;

  /// Injectable clock for tests; defaults to [DateTime.now].
  final int Function()? nowMs;

  /// Under this remaining time the pill switches to the "sắp hết" style.
  final int warnUnderMs;

  /// Formats a duration as `m:ss`, or `h:mm:ss` once an hour remains.
  ///
  /// Public (and static) so the copy can be unit-tested without pumping a
  /// widget, and so any other countdown in the app formats identically.
  static String formatRemaining(Duration remaining) {
    final total = remaining.inSeconds.clamp(0, 24 * 60 * 60);
    final hours = total ~/ 3600;
    final minutes = (total % 3600) ~/ 60;
    final seconds = total % 60;
    final two = seconds.toString().padLeft(2, '0');
    if (hours > 0) return '$hours:${minutes.toString().padLeft(2, '0')}:$two';
    return '$minutes:$two';
  }

  @override
  State<LiveRoomCountdown> createState() => _LiveRoomCountdownState();
}

class _LiveRoomCountdownState extends State<LiveRoomCountdown> {
  late final Timer _ticker;
  late Duration _remaining = _computeRemaining();

  int _now() => widget.nowMs?.call() ?? DateTime.now().millisecondsSinceEpoch;

  Duration _computeRemaining() {
    final expires = widget.expiresAtMs;
    if (expires == null) return Duration.zero;
    final ms = expires - _now();
    return ms <= 0 ? Duration.zero : Duration(milliseconds: ms);
  }

  @override
  void initState() {
    super.initState();
    // One second is the right cadence: the label only shows mm:ss, and a faster
    // tick would rebuild the header 60× for no visible gain.
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      final next = _computeRemaining();
      if (next != _remaining) setState(() => _remaining = next);
    });
  }

  @override
  void didUpdateWidget(covariant LiveRoomCountdown oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.expiresAtMs != widget.expiresAtMs) {
      setState(() => _remaining = _computeRemaining());
    }
  }

  @override
  void dispose() {
    _ticker.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final expires = widget.expiresAtMs;
    if (expires == null) return const SizedBox.shrink();
    final remaining = _remaining;
    if (remaining == Duration.zero) return const SizedBox.shrink();

    final urgent = remaining.inMilliseconds <= widget.warnUnderMs;
    final accent = urgent ? DnkColors.danger : DnkColors.goldBright;
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;

    final pill = Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: DnkColors.ink.withValues(alpha: 0.46),
        borderRadius: BorderRadius.circular(DnkRadius.pill),
        border: Border.all(color: accent.withValues(alpha: 0.45)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.timer_outlined, size: 12, color: accent),
          const SizedBox(width: 4),
          Text(
            'còn ${LiveRoomCountdown.formatRemaining(remaining)}',
            style: TextStyle(
              fontFamily: 'BeVietnamPro',
              fontSize: 11,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.3,
              height: 1.1,
              color: accent,
            ),
          ),
        ],
      ),
    );

    if (!urgent || reduceMotion) return pill;
    // Urgent + motion allowed: a slow alpha breath, never a hard blink.
    return _UrgentPulse(child: pill);
  }
}

class _UrgentPulse extends StatefulWidget {
  const _UrgentPulse({required this.child});

  final Widget child;

  @override
  State<_UrgentPulse> createState() => _UrgentPulseState();
}

class _UrgentPulseState extends State<_UrgentPulse>
    with SingleTickerProviderStateMixin {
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
    return AnimatedBuilder(
      animation: _c,
      builder: (context, child) {
        final t = Curves.easeInOut.transform(_c.value);
        return Opacity(
          opacity: 0.72 + 0.28 * t,
          child: Transform.scale(scale: 1.0 + 0.03 * t, child: child),
        );
      },
      child: widget.child,
    );
  }
}

/// Compact pill indicating LiveKit Cloud SFU HD voice transport is active.
class LiveKitHdPill extends StatelessWidget {
  const LiveKitHdPill({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const ValueKey<String>('livekit-hd-pill'),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: DnkColors.live.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(DnkRadius.pill),
        border: Border.all(color: DnkColors.goldBright.withValues(alpha: 0.45)),
      ),
      child: const Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.graphic_eq_rounded, size: 10.5, color: DnkColors.goldBright),
          SizedBox(width: 3),
          Text(
            'LiveKit HD',
            style: TextStyle(
              fontFamily: 'BeVietnamPro',
              fontSize: 9.5,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.2,
              height: 1.1,
              color: DnkColors.goldBright,
            ),
          ),
        ],
      ),
    );
  }
}

/// Visible top-bar report button for non-DJ room listeners and guests.
class RoomReportButton extends StatelessWidget {
  const RoomReportButton({
    super.key,
    required this.roomId,
    this.roomTitle,
    this.size = 30,
  });

  final String roomId;
  final String? roomTitle;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: 'Báo cáo phòng Live',
      child: Material(
        color: DnkColors.ink.withValues(alpha: 0.42),
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: const ValueKey<String>('room-report-button'),
          onTap: () => showQuickReportSheet(
            context,
            targetType: 'room',
            targetId: roomId,
            targetLabel: roomTitle,
          ),
          child: Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: DnkColors.borderSoft.withValues(alpha: 0.65)),
            ),
            child: const Icon(
              Icons.flag_outlined,
              size: 16,
              color: DnkColors.textSecondary,
            ),
          ),
        ),
      ),
    );
  }
}
