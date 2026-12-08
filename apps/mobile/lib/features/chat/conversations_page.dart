import 'package:cached_network_image/cached_network_image.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/app_services.dart';
import '../../core/router/routes.dart';
import '../../core/services/realtime_notification_service.dart';
import '../../core/state/auth_state.dart';
import '../../core/state/live_presence_state.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/day_phase.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/premium_list.dart';
import '../../core/widgets/skeletons.dart';
import '../common/dnk_ui.dart';
import '../common/motion.dart';
import '../search/search_page.dart';
import 'dm_api.dart';
import 'dm_chat_page.dart';
import 'dm_group_page.dart';
import 'dm_inbox_state.dart';
import 'dm_models.dart';

/// Filter applied to the inbox list.
enum DmInboxFilter { all, unread, groups }

/// Instagram-class DM inbox: a calm premium list of conversations with
/// arch-window avatars, draw-in gold hairlines, a breathing unread pill and a
/// soft gold flash whenever a message lands, updated live over `dm:new`.
///
/// v2 adds three filter chips (Tất cả / Chưa đọc / Nhóm), group rows with a
/// stacked avatar + member count, and a "Tạo nhóm" action.
class ConversationsPage extends StatefulWidget {
  const ConversationsPage({super.key});

  @override
  State<ConversationsPage> createState() => _ConversationsPageState();
}

class _ConversationsPageState extends State<ConversationsPage> {
  DmInboxState? _inbox;
  int _arrivalTick = 0;
  int _unreadSeen = 0;
  DmInboxFilter _filter = DmInboxFilter.all;
  final TextEditingController _searchCtrl = TextEditingController();
  String _query = '';
  final Set<String> _pinnedIds = <String>{};
  final Set<String> _watchedPeerIds = <String>{};

  @override
  void initState() {
    super.initState();
    final myId = context.read<AuthState>().user?.id;
    _inbox = DmInboxState.ensure(
      api: context.api,
      socket: context.sock,
      myId: myId,
    );
    _inbox!.addListener(_onChanged);
    LivePresence.instance.addListener(_onPresenceChanged);
    _unreadSeen = _inbox!.unreadTotal;
    _syncWatchedPeers(_inbox!.conversations);
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _inbox?.refresh(silent: true),
    );
  }

  void _onPresenceChanged() {
    if (mounted) setState(() {});
  }

  void _syncWatchedPeers(List<DmConversation> conversations) {
    final desired = <String>{};
    for (final c in conversations) {
      if (c.isGroup) continue;
      final id = c.otherUser?.id ?? '';
      if (id.isNotEmpty) desired.add(id);
      if (desired.length >= 60) break;
    }
    final toWatch = desired.difference(_watchedPeerIds);
    final toUnwatch = _watchedPeerIds.difference(desired);
    if (toWatch.isNotEmpty) {
      LivePresence.instance.watchUsers(toWatch);
      _watchedPeerIds.addAll(toWatch);
    }
    if (toUnwatch.isNotEmpty) {
      LivePresence.instance.unwatchUsers(toUnwatch);
      _watchedPeerIds.removeAll(toUnwatch);
    }
  }

  void _onChanged() {
    if (!mounted) return;
    final unread = _inbox?.unreadTotal ?? 0;
    // A soft gold arrival flash when the unread total grows (never on read).
    if (unread > _unreadSeen) {
      _arrivalTick++;
      Haptics.impact();
    }
    _unreadSeen = unread;
    _syncWatchedPeers(_inbox?.conversations ?? const <DmConversation>[]);
    setState(() {});
  }

  @override
  void dispose() {
    _inbox?.removeListener(_onChanged);
    LivePresence.instance.removeListener(_onPresenceChanged);
    if (_watchedPeerIds.isNotEmpty) {
      LivePresence.instance.unwatchUsers(_watchedPeerIds);
      _watchedPeerIds.clear();
    }
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _openGroupManagement(DmConversation conversation) async {
    Haptics.tap();
    await Navigator.of(context).push<DmConversation?>(
      MaterialPageRoute<DmConversation?>(
        builder: (_) => DmGroupPage(conversation: conversation),
      ),
    );
    if (!mounted) return;
    await _inbox?.refresh(silent: true);
  }

  Future<void> _onLongPressConversation(DmConversation c) async {
    if (!c.isGroup) {
      _togglePinConversation(c);
      return;
    }
    Haptics.impact();
    final pinned = _pinnedIds.contains(c.id);
    await DnkBottomSheet.show<void>(
      context,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              c.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontFamily: 'BeVietnamPro',
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: DnkColors.textPrimary,
              ),
            ),
            const SizedBox(height: 12),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(
                Icons.groups_rounded,
                color: DnkColors.goldBright,
              ),
              title: const Text('Quản lý nhóm'),
              subtitle: const Text(
                'Đổi tên, thêm hoặc xoá thành viên, rời nhóm',
                style: TextStyle(fontSize: 11.5, color: DnkColors.textTertiary),
              ),
              onTap: () {
                Navigator.of(context).pop();
                unawaited(_openGroupManagement(c));
              },
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(
                pinned ? Icons.push_pin_outlined : Icons.push_pin_rounded,
                color: DnkColors.gold,
              ),
              title: Text(pinned ? 'Bỏ ghim cuộc trò chuyện' : 'Ghim lên đầu'),
              onTap: () {
                Navigator.of(context).pop();
                _togglePinConversation(c);
              },
            ),
          ],
        ),
      ),
    );
  }

  void _togglePinConversation(DmConversation c) {
    Haptics.impact();
    setState(() {
      if (!_pinnedIds.remove(c.id)) {
        _pinnedIds.add(c.id);
        showSnack(context, 'Đã ghim cuộc trò chuyện "${c.title}" lên đầu.');
      } else {
        showSnack(context, 'Đã bỏ ghim "${c.title}".');
      }
    });
  }

  /// Apply the active filter chip, search query, and pinned ordering.
  List<DmConversation> _filtered(List<DmConversation> all) {
    Iterable<DmConversation> items = switch (_filter) {
      DmInboxFilter.all => all,
      DmInboxFilter.unread => all.where((c) => c.unreadCount > 0),
      DmInboxFilter.groups => all.where((c) => c.isGroup),
    };
    final needle = _query.trim().toLowerCase();
    if (needle.isNotEmpty) {
      items = items.where(
        (c) =>
            c.title.toLowerCase().contains(needle) ||
            (c.otherUser?.username.toLowerCase().contains(needle) ?? false) ||
            dmPreview(c.lastMessage).toLowerCase().contains(needle),
      );
    }
    final list = items.toList();
    if (_pinnedIds.isNotEmpty) {
      list.sort((a, b) {
        final ap = _pinnedIds.contains(a.id) ? 0 : 1;
        final bp = _pinnedIds.contains(b.id) ? 0 : 1;
        return ap.compareTo(bp);
      });
    }
    return list;
  }

  Future<void> _openConversation(DmConversation conversation) async {
    Haptics.tap();
    _inbox?.markConversationRead(conversation.id);
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            DmChatPage(conversation: conversation, myId: _inbox?.myId),
      ),
    );
    if (!mounted) return;
    await _inbox?.refresh(silent: true);
  }

  Future<void> _markRead(DmConversation conversation) async {
    _inbox?.markConversationRead(conversation.id);
    try {
      await DmApi(context.api).markRead(conversation.id);
    } catch (_) {
      // Read receipts are best-effort; the local pill already cleared.
    }
  }

  void _openExplore() {
    Haptics.tap();
    Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => const SearchPage()));
  }

  /// Create a group, then open the freshly created conversation.
  Future<void> _createGroup() async {
    Haptics.tap();
    final conversation = await Navigator.of(context).push<DmConversation>(
      MaterialPageRoute<DmConversation>(
        builder: (_) => const DmGroupPage(),
      ),
    );
    if (!mounted || conversation == null) return;
    await _inbox?.refresh(silent: true);
    if (!mounted) return;
    await _openConversation(conversation);
  }

  void _setFilter(DmInboxFilter filter) {
    if (_filter == filter) return;
    Haptics.tap();
    setState(() => _filter = filter);
  }

  @override
  Widget build(BuildContext context) {
    final palette = DayPhaseScope.paletteOf(context);
    final inbox = _inbox;
    final all = inbox?.conversations ?? const <DmConversation>[];
    final conversations = _filtered(all);
    final loading = inbox == null || (inbox.loading && all.isEmpty);
    final error = inbox?.error;

    return Scaffold(
      backgroundColor: palette.ink,
      appBar: AppBar(
        title: const Text('Tin nhắn'),
        actions: [
          IconButton(
            onPressed: _createGroup,
            tooltip: 'Tạo nhóm',
            icon: const Icon(
              Icons.group_add_outlined,
              size: 21,
              color: DnkColors.goldBright,
            ),
          ),
          IconButton(
            onPressed: _openExplore,
            tooltip: 'Tìm người để nhắn',
            icon: const Icon(
              Icons.edit_square,
              size: 21,
              color: DnkColors.goldBright,
            ),
          ),
          const SizedBox(width: 6),
        ],
      ),
      body: GoldArrivalFlash(
        trigger: _arrivalTick,
        child: Column(
          children: [
            if (!loading) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                child: Container(
                  height: 40,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  decoration: BoxDecoration(
                    color: DnkColors.surface2,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: DnkColors.borderSoft),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.search_rounded,
                        size: 18,
                        color: DnkColors.textTertiary,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: _searchCtrl,
                          onChanged: (v) => setState(() => _query = v),
                          style: const TextStyle(fontSize: 13),
                          decoration: const InputDecoration(
                            hintText: 'Tìm bạn bè, nhóm hoặc nội dung tin nhắn…',
                            hintStyle: TextStyle(
                              fontSize: 12.5,
                              color: DnkColors.textTertiary,
                            ),
                            isDense: true,
                            border: InputBorder.none,
                            enabledBorder: InputBorder.none,
                            focusedBorder: InputBorder.none,
                          ),
                        ),
                      ),
                      if (_query.isNotEmpty)
                        GestureDetector(
                          onTap: () {
                            _searchCtrl.clear();
                            setState(() => _query = '');
                          },
                          child: const Icon(
                            Icons.close_rounded,
                            size: 16,
                            color: DnkColors.textTertiary,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              _LiveContactsRail(conversations: all),
              AnimatedBuilder(
                animation: RealtimeNotificationService.instance,
                builder: (context, _) {
                  if (RealtimeNotificationService.instance.permissionGranted) {
                    return const SizedBox.shrink();
                  }
                  return GestureDetector(
                    onTap: () => showNotificationPermissionSheet(context),
                    child: Container(
                      margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      decoration: BoxDecoration(
                        color: DnkColors.gold.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: DnkColors.gold.withValues(alpha: 0.38),
                        ),
                      ),
                      child: const Row(
                        children: [
                          Icon(
                            Icons.notifications_active_outlined,
                            size: 16,
                            color: DnkColors.goldBright,
                          ),
                          SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Bật thông báo để nhận được thông báo từ những điều thú vị và tin nhắn mới',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                                color: DnkColors.textPrimary,
                              ),
                            ),
                          ),
                          Text(
                            'Bật',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w800,
                              color: DnkColors.goldBright,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
              _FilterBar(filter: _filter, onSelect: _setFilter),
            ],
            Expanded(
              child: loading
                  ? const SkeletonList(rows: 8, leadingSize: 52)
                  : error != null && all.isEmpty
                  ? ErrorPane(error: error, onRetry: () => _inbox?.refresh())
                  : ArchRefresh(
                      onRefresh: () async => _inbox?.refresh(silent: true),
                      child: conversations.isEmpty
                          ? ListView(
                              physics: const AlwaysScrollableScrollPhysics(
                                parent: BouncingScrollPhysics(),
                              ),
                              children: [
                                const SizedBox(height: 60),
                                EmptyState(
                                  icon: _emptyIcon,
                                  title: _emptyTitle,
                                  message: _emptyMessage,
                                  actionLabel: _emptyAction,
                                  onAction: _filter == DmInboxFilter.groups
                                      ? _createGroup
                                      : _openExplore,
                                ),
                                const SizedBox(height: 12),
                                const Center(
                                  child: AnimatedGoldHairline(width: 90),
                                ),
                              ],
                            )
                          : ListView.separated(
                              physics: const AlwaysScrollableScrollPhysics(
                                parent: BouncingScrollPhysics(),
                              ),
                              padding: const EdgeInsets.only(bottom: 30),
                              itemCount: conversations.length,
                              separatorBuilder: (_, _) =>
                                  const PremiumDivider(indent: 76),
                              itemBuilder: (context, index) {
                                final conversation = conversations[index];
                                return SwipeReadAction(
                                  itemKey: conversation.id,
                                  enabled: conversation.unreadCount > 0,
                                  onSwipe: () => _markRead(conversation),
                                  child: FadeSlideIn(
                                    key: ValueKey<String>(conversation.id),
                                    index: index % 10,
                                    child: GestureDetector(
                                      onLongPress: () =>
                                          _onLongPressConversation(conversation),
                                      child: _ConversationRow(
                                        conversation: conversation,
                                        pinned: _pinnedIds.contains(
                                          conversation.id,
                                        ),
                                        typing: inbox.isTyping(conversation.id),
                                        online: !conversation.isGroup &&
                                            conversation.otherUser != null &&
                                            (LivePresence.instance.hasPeerPresence(
                                                  conversation.otherUser!.id,
                                                )
                                                ? LivePresence.instance.isUserOnline(
                                                    conversation.otherUser!.id,
                                                  )
                                                : conversation.otherUser!.isOnline),
                                        lastSeenAt: !conversation.isGroup &&
                                                conversation.otherUser != null
                                            ? (LivePresence.instance.hasPeerPresence(
                                                    conversation.otherUser!.id,
                                                  )
                                                  ? LivePresence.instance.userLastSeenAt(
                                                      conversation.otherUser!.id,
                                                    )
                                                  : conversation.otherUser!.lastSeenAt)
                                            : null,
                                        onTap: () =>
                                            _openConversation(conversation),
                                        onManageGroup: conversation.isGroup
                                            ? () => _openGroupManagement(
                                                conversation,
                                              )
                                            : null,
                                      ),
                                    ),
                                  ),
                                );
                              },
                            ),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  IconData get _emptyIcon => switch (_filter) {
    DmInboxFilter.unread => Icons.done_all_rounded,
    DmInboxFilter.groups => Icons.groups_outlined,
    DmInboxFilter.all => Icons.chat_bubble_outline_rounded,
  };

  String get _emptyTitle => switch (_filter) {
    DmInboxFilter.unread => 'Đã đọc hết tin nhắn',
    DmInboxFilter.groups => 'Chưa có nhóm nào',
    DmInboxFilter.all => 'Chưa có cuộc trò chuyện nào',
  };

  String get _emptyMessage => switch (_filter) {
    DmInboxFilter.unread =>
      'Bạn không còn tin nhắn nào chưa đọc. Thư giãn nhé — hoặc mở một cuộc '
          'trò chuyện mới.',
    DmInboxFilter.groups =>
      'Tạo một nhóm nhỏ để cùng nghe sóng và trò chuyện với những người bạn '
          'quan tâm.',
    DmInboxFilter.all =>
      'Mở hồ sơ của một giọng ca và chọn “Nhắn tin” để bắt đầu trò chuyện riêng.',
  };

  String get _emptyAction => switch (_filter) {
    DmInboxFilter.unread => 'Khám phá',
    DmInboxFilter.groups => 'Tạo nhóm',
    DmInboxFilter.all => 'Khám phá',
  };
}

/// The three filter chips above the list.
class _FilterBar extends StatelessWidget {
  const _FilterBar({required this.filter, required this.onSelect});

  final DmInboxFilter filter;
  final ValueChanged<DmInboxFilter> onSelect;

  @override
  Widget build(BuildContext context) {
    final palette = DayPhaseScope.paletteOf(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
      child: Row(
        children: [
          _Chip(
            label: 'Tất cả',
            selected: filter == DmInboxFilter.all,
            onTap: () => onSelect(DmInboxFilter.all),
          ),
          const SizedBox(width: 8),
          _Chip(
            label: 'Chưa đọc',
            selected: filter == DmInboxFilter.unread,
            onTap: () => onSelect(DmInboxFilter.unread),
          ),
          const SizedBox(width: 8),
          _Chip(
            label: 'Nhóm',
            selected: filter == DmInboxFilter.groups,
            onTap: () => onSelect(DmInboxFilter.groups),
            accent: palette.accent,
          ),
        ],
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({
    required this.label,
    required this.selected,
    required this.onTap,
    this.accent,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final Color? accent;

  @override
  Widget build(BuildContext context) {
    final palette = DayPhaseScope.paletteOf(context);
    final color = accent ?? DnkColors.goldBright;
    return PressableScale(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOutCubic,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
        decoration: BoxDecoration(
          color: selected
              ? color.withValues(alpha: 0.16)
              : palette.surface.withValues(alpha: 0.5),
          borderRadius: BorderRadius.circular(30),
          border: Border.all(
            color: selected
                ? color.withValues(alpha: 0.55)
                : DnkColors.textTertiary.withValues(alpha: 0.18),
            width: 1,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontFamily: 'BeVietnamPro',
            fontSize: 12,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            color: selected ? color : DnkColors.textSecondary,
          ),
        ),
      ),
    );
  }
}

class _LiveContactsRail extends StatelessWidget {
  const _LiveContactsRail({required this.conversations});

  final List<DmConversation> conversations;

  @override
  Widget build(BuildContext context) {
    final liveContacts = conversations
        .where(
          (c) =>
              !c.isGroup &&
              c.otherUser?.isLive == true &&
              (c.otherUser?.liveRoomId ?? '').isNotEmpty,
        )
        .toList(growable: false);
    if (liveContacts.isEmpty) return const SizedBox.shrink();
    return SizedBox(
      height: 76,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
        itemCount: liveContacts.length,
        separatorBuilder: (_, _) => const SizedBox(width: 12),
        itemBuilder: (context, index) {
          final user = liveContacts[index].otherUser!;
          return GestureDetector(
            onTap: () {
              Haptics.impact();
              AppNav.push(
                Routes.liveRoom,
                args: LiveRoomArgs(roomId: user.liveRoomId!),
              );
            },
            child: SizedBox(
              width: 58,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DnkAvatar(
                    imageUrl: context.api.absoluteUrl(user.avatarUrl),
                    initials: user.initials,
                    size: 44,
                    live: true,
                    ring: true,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    user.displayName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 10.5),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _ConversationRow extends StatelessWidget {
  const _ConversationRow({
    required this.conversation,
    required this.onTap,
    this.pinned = false,
    this.typing = false,
    this.online = false,
    this.lastSeenAt,
    this.onManageGroup,
  });

  final DmConversation conversation;
  final VoidCallback onTap;
  final bool pinned;
  final bool typing;
  final bool online;
  final DateTime? lastSeenAt;
  final VoidCallback? onManageGroup;

  @override
  Widget build(BuildContext context) {
    final palette = DayPhaseScope.paletteOf(context);
    final other = conversation.otherUser;
    final last = conversation.lastMessage;
    final unread = conversation.unreadCount;
    final preview = dmPreview(last);
    final lastAt = conversation.lastActivityAt ?? conversation.createdAt;
    final isGroup = conversation.isGroup;

    return PressableListRow(
      onTap: onTap,
      padding: const EdgeInsets.fromLTRB(16, 12, 14, 12),
      child: Row(
        children: [
          if (isGroup)
            _GroupAvatar(conversation: conversation, size: 48)
          else
            ArchThumb(
              imageUrl: other?.avatarUrl == null
                  ? null
                  : context.api.absoluteUrl(other!.avatarUrl),
              initials: other?.initials ?? '?',
              size: 48,
              badge: other?.isLive == true
                  ? Container(
                      width: 13,
                      height: 13,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: DnkColors.live,
                        border: Border.all(color: palette.ink, width: 1.6),
                        boxShadow: [
                          BoxShadow(
                            color: DnkColors.live.withValues(alpha: 0.5),
                            blurRadius: 6,
                          ),
                        ],
                      ),
                    )
                  : online
                  ? Container(
                      width: 12,
                      height: 12,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: DnkColors.jade,
                        border: Border.all(color: palette.ink, width: 1.6),
                      ),
                    )
                  : null,
            ),
          const SizedBox(width: 13),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    if (pinned) ...[
                      const Icon(
                        Icons.push_pin_rounded,
                        size: 12,
                        color: DnkColors.goldBright,
                      ),
                      const SizedBox(width: 4),
                    ],
                    if (isGroup) ...[
                      const Icon(
                        Icons.groups_rounded,
                        size: 13,
                        color: DnkColors.goldBright,
                      ),
                      const SizedBox(width: 5),
                    ],
                    Expanded(
                      child: Text(
                        conversation.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: 'BeVietnamPro',
                          fontSize: 14,
                          height: 1.2,
                          fontWeight: unread > 0
                              ? FontWeight.w700
                              : FontWeight.w600,
                          color: DnkColors.textPrimary,
                        ),
                      ),
                    ),
                    if (!isGroup && !online && other?.isLive != true) ...[
                      Builder(
                        builder: (_) {
                          final activeText = formatCompactLastActive(lastSeenAt);
                          if (activeText.isEmpty) return const SizedBox.shrink();
                          return Padding(
                            padding: const EdgeInsets.only(left: 6),
                            child: Text(
                              '· $activeText',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontFamily: 'BeVietnamPro',
                                fontSize: 10,
                                color: DnkColors.textTertiary,
                              ),
                            ),
                          );
                        },
                      ),
                    ],
                    if (isGroup && conversation.memberCount > 0) ...[
                      const SizedBox(width: 6),
                      Text(
                        '${conversation.memberCount}',
                        style: TextStyle(
                          fontFamily: 'BeVietnamPro',
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                          color: DnkColors.textTertiary,
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    if (last?.isImage == true ||
                        last?.isVoice == true ||
                        last?.isSticker == true) ...[
                      Icon(
                        last!.isImage
                            ? Icons.photo_rounded
                            : last.isSticker
                            ? Icons.emoji_emotions_rounded
                            : Icons.mic_rounded,
                        size: 12,
                        color: unread > 0
                            ? palette.accent
                            : DnkColors.textTertiary,
                      ),
                      const SizedBox(width: 4),
                    ],
                    Expanded(
                      child: typing
                          ? const Text(
                              'đang nhập tin nhắn…',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontFamily: 'BeVietnamPro',
                                fontSize: 12.5,
                                fontStyle: FontStyle.italic,
                                fontWeight: FontWeight.w700,
                                color: DnkColors.goldBright,
                              ),
                            )
                          : Text(
                              preview,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: 'BeVietnamPro',
                          fontSize: 12,
                          height: 1.3,
                          color: unread > 0
                              ? DnkColors.textSecondary
                              : DnkColors.textTertiary,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          // right-aligned meta column: time on top, unread pill below
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                timeAgo(lastAt),
                style: TextStyle(
                  fontFamily: 'BeVietnamPro',
                  fontSize: 9.5,
                  fontWeight: unread > 0 ? FontWeight.w600 : FontWeight.w500,
                  color: unread > 0
                      ? DnkColors.goldBright.withValues(alpha: 0.9)
                      : DnkColors.textTertiary,
                ),
              ),
              const SizedBox(height: 7),
              if (unread > 0)
                UnreadPill(count: unread)
              else if (onManageGroup != null)
                GestureDetector(
                  onTap: onManageGroup,
                  behavior: HitTestBehavior.opaque,
                  child: Padding(
                    padding: const EdgeInsets.all(2),
                    child: Icon(
                      Icons.tune_rounded,
                      size: 15,
                      color: DnkColors.gold.withValues(alpha: 0.85),
                    ),
                  ),
                )
              else
                Icon(
                  Icons.done_rounded,
                  size: 13,
                  color: DnkColors.textTertiary.withValues(alpha: 0.5),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Stacked avatar for group conversations: the first two member avatars plus
/// a "+N" marker when the group is larger.
class _GroupAvatar extends StatelessWidget {
  const _GroupAvatar({required this.conversation, required this.size});

  final DmConversation conversation;
  final double size;

  @override
  Widget build(BuildContext context) {
    final palette = DayPhaseScope.paletteOf(context);
    final members = conversation.participants
        .where((user) => user.id != conversation.otherUser?.id || true)
        .take(2)
        .toList(growable: false);
    final extra = conversation.memberCount - members.length;

    Widget circle(String? url, String initials, double d, double offset) {
      return Positioned(
        left: offset,
        child: Container(
          width: d,
          height: d,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: palette.surface,
            border: Border.all(color: palette.ink, width: 1.8),
          ),
          clipBehavior: Clip.antiAlias,
          child: url == null
              ? Center(
                  child: Text(
                    initials,
                    style: TextStyle(
                      fontFamily: 'BeVietnamPro',
                      fontSize: d * 0.34,
                      fontWeight: FontWeight.w700,
                      color: DnkColors.goldBright,
                    ),
                  ),
                )
              : CachedNetworkImage(
                  imageUrl: context.api.absoluteUrl(url),
                  fit: BoxFit.cover,
                  memCacheWidth: 96,
                  memCacheHeight: 96,
                  fadeInDuration: const Duration(milliseconds: 150),
                  errorWidget: (_, _, _) => Center(
                    child: Text(
                      initials,
                      style: TextStyle(
                        fontFamily: 'BeVietnamPro',
                        fontSize: d * 0.34,
                        fontWeight: FontWeight.w700,
                        color: DnkColors.goldBright,
                      ),
                    ),
                  ),
                ),
        ),
      );
    }

    if (members.isEmpty) {
      return Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: palette.surface,
          border: Border.all(
            color: DnkColors.goldBright.withValues(alpha: 0.3),
          ),
        ),
        child: const Center(
          child: Icon(
            Icons.groups_rounded,
            size: 22,
            color: DnkColors.goldBright,
          ),
        ),
      );
    }

    final front = members.length > 1 ? members[1] : members[0];
    final back = members[0];
    return SizedBox(
      width: size + 12,
      height: size,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          if (members.length > 1)
            circle(
              back.avatarUrl,
              back.initials,
              size * 0.74,
              0,
            ),
          circle(
            front.avatarUrl,
            front.initials,
            size * 0.74,
            size * 0.26,
          ),
          if (extra > 0)
            Positioned(
              right: 0,
              bottom: 0,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 5,
                  vertical: 1.5,
                ),
                decoration: BoxDecoration(
                  color: DnkColors.goldBright,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: palette.ink, width: 1.4),
                ),
                child: Text(
                  '+$extra',
                  style: TextStyle(
                    fontFamily: 'BeVietnamPro',
                    fontSize: 8.5,
                    fontWeight: FontWeight.w800,
                    color: palette.ink,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
