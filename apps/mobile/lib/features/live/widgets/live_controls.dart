// Live-room control widgets: loading/error panes and the round action buttons.
//
// Extracted from `live_room_page.dart` (2026-11 refactor) because the page had
// grown past 2 000 lines and these widgets share no state with it beyond a
// [LiveRoomController] reference. They are presentation-only: no controller
// method is defined here, and every animation has a dispose path.
//
// Public names (previously `_`-prefixed and file-private) so the page can
// import them; nothing else in the app uses these.
import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/app_services.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/brand.dart';
import '../../../core/widgets/common.dart';
import '../live_room_controller.dart';

/// Small breathing dot used by the live recording HUD.
class LivePulsingDot extends StatefulWidget {
  const LivePulsingDot({super.key, required this.color});

  final Color color;

  @override
  State<LivePulsingDot> createState() => LivePulsingDotState();
}

class LivePulsingDotState extends State<LivePulsingDot> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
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
      builder: (context, _) => Container(
        width: 9,
        height: 9,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: widget.color.withValues(alpha: 0.55 + 0.45 * _c.value),
          boxShadow: [
            BoxShadow(color: widget.color.withValues(alpha: 0.4 * _c.value), blurRadius: 6, spreadRadius: 1),
          ],
        ),
      ),
    );
  }
}

// ============================================================================ helpers
class RoomLoadingView extends StatelessWidget {
  const RoomLoadingView({super.key});

  @override
  Widget build(BuildContext context) {
    // This pane mounts before the room layout is known and can be handed a box
    // smaller than its content (split screen, tests, a keyboard-up surface). A
    // bare Column under Center overflows there, which on a device is the
    // yellow-black banner over the loading screen.
    //
    // The fix must not introduce an infinite constraint of its own: a FittedBox
    // or scroll view inside an unbounded parent asserts (`BoxConstraints forces
    // an infinite height`). So the scroll view supplies the unbounded axis and
    // the content stays intrinsically sized.
    return NightBackdrop(
      child: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final content = Column(
              mainAxisSize: MainAxisSize.min,
              children: const [
                ArchLogo(size: 84),
                SizedBox(height: 20),
                SizedBox(
                  width: 24,
                  height: 24,
                  child: CircularProgressIndicator(strokeWidth: 2, color: DnkColors.gold),
                ),
                SizedBox(height: 14),
                Text(
                  'Đang vào phòng Live…',
                  style: TextStyle(fontSize: 13, color: DnkColors.textSecondary),
                ),
              ],
            );
            final fits = constraints.maxHeight.isFinite &&
                constraints.maxHeight >= 160 &&
                constraints.maxWidth >= 120;
            if (fits) {
              return Center(child: content);
            }
            // Too small: scroll instead of overflowing. No FittedBox here — its
            // child would receive unbounded constraints in one axis.
            return SingleChildScrollView(
              physics: const ClampingScrollPhysics(),
              child: Center(child: content),
            );
          },
        ),
      ),
    );
  }
}

class RoomErrorView extends StatelessWidget {
  const RoomErrorView({super.key, required this.controller});

  final LiveRoomController controller;

  @override
  Widget build(BuildContext context) {
    return NightBackdrop(
      child: SafeArea(
        child: Column(
          children: [
            Align(
              alignment: Alignment.topLeft,
              child: IconButton(
                onPressed: () => Navigator.of(context).maybePop(),
                icon: const Icon(Icons.close_rounded),
              ),
            ),
            Expanded(
              child: ErrorView(
                error: controller.error ?? 'Không vào được phòng Live.',
                onRetry: () => controller.retry(),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class GlassIconButton extends StatelessWidget {
  const GlassIconButton({
    super.key,
    required this.icon,
    required this.onTap,
    this.tooltip,
    this.size = 34,
  });

  final IconData icon;
  final VoidCallback onTap;
  final String? tooltip;
  final double size;

  @override
  Widget build(BuildContext context) {
    final button = GestureDetector(
      onTap: () {
        Haptics.tap();
        onTap();
      },
      behavior: HitTestBehavior.opaque,
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: DnkColors.ink.withValues(alpha: 0.42),
          border: Border.all(color: DnkColors.borderSoft),
        ),
        child: Icon(icon, size: (size * 0.6).clamp(16.0, 21.0), color: DnkColors.textPrimary),
      ),
    );
    return tooltip == null ? button : Tooltip(message: tooltip!, child: button);
  }
}

class RoundActionButton extends StatelessWidget {
  const RoundActionButton({super.key, required this.icon, required this.onTap, this.tooltip, this.gold = false, this.onLongPress});

  final IconData icon;
  final VoidCallback onTap;
  final String? tooltip;
  final bool gold;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final button = GestureDetector(
      onTap: () {
        Haptics.tap();
        onTap();
      },
      onLongPress: onLongPress == null
          ? null
          : () {
              Haptics.impact();
              onLongPress!();
            },
      behavior: HitTestBehavior.opaque,
      child: Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: gold ? DnkColors.goldGradient : null,
          color: gold ? null : DnkColors.ink.withValues(alpha: 0.5),
          border: Border.all(color: gold ? Colors.transparent : DnkColors.borderSoft),
          boxShadow: gold
              ? [BoxShadow(color: DnkColors.gold.withValues(alpha: 0.3), blurRadius: 12)]
              : null,
        ),
        child: Icon(icon, size: 19, color: gold ? DnkColors.textOnGold : DnkColors.textPrimary),
      ),
    );
    return tooltip == null ? button : Tooltip(message: tooltip!, child: button);
  }
}

/// Hold-to-react heart button: one tap sends a heart, holding spams at ~7/s
/// (the controller batches and throttles the wire traffic to ≤4 emits/s).

/// The one capability the heart control needs from the room.
///
/// Declared separately so the widget can be mounted in a test without building a
/// [LiveRoomController] (which owns sockets, an audio engine and auth). A widget that
/// only needs to send a heart should not require the entire session.
abstract interface class HeartSender {
  /// Sends [count] hearts to the room.
  void sendHearts(int count);
}

class HeartActionButton extends StatefulWidget {
  const HeartActionButton({super.key, required this.controller});

  /// Anything that can send hearts — the room controller, or a test fake.
  final HeartSender controller;

  @override
  State<HeartActionButton> createState() => HeartActionButtonState();
}

class HeartActionButtonState extends State<HeartActionButton> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 220),
  );
  Timer? _timer;
  int _count = 0;

  @override
  void dispose() {
    _timer?.cancel();
    _c.dispose();
    super.dispose();
  }

  void _beat() {
    _count += 1;
    widget.controller.sendHearts(1);
    _c.forward(from: 0);
  }

  void _start() {
    Haptics.impact();
    _beat();
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(milliseconds: 140), (_) => _beat());
  }

  void _stop() {
    _timer?.cancel();
    _timer = null;
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTapDown: (_) => _start(),
      onTapUp: (_) => _stop(),
      onTapCancel: _stop,
      behavior: HitTestBehavior.opaque,
      child: AnimatedBuilder(
        animation: _c,
        builder: (context, child) {
          final scale = 1 + 0.22 * (1 - (2 * _c.value - 1).abs()).clamp(0.0, 1.0);
          return Transform.scale(scale: scale, child: child);
        },
        child: Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: DnkColors.heart.withValues(alpha: 0.14),
            border: Border.all(color: DnkColors.heart.withValues(alpha: 0.5)),
          ),
          child: Stack(
            alignment: Alignment.center,
            children: [
              const Icon(Icons.favorite_rounded, size: 20, color: DnkColors.heart),
              if (_count > 0)
                Positioned(
                  right: 4,
                  top: 3,
                  child: Container(
                    padding: const EdgeInsets.all(2.5),
                    decoration: const BoxDecoration(color: DnkColors.heart, shape: BoxShape.circle),
                    constraints: const BoxConstraints(minWidth: 12, minHeight: 12),
                    child: Text(
                      _count > 99 ? '99+' : '$_count',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 6.5,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                        height: 1.1,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class MicActionButton extends StatelessWidget {
  const MicActionButton({super.key, 
    required this.micOn,
    required this.canPublish,
    required this.seated,
    required this.onTap,
    this.onLongPress,
  });

  final bool micOn;
  final bool canPublish;
  final bool seated;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final active = canPublish && micOn;
    return GestureDetector(
      onTap: () {
        Haptics.tap();
        onTap();
      },
      onLongPress: onLongPress,
      behavior: HitTestBehavior.opaque,
      child: Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: active ? DnkColors.goldGradient : null,
          color: active ? null : DnkColors.ink.withValues(alpha: 0.5),
          border: Border.all(
            color: active ? Colors.transparent : DnkColors.gold.withValues(alpha: 0.35),
          ),
        ),
        child: Icon(
          !canPublish
              ? Icons.mic_none_rounded
              : active
                  ? Icons.mic_rounded
                  : Icons.mic_off_rounded,
          size: 19,
          color: active ? DnkColors.textOnGold : (canPublish ? DnkColors.textPrimary : DnkColors.gold),
        ),
      ),
    );
  }
}
