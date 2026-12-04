import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/api/api_client.dart' show RankingUserEntry;
import '../../../core/app_services.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/brand.dart';
import '../../../core/widgets/common.dart';
import '../live_pro_api.dart';
import '../live_room_controller.dart';

/// Top supporters of **this** room (real `GET /rooms/:id/gift-leaderboard`).
///
/// Opened from the gift action (long-press) and the room "⋯" menu. If the
/// endpoint is not deployed the sheet says so honestly — no fabricated numbers.
Future<void> showGiftLeaderboardSheet(BuildContext context, {required LiveRoomController controller}) {
  return DnkBottomSheet.show<void>(
    context,
    child: _GiftLeaderboardSheet(controller: controller),
  );
}

class _GiftLeaderboardSheet extends StatefulWidget {
  const _GiftLeaderboardSheet({required this.controller});

  final LiveRoomController controller;

  @override
  State<_GiftLeaderboardSheet> createState() => _GiftLeaderboardSheetState();
}

class _GiftLeaderboardSheetState extends State<_GiftLeaderboardSheet> {
  int _tab = 0; // 0 = Trong phòng này, 1 = Top Fan của DJ
  bool _djFansLoading = false;
  List<RankingUserEntry> _djTopFans = const <RankingUserEntry>[];
  bool _djFansLoadedOnce = false;

  @override
  void initState() {
    super.initState();
    widget.controller.loadGiftLeaderboard();
  }

  Future<void> _loadDjTopFans() async {
    final djId = widget.controller.room?.dj?.id ?? '';
    if (djId.isEmpty || _djFansLoading) return;
    setState(() => _djFansLoading = true);
    try {
      final list = await context.api.userTopFans(djId, limit: 20);
      if (!mounted) return;
      setState(() {
        _djTopFans = list;
        _djFansLoadedOnce = true;
        _djFansLoading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _djTopFans = const <RankingUserEntry>[];
        _djFansLoadedOnce = true;
        _djFansLoading = false;
      });
    }
  }

  void _selectTab(int next) {
    if (_tab == next) return;
    setState(() => _tab = next);
    if (next == 1 && !_djFansLoadedOnce) {
      unawaited(_loadDjTopFans());
    }
  }

  void _refreshCurrent() {
    if (_tab == 0) {
      unawaited(widget.controller.loadGiftLeaderboard());
    } else {
      unawaited(_loadDjTopFans());
    }
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.8),
        child: AnimatedBuilder(
          animation: widget.controller,
          builder: (context, _) {
            final controller = widget.controller;
            final board = controller.giftLeaderboard;
            final djFansAsSupporters = _djTopFans
                .map(
                  (e) => GiftSupporter(
                    rank: e.rank,
                    user: e.user,
                    diamonds: e.diamonds,
                    count: e.giftCount,
                  ),
                )
                .toList(growable: false);
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 4, 10, 4),
                  child: Row(
                    children: [
                      GoldText(
                        'Bảng quà tặng',
                        style: const TextStyle(fontFamily: 'Playfair', fontSize: 13, letterSpacing: 2.4),
                      ),
                      const Spacer(),
                      IconButton(
                        onPressed: _refreshCurrent,
                        icon: const Icon(Icons.refresh_rounded, size: 19),
                        tooltip: 'Làm mới',
                      ),
                      IconButton(
                        onPressed: () => Navigator.of(context).pop(),
                        icon: const Icon(Icons.close_rounded, size: 20),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
                  child: Row(
                    children: [
                      Expanded(
                        child: _SheetTabChip(
                          label: 'Trong phòng này',
                          selected: _tab == 0,
                          onTap: () => _selectTab(0),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _SheetTabChip(
                          label: 'Top Fan của DJ',
                          selected: _tab == 1,
                          onTap: () => _selectTab(1),
                        ),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                Flexible(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 22),
                    child: _tab == 0
                        ? Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (!controller.liveProProbed)
                                const Padding(
                                  padding: EdgeInsets.symmetric(vertical: 30),
                                  child: LoadingView(label: 'Đang tải bảng quà…'),
                                )
                              else if (!controller.giftLeaderboardAvailable)
                                _BoardUnavailable(onRetry: () => controller.refreshLivePro())
                              else if (controller.giftBoardBusy && board.isEmpty)
                                const Padding(
                                  padding: EdgeInsets.symmetric(vertical: 30),
                                  child: LoadingView(label: 'Đang tải bảng quà…'),
                                )
                              else if (board.isEmpty)
                                const EmptyState(
                                  compact: true,
                                  icon: Icons.card_giftcard_rounded,
                                  title: 'Chưa có ai tặng quà',
                                  message: 'Người tặng quà đầu tiên trong phòng sẽ xuất hiện trên bảng này.',
                                )
                              else ...[
                                _Podium(board: board.take(3).toList()),
                                const SizedBox(height: 14),
                                const Align(
                                  alignment: Alignment.centerLeft,
                                  child: Text(
                                    'TOÀN BỘ NGƯỜI TẶNG',
                                    style: TextStyle(
                                      fontFamily: 'BeVietnamPro',
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: 1.2,
                                      color: DnkColors.textTertiary,
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 6),
                                for (final supporter in board) _SupporterRow(entry: supporter),
                              ],
                            ],
                          )
                        : Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (_djFansLoading && djFansAsSupporters.isEmpty)
                                const Padding(
                                  padding: EdgeInsets.symmetric(vertical: 30),
                                  child: LoadingView(label: 'Đang tải Top Fan của DJ…'),
                                )
                              else if (djFansAsSupporters.isEmpty)
                                EmptyState(
                                  compact: true,
                                  icon: Icons.favorite_outline_rounded,
                                  title: 'Chưa có Top Fan',
                                  message: 'Những người ủng hộ DJ ${controller.djName} nhiều nhất sẽ xuất hiện tại đây.',
                                )
                              else ...[
                                _Podium(board: djFansAsSupporters.take(3).toList()),
                                const SizedBox(height: 14),
                                Align(
                                  alignment: Alignment.centerLeft,
                                  child: Text(
                                    'TOP FAN CỦA ${controller.djName.toUpperCase()}',
                                    style: const TextStyle(
                                      fontFamily: 'BeVietnamPro',
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: 1.2,
                                      color: DnkColors.textTertiary,
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 6),
                                for (final supporter in djFansAsSupporters)
                                  _SupporterRow(entry: supporter),
                              ],
                            ],
                          ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _SheetTabChip extends StatelessWidget {
  const _SheetTabChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(vertical: 8),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          gradient: selected ? DnkColors.goldGradient : null,
          color: selected ? null : DnkColors.surface2,
          borderRadius: BorderRadius.circular(DnkRadius.pill),
          border: Border.all(
            color: selected ? Colors.transparent : DnkColors.borderSoft,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontFamily: 'BeVietnamPro',
            fontSize: 12,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            color: selected ? DnkColors.textOnGold : DnkColors.textSecondary,
          ),
        ),
      ),
    );
  }
}

class _BoardUnavailable extends StatelessWidget {
  const _BoardUnavailable({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 26),
      child: Column(
        children: [
          const Icon(Icons.card_giftcard_rounded, size: 32, color: DnkColors.textTertiary),
          const SizedBox(height: 10),
          const Text(
            'Bảng quà tặng chưa khả dụng',
            style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: DnkColors.textPrimary),
          ),
          const SizedBox(height: 6),
          const Text(
            'Máy chủ chưa cung cấp bảng xếp hạng quà tặng cho phòng này. Bảng sẽ tự xuất hiện khi tính năng được bật.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12.5, height: 1.5, color: DnkColors.textSecondary),
          ),
          const SizedBox(height: 10),
          TextButton(onPressed: onRetry, child: const Text('Kiểm tra lại')),
        ],
      ),
    );
  }
}

class _Podium extends StatelessWidget {
  const _Podium({required this.board});

  final List<GiftSupporter> board;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 172,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          if (board.length > 1) Expanded(child: _PodiumCard(entry: board[1], height: 116)),
          const SizedBox(width: 8),
          Expanded(child: _PodiumCard(entry: board[0], height: 148, gold: true)),
          const SizedBox(width: 8),
          if (board.length > 2) Expanded(child: _PodiumCard(entry: board[2], height: 100)),
        ],
      ),
    );
  }
}

class _PodiumCard extends StatelessWidget {
  const _PodiumCard({required this.entry, required this.height, this.gold = false});

  final GiftSupporter entry;
  final double height;
  final bool gold;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: height,
      padding: const EdgeInsets.fromLTRB(8, 10, 8, 10),
      decoration: BoxDecoration(
        gradient: gold ? DnkColors.goldSheen : null,
        color: gold ? null : DnkColors.surface2,
        borderRadius: BorderRadius.circular(DnkRadius.md),
        border: Border.all(color: gold ? Colors.transparent : DnkColors.borderSoft),
        boxShadow: gold ? [BoxShadow(color: DnkColors.gold.withValues(alpha: 0.28), blurRadius: 16, offset: const Offset(0, 6))] : null,
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            _medal(entry.rank),
            style: TextStyle(fontSize: gold ? 22 : 18, fontWeight: FontWeight.w800, color: gold ? DnkColors.textOnGold : DnkColors.gold),
          ),
          const SizedBox(height: 6),
          DnkAvatar(imageUrl: entry.user.avatarUrl, initials: entry.user.initials, size: gold ? 42 : 34),
          const SizedBox(height: 6),
          Text(
            entry.user.displayName,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              color: gold ? DnkColors.textOnGold : DnkColors.textPrimary,
            ),
          ),
          const SizedBox(height: 2),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.diamond_rounded, size: 10, color: gold ? DnkColors.textOnGold : DnkColors.gold),
              const SizedBox(width: 3),
              Text(
                formatCount(entry.diamonds),
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  color: gold ? DnkColors.textOnGold : DnkColors.goldBright,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  static String _medal(int rank) {
    if (rank == 1) return '🥇';
    if (rank == 2) return '🥈';
    if (rank == 3) return '🥉';
    return '#$rank';
  }
}

class _SupporterRow extends StatelessWidget {
  const _SupporterRow({required this.entry});

  final GiftSupporter entry;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: DnkColors.surface2.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(DnkRadius.sm),
        border: Border.all(color: DnkColors.borderSoft),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 26,
            child: Text(
              '${entry.rank}',
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: DnkColors.gold),
            ),
          ),
          DnkAvatar(imageUrl: entry.user.avatarUrl, initials: entry.user.initials, size: 30),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  entry.user.displayName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: DnkColors.textPrimary),
                ),
                Text(
                  '${entry.count} món quà',
                  style: const TextStyle(fontSize: 10.5, color: DnkColors.textTertiary),
                ),
              ],
            ),
          ),
          Row(
            children: [
              const Icon(Icons.diamond_rounded, size: 12, color: DnkColors.gold),
              const SizedBox(width: 3),
              Text(
                formatCount(entry.diamonds),
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: DnkColors.goldBright),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
