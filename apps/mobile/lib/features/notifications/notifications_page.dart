import 'package:flutter/material.dart';

import '../../core/api/api_exception.dart';
import '../../core/app_services.dart';
import '../../core/models/models.dart';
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
    }
  }

  Future<void> _open(AppNotification notification) async {
    Haptics.tap();
    await _notifications.markRead(notification);
    if (!mounted) return;

    final data = notification.data;
    final conversationId = _stringOf(data['conversationId']);
    if (conversationId != null && mounted) {
      await openDmWithConversationId(context, conversationId);
      return;
    }
    final roomId = _stringOf(data['roomId']);
    if (roomId != null) {
      await AppNav.openLiveRoom(roomId);
      return;
    }
    final userId =
        _stringOf(data['userId']) ??
        _stringOf(data['actorId']) ??
        _actorId(data);
    if (userId != null && mounted) {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => UserProfilePage(userId: userId),
        ),
      );
    }
  }

  static String? _actorId(Map<String, dynamic> data) {
    final actor = data['actor'];
    if (actor is Map) return _stringOf(actor['id']);
    return null;
  }

  static String? _stringOf(dynamic value) {
    if (value is String && value.trim().isNotEmpty) return value.trim();
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final palette = DayPhaseScope.paletteOf(context);
    final items = _notifications.items;
    final loading = _notifications.loading && items.isEmpty;
    final error = _notifications.error;
    final unread = _notifications.unread;

    return Scaffold(
      backgroundColor: palette.ink,
      appBar: AppBar(
        title: const Text('Thông báo'),
        actions: [
          if (unread > 0)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: TextButton(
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
                    : const Text('Đọc tất cả', style: TextStyle(fontSize: 12)),
              ),
            ),
        ],
      ),
      body: Column(
        children: [
          _SystemNotificationControlsCard(),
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
                          return Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              SwipeReadAction(
                                itemKey: notification.id,
                                enabled: !notification.read,
                                onSwipe: () => _notifications.markRead(notification),
                                child: FadeSlideIn(
                                  key: ValueKey<String>(notification.id),
                                  index: index % 12,
                                  child: _NotificationTile(
                                    notification: notification,
                                    onTap: () => _open(notification),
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
                              ? 'Thông báo ngoài màn hình đã bật (0 độ trễ)'
                              : 'Bật thông báo Live & Tin nhắn ngoài app',
                          style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: DnkColors.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          granted
                              ? 'Nhận ngay báo ai đang Live và ai nhắn tin kể cả khi thoát app'
                              : 'Cho phép quyền để hiện cảnh báo giống Zalo khi có tin mới',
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
                        'Thanh truy cập nhanh khi kéo thanh trạng thái (như Zalo)',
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
  'room_live' => (icon: Icons.podcasts_rounded, color: DnkColors.live),
  'gift' => (icon: Icons.card_giftcard_rounded, color: DnkColors.lotus),
  'seat_request' => (icon: Icons.mic_rounded, color: DnkColors.jade),
  'report' => (icon: Icons.flag_rounded, color: DnkColors.warning),
  'warning' => (icon: Icons.warning_amber_rounded, color: DnkColors.danger),
  'admin' => (icon: Icons.campaign_rounded, color: DnkColors.danger),
  'dm' => (icon: Icons.chat_bubble_rounded, color: DnkColors.goldBright),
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

class _NotificationTile extends StatelessWidget {
  const _NotificationTile({required this.notification, required this.onTap});

  final AppNotification notification;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final visual = _visualFor(notification.type);
    final isWarning =
        notification.type == 'warning' || notification.type == 'admin';
    final actor = _actorOf(notification);
    final title = notification.title.isEmpty ? 'Thông báo' : notification.title;
    final unread = !notification.read;

    return PressableListRow(
      onTap: onTap,
      padding: const EdgeInsets.fromLTRB(16, 12, 14, 12),
      pressedColor: isWarning
          ? DnkColors.danger.withValues(alpha: 0.05)
          : null,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ArchThumb(
            imageUrl: actor?.avatarUrl == null
                ? null
                : context.api.absoluteUrl(actor!.avatarUrl),
            initials: actor == null
                ? '?'
                : actor.name.characters.first.toUpperCase(),
            icon: actor == null ? visual.icon : null,
            accent: visual.color,
            size: 42,
            badge: unread
                ? BreathingGoldDot(size: 9, color: visual.color)
                : null,
          ),
          const SizedBox(width: 13),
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
                    fontSize: 13.5,
                    height: 1.25,
                    fontWeight: unread ? FontWeight.w700 : FontWeight.w500,
                    color: isWarning ? DnkColors.danger : DnkColors.textPrimary,
                  ),
                ),
                if (notification.body.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(
                    notification.body,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: 'BeVietnamPro',
                      fontSize: 12,
                      height: 1.4,
                      color: isWarning
                          ? DnkColors.danger.withValues(alpha: 0.85)
                          : DnkColors.textSecondary,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 10),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            mainAxisSize: MainAxisSize.min,
            children: [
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
              const SizedBox(height: 6),
              if (_hasDestination(notification))
                Icon(
                  Icons.chevron_right_rounded,
                  size: 14,
                  color: DnkColors.textTertiary.withValues(alpha: 0.6),
                )
              else
                const SizedBox(height: 14),
            ],
          ),
        ],
      ),
    );
  }

  static bool _hasDestination(AppNotification notification) {
    final data = notification.data;
    return data['roomId'] is String ||
        data['userId'] is String ||
        data['actorId'] is String ||
        data['postId'] is String ||
        data['conversationId'] is String;
  }
}
