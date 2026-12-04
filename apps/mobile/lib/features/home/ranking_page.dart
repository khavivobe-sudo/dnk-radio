import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/api/api_client.dart' show RankingUserEntry;
import '../../core/api/api_exception.dart';
import '../../core/app_services.dart';
import '../../core/models/models.dart';
import '../../core/router/routes.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/brand.dart';
import '../../core/state/live_presence_state.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/premium_motion.dart';
import '../common/dnk_ui.dart';
import '../common/motion.dart';

/// Spoon/Hakuna 3-tab rankings:
///  * **DJ nổi bật** (`GET /api/v1/rankings/djs?period=day|week|month`)
///  * **Fan cứng** (`GET /api/v1/rankings/fans?period=day|week|month`)
///  * **Phòng hot** (`GET /api/v1/rooms/leaderboard?period=live|daily|weekly`)
class RankingPage extends StatefulWidget {
  const RankingPage({super.key});

  @override
  State<RankingPage> createState() => _RankingPageState();
}

class _RankingPageState extends State<RankingPage> {
  static const List<String> _tabLabels = ['DJ nổi bật', 'Fan cứng', 'Phòng hot'];
  static const List<({String code, String label})> _userPeriods = [
    (code: 'day', label: 'Ngày'),
    (code: 'week', label: 'Tuần'),
    (code: 'month', label: 'Tháng'),
  ];
  static const List<({String code, String label})> _roomPeriods = [
    (code: 'live', label: 'Đang live'),
    (code: 'daily', label: 'Ngày'),
    (code: 'weekly', label: 'Tuần'),
  ];

  int _tab = 0; // 0 = DJ nổi bật, 1 = Fan cứng, 2 = Phòng hot
  String _userPeriod = 'week';
  String _roomPeriod = 'live';

  bool _loading = true;
  Object? _error;
  List<RankingUserEntry> _userItems = const [];
  List<LeaderboardEntry> _roomItems = const [];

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
      if (_tab == 0) {
        final items = await context.api.djRankings(period: _userPeriod, limit: 30);
        if (!mounted) return;
        setState(() {
          _userItems = items;
          _loading = false;
        });
      } else if (_tab == 1) {
        final items = await context.api.fanRankings(period: _userPeriod, limit: 30);
        if (!mounted) return;
        setState(() {
          _userItems = items;
          _loading = false;
        });
      } else {
        final items = await context.api.leaderboard(period: _roomPeriod, limit: 30);
        if (!mounted) return;
        setState(() {
          _roomItems = items;
          _loading = false;
        });
      }
    } on ApiException catch (e) {
      if (!mounted) return;
      if (e.statusCode == 404 || e.code == 'NOT_FOUND') {
        setState(() {
          _userItems = const [];
          _roomItems = const [];
          _error = null;
          _loading = false;
        });
        return;
      }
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

  void _selectTab(int index) {
    if (index == _tab) return;
    Haptics.tap();
    setState(() {
      _tab = index;
      _userItems = const [];
      _roomItems = const [];
    });
    _load();
  }

  void _selectPeriod(String code) {
    if (_tab == 2) {
      if (_roomPeriod == code) return;
      Haptics.tap();
      setState(() {
        _roomPeriod = code;
        _roomItems = const [];
      });
    } else {
      if (_userPeriod == code) return;
      Haptics.tap();
      setState(() {
        _userPeriod = code;
        _userItems = const [];
      });
    }
    _load();
  }

  void _openRoom(LeaderboardEntry entry) {
    if (!entry.room.isLive || LivePresence.instance.isRoomEnded(entry.room.id)) {
      showSnack(context, 'Phòng Live này đã kết thúc.', isError: true);
      return;
    }
    unawaited(AppNav.openLiveRoom(entry.room.id, room: entry.room));
  }

  void _openUser(RankingUserEntry entry) {
    Haptics.tap();
    AppNav.push(Routes.userProfile, args: entry.user.id);
  }

  String get _subtitle => switch (_tab) {
    0 => 'Xếp hạng DJ theo tổng Kim Cương quà tặng nhận được',
    1 => 'Xếp hạng Fan cứng theo tổng Kim Cương ủng hộ DJ',
    _ => _roomPeriod == 'live'
        ? 'Xếp hạng theo điểm tương tác khi đang phát sóng'
        : 'Xếp hạng phòng Live theo điểm tương tác đã tích luỹ',
  };

  @override
  Widget build(BuildContext context) {
    final periods = _tab == 2 ? _roomPeriods : _userPeriods;
    final activePeriod = _tab == 2 ? _roomPeriod : _userPeriod;
    final isEmpty = _tab == 2 ? _roomItems.isEmpty : _userItems.isEmpty;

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
                  labels: _tabLabels,
                  index: _tab,
                  onChanged: _selectTab,
                ),
                const SizedBox(height: 12),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: DnkSpacing.lg),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      for (final p in periods)
                        FilterPill(
                          label: p.label,
                          selected: activePeriod == p.code,
                          onTap: () => _selectPeriod(p.code),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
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
                      Expanded(
                        child: Text(
                          _subtitle,
                          style: const TextStyle(
                            fontSize: 10.5,
                            color: DnkColors.textTertiary,
                          ),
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
                else if (isEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 40),
                    child: EmptyState(
                      icon: Icons.emoji_events_outlined,
                      title: 'Bảng xếp hạng đang trống',
                      message: _tab == 2
                          ? 'Khi các phòng Live bắt đầu nhận lượt thích và quà tặng, '
                              'những phòng dẫn đầu sẽ xuất hiện tại đây.'
                          : 'Chưa có dữ liệu xếp hạng cho giai đoạn này. Hãy ủng hộ DJ yêu thích của bạn nhé!',
                      actionLabel: 'Làm mới',
                      onAction: _load,
                    ),
                  )
                else if (_tab == 2)
                  ..._roomItems.asMap().entries.map(
                    // index % 6 keeps the cascade short so the list never appears
                    // to "chase" itself when you scroll fast.
                    (e) => DnkRise(
                      delay: Duration(milliseconds: 42 * (e.key % 6)),
                      offset: 16,
                      scaleFrom: 0.985,
                      child: _RankRow(
                        entry: e.value,
                        onTap: () => _openRoom(e.value),
                      ),
                    ),
                  )
                else
                  ..._userItems.asMap().entries.map(
                    (e) => DnkRise(
                      delay: Duration(milliseconds: 42 * (e.key % 6)),
                      offset: 16,
                      scaleFrom: 0.985,
                      child: _UserRankRow(
                        entry: e.value,
                        isDjTab: _tab == 0,
                        onTap: () => _openUser(e.value),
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

class _UserRankRow extends StatelessWidget {
  const _UserRankRow({
    required this.entry,
    required this.isDjTab,
    required this.onTap,
  });

  final RankingUserEntry entry;
  final bool isDjTab;
  final VoidCallback onTap;

  static const List<Color> _gold = [Color(0xFFFFE7B0), DnkColors.gold];
  static const List<Color> _silver = [Color(0xFFE7ECF3), Color(0xFF9FB0C4)];
  static const List<Color> _bronze = [Color(0xFFE7B48A), Color(0xFFA96B3C)];

  @override
  Widget build(BuildContext context) {
    final rank = entry.rank;
    final hasMedal = rank >= 1 && rank <= 3;
    final gradient = rank == 1 ? _gold : (rank == 2 ? _silver : _bronze);
    final user = entry.user;
    final liveRoomId = user.liveRoomId;
    final isLive = isDjTab &&
        liveRoomId != null &&
        liveRoomId.isNotEmpty &&
        LivePresence.instance.isUserLive(user.id, hintRoomId: liveRoomId);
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
                                    color: DnkColors.gold.withValues(alpha: 0.35),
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
            DnkAvatar(
              imageUrl: user.avatarUrl,
              initials: user.initials,
              size: 48,
              ring: rank == 1 || isLive,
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
                          user.displayName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: 'BeVietnamPro',
                            fontSize: 14,
                            fontWeight: rank == 1 ? FontWeight.w700 : FontWeight.w600,
                            color: DnkColors.textPrimary,
                          ),
                        ),
                      ),
                      if (isLive) ...[
                        const SizedBox(width: 6),
                        GestureDetector(
                          onTap: () => unawaited(AppNav.openLiveRoom(liveRoomId)),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                            decoration: BoxDecoration(
                              color: DnkColors.live,
                              borderRadius: BorderRadius.circular(DnkRadius.pill),
                            ),
                            child: const Text(
                              'LIVE',
                              style: TextStyle(
                                fontSize: 8.5,
                                fontWeight: FontWeight.w800,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(
                    '@${user.username} · ${entry.giftCount} quà tặng',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontFamily: 'BeVietnamPro',
                      fontSize: 11,
                      color: DnkColors.textTertiary,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.diamond_rounded, size: 13, color: DnkColors.gold),
                    const SizedBox(width: 3),
                    Text(
                      formatThousands(entry.diamonds),
                      style: TextStyle(
                        fontFamily: 'BeVietnamPro',
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                        color: rank == 1 ? DnkColors.goldBright : DnkColors.textPrimary,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 1),
                Text(
                  isDjTab ? 'nhận được' : 'đã tặng',
                  style: const TextStyle(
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
