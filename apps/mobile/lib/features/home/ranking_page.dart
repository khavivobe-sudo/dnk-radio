import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/api/api_exception.dart';
import '../../core/app_services.dart';
import '../../core/models/models.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/brand.dart';
import '../../core/state/live_presence_state.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/premium_motion.dart';
import '../common/dnk_ui.dart';
import '../common/motion.dart';

/// Leaderboard tab: live / today / this week, with rank medals and room stats.
class RankingPage extends StatefulWidget {
  const RankingPage({super.key});

  @override
  State<RankingPage> createState() => _RankingPageState();
}

class _RankingPageState extends State<RankingPage> {
  static const List<String> _labels = ['Đang live', 'Hôm nay', 'Tuần này'];
  static const List<String> _periods = ['live', 'daily', 'weekly'];

  int _index = 0;
  bool _loading = true;
  Object? _error;
  List<LeaderboardEntry> _items = const [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    if (!mounted) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final items = await context.api.leaderboard(
        period: _periods[_index],
        limit: 30,
      );
      if (!mounted) return;
      setState(() {
        _items = items;
        _loading = false;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e;
        _loading = false;
      });
    }
  }

  void _select(int index) {
    if (index == _index) return;
    setState(() {
      _index = index;
      _items = const [];
    });
    _load();
  }

  void _open(LeaderboardEntry entry) {
    if (!entry.room.isLive || LivePresence.instance.isRoomEnded(entry.room.id)) {
      showSnack(context, 'Phòng Live này đã kết thúc.', isError: true);
      return;
    }
    unawaited(AppNav.openLiveRoom(entry.room.id, room: entry.room));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: DnkColors.ink,
      appBar: AppBar(
        title: const Text('Bảng xếp hạng'),
        actions: [
          IconButton(
            onPressed: () => _load(),
            tooltip: 'Làm mới',
            icon: const Icon(
              Icons.refresh_rounded,
              size: 20,
              color: DnkColors.textTertiary,
            ),
          ),
          const SizedBox(width: 6),
        ],
      ),
      body: Stack(
        fit: StackFit.expand,
        children: [
          // Exactly one ambient aurora on this screen. DnkAurora already wraps
          // itself in a RepaintBoundary + IgnorePointer, so the drifting blobs
          // never dirty the scrolling leaderboard.
          const DnkAurora(opacity: 0.16),
          RefreshIndicator(
            color: DnkColors.gold,
            backgroundColor: DnkColors.surface2,
            strokeWidth: 2.2,
            displacement: 46,
            onRefresh: _load,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(
                parent: BouncingScrollPhysics(),
              ),
              padding: EdgeInsets.only(bottom: shellNavSafeBottom(context)),
              children: [
                const SizedBox(height: 6),
                const Center(child: OrnamentDivider(width: 130)),
                const SizedBox(height: 8),
                const Text(
                  'VINH DANH NHỮNG GIỌNG CA',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: 'BeVietnamPro',
                    fontSize: 9.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 2.6,
                    color: DnkColors.textTertiary,
                  ),
                ),
                const SizedBox(height: 8),
                const Center(
                  child: AnimatedGoldHairline(width: 92, thickness: 1.1),
                ),
                const SizedBox(height: 16),
                DnkSegmented(
                  labels: _labels,
                  index: _index,
                  onChanged: _select,
                ),
                const SizedBox(height: 12),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: DnkSpacing.lg,
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.bolt_rounded,
                        size: 13,
                        color: DnkColors.gold,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        _index == 0
                            ? 'Xếp hạng theo điểm tương tác khi đang phát sóng'
                            : 'Xếp hạng theo điểm tương tác đã tích luỹ',
                        style: const TextStyle(
                          fontSize: 10.5,
                          color: DnkColors.textTertiary,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                if (_loading)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      DnkSpacing.lg,
                      8,
                      DnkSpacing.lg,
                      0,
                    ),
                    child: Column(
                      children: List<Widget>.generate(
                        7,
                        (_) => const _RankSkeletonRow(),
                      ),
                    ),
                  )
                else if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 40),
                    child: ErrorPane(error: _error!, onRetry: _load),
                  )
                else if (_items.isEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 40),
                    child: EmptyState(
                      icon: Icons.emoji_events_outlined,
                      title: 'Bảng xếp hạng đang trống',
                      message:
                          'Khi các phòng Live bắt đầu nhận lượt thích và quà tặng, '
                          'những giọng ca dẫn đầu sẽ xuất hiện tại đây.',
                      actionLabel: 'Làm mới',
                      onAction: _load,
                    ),
                  )
                else
                  ..._items.asMap().entries.map(
                    // index % 6 keeps the cascade short so the list never appears
                    // to "chase" itself when you scroll fast.
                    (e) => DnkRise(
                      delay: Duration(milliseconds: 42 * (e.key % 6)),
                      offset: 16,
                      scaleFrom: 0.985,
                      child: _RankRow(
                        entry: e.value,
                        onTap: () => _open(e.value),
                      ),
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

class _RankRow extends StatelessWidget {
  const _RankRow({required this.entry, required this.onTap});

  final LeaderboardEntry entry;
  final VoidCallback onTap;

  static const List<Color> _gold = [Color(0xFFFFE7B0), DnkColors.gold];
  static const List<Color> _silver = [Color(0xFFE7ECF3), Color(0xFF9FB0C4)];
  static const List<Color> _bronze = [Color(0xFFE7B48A), Color(0xFFA96B3C)];

  @override
  Widget build(BuildContext context) {
    final rank = entry.rank;
    final hasMedal = rank <= 3;
    final gradient = rank == 1 ? _gold : (rank == 2 ? _silver : _bronze);
    return DnkPress(
      onTap: onTap,
      scale: 0.96,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: DnkSpacing.lg,
          vertical: 10,
        ),
        child: Row(
          children: [
            SizedBox(
              width: 32,
              child: hasMedal
                  ? DnkShine(
                      // Only the champion medal gets the periodic sweep.
                      animate: rank == 1,
                      strength: 0.45,
                      child: Container(
                        width: 26,
                        height: 26,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: LinearGradient(colors: gradient),
                          boxShadow: rank == 1
                              ? [
                                  BoxShadow(
                                    color: DnkColors.gold.withValues(
                                      alpha: 0.35,
                                    ),
                                    blurRadius: 12,
                                  ),
                                ]
                              : null,
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          '$rank',
                          style: const TextStyle(
                            fontFamily: 'BeVietnamPro',
                            fontSize: 11.5,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF2A1B05),
                          ),
                        ),
                      ),
                    )
                  : Text(
                      '$rank',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontFamily: 'BeVietnamPro',
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: DnkColors.textTertiary,
                      ),
                    ),
            ),
            const SizedBox(width: 8),
            RemoteImage(
              url: entry.room.coverUrl,
              width: 54,
              height: 54,
              radius: BorderRadius.circular(
                rank == 1 ? DnkRadius.md : DnkRadius.sm,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          entry.room.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: 'BeVietnamPro',
                            fontSize: 13.5,
                            fontWeight: rank == 1
                                ? FontWeight.w700
                                : FontWeight.w600,
                            color: DnkColors.textPrimary,
                          ),
                        ),
                      ),
                      if (entry.room.isLive) ...[
                        const SizedBox(width: 6),
                        const LiveDot(size: 6),
                      ],
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(
                    entry.room.dj?.displayName ?? 'DJ',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontFamily: 'BeVietnamPro',
                      fontSize: 11.5,
                      color: DnkColors.textTertiary,
                    ),
                  ),
                  const SizedBox(height: 5),
                  Row(
                    children: [
                      Icon(
                        Icons.favorite_rounded,
                        size: 11,
                        color: DnkColors.heart.withValues(alpha: 0.8),
                      ),
                      const SizedBox(width: 3),
                      CountUpText(
                        value: entry.likeTotal,
                        style: const TextStyle(
                          fontSize: 10.5,
                          color: DnkColors.textTertiary,
                        ),
                      ),
                      const SizedBox(width: 10),
                      const Icon(
                        Icons.diamond_outlined,
                        size: 11,
                        color: DnkColors.gold,
                      ),
                      const SizedBox(width: 3),
                      CountUpText(
                        value: entry.giftDiamondTotal,
                        formatter: formatThousands,
                        style: const TextStyle(
                          fontSize: 10.5,
                          color: DnkColors.textTertiary,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                DnkCounter(
                  value: entry.score,
                  duration: const Duration(milliseconds: 850),
                  style: TextStyle(
                    fontFamily: 'BeVietnamPro',
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: rank == 1
                        ? DnkColors.goldBright
                        : DnkColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 1),
                const Text(
                  'điểm',
                  style: TextStyle(
                    fontSize: 9.5,
                    color: DnkColors.textTertiary,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Loading placeholder for one leaderboard row: the same silhouette as a real
/// row, drawn with travelling DnkShimmer highlights instead of flat grey boxes.
class _RankSkeletonRow extends StatelessWidget {
  const _RankSkeletonRow();

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.symmetric(horizontal: DnkSpacing.lg, vertical: 10),
      child: Row(
        children: [
          DnkShimmer(height: 26, width: 26, radius: 13),
          SizedBox(width: 12),
          DnkShimmer(height: 54, width: 54, radius: DnkRadius.sm),
          SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                DnkShimmer(height: 12, width: 148, radius: 6),
                SizedBox(height: 7),
                DnkShimmer(height: 10, width: 92, radius: 5),
                SizedBox(height: 7),
                DnkShimmer(height: 9, width: 64, radius: 5),
              ],
            ),
          ),
          SizedBox(width: 12),
          DnkShimmer(height: 18, width: 44, radius: 6),
        ],
      ),
    );
  }
}
