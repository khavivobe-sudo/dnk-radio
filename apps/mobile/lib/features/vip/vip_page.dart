import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/api/api_exception.dart';
import '../../core/app_services.dart';
import '../../core/router/routes.dart';
import '../../core/state/auth_state.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/common.dart';
import 'vip_api.dart';
import 'vip_badge.dart';
import 'vip_models.dart';

String _fmt(int value) {
  final s = value.abs().toString();
  final out = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) out.write('.');
    out.write(s[i]);
  }
  return '${value < 0 ? '-' : ''}$out';
}

/// VIP membership: personal progress, all tiers, live leaderboard and history.
class VipPage extends StatefulWidget {
  const VipPage({super.key});

  @override
  State<VipPage> createState() => _VipPageState();
}

class _VipPageState extends State<VipPage> with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(length: 2, vsync: this);
  VipSnapshot? _snapshot;
  String? _error;
  bool _loading = true;

  String _period = 'all';
  List<VipLeaderboardEntry> _leaders = const [];
  bool _leadersLoading = false;
  final List<StreamSubscription<Map<String, dynamic>>> _subs = [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _bindVipSocket();
      unawaited(_load());
    });
  }

  void _bindVipSocket() {
    final sock = context.sock;
    _subs.add(sock.onMap('vip:update').listen(_onVipUpdate));
    _subs.add(sock.onMap('vip:upgraded').listen(_onVipUpgraded));
  }

  void _onVipUpdate(Map<String, dynamic> payload) {
    if (!mounted) return;
    final myId = context.read<AuthState>().user?.id ?? '';
    final userId = '${payload['userId'] ?? ''}'.trim();
    if (userId.isNotEmpty && myId.isNotEmpty && userId != myId) return;

    final rawProfile = payload['profile'];
    if (rawProfile is Map && _snapshot != null) {
      final map = rawProfile.map((k, v) => MapEntry('$k', v));
      final nextProfile = VipProfile.fromJson(map);
      setState(() {
        _snapshot = VipSnapshot(
          profile: nextProfile,
          tiers: _snapshot!.tiers,
          history: _snapshot!.history,
        );
      });
    }
    if (payload['upgraded'] == true || _snapshot == null) {
      unawaited(_load());
    } else {
      unawaited(_loadLeaders());
    }
  }

  void _onVipUpgraded(Map<String, dynamic> payload) {
    if (!mounted) return;
    final myId = context.read<AuthState>().user?.id ?? '';
    final userId = '${payload['userId'] ?? ''}'.trim();
    if (myId.isNotEmpty && userId == myId) {
      unawaited(_load());
    } else {
      unawaited(_loadLeaders());
    }
  }

  @override
  void dispose() {
    for (final sub in _subs) {
      unawaited(sub.cancel());
    }
    _subs.clear();
    _tabs.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = _snapshot == null;
      _error = null;
    });
    try {
      final snap = await context.api.vipSnapshot();
      if (!mounted) return;
      setState(() {
        _snapshot = snap;
        _loading = false;
      });
      await _loadLeaders();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e is ApiException ? e.friendly : 'Không tải được dữ liệu VIP.';
      });
    }
  }

  Future<void> _loadLeaders() async {
    setState(() => _leadersLoading = true);
    try {
      final list = await context.api.vipLeaderboard(period: _period);
      if (!mounted) return;
      setState(() {
        _leaders = list;
        _leadersLoading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _leadersLoading = false);
    }
  }

  void _openTopup() {
    AppNav.push(Routes.topup);
  }

  @override
  Widget build(BuildContext context) {
    final snap = _snapshot;
    return Scaffold(
      backgroundColor: DnkColors.ink,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        title: Row(
          children: [
            const Icon(Icons.workspace_premium_rounded, size: 20, color: DnkColors.goldBright),
            const SizedBox(width: 8),
            const Text(
              'DNK VIP',
              style: TextStyle(
                fontFamily: 'BeVietnamPro',
                fontSize: 16,
                fontWeight: FontWeight.w800,
                color: DnkColors.textPrimary,
                letterSpacing: 0.4,
              ),
            ),
            if (snap != null) ...[
              const SizedBox(width: 8),
              VipBadge(level: snap.profile.tier.level, showMember: true),
            ],
          ],
        ),
        actions: [
          IconButton(
            onPressed: _openTopup,
            tooltip: 'Nạp kim cương',
            icon: const Icon(Icons.add_circle_outline_rounded, color: DnkColors.goldBright),
          ),
        ],
        bottom: TabBar(
          controller: _tabs,
          indicatorColor: DnkColors.gold,
          labelColor: DnkColors.goldBright,
          unselectedLabelColor: DnkColors.textTertiary,
          labelStyle: const TextStyle(fontFamily: 'BeVietnamPro', fontWeight: FontWeight.w700, fontSize: 13),
          tabs: const [
            Tab(text: 'Cấp bậc'),
            Tab(text: 'Xếp hạng'),
          ],
        ),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator(color: DnkColors.gold))
          : _error != null && snap == null
              ? _errorView()
              : TabBarView(
                  controller: _tabs,
                  children: [
                    _tiersTab(snap ?? const VipSnapshot(profile: VipProfile(), tiers: VipTier.fallback, history: [])),
                    _rankingTab(),
                  ],
                ),
    );
  }

  Widget _errorView() => Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.cloud_off_rounded, color: DnkColors.textTertiary, size: 42),
              const SizedBox(height: 12),
              Text(
                _error ?? 'Lỗi kết nối',
                textAlign: TextAlign.center,
                style: const TextStyle(fontFamily: 'BeVietnamPro', color: DnkColors.textSecondary),
              ),
              const SizedBox(height: 16),
              SecondaryButton(label: 'Thử lại', onPressed: _load),
            ],
          ),
        ),
      );

  Widget _tiersTab(VipSnapshot snap) {
    final profile = snap.profile;
    final tiers = snap.tiers.isEmpty ? VipTier.fallback : snap.tiers;
    return RefreshIndicator(
      color: DnkColors.gold,
      backgroundColor: DnkColors.surface2,
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
        children: [
          _heroCard(profile),
          const SizedBox(height: 18),
          const SectionHeader(title: 'Con đường VIP', subtitle: 'Chi tiêu kim cương để thăng hạng'),
          const SizedBox(height: 10),
          ...tiers.map((tier) => _tierRow(tier, profile.tier.level)),
          if (snap.history.isNotEmpty) ...[
            const SizedBox(height: 18),
            const SectionHeader(title: 'Lịch sử thăng hạng'),
            const SizedBox(height: 8),
            ...snap.history.take(5).map(_historyRow),
          ],
          const SizedBox(height: 18),
          _rulesCard(),
        ],
      ),
    );
  }

  Widget _heroCard(VipProfile profile) {
    final tier = profile.tier;
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            tier.color.withValues(alpha: 0.30),
            DnkColors.surface2,
            DnkColors.ink2,
          ],
        ),
        border: Border.all(color: tier.color.withValues(alpha: 0.45)),
        boxShadow: [
          BoxShadow(color: tier.color.withValues(alpha: 0.12), blurRadius: 26, spreadRadius: 1),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 58,
                height: 58,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(colors: [tier.color.withValues(alpha: 0.55), tier.color.withValues(alpha: 0.08)]),
                  border: Border.all(color: tier.color, width: 1.6),
                ),
                child: Icon(
                  tier.level >= 5 ? Icons.diamond_rounded : Icons.workspace_premium_rounded,
                  color: tier.color,
                  size: 28,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Hạng ${tier.name.toUpperCase()}',
                      style: TextStyle(
                        fontFamily: 'BeVietnamPro',
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.4,
                        color: tier.color,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${_fmt(profile.points)} điểm VIP',
                      style: const TextStyle(
                        fontFamily: 'BeVietnamPro',
                        fontSize: 22,
                        fontWeight: FontWeight.w900,
                        color: DnkColors.textPrimary,
                      ),
                    ),
                    Text(
                      'Đã chi ${_fmt(profile.lifetimeSpent)} kim cương',
                      style: const TextStyle(fontFamily: 'BeVietnamPro', fontSize: 11.5, color: DnkColors.textTertiary),
                    ),
                  ],
                ),
              ),
              VipBadge(level: tier.level, showMember: true),
            ],
          ),
          const SizedBox(height: 16),
          GoldProgressBar(value: profile.progressPct / 100),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: Text(
                  profile.nextTier == null
                      ? 'Bạn đã chạm đỉnh Huyền Thoại.'
                      : 'Còn ${_fmt(profile.pointsToNext)} điểm để lên ${profile.nextTier!.name}',
                  style: const TextStyle(fontFamily: 'BeVietnamPro', fontSize: 11.5, color: DnkColors.textSecondary),
                ),
              ),
              Text(
                '${profile.progressPct.toStringAsFixed(0)}%',
                style: const TextStyle(
                  fontFamily: 'BeVietnamPro',
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  color: DnkColors.goldBright,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _perkChip(Icons.local_offer_rounded, 'Giảm ${profile.discountPct}% giá quà'),
              _perkChip(Icons.bolt_rounded, 'Huy hiệu trong phòng'),
              if (tier.level >= 4) _perkChip(Icons.meeting_room_rounded, 'Phòng VIP'),
              if (tier.level >= 5) _perkChip(Icons.auto_awesome_rounded, 'Hiệu ứng đặc biệt'),
            ],
          ),
          const SizedBox(height: 14),
          PrimaryButton(
            label: 'Nạp thêm kim cương',
            onPressed: _openTopup,
          ),
        ],
      ),
    );
  }

  Widget _perkChip(IconData icon, String label) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
        decoration: BoxDecoration(
          color: DnkColors.surface3.withValues(alpha: 0.75),
          borderRadius: BorderRadius.circular(9),
          border: Border.all(color: DnkColors.borderSoft),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 12, color: DnkColors.goldBright),
            const SizedBox(width: 5),
            Text(
              label,
              style: const TextStyle(fontFamily: 'BeVietnamPro', fontSize: 10.5, color: DnkColors.textSecondary),
            ),
          ],
        ),
      );

  Widget _tierRow(VipTier tier, int currentLevel) {
    final isCurrent = tier.level == currentLevel;
    final isPast = tier.level < currentLevel;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
      decoration: BoxDecoration(
        color: isCurrent ? tier.color.withValues(alpha: 0.10) : DnkColors.surface.withValues(alpha: 0.65),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isCurrent ? tier.color.withValues(alpha: 0.55) : DnkColors.borderSoft,
          width: isCurrent ? 1.2 : 0.8,
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: tier.color.withValues(alpha: isCurrent || isPast ? 0.18 : 0.06),
              border: Border.all(color: tier.color.withValues(alpha: isCurrent ? 0.9 : 0.35)),
            ),
            child: Center(
              child: Text(
                '${tier.level}',
                style: TextStyle(
                  fontFamily: 'BeVietnamPro',
                  fontWeight: FontWeight.w900,
                  fontSize: 13,
                  color: isCurrent ? tier.color : DnkColors.textTertiary,
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      tier.name,
                      style: TextStyle(
                        fontFamily: 'BeVietnamPro',
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                        color: isCurrent ? DnkColors.textPrimary : DnkColors.textSecondary,
                      ),
                    ),
                    if (isCurrent) ...[
                      const SizedBox(width: 7),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                        decoration: BoxDecoration(
                          color: tier.color.withValues(alpha: 0.18),
                          borderRadius: BorderRadius.circular(5),
                        ),
                        child: Text(
                          'HIỆN TẠI',
                          style: TextStyle(
                            fontFamily: 'BeVietnamPro',
                            fontSize: 7.5,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 0.6,
                            color: tier.color,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  '${_fmt(tier.minPoints)} điểm · ${tier.perk}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontFamily: 'BeVietnamPro', fontSize: 10, color: DnkColors.textTertiary),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(
            '-${tier.discountPct}%',
            style: TextStyle(
              fontFamily: 'BeVietnamPro',
              fontSize: 12.5,
              fontWeight: FontWeight.w900,
              color: tier.discountPct > 0 ? DnkColors.goldBright : DnkColors.textTertiary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _historyRow(VipHistoryEntry entry) {
    final tier = VipStyles.of(entry.tierAfter);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8, left: 4),
      child: Row(
        children: [
          Icon(Icons.arrow_upward_rounded, size: 14, color: tier.color),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Lên ${tier.name} · +${_fmt(entry.pointsAfter - entry.pointsBefore)} điểm',
              style: const TextStyle(fontFamily: 'BeVietnamPro', fontSize: 11.5, color: DnkColors.textSecondary),
            ),
          ),
          Text(
            _relative(entry.createdAt),
            style: const TextStyle(fontFamily: 'BeVietnamPro', fontSize: 10, color: DnkColors.textTertiary),
          ),
        ],
      ),
    );
  }

  String _relative(DateTime? at) {
    if (at == null) return '';
    final diff = DateTime.now().difference(at);
    if (diff.inMinutes < 1) return 'vừa xong';
    if (diff.inHours < 1) return '${diff.inMinutes} phút trước';
    if (diff.inDays < 1) return '${diff.inHours} giờ trước';
    return '${diff.inDays} ngày trước';
  }

  Widget _rulesCard() => Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: DnkColors.surface.withValues(alpha: 0.55),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: DnkColors.borderSoft),
        ),
        child: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.info_outline_rounded, size: 15, color: DnkColors.textTertiary),
                SizedBox(width: 6),
                Text(
                  'Cách tính điểm VIP',
                  style: TextStyle(
                    fontFamily: 'BeVietnamPro',
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: DnkColors.textSecondary,
                  ),
                ),
              ],
            ),
            SizedBox(height: 6),
            Text(
              'Mỗi kim cương thực chi cho quà tặng = 1 điểm VIP. Điểm được cộng ngay trong giao dịch, không mất khi đổi hạng. '
              'Ưu đãi giảm giá áp dụng tự động ở lần gửi quà kế tiếp.',
              style: TextStyle(fontFamily: 'BeVietnamPro', fontSize: 10.5, height: 1.5, color: DnkColors.textTertiary),
            ),
          ],
        ),
      );

  Widget _rankingTab() {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
          child: Row(
            children: [
              _periodChip('all', 'Mọi lúc'),
              const SizedBox(width: 8),
              _periodChip('month', '30 ngày'),
              const SizedBox(width: 8),
              _periodChip('week', '7 ngày'),
              const Spacer(),
              if (_leadersLoading)
                const SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(strokeWidth: 1.6, color: DnkColors.gold),
                ),
            ],
          ),
        ),
        Expanded(
          child: RefreshIndicator(
            color: DnkColors.gold,
            backgroundColor: DnkColors.surface2,
            onRefresh: () async {
              await _load();
            },
            child: _leaders.isEmpty
                ? ListView(
                    padding: const EdgeInsets.only(top: 90),
                    children: const [
                      Icon(Icons.emoji_events_outlined, color: DnkColors.textTertiary, size: 40),
                      SizedBox(height: 10),
                      Center(
                        child: Text(
                          'Chưa có ai trên bảng xếp hạng',
                          style: TextStyle(fontFamily: 'BeVietnamPro', color: DnkColors.textTertiary, fontSize: 12),
                        ),
                      ),
                    ],
                  )
                : ListView.builder(
                    padding: const EdgeInsets.fromLTRB(16, 6, 16, 28),
                    itemCount: _leaders.length,
                    itemBuilder: (context, index) => _leaderRow(_leaders[index]),
                  ),
          ),
        ),
      ],
    );
  }

  Widget _periodChip(String value, String label) {
    final selected = _period == value;
    return GestureDetector(
      onTap: () {
        if (_period == value) return;
        setState(() => _period = value);
        _loadLeaders();
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
        decoration: BoxDecoration(
          color: selected ? DnkColors.gold.withValues(alpha: 0.18) : DnkColors.surface2,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: selected ? DnkColors.gold.withValues(alpha: 0.6) : DnkColors.borderSoft),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontFamily: 'BeVietnamPro',
            fontSize: 10.5,
            fontWeight: FontWeight.w700,
            color: selected ? DnkColors.goldBright : DnkColors.textTertiary,
          ),
        ),
      ),
    );
  }

  Widget _leaderRow(VipLeaderboardEntry entry) {
    final user = entry.user;
    final medalColor = switch (entry.rank) {
      1 => const Color(0xFFFFD76A),
      2 => const Color(0xFFC9D4E0),
      3 => const Color(0xFFD3925A),
      _ => DnkColors.textTertiary,
    };
    return GestureDetector(
      onTap: () => AppNav.push(Routes.userProfile, args: user.id),
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        decoration: BoxDecoration(
          color: entry.rank <= 3 ? medalColor.withValues(alpha: 0.06) : DnkColors.surface.withValues(alpha: 0.6),
          borderRadius: BorderRadius.circular(13),
          border: Border.all(color: entry.rank <= 3 ? medalColor.withValues(alpha: 0.28) : DnkColors.borderSoft),
        ),
        child: Row(
          children: [
            SizedBox(
              width: 26,
              child: entry.rank <= 3
                  ? Icon(Icons.workspace_premium_rounded, size: 19, color: medalColor)
                  : Text(
                      '${entry.rank}',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontFamily: 'BeVietnamPro',
                        fontWeight: FontWeight.w800,
                        fontSize: 12,
                        color: DnkColors.textTertiary,
                      ),
                    ),
            ),
            const SizedBox(width: 6),
            VipAvatarRing(
              level: user.vipTier,
              child: DnkAvatar(
                imageUrl: _abs(user.avatarUrl),
                initials: user.initials,
                size: 34,
              ),
            ),
            const SizedBox(width: 10),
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
                          style: const TextStyle(
                            fontFamily: 'BeVietnamPro',
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: DnkColors.textPrimary,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      VipBadge(level: user.vipTier, compact: true),
                    ],
                  ),
                  Text(
                    '@${user.username}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontFamily: 'BeVietnamPro', fontSize: 10, color: DnkColors.textTertiary),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  _fmt(entry.points),
                  style: const TextStyle(
                    fontFamily: 'BeVietnamPro',
                    fontSize: 12.5,
                    fontWeight: FontWeight.w900,
                    color: DnkColors.goldBright,
                  ),
                ),
                const Text(
                  'điểm',
                  style: TextStyle(fontFamily: 'BeVietnamPro', fontSize: 8.5, color: DnkColors.textTertiary),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  String? _abs(String? url) {
    if (url == null || url.isEmpty) return null;
    if (url.startsWith('http')) return url;
    return context.api.absoluteUrl(url);
  }
}
