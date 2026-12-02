import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';

/// A five-segment microphone level meter (v3.11 live mic).
///
/// ## Why segments and not a smooth bar
///
/// A continuous bar at avatar size (30 px) reads as "a line that changes
/// length", which the eye does not process as loudness. Discretely lit segments
/// read like hardware — the same reason a mixer has LEDs rather than a
/// gradient — and they quantise the value, so a jittery level does not flicker
/// the edge of a bar every frame.
///
/// The colour ramp is the familiar one, so no legend is needed:
///   green (quiet) → amber (hot) → red (clipping).
///
/// ## Behaviour
///
/// * **Hidden below 0.02** — an idle seat must not carry a dead grey widget
///   under the name; it collapses to zero size so layout does not reserve space.
/// * **Static under reduced motion** — `disableAnimations` keeps the meter
///   informative but drops the implicit colour transition.
/// * Never animates its *size*, so it can sit inside a `Row`/`Column` without
///   causing a relayout cascade while someone talks.
class MicLevelBar extends StatelessWidget {
  const MicLevelBar({
    super.key,
    required this.level,
    this.bars = 5,
    this.width = 30,
    this.height = 4,
    this.segmentGap = 2,
  });

  /// 0..1 smoothed level. Values outside the range are clamped, never asserted:
  /// a meter is a display and must not throw on a bad sample.
  final double level;

  /// Number of segments.
  final int bars;

  /// Overall widget width.
  final double width;

  /// Overall widget height (each segment is this tall).
  final double height;

  /// Space between segments.
  final double segmentGap;

  /// Level under which the meter is not rendered at all.
  static const double hideBelow = 0.02;

  /// Green → amber → red thresholds shared with the rest of the live UI.
  static const Color quietColor = Color(0xFF4ADE80);
  static const Color hotColor = Color(0xFFFBBF24);
  static const Color clipColor = Color(0xFFF87171);

  /// The colour for a given level (also used by tests as the single source of
  /// truth for the ramp).
  static Color colorFor(double level) {
    if (level >= 0.85) return clipColor;
    if (level >= 0.6) return hotColor;
    return quietColor;
  }

  /// How many segments should be lit at [level].
  static int litSegmentsFor(double level, int bars) {
    final clamped = level.clamp(0.0, 1.0);
    if (clamped <= 0) return 0;
    // Never show "one lit segment" for a barely-there signal: the first segment
    // lights at ~1/bars of full scale, so the meter reads as a meter.
    return (clamped * bars).ceil().clamp(0, bars);
  }

  @override
  Widget build(BuildContext context) {
    final clamped = level.isFinite ? level.clamp(0.0, 1.0) : 0.0;
    if (clamped < hideBelow) return const SizedBox.shrink();

    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final safeBars = math.max(1, bars);
    final lit = litSegmentsFor(clamped, safeBars);
    final active = colorFor(clamped);
    final gap = safeBars > 1 ? segmentGap : 0.0;
    final segmentWidth = math.max(1.0, (width - gap * (safeBars - 1)) / safeBars);

    final segments = <Widget>[];
    for (var i = 0; i < safeBars; i++) {
      final isLit = i < lit;
      // Lit segments take the level colour; unlit ones stay a dim track so the
      // meter's full scale remains visible.
      final color = isLit
          ? Color.lerp(active, Colors.white, i == lit - 1 ? 0.30 : 0.0)!
          : DnkColors.borderSoft.withValues(alpha: 0.55);
      final segment = Container(
        width: segmentWidth,
        height: height,
        decoration: BoxDecoration(
          color: color.withValues(alpha: isLit ? 0.95 : 1.0),
          borderRadius: BorderRadius.circular(height / 2),
          boxShadow: isLit
              ? <BoxShadow>[
                  BoxShadow(
                    color: active.withValues(alpha: 0.45),
                    blurRadius: 4,
                    spreadRadius: -1,
                  ),
                ]
              : null,
        ),
      );
      segments.add(
        reduceMotion
            ? segment
            // A short colour tween keeps the ramp from snapping between green
            // and red on a single hot sample. Size is never animated.
            : AnimatedContainer(
                duration: const Duration(milliseconds: 120),
                curve: Curves.easeOut,
                width: segmentWidth,
                height: height,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: isLit ? 0.95 : 1.0),
                  borderRadius: BorderRadius.circular(height / 2),
                  boxShadow: isLit
                      ? <BoxShadow>[
                          BoxShadow(
                            color: active.withValues(alpha: 0.45),
                            blurRadius: 4,
                            spreadRadius: -1,
                          ),
                        ]
                      : null,
                ),
              ),
      );
      if (i < safeBars - 1) segments.add(SizedBox(width: gap));
    }

    return Semantics(
      label: 'm lượng mic ${(clamped * 100).round()} phần trăm',
      child: SizedBox(
        width: width,
        height: height,
        child: Row(mainAxisSize: MainAxisSize.min, children: segments),
      ),
    );
  }
}
