import 'package:flutter/material.dart';

import '../../../core/models/models.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/brand.dart';
import '../../../core/widgets/common.dart';
import '../live_room_controller.dart';
import 'mic_queue_sheet.dart';
import 'viewers_sheet.dart' show RoomManagerBadge;

/// DJ moderation panel — the real controls for a live room:
///
///  * mute / unmute a guest microphone (`POST /rooms/:id/mute-user`),
///  * lower a guest from a seat (`POST /rooms/:id/seats/:index/remove`),
///  * lock chat / listen-only mode (`/rooms/:id/moderate` via
///    [LiveProApi.setModeration]).
///
/// Mute/lower use the existing, always-available endpoints. The lock switches
/// are only shown when the backend answered `GET /rooms/:id/moderation`; a 404
/// shows a truthful note instead of a fake toggle.
Future<void> showModerationSheet(BuildContext context, {required LiveRoomController controller}) {
  return DnkBottomSheet.show<void>(
    context,
    child: _ModerationSheet(controller: controller),
  );
}

class _ModerationSheet extends StatelessWidget {
  const _ModerationSheet({required this.controller});

  final LiveRoomController controller;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.8),
        child: AnimatedBuilder(
          animation: controller,
          builder: (context, _) {
            final guests = controller.seats.where((s) => s.isOccupied && s.user != null).toList();
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 4, 10, 4),
                  child: Row(
                    children: [
                      GoldText(
                        'Quản lý phòng',
                        style: const TextStyle(fontFamily: 'Playfair', fontSize: 13, letterSpacing: 2.4),
                      ),
                      const Spacer(),
                      IconButton(
                        onPressed: () => controller.refreshLivePro(),
                        icon: const Icon(Icons.refresh_rounded, size: 19),
                        tooltip: 'Đồng bộ trạng thái',
                      ),
                      IconButton(
                        onPressed: () => Navigator.of(context).pop(),
                        icon: const Icon(Icons.close_rounded, size: 20),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                Flexible(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _sectionTitle('Chế độ phòng'),
                        if (controller.moderationAvailable) ...[
                          _ModerationSwitch(
                            icon: Icons.forum_outlined,
                            title: 'Khoá chat',
                            subtitle: 'Người nghe không thể gửi tin nhắn hoặc ảnh.',
                            value: controller.isChatLocked,
                            onChanged: (value) => controller.setChatLocked(value),
                          ),
                          _ModerationSwitch(
                            icon: Icons.hearing_rounded,
                            title: 'Chế độ chỉ nghe',
                            subtitle: 'Tạm khoá micro và hàng chờ — phòng chỉ phát nhạc.',
                            value: controller.isListenOnly,
                            onChanged: (value) => controller.setListenOnly(value),
                          ),
                        ] else
                          _UnavailableNote(
                            text: controller.liveProProbed
                                ? 'Máy chủ chưa hỗ trợ khoá chat / chỉ nghe. Bạn vẫn có thể tắt micro và hạ ghế bên dưới.'
                                : 'Đang đồng bộ trạng thái phòng…',
                            onRetry: () => controller.refreshLivePro(),
                          ),
                        const SizedBox(height: 18),
                        _sectionTitle('Người đang ngồi ghế'),
                        if (guests.isEmpty)
                          const EmptyState(
                            compact: true,
                            icon: Icons.event_seat_outlined,
                            title: 'Chưa có ai trên ghế',
                            message: 'Khi người nghe lên ghế, bạn có thể tắt micro hoặc hạ ghế tại đây.',
                          )
                        else
                          for (final seat in guests)
                            _GuestTile(
                              controller: controller,
                              seat: seat,
                            ),
                        const SizedBox(height: 14),
                        _sectionTitle('Hàng chờ micro'),
                        _QueueSummary(controller: controller),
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

  Widget _sectionTitle(String text) => Padding(
        padding: const EdgeInsets.only(bottom: 8, top: 4),
        child: Text(
          text.toUpperCase(),
          style: const TextStyle(
            fontFamily: 'BeVietnamPro',
            fontSize: 10.5,
            fontWeight: FontWeight.w700,
            letterSpacing: 1.2,
            color: DnkColors.textTertiary,
          ),
        ),
      );
}

class _ModerationSwitch extends StatelessWidget {
  const _ModerationSwitch({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: DnkColors.surface2,
        borderRadius: BorderRadius.circular(DnkRadius.md),
        border: Border.all(color: value ? DnkColors.gold.withValues(alpha: 0.45) : DnkColors.borderSoft),
      ),
      child: SwitchListTile.adaptive(
        value: value,
        onChanged: onChanged,
        activeThumbColor: DnkColors.gold,
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
        secondary: Icon(icon, size: 20, color: value ? DnkColors.gold : DnkColors.textSecondary),
        title: Text(title, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
        subtitle: Text(subtitle, style: const TextStyle(fontSize: 11.5, height: 1.35)),
      ),
    );
  }
}

class _UnavailableNote extends StatelessWidget {
  const _UnavailableNote({required this.text, required this.onRetry});

  final String text;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: DnkColors.surface2,
        borderRadius: BorderRadius.circular(DnkRadius.md),
        border: Border.all(color: DnkColors.borderSoft),
      ),
      child: Row(
        children: [
          const Icon(Icons.info_outline_rounded, size: 18, color: DnkColors.textTertiary),
          const SizedBox(width: 8),
          Expanded(
            child: Text(text, style: const TextStyle(fontSize: 12, height: 1.45, color: DnkColors.textSecondary)),
          ),
          TextButton(onPressed: onRetry, child: const Text('Thử lại', style: TextStyle(fontSize: 12))),
        ],
      ),
    );
  }
}

class _GuestTile extends StatelessWidget {
  const _GuestTile({required this.controller, required this.seat});

  final LiveRoomController controller;
  final Seat seat;

  @override
  Widget build(BuildContext context) {
    final user = seat.user;
    if (user == null) return const SizedBox.shrink();
    final muted = seat.micMuted;
    final isMe = user.id == controller.myId;
    final isManager = controller.isUserManager(user.id);
    final canAct = controller.canModerateTarget(user.id);
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(10, 8, 6, 8),
      decoration: BoxDecoration(
        color: DnkColors.surface2,
        borderRadius: BorderRadius.circular(DnkRadius.md),
        border: Border.all(color: DnkColors.borderSoft),
      ),
      child: Row(
        children: [
          DnkAvatar(imageUrl: user.avatarUrl, initials: user.initials, size: 36),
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
                        style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
                      ),
                    ),
                    if (isMe) ...[
                      const SizedBox(width: 5),
                      const Text('(bạn)', style: TextStyle(fontSize: 10.5, color: DnkColors.textTertiary)),
                    ],
                    if (isManager) ...[
                      const SizedBox(width: 5),
                      const RoomManagerBadge(fontSize: 8.5),
                    ],
                  ],
                ),
                const SizedBox(height: 2),
                Row(
                  children: [
                    Icon(muted ? Icons.mic_off_rounded : Icons.mic_rounded, size: 12, color: muted ? DnkColors.textTertiary : DnkColors.success),
                    const SizedBox(width: 4),
                    Text(
                      'Ghế ${seat.index + 1} · ${muted ? 'đang tắt micro' : 'đang bật micro'}',
                      style: const TextStyle(fontSize: 10.5, color: DnkColors.textTertiary),
                    ),
                  ],
                ),
              ],
            ),
          ),
          if (canAct) ...[
            IconButton(
              tooltip: muted ? 'Bật micro' : 'Tắt micro',
              visualDensity: VisualDensity.compact,
              onPressed: () => controller.muteUser(user.id, !muted),
              icon: Icon(
                muted ? Icons.mic_rounded : Icons.mic_off_rounded,
                size: 19,
                color: muted ? DnkColors.success : DnkColors.gold,
              ),
            ),
            IconButton(
              tooltip: 'Hạ khỏi ghế',
              visualDensity: VisualDensity.compact,
              onPressed: () async {
                final confirmed = await confirmDialog(
                  context,
                  title: 'Hạ ${user.displayName} khỏi ghế?',
                  message: 'Người này sẽ trở lại làm người nghe.',
                  confirmLabel: 'Hạ ghế',
                  destructive: true,
                );
                if (confirmed) await controller.removeFromSeat(seat.index);
              },
              icon: const Icon(Icons.person_remove_alt_1_rounded, size: 19, color: DnkColors.danger),
            ),
          ],
        ],
      ),
    );
  }
}

class _QueueSummary extends StatelessWidget {
  const _QueueSummary({required this.controller});

  final LiveRoomController controller;

  @override
  Widget build(BuildContext context) {
    final waiting = controller.queueWaitingCount;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: DnkColors.surface2,
        borderRadius: BorderRadius.circular(DnkRadius.md),
        border: Border.all(color: DnkColors.borderSoft),
      ),
      child: Row(
        children: [
          const Icon(Icons.queue_music_rounded, size: 20, color: DnkColors.gold),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              controller.queueAvailable
                  ? (waiting == 0 ? 'Hàng chờ đang trống.' : '$waiting người đang chờ lên ghế.')
                  : 'Hàng chờ chưa khả dụng trên máy chủ này.',
              style: const TextStyle(fontSize: 12.5, height: 1.4, color: DnkColors.textSecondary),
            ),
          ),
          if (controller.queueAvailable)
            TextButton(
              onPressed: () {
                Navigator.of(context).pop();
                showMicQueueSheet(context, controller: controller);
              },
              child: const Text('Mở', style: TextStyle(fontSize: 12.5)),
            ),
        ],
      ),
    );
  }
}
