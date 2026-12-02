import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/app_services.dart';
import '../../core/models/models.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/brand.dart';
import '../common/motion.dart';
import '../common/room_card.dart';
import 'courtyard_lantern.dart';

// ============================================================================
// Daily ritual — my own lantern by the gate
// ============================================================================

/// Persisted state of the “light my lantern” ritual.
class CourtyardStreak {
  const CourtyardStreak({
    required this.streak,
    required this.litToday,
    this.lastLit,
  });

  const CourtyardStreak.cold() : streak = 0, litToday = false, lastLit = null;

  final int streak;
  final bool litToday;
  final DateTime? lastLit;
}

/// Tiny SharedPreferences-backed ritual store (Home feature owns its own keys
/// so the core storage layer stays untouched).
abstract final class CourtyardRitual {
  static const String _lastKey = 'dnk.courtyard.last_lit';
  static const String _streakKey = 'dnk.courtyard.streak';

  static String _dayKey(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  static bool _sameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  static Future<CourtyardStreak> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_lastKey);
      final last = raw == null ? null : DateTime.tryParse(raw);
      final streak = prefs.getInt(_streakKey) ?? 0;
      final litToday = last != null && _sameDay(last, DateTime.now());
      return CourtyardStreak(streak: streak, litToday: litToday, lastLit: last);
    } catch (_) {
      return const CourtyardStreak.cold();
    }
  }

  /// Lights the lantern for today. Returns the new state (streak grows only
  /// when yesterday was also lit, otherwise it restarts at 1).
  static Future<CourtyardStreak> lightToday() async {
    final now = DateTime.now();
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_lastKey);
      final last = raw == null ? null : DateTime.tryParse(raw);
      final previous = prefs.getInt(_streakKey) ?? 0;
      int next;
      if (last != null && _sameDay(last, now)) {
        next = previous;
      } else if (last != null &&
          _sameDay(last.add(const Duration(days: 1)), now)) {
        next = previous + 1;
      } else {
        next = 1;
      }
      await prefs.setString(_lastKey, _dayKey(now));
      await prefs.setInt(_streakKey, next);
      return CourtyardStreak(streak: next, litToday: true, lastLit: now);
    } catch (_) {
      return CourtyardStreak(streak: 1, litToday: true, lastLit: now);
    }
  }
}

/// “Đèn của tôi” — the personal lantern by the gate, with the streak pips and
/// the once-a-day lighting ritual.
class OwnLantern extends StatelessWidget {
  const OwnLantern({
    super.key,
    required this.litToday,
    required this.streak,
    required this.lighting,
    required this.onTap,
    this.size = 38,
  });

  final bool litToday;
  final int streak;
  final bool lighting;
  final VoidCallback onTap;
  final double size;

  @override
  Widget build(BuildContext context) {
    final lit = litToday || lighting;
    return PressableScale(
      onTap: onTap,
      scale: 0.94,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.center,
            children: [
              if (lighting) const _IgniteBurst(size: 74),
              RepaintBoundary(
                child: MoonLantern(
                  bodySize: size,
                  lit: lit,
                  warmth: litToday ? 0.9 : (lighting ? 1.0 : 0.25),
                  seed: 0,
                ),
              ),
            ],
          ),
          const SizedBox(height: 3),
          Container(
            padding: const EdgeInsets.fromLTRB(8, 4, 8, 5),
            decoration: BoxDecoration(
              color: const Color(0xC708060A),
              borderRadius: BorderRadius.circular(9),
              border: Border.all(
                color: DnkColors.gold.withValues(alpha: litToday ? 0.42 : 0.22),
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(
                      child: Text(
                        litToday ? 'Đêm thứ $streak' : 'Đèn của tôi',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontFamily: 'BeVietnamPro',
                          fontSize: 9.5,
                          fontWeight: FontWeight.w700,
                          color: DnkColors.textPrimary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    _StreakPips(streak: streak, lit: litToday),
                  ],
                ),
                const SizedBox(height: 1),
                Text(
                  litToday ? 'Đã thắp · yên tâm nghe nhạc' : 'Thắp đèn đêm nay',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: 'BeVietnamPro',
                    fontSize: 8.5,
                    color: litToday
                        ? DnkColors.textTertiary
                        : DnkColors.goldBright,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _StreakPips extends StatelessWidget {
  const _StreakPips({required this.streak, required this.lit});

  final int streak;
  final bool lit;

  @override
  Widget build(BuildContext context) {
    final count = streak.clamp(0, 5);
    if (count == 0) return const SizedBox.shrink();
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < count; i++)
          Container(
            width: 3.5,
            height: 3.5,
            margin: EdgeInsets.only(right: i == count - 1 ? 0 : 1.6),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: i == count - 1
                  ? (lit ? DnkColors.goldBright : DnkColors.goldDeep)
                  : DnkColors.gold.withValues(alpha: 0.55),
            ),
          ),
      ],
    );
  }
}

class _IgniteBurst extends StatefulWidget {
  const _IgniteBurst({required this.size});

  final double size;

  @override
  State<_IgniteBurst> createState() => _IgniteBurstState();
}

class _IgniteBurstState extends State<_IgniteBurst>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  )..forward();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: AnimatedBuilder(
        animation: _c,
        builder: (_, _) {
          final t = Curves.easeOutCubic.transform(_c.value);
          return Opacity(
            opacity: (1 - t).clamp(0.0, 1.0),
            child: Transform.scale(
              scale: 0.4 + 1.2 * t,
              child: Container(
                width: widget.size,
                height: widget.size,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [
                      DnkColors.goldGlow.withValues(alpha: 0.5),
                      DnkColors.gold.withValues(alpha: 0.18),
                      const Color(0x00D4A24C),
                    ],
                    stops: const [0.0, 0.45, 1.0],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// The “còn N phòng nữa” cluster by the gate: a little bundle of unlit/mini
/// lanterns that opens the overflow sheet.
class ClusterLantern extends StatelessWidget {
  const ClusterLantern({
    super.key,
    required this.remaining,
    required this.hasMore,
    required this.onTap,
  });

  final int remaining;
  final bool hasMore;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final label = hasMore ? 'còn $remaining phòng nữa' : '$remaining phòng nữa';
    return PressableScale(
      onTap: onTap,
      scale: 0.94,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: 66,
            height: 46,
            child: Stack(
              alignment: Alignment.center,
              children: [
                _mini(24, const Color(0x668C7056), const Offset(-18, 6)),
                _mini(28, const Color(0x88B98A4C), const Offset(14, 8)),
                _mini(32, DnkColors.gold, const Offset(-2, -6)),
              ],
            ),
          ),
          const SizedBox(height: 3),
          Container(
            padding: const EdgeInsets.fromLTRB(8, 5, 8, 5),
            decoration: BoxDecoration(
              color: const Color(0xC708060A),
              borderRadius: BorderRadius.circular(9),
              border: Border.all(color: DnkColors.gold.withValues(alpha: 0.22)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontFamily: 'BeVietnamPro',
                      fontSize: 9.5,
                      fontWeight: FontWeight.w700,
                      color: DnkColors.goldBright,
                    ),
                  ),
                ),
                const SizedBox(width: 2),
                const Icon(
                  Icons.chevron_right_rounded,
                  size: 12,
                  color: DnkColors.gold,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _mini(double size, Color color, Offset offset) {
    return Transform.translate(
      offset: offset,
      child: Container(
        width: size * 0.72,
        height: size,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(size * 0.42),
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              color.withValues(alpha: 0.55),
              color.withValues(alpha: 0.22),
            ],
          ),
          border: Border.all(color: DnkColors.gold.withValues(alpha: 0.35)),
          boxShadow: [
            BoxShadow(color: color.withValues(alpha: 0.28), blurRadius: 10),
          ],
        ),
      ),
    );
  }
}

// ============================================================================
// Ambient activity ticker
// ============================================================================

/// One drifting line of ambient activity at the foot of the courtyard. Lines
/// are built from the real rooms/following data by [HomePage]; the ticker only
/// cross-fades them every [period].
class CourtyardTicker extends StatefulWidget {
  const CourtyardTicker({
    super.key,
    required this.lines,
    this.period = const Duration(seconds: 8),
    this.reduceMotion = false,
    this.presenceLabel,
  });

  final List<String> lines;
  final Duration period;
  final bool reduceMotion;

  /// Live presence line from the real server (`N người trong sân`).
  final String? presenceLabel;

  @override
  State<CourtyardTicker> createState() => _CourtyardTickerState();
}

class _CourtyardTickerState extends State<CourtyardTicker> {
  Timer? _timer;
  int _index = 0;

  @override
  void initState() {
    super.initState();
    _schedule();
  }

  @override
  void didUpdateWidget(covariant CourtyardTicker old) {
    super.didUpdateWidget(old);
    if (old.lines.length != widget.lines.length) {
      _index = _index % math.max(1, widget.lines.length);
    }
  }

  void _schedule() {
    if (widget.reduceMotion || widget.lines.length < 2) return;
    _timer = Timer.periodic(widget.period, (_) {
      if (!mounted) return;
      setState(() => _index = (_index + 1) % widget.lines.length);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final lines = widget.lines.isEmpty
        ? const ['Sân đang đợi tiếng hát đầu tiên.']
        : widget.lines;
    final line = lines[_index % lines.length];
    return IgnorePointer(
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (widget.presenceLabel != null) ...[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
              decoration: BoxDecoration(
                color: const Color(0x9908060A),
                borderRadius: BorderRadius.circular(7),
                border: Border.all(
                  color: DnkColors.gold.withValues(alpha: 0.24),
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const PulsingLiveDot(size: 3.5, color: DnkColors.gold),
                  const SizedBox(width: 4),
                  Text(
                    widget.presenceLabel!,
                    style: const TextStyle(
                      fontFamily: 'BeVietnamPro',
                      fontSize: 9.5,
                      fontWeight: FontWeight.w700,
                      color: DnkColors.goldBright,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 7),
          ],
          Icon(
            Icons.nightlight_round,
            size: 10,
            color: DnkColors.gold.withValues(alpha: 0.7),
          ),
          const SizedBox(width: 6),
          Flexible(
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 650),
              switchInCurve: Curves.easeOutCubic,
              switchOutCurve: Curves.easeInCubic,
              transitionBuilder: (child, animation) => FadeTransition(
                opacity: animation,
                child: SlideTransition(
                  position: Tween<Offset>(
                    begin: const Offset(0, 0.35),
                    end: Offset.zero,
                  ).animate(animation),
                  child: child,
                ),
              ),
              child: Text(
                line,
                key: ValueKey<int>(_index),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: 'BeVietnamPro',
                  fontSize: 10.5,
                  fontWeight: FontWeight.w500,
                  letterSpacing: 0.1,
                  color: DnkColors.textSecondary.withValues(alpha: 0.9),
                  shadows: const [
                    Shadow(
                      color: Color(0xCC000000),
                      blurRadius: 6,
                      offset: Offset(0, 1),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ============================================================================
// Overflow sheet — “còn N phòng nữa”
// ============================================================================

/// Bottom sheet listing the rooms that did not fit in the courtyard (plus a
/// “load more” action that keeps the existing cursor pagination).
class RoomClusterSheet extends StatelessWidget {
  const RoomClusterSheet({
    super.key,
    required this.rooms,
    required this.remaining,
    required this.hasMore,
    required this.loadingMore,
    required this.onLoadMore,
    required this.onOpen,
  });

  final List<Room> rooms;
  final int remaining;
  final bool hasMore;
  final bool loadingMore;
  final Future<void> Function() onLoadMore;
  final void Function(Room room) onOpen;

  @override
  Widget build(BuildContext context) {
    final maxHeight = MediaQuery.sizeOf(context).height * 0.72;
    return Container(
      constraints: BoxConstraints(maxHeight: maxHeight),
      decoration: const BoxDecoration(
        color: DnkColors.surface,
        borderRadius: BorderRadius.vertical(top: Radius.circular(DnkRadius.xl)),
        border: Border(top: BorderSide(color: DnkColors.border)),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 10),
            const OrnamentDivider(width: 90),
            const SizedBox(height: 6),
            Text(
              'Còn $remaining phòng trong sân',
              style: const TextStyle(
                fontFamily: 'BeVietnamPro',
                fontSize: 15.5,
                fontWeight: FontWeight.w700,
                color: DnkColors.textPrimary,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              'Những chiếc đèn chưa treo vừa sân.',
              style: TextStyle(
                fontFamily: 'BeVietnamPro',
                fontSize: 11.5,
                color: DnkColors.textTertiary.withValues(alpha: 0.95),
              ),
            ),
            const SizedBox(height: 8),
            Flexible(
              child: ListView.separated(
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                itemCount: rooms.length,
                separatorBuilder: (_, _) => const SizedBox(height: 10),
                itemBuilder: (context, index) {
                  final room = rooms[index];
                  return ArchedListRow(
                    room: room,
                    index: index,
                    onTap: () => onOpen(room),
                  );
                },
              ),
            ),
            if (remaining <= 0 && !hasMore)
              const Padding(
                padding: EdgeInsets.only(bottom: 16, top: 2),
                child: Text(
                  'Đã hết đèn trong sân đêm nay',
                  style: TextStyle(
                    fontFamily: 'BeVietnamPro',
                    fontSize: 10.5,
                    color: DnkColors.textTertiary,
                  ),
                ),
              )
            else
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
                child: SizedBox(
                  height: 42,
                  width: double.infinity,
                  child: OutlinedButton(
                    onPressed: loadingMore
                        ? null
                        : () {
                            Haptics.tap();
                            onLoadMore();
                          },
                    style: OutlinedButton.styleFrom(
                      side: BorderSide(
                        color: DnkColors.gold.withValues(alpha: 0.4),
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: loadingMore
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: DnkColors.gold,
                            ),
                          )
                        : const Text(
                            'Tải thêm đèn',
                            style: TextStyle(
                              fontFamily: 'BeVietnamPro',
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: DnkColors.goldBright,
                            ),
                          ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
