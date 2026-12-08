import 'package:flutter/material.dart';

import '../../core/api/api_exception.dart';
import '../../core/app_services.dart';
import '../../core/models/models.dart';
import '../../core/router/routes.dart';
import '../../core/services/realtime_notification_service.dart';
import '../../core/state/notifications_state.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/day_phase.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/premium_list.dart';
import '../../core/widgets/skeletons.dart';
import '../chat/dm_entry.dart';
import '../common/dnk_ui.dart';
import '../common/motion.dart';
import '../profile/user_profile_page.dart';
import '../settings/account_sheets.dart';
import '../social/post_detail_page.dart';

/// Destination resolved when tapping a notification row.
enum NotificationDestinationKind {
  dm,
  liveRoom,
  post,
  userProfile,
  teams,
  scheduleReminder,
  securitySessions,
  details,
}

/// Target screen/sheet resolved for an [AppNotification].
class NotificationDestination {
  const NotificationDestination({required this.kind, this.id});

  final NotificationDestinationKind kind;
  final String? id;
}

/// Pure, crash-free routing resolver covering every backend notification type:
/// `dm`, `room_live`, `seat_request`, `gift`, `queue_approved`, `like`,
/// `comment`, `reply`, `mention`, `repost`, `poll_vote`, `community_post`,
/// `follow`, `poke_dj`, `schedule_reminder`, `login`, `report`, `warning`, etc.
NotificationDestination resolveNotificationDestination(
  AppNotification notification,
) {
  final data = notification.data;
  final type = notification.type.trim().toLowerCase();

  String? str(dynamic value) {
    if (value is String) {
      final trimmed = value.trim();
      return trimmed.isEmpty ? null : trimmed;
    }
    return null;
  }

  String? actorIdOf() {
    final actor = data['actor'];
    if (actor is Map) return str(actor['id']) ?? str(actor['userId']);
    return null;
  }

  final conversationId = str(data['conversationId']);
  final roomId = str(data['roomId']);
  final postId = str(data['postId']) ?? str(data['originalPostId']);
  final userId =
      str(data['userId']) ??
      str(data['actorId']) ??
      str(data['followerId']) ??
      str(data['pokerId']) ??
      str(data['djId']) ??
      str(data['senderId']) ??
      actorIdOf();

  // 1. Direct message notifications always jump to their DM conversation.
  if (conversationId != null) {
    return NotificationDestination(
      kind: NotificationDestinationKind.dm,
      id: conversationId,
    );
  }

  // 2. Live room notifications (room_live, seat_request, gift, queue_approved).
  if (roomId != null) {
    return NotificationDestination(
      kind: NotificationDestinationKind.liveRoom,
      id: roomId,
    );
  }

  // 3. Post/comment interactions (like, comment, reply, mention, repost, poll_vote)
  //    MUST check `postId` before `actorId`, because these payloads carry both.
  if (postId != null) {
    return NotificationDestination(
      kind: NotificationDestinationKind.post,
      id: postId,
    );
  }

  // 4. Broadcast schedule reminders (no live room yet).
  if (type == 'schedule_reminder') {
    final scheduleId = str(data['scheduleId']);
    if (userId != null) {
      return NotificationDestination(
        kind: NotificationDestinationKind.userProfile,
        id: userId,
      );
    }
    return NotificationDestination(
      kind: NotificationDestinationKind.scheduleReminder,
      id: scheduleId,
    );
  }

  // 5. New-device login alerts open active session management.
  if (type == 'login') {
    return const NotificationDestination(
      kind: NotificationDestinationKind.securitySessions,
    );
  }

  // 5b. Family / Gia tộc invites & role updates jump straight to Teams hub.
  if (type == 'team_invite' || type == 'team_role' || type == 'team_kicked') {
    return NotificationDestination(
      kind: NotificationDestinationKind.teams,
      id: str(data['teamId']),
    );
  }

  // 6. Follow, poke_dj, mention without postId, or any actor-backed alert.
  if (userId != null) {
    return NotificationDestination(
      kind: NotificationDestinationKind.userProfile,
      id: userId,
    );
  }

  // 7. System / report / warning fallback — always show details cleanly.
  return const NotificationDestination(
    kind: NotificationDestinationKind.details,
  );
}

/// Realtime notification inbox.
///
/// State lives in the shared [NotificationsState] singleton, so a
/// `notification:new` socket event prepends here *and* moves the unread badge on
/// the Home bell at the same time. Every item is marked read when opened, and a
/// soft gold flash lands with each incoming notification.
class NotificationsPage extends StatefulWidget {
  const NotificationsPage({super.key});

  @override
  State<NotificationsPage> createState() => _NotificationsPageState();
}

class _NotificationsPageState extends State<NotificationsPage> {
  final ScrollController _scroll = ScrollController();
  late final NotificationsState _notifications;
  int _arrivalTick = 0;
  int _unreadSeen = 0;
  bool _primed = false;
  bool _selectMode = false;
  final Set<String> _selectedIds = <String>{};

  @override
  void initState() {
    super.initState();
    _notifications = NotificationsState.ensure(
      api: context.api,
      socket: context.sock,
    );
    _unreadSeen = _notifications.unread;
    _notifications.addListener(_onChanged);
    _scroll.addListener(_onScroll);
  }

  @override
  void dispose() {
    _notifications.removeListener(_onChanged);
    _scroll
      ..removeListener(_onScroll)
      ..dispose();
    super.dispose();
  }

  void _onChanged() {
    if (!mounted) return;
    final unread = _notifications.unread;
    if (_primed && unread > _unreadSeen) {
      _arrivalTick++;
      Haptics.impact();
    }
    _primed = true;
    _unreadSeen = unread;
    setState(() {});
  }

  void _onScroll() {
    if (!_scroll.hasClients) return;
    final position = _scroll.position;
    if (position.pixels > position.maxScrollExtent - 360 &&
        !_notifications.loadingMore &&
        _notifications.hasMore) {
      _notifications.loadMore();
    }
  }

  Future<void> _markAllRead() async {
    Haptics.tap();
    try {
      await _notifications.markAllRead();
      if (!mounted) return;
      showSnack(context, 'Đã đánh dấu tất cả là đã đọc');
    } on ApiException catch (error) {
      if (!mounted) return;
      showSnack(context, error.friendly, isError: true);
    } catch (_) {
      if (!mounted) return;
      showSnack(
        context,
        'Không thể đánh dấu tất cả là đã đọc lúc này.',
        isError: true,
      );
    }
  }

  Future<void> _deleteOne(AppNotification notification) async {
    Haptics.tap();
    try {
      await _notifications.deleteOne(notification);
      if (!mounted) return;
      _selectedIds.remove(notification.id);
      showSnack(context, 'Đã xóa thông báo');
    } on ApiException catch (error) {
      if (!mounted) return;
      showSnack(context, error.friendly, isError: true);
    } catch (_) {
      if (!mounted) return;
      showSnack(context, 'Không thể xóa thông báo lúc này.', isError: true);
    }
  }

  Future<void> _deleteSelected() async {
    if (_selectedIds.isEmpty) return;
    Haptics.impact();
    final ids = Set<String>.from(_selectedIds);
    try {
      await _notifications.deleteSelected(ids);
      if (!mounted) return;
      setState(() {
        _selectedIds.clear();
        _selectMode = false;
      });
      showSnack(context, 'Đã xóa ${ids.length} thông báo');
    } on ApiException catch (error) {
      if (!mounted) return;
      showSnack(context, error.friendly, isError: true);
    } catch (_) {
      if (!mounted) return;
      showSnack(context, 'Không thể xóa các thông báo đã chọn.', isError: true);
    }
  }

  Future<void> _deleteRead() async {
    Haptics.tap();
    try {
      await _notifications.deleteRead();
      if (!mounted) return;
      setState(() {
        _selectedIds.clear();
        _selectMode = false;
      });
      showSnack(context, 'Đã dọn sạch các thông báo đã đọc');
    } on ApiException catch (error) {
      if (!mounted) return;
      showSnack(context, error.friendly, isError: true);
    } catch (_) {
      if (!mounted) return;
      showSnack(context, 'Không thể xóa thông báo đã đọc lúc này.', isError: true);
    }
  }

  Future<void> _confirmDeleteAll() async {
    Haptics.tap();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: DnkColors.surface2,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: DnkColors.borderSoft),
        ),
        title: const Text('Xóa tất cả thông báo?'),
        content: const Text(
          'Toàn bộ danh sách thông báo hiện tại sẽ được xóa gọn để hộp thư luôn thoáng sạch.',
          style: TextStyle(fontSize: 13, color: DnkColors.textSecondary),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Hủy'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: DnkColors.danger),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Xóa tất cả', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await _notifications.deleteAll();
      if (!mounted) return;
      setState(() {
        _selectedIds.clear();
        _selectMode = false;
      });
      showSnack(context, 'Đã xóa tất cả thông báo');
    } on ApiException catch (error) {
      if (!mounted) return;
      showSnack(context, error.friendly, isError: true);
    } catch (_) {
      if (!mounted) return;
      showSnack(context, 'Không thể xóa tất cả thông báo lúc này.', isError: true);
    }
  }

  Future<void> _open(AppNotification notification) async {
    if (_selectMode) {
      Haptics.tap();
      setState(() {
        if (_selectedIds.contains(notification.id)) {
          _selectedIds.remove(notification.id);
        } else {
          _selectedIds.add(notification.id);
        }
      });
      return;
    }
    Haptics.tap();
    await _notifications.markRead(notification);
    if (!mounted) return;

    final dest = resolveNotificationDestination(notification);
    switch (dest.kind) {
      case NotificationDestinationKind.dm:
        if (dest.id != null) {
          await openDmWithConversationId(context, dest.id!);
        }
        return;
      case NotificationDestinationKind.liveRoom:
        if (dest.id != null) {
          await AppNav.openLiveRoom(dest.id!);
        }
        return;
      case NotificationDestinationKind.post:
        if (dest.id != null) {
          await Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => PostDetailPage(postId: dest.id!),
            ),
          );
        }
        return;
      case NotificationDestinationKind.userProfile:
        if (dest.id != null) {
          await Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => UserProfilePage(userId: dest.id!),
            ),
          );
        }
        return;
      case NotificationDestinationKind.teams:
        AppNav.push(Routes.teams);
        return;
      case NotificationDestinationKind.scheduleReminder:
        await _showScheduleReminderSheet(notification);
        return;
      case NotificationDestinationKind.securitySessions:
        await DnkBottomSheet.show<void>(
          context,
          child: const ActiveSessionsSheet(),
        );
        return;
      case NotificationDestinationKind.details:
        await _showNotificationDetailSheet(notification);
        return;
    }
  }

  Future<void> _showScheduleReminderSheet(AppNotification notification) async {
    final title = notification.title.isNotEmpty
        ? notification.title
        : 'Nhắc lịch phát sóng';
    final scheduledTitle = notification.data['title'] is String
        ? (notification.data['title'] as String).trim()
        : '';
    await DnkBottomSheet.show<void>(
      context,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 10, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Icon(
                  Icons.event_available_rounded,
                  size: 20,
                  color: DnkColors.goldBright,
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Text(
                    title,
                    style: const TextStyle(
                      fontFamily: 'BeVietnamPro',
                      fontSize: 15.5,
                      fontWeight: FontWeight.w700,
                      color: DnkColors.textPrimary,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              notification.body.isNotEmpty
                  ? notification.body
                  : (scheduledTitle.isNotEmpty
                        ? scheduledTitle
                        : 'Đã đến giờ chuẩn bị lên sóng trên DNK Radio.'),
              style: const TextStyle(
                fontSize: 13,
                height: 1.45,
                color: DnkColors.textSecondary,
              ),
            ),
            const SizedBox(height: 18),
            PrimaryButton(
              label: 'Mở phòng Live ngay',
              icon: Icons.podcasts_rounded,
              onPressed: () {
                Navigator.of(context).pop();
                AppNav.push(Routes.createRoom);
              },
            ),
            const SizedBox(height: 8),
            SecondaryButton(
              label: 'Đóng',
              onPressed: () => Navigator.of(context).pop(),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showNotificationDetailSheet(
    AppNotification notification,
  ) async {
    await DnkBottomSheet.show<void>(
      context,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 10, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              notification.title.isNotEmpty ? notification.title : 'Thông báo',
              style: const TextStyle(
                fontFamily: 'BeVietnamPro',
                fontSize: 15.5,
                fontWeight: FontWeight.w700,
                color: DnkColors.textPrimary,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              timeAgo(notification.createdAt),
              style: const TextStyle(
                fontSize: 11,
                color: DnkColors.textTertiary,
              ),
            ),
            if (notification.body.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(
                notification.body,
                style: const TextStyle(
                  fontSize: 13,
                  height: 1.5,
                  color: DnkColors.textSecondary,
                ),
              ),
            ],
            const SizedBox(height: 18),
            SecondaryButton(
              label: 'Đóng',
              onPressed: () => Navigator.of(context).pop(),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = DayPhaseScope.paletteOf(context);
    final items = _notifications.items;
    final loading = _notifications.loading && items.isEmpty;
    final error = _notifications.error;
    final unread = _notifications.unread;

    final readCount = items.where((i) => i.read).length;

    return Scaffold(
      backgroundColor: palette.ink,
      appBar: AppBar(
        title: Text(
          _selectMode
              ? 'Đã chọn ${_selectedIds.length} thông báo'
              : 'Thông báo',
        ),
        actions: [
          if (_selectMode) ...[
            TextButton(
              onPressed: () {
                Haptics.tap();
                setState(() {
                  if (_selectedIds.length == items.length) {
                    _selectedIds.clear();
                  } else {
                    _selectedIds
                      ..clear()
                      ..addAll(items.map((e) => e.id));
                  }
                });
              },
              child: Text(
                _selectedIds.length == items.length ? 'Bỏ chọn' : 'Chọn hết',
                style: const TextStyle(fontSize: 12, color: DnkColors.goldBright),
              ),
            ),
            TextButton(
              onPressed: () {
                setState(() {
                  _selectMode = false;
                  _selectedIds.clear();
                });
              },
              child: const Text('Xong', style: TextStyle(fontSize: 12)),
            ),
          ] else ...[
            if (unread > 0)
              TextButton(
                onPressed: _notifications.marking ? null : _markAllRead,
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                ),
                child: _notifications.marking
                    ? const SizedBox(
                        width: 15,
                        height: 15,
                        child: CircularProgressIndicator(
                          strokeWidth: 1.8,
                          color: DnkColors.gold,
                        ),
                      )
                    : const Text(
                        'Đọc hết',
                        style: TextStyle(fontSize: 12),
                      ),
              ),
            if (items.isNotEmpty)
              PopupMenuButton<String>(
                tooltip: 'Dọn dẹp thông báo',
                color: DnkColors.surface2,
                icon: const Icon(
                  Icons.delete_sweep_rounded,
                  size: 21,
                  color: DnkColors.textSecondary,
                ),
                onSelected: (value) {
                  if (value == 'select') {
                    Haptics.tap();
                    setState(() {
                      _selectMode = true;
                      _selectedIds.clear();
                    });
                  } else if (value == 'read') {
                    _deleteRead();
                  } else if (value == 'all') {
                    _confirmDeleteAll();
                  }
                },
                itemBuilder: (_) => [
                  const PopupMenuItem<String>(
                    value: 'select',
                    child: Row(
                      children: [
                        Icon(Icons.checklist_rounded, size: 18, color: DnkColors.goldBright),
                        SizedBox(width: 8),
                        Text('Chọn xóa linh hoạt'),
                      ],
                    ),
                  ),
                  if (readCount > 0)
                    PopupMenuItem<String>(
                      value: 'read',
                      child: Row(
                        children: [
                          const Icon(Icons.cleaning_services_rounded, size: 18, color: DnkColors.moon),
                          const SizedBox(width: 8),
                          Text('Xóa thông báo đã đọc ($readCount)'),
                        ],
                      ),
                    ),
                  const PopupMenuItem<String>(
                    value: 'all',
                    child: Row(
                      children: [
                        Icon(Icons.delete_forever_rounded, size: 18, color: DnkColors.danger),
                        SizedBox(width: 8),
                        Text(
                          'Xóa tất cả thông báo',
                          style: TextStyle(color: DnkColors.danger),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
          ],
        ],
      ),
      bottomNavigationBar: _selectMode
          ? SafeArea(
              top: false,
              child: Container(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
                decoration: BoxDecoration(
                  color: DnkColors.surface2,
                  border: Border(
                    top: BorderSide(color: DnkColors.borderSoft),
                  ),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: SecondaryButton(
                        label: 'Xóa tất cả',
                        onPressed: _confirmDeleteAll,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: DnkColors.danger,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        onPressed: _selectedIds.isEmpty ? null : _deleteSelected,
                        icon: const Icon(Icons.delete_outline_rounded, size: 18),
                        label: Text('Xóa (${_selectedIds.length})'),
                      ),
                    ),
                  ],
                ),
              ),
            )
          : null,
      body: Column(
        children: [
          _SystemNotificationControlsCard(),
          if (items.isNotEmpty && !_selectMode)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 2, 14, 6),
              child: Row(
                children: [
                  Text(
                    '${items.length} thông báo',
                    style: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: DnkColors.textTertiary,
                    ),
                  ),
                  const Spacer(),
                  _QuickCleanupChip(
                    icon: Icons.checklist_rounded,
                    label: 'Chọn xóa',
                    onTap: () {
                      Haptics.tap();
                      setState(() {
                        _selectMode = true;
                        _selectedIds.clear();
                      });
                    },
                  ),
                  if (readCount > 0) ...[
                    const SizedBox(width: 6),
                    _QuickCleanupChip(
                      icon: Icons.done_all_rounded,
                      label: 'Xóa đã đọc',
                      onTap: _deleteRead,
                    ),
                  ],
                  const SizedBox(width: 6),
                  _QuickCleanupChip(
                    icon: Icons.delete_outline_rounded,
                    label: 'Xóa hết',
                    danger: true,
                    onTap: _confirmDeleteAll,
                  ),
                ],
              ),
            ),
          Expanded(
            child: GoldArrivalFlash(
              trigger: _arrivalTick,
              child: loading
                  ? const SkeletonList(rows: 8, leadingSize: 46)
                  : error != null && items.isEmpty
                  ? ErrorPane(error: error, onRetry: () => _notifications.refresh())
                  : ArchRefresh(
                      onRefresh: () => _notifications.refresh(silent: true),
                      child: items.isEmpty
                          ? ListView(
                              physics: const AlwaysScrollableScrollPhysics(
                                parent: BouncingScrollPhysics(),
                              ),
                              children: [
                                const SizedBox(height: 52),
                                EmptyState(
                                  icon: Icons.notifications_none_rounded,
                                  title: 'Chưa có thông báo nào',
                                  message:
                                      'Khi ai đó theo dõi, thích hoặc bình luận bài viết, '
                                      'tặng quà hay mở phòng Live, thông báo sẽ hiện ngay tại đây.',
                                  actionLabel: 'Về trang chủ',
                            onAction: () => Navigator.of(context).maybePop(),
                          ),
                          const SizedBox(height: 12),
                          const Center(
                            child: AnimatedGoldHairline(width: 90),
                          ),
                        ],
                      )
                    : ListView.builder(
                        controller: _scroll,
                        physics: const AlwaysScrollableScrollPhysics(
                          parent: BouncingScrollPhysics(),
                        ),
                        padding: const EdgeInsets.only(bottom: 26),
                        itemCount:
                            items.length + (_notifications.loadingMore ? 1 : 0),
                        itemBuilder: (context, index) {
                          if (index >= items.length) {
                            return const Padding(
                              padding: EdgeInsets.all(16),
                              child: Center(
                                child: SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: DnkColors.gold,
                                  ),
                                ),
                              ),
                            );
                          }
                          final notification = items[index];
                          final selected = _selectedIds.contains(notification.id);
                          return Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Dismissible(
                                key: ValueKey<String>('notif-dismiss-${notification.id}'),
                                direction: _selectMode
                                    ? DismissDirection.none
                                    : DismissDirection.endToStart,
                                background: Container(
                                  color: DnkColors.danger.withValues(alpha: 0.85),
                                  alignment: Alignment.centerRight,
                                  padding: const EdgeInsets.only(right: 20),
                                  child: const Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(Icons.delete_outline_rounded, color: Colors.white, size: 18),
                                      SizedBox(width: 6),
                                      Text(
                                        'Xóa',
                                        style: TextStyle(
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w700,
                                          color: Colors.white,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                onDismissed: (_) => _deleteOne(notification),
                                child: FadeSlideIn(
                                  key: ValueKey<String>(notification.id),
                                  index: index % 12,
                                  child: _NotificationTile(
                                    notification: notification,
                                    selectMode: _selectMode,
                                    selected: selected,
                                    onTap: () => _open(notification),
                                    onDelete: () => _deleteOne(notification),
                                  ),
                                ),
                              ),
                              if (index < items.length - 1)
                                const PremiumDivider(indent: 74),
                            ],
                          );
                        },
                      ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SystemNotificationControlsCard extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final service = RealtimeNotificationService.instance;
    return AnimatedBuilder(
      animation: service,
      builder: (context, _) {
        final granted = service.permissionGranted;
        final quickBar = service.quickBarEnabled;
        return Container(
          margin: const EdgeInsets.fromLTRB(14, 10, 14, 6),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: DnkColors.surface2,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: granted
                  ? DnkColors.gold.withValues(alpha: 0.35)
                  : DnkColors.warning.withValues(alpha: 0.45),
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Icon(
                    granted
                        ? Icons.notifications_active_rounded
                        : Icons.notifications_off_outlined,
                    size: 19,
                    color: granted ? DnkColors.goldBright : DnkColors.warning,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          granted
                              ? 'Thông báo đã sẵn sàng'
                              : 'Bật thông báo ngay',
                          style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: DnkColors.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          granted
                              ? 'Bạn đang nhận được thông báo từ những điều thú vị mỗi ngày'
                              : 'Bật thông báo để nhận được thông báo từ những điều thú vị',
                          style: const TextStyle(
                            fontSize: 11,
                            color: DnkColors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (!granted)
                    TextButton(
                      onPressed: () async {
                        final ok = await service.enableNotifications();
                        if (!ok && context.mounted) {
                          await service.bridge.openNotificationSettings();
                        }
                      },
                      child: const Text(
                        'Bật ngay',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: DnkColors.goldBright,
                        ),
                      ),
                    ),
                ],
              ),
              if (granted) ...[
                const SizedBox(height: 6),
                Row(
                  children: [
                    const Icon(
                      Icons.view_agenda_outlined,
                      size: 16,
                      color: DnkColors.textSecondary,
                    ),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text(
                        'Hiển thị thanh truy cập nhanh trên thanh trạng thái',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: DnkColors.textSecondary,
                        ),
                      ),
                    ),
                    Switch.adaptive(
                      value: quickBar,
                      activeTrackColor: DnkColors.gold,
                      onChanged: (v) => service.setZaloQuickBarEnabled(v),
                    ),
                  ],
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}

/// Presentation per notification type (icon + accent).
({IconData icon, Color color}) _visualFor(String type) => switch (type) {
  'follow' => (icon: Icons.person_add_alt_1_rounded, color: DnkColors.gold),
  'like' => (icon: Icons.favorite_rounded, color: DnkColors.heart),
  'comment' => (icon: Icons.mode_comment_rounded, color: DnkColors.moon),
  'reply' => (icon: Icons.reply_rounded, color: DnkColors.moon),
  'mention' => (icon: Icons.alternate_email_rounded, color: DnkColors.goldBright),
  'repost' => (icon: Icons.repeat_rounded, color: DnkColors.jade),
  'poll_vote' => (icon: Icons.poll_outlined, color: DnkColors.gold),
  'community_post' => (icon: Icons.forum_rounded, color: DnkColors.gold),
  'room_live' => (icon: Icons.podcasts_rounded, color: DnkColors.live),
  'schedule_reminder' => (icon: Icons.event_available_rounded, color: DnkColors.goldBright),
  'poke_dj' => (icon: Icons.waving_hand_rounded, color: DnkColors.goldBright),
  'gift' => (icon: Icons.card_giftcard_rounded, color: DnkColors.lotus),
  'seat_request' || 'queue_approved' => (icon: Icons.mic_rounded, color: DnkColors.jade),
  'login' => (icon: Icons.security_rounded, color: DnkColors.warning),
  'report' => (icon: Icons.flag_rounded, color: DnkColors.warning),
  'warning' => (icon: Icons.warning_amber_rounded, color: DnkColors.danger),
  'dm' => (icon: Icons.chat_bubble_rounded, color: DnkColors.goldBright),
  'team_invite' => (icon: Icons.shield_rounded, color: DnkColors.goldBright),
  'team_role' => (icon: Icons.workspace_premium_rounded, color: DnkColors.jade),
  'team_kicked' => (icon: Icons.group_remove_rounded, color: DnkColors.warning),
  _ => (icon: Icons.notifications_rounded, color: DnkColors.gold),
};

({String name, String? avatarUrl})? _actorOf(AppNotification notification) {
  final actor = notification.data['actor'];
  if (actor is! Map) return null;
  String? first(String key) {
    final value = actor[key];
    if (value is String && value.trim().isNotEmpty) return value.trim();
    return null;
  }

  final name = first('displayName') ?? first('name') ?? first('username');
  final avatar = first('avatarUrl');
  if (name == null && avatar == null) return null;
  return (name: name ?? 'Người dùng', avatarUrl: avatar);
}

class _QuickCleanupChip extends StatelessWidget {
  const _QuickCleanupChip({
    required this.icon,
    required this.label,
    required this.onTap,
    this.danger = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final fg = danger ? DnkColors.danger : DnkColors.textSecondary;
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4.5),
        decoration: BoxDecoration(
          color: danger
              ? DnkColors.danger.withValues(alpha: 0.12)
              : DnkColors.surface2,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: danger
                ? DnkColors.danger.withValues(alpha: 0.40)
                : DnkColors.borderSoft,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 12.5, color: fg),
            const SizedBox(width: 4),
            Text(
              label,
              style: TextStyle(
                fontFamily: 'BeVietnamPro',
                fontSize: 10.8,
                fontWeight: FontWeight.w700,
                color: fg,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _NotificationTile extends StatelessWidget {
  const _NotificationTile({
    required this.notification,
    required this.onTap,
    required this.onDelete,
    this.selectMode = false,
    this.selected = false,
  });

  final AppNotification notification;
  final VoidCallback onTap;
  final VoidCallback onDelete;
  final bool selectMode;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final visual = _visualFor(notification.type);
    final isWarning =
        notification.type == 'warning' || notification.type == 'login';
    final actor = _actorOf(notification);
    final title = notification.title.isEmpty ? 'Thông báo' : notification.title;
    final unread = !notification.read;

    return PressableListRow(
      onTap: onTap,
      padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
      pressedColor: isWarning
          ? DnkColors.danger.withValues(alpha: 0.05)
          : null,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          if (selectMode) ...[
            Icon(
              selected
                  ? Icons.check_circle_rounded
                  : Icons.radio_button_unchecked_rounded,
              size: 20,
              color: selected ? DnkColors.goldBright : DnkColors.textTertiary,
            ),
            const SizedBox(width: 10),
          ],
          ArchThumb(
            imageUrl: actor?.avatarUrl == null
                ? null
                : context.api.absoluteUrl(actor!.avatarUrl),
            initials: actor == null
                ? '?'
                : actor.name.characters.first.toUpperCase(),
            icon: actor == null ? visual.icon : null,
            accent: visual.color,
            size: 40,
            badge: unread
                ? BreathingGoldDot(size: 8.5, color: visual.color)
                : null,
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: 'BeVietnamPro',
                    fontSize: 13,
                    height: 1.25,
                    fontWeight: unread ? FontWeight.w700 : FontWeight.w500,
                    color: isWarning ? DnkColors.danger : DnkColors.textPrimary,
                  ),
                ),
                if (notification.body.isNotEmpty) ...[
                  const SizedBox(height: 2.5),
                  Text(
                    notification.body,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: 'BeVietnamPro',
                      fontSize: 11.5,
                      height: 1.35,
                      color: isWarning
                          ? DnkColors.danger.withValues(alpha: 0.85)
                          : DnkColors.textSecondary,
                    ),
                  ),
                ],
                const SizedBox(height: 2),
                Text(
                  timeAgo(notification.createdAt),
                  style: TextStyle(
                    fontFamily: 'BeVietnamPro',
                    fontSize: 9.5,
                    fontWeight: unread ? FontWeight.w600 : FontWeight.w500,
                    color: unread
                        ? DnkColors.goldBright.withValues(alpha: 0.9)
                        : DnkColors.textTertiary,
                  ),
                ),
              ],
            ),
          ),
          if (!selectMode)
            IconButton(
              tooltip: 'Xóa thông báo này',
              visualDensity: VisualDensity.compact,
              onPressed: onDelete,
              icon: Icon(
                Icons.close_rounded,
                size: 16,
                color: DnkColors.textTertiary.withValues(alpha: 0.75),
              ),
            ),
        ],
      ),
    );
  }
}
