import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/models/models.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/common.dart' show DnkAvatar;

/// The row of listener avatars that slides across the room header.
///
/// ## Why it moves at all
///
/// A live room's social proof is "other people are here right now". A static
/// count is abstract; a strip of faces gently sliding past reads as a crowd even
/// when the room is quiet. The motion is deliberately slow (one loop ≈ 40 s) and
/// pauses entirely under `disableAnimations`, because a header that never stops
/// moving is nauseating for motion-sensitive users.
///
/// Implementation notes:
///  * The list is duplicated so the scroll wraps seamlessly: when the first copy
///    has fully left, the offset resets to zero — no visible jump, no rebuild.
///  * Only painted avatars, no per-frame widget rebuild: the whole strip is moved
///    with a single [Transform.translate] driven by one controller.
class ViewerMarquee extends StatefulWidget {
  const ViewerMarquee({
    super.key,
    required this.viewers,
    this.height = 26,
    this.avatarSize = 22,
    this.sectionWidth = 92,
    this.onTap,
  });

  final List<User> viewers;
  final double height;
  final double avatarSize;

  /// Width of one avatar+name cell, used to compute the loop distance.
  final double sectionWidth;

  final void Function(User user)? onTap;

  @override
  State<ViewerMarquee> createState() => _ViewerMarqueeState();
}

class _ViewerMarqueeState extends State<ViewerMarquee>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 40),
  );

  @override
  void initState() {
    super.initState();
    // No MediaQuery here: inherited widgets are not available until
    // didChangeDependencies, and reading one from initState throws.
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Runs on first frame and again whenever reduce-motion (or any other
    // inherited state) changes, which is exactly when the animation must be
    // started or stopped.
    _syncAnimation();
  }

  @override
  void didUpdateWidget(covariant ViewerMarquee oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.viewers.length != widget.viewers.length) _syncAnimation();
  }

  /// Runs only when there is actually something to scroll.
  void _syncAnimation() {
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final shouldRun = widget.viewers.length > 1 && !reduceMotion;
    if (shouldRun && !_c.isAnimating) {
      _c.repeat();
    } else if (!shouldRun && _c.isAnimating) {
      _c.stop();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final viewers = widget.viewers;
    if (viewers.isEmpty) return const SizedBox.shrink();

    final content = _strip(viewers);
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (reduceMotion || viewers.length < 2) {
      return SizedBox(height: widget.height, child: content);
    }
    final loopWidth = widget.sectionWidth * viewers.length;
    return SizedBox(
      height: widget.height,
      child: ClipRect(
        child: AnimatedBuilder(
          animation: _c,
          builder: (context, child) {
            // 0 → -loopWidth then wrap. Using modulo on the translated offset is
            // what makes the duplicate copy invisible.
            final dx = -(_c.value * loopWidth) % loopWidth;
            return Transform.translate(offset: Offset(dx, 0), child: child);
          },
          child: OverflowBox(
            alignment: Alignment.centerLeft,
            maxWidth: double.infinity,
            child: _strip(<User>[...viewers, ...viewers]),
          ),
        ),
      ),
    );
  }

  Widget _strip(List<User> viewers) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < viewers.length; i++)
          SizedBox(
            width: widget.sectionWidth,
            child: _MarqueeCell(
              user: viewers[i],
              avatarSize: widget.avatarSize,
              onTap: widget.onTap,
            ),
          ),
      ],
    );
  }
}

class _MarqueeCell extends StatelessWidget {
  const _MarqueeCell({
    required this.user,
    required this.avatarSize,
    this.onTap,
  });

  final User user;
  final double avatarSize;
  final void Function(User user)? onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap == null
          ? null
          : () {
              onTap!(user);
            },
      borderRadius: BorderRadius.circular(999),
      child: Row(
        children: [
          DnkAvatar(
            imageUrl: user.avatarUrl,
            initials: user.initials,
            size: avatarSize,
            ring: user.isLive,
          ),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              user.displayName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontFamily: 'BeVietnamPro',
                fontSize: 10,
                fontWeight: FontWeight.w500,
                color: DnkColors.textSecondary,
                height: 1.1,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A tiny "who is here" stack used where the marquee would be too wide.
///
/// Shows up to [max] overlapping avatars plus a `+N` chip — the TikTok/IG
/// pattern that fits in a single pill.
class ViewerStack extends StatelessWidget {
  const ViewerStack({
    super.key,
    required this.viewers,
    this.max = 4,
    this.avatarSize = 20,
  });

  final List<User> viewers;
  final int max;
  final double avatarSize;

  @override
  Widget build(BuildContext context) {
    if (viewers.isEmpty) return const SizedBox.shrink();
    final shown = viewers.take(max).toList(growable: false);
    final overflow = math.max(0, viewers.length - max);
    final step = avatarSize * 0.62;
    return SizedBox(
      height: avatarSize,
      width: step * shown.length + (overflow > 0 ? step + 12 : 12),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          for (var i = 0; i < shown.length; i++)
            Positioned(
              left: step * i,
              child: DnkAvatar(
                imageUrl: shown[i].avatarUrl,
                initials: shown[i].initials,
                size: avatarSize,
              ),
            ),
          if (overflow > 0)
            Positioned(
              left: step * shown.length,
              child: Container(
                height: avatarSize,
                padding: const EdgeInsets.symmetric(horizontal: 4),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: DnkColors.surface3,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: DnkColors.ink, width: 1.2),
                ),
                child: Text(
                  '+$overflow',
                  style: const TextStyle(
                    fontFamily: 'BeVietnamPro',
                    fontSize: 9,
                    fontWeight: FontWeight.w700,
                    color: DnkColors.goldBright,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
