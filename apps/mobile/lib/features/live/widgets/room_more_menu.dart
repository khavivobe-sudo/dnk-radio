import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/app_services.dart';
import '../../../core/platform/live_pip.dart';
import '../../../core/state/app_settings.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/brand.dart';
import '../../../core/widgets/common.dart';
import '../../../services/audio/media_engine_adapter.dart';
import '../live_room_controller.dart';
import '../v6_highload_room_engine.dart';
import '../../settings/report_page.dart' show showQuickReportSheet;
import 'gift_leaderboard_sheet.dart';
import 'mic_queue_sheet.dart';
import 'moderation_sheet.dart';
import 'quick_profile_sheet.dart';
import 'room_history_sheet.dart';
import 'room_share_sheet.dart';
import 'schedule_sheet.dart';
import 'viewers_sheet.dart';

/// The `...` overflow menu of the live room.
///
/// Moderation controls are strictly scoped to the Room Host (DJ) and
/// DJ-appointed Room Managers (`controller.canModerate`).
Future<void> showRoomMoreMenu(BuildContext context, {required LiveRoomController controller}) {
  return DnkBottomSheet.show<void>(
    context,
    child: _RoomMoreMenuSheet(controller: controller),
  );
}

class _RoomMoreMenuSheet extends StatefulWidget {
  const _RoomMoreMenuSheet({required this.controller});

  final LiveRoomController controller;

  @override
  State<_RoomMoreMenuSheet> createState() => _RoomMoreMenuSheetState();
}

class _RoomMoreMenuSheetState extends State<_RoomMoreMenuSheet> {
  late bool _joinNotice = widget.controller.joinNotice;
  bool _noticeBusy = false;
  late bool _speaker = widget.controller.speakerOn;

  LiveRoomController get _c => widget.controller;

  void _closeThen(VoidCallback action) {
    Navigator.of(context).pop();
    action();
  }

  Future<void> _toggleSpeaker(bool value) async {
    setState(() => _speaker = value);
    await _c.setSpeakerOn(value);
    if (!mounted) return;
    setState(() => _speaker = _c.speakerOn);
    if (_c.speakerOn != value) {
      showSnack(context, 'Thiết bị không đổi được loa ra.', isError: true);
    }
  }

  Future<void> _toggleJoinNotice(bool value) async {
    setState(() {
      _joinNotice = value;
      _noticeBusy = true;
    });
    final actual = await _c.setJoinNotice(value);
    if (!mounted) return;
    setState(() {
      _joinNotice = actual;
      _noticeBusy = false;
    });
  }

  /// Enters Android picture-in-picture with the room's own aspect ratio, so the
  /// floating window is shaped like the device rather than letterboxed.
  Future<void> _enterPip(BuildContext context) async {
    final size = MediaQuery.sizeOf(context);
    final ok = await LivePip.instance.enter(
      width: size.width.round().clamp(1, 1000),
      height: size.height.round().clamp(1, 1000),
    );
    if (!ok) {
      AppNav.snack('Thiết bị này không hỗ trợ cửa sổ nổi.', isError: true);
    }
  }

  Future<void> _endRoom() async {
    final confirmed = await confirmDialog(
      context,
      title: 'Kết thúc phòng Live?',
      message: 'Mọi người sẽ được thông báo phòng đã kết thúc.',
      confirmLabel: 'Kết thúc',
      destructive: true,
    );
    if (!confirmed || !mounted) return;
    Navigator.of(context).pop();
    await _c.endRoom();
  }

  /// Badge: DJ sees the waiting count, a listener sees their live queue position.
  Widget? _queueBadge() {
    if (_c.isInQueue) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
        decoration: BoxDecoration(
          color: DnkColors.gold.withValues(alpha: 0.16),
          borderRadius: BorderRadius.circular(DnkRadius.pill),
          border: Border.all(color: DnkColors.gold.withValues(alpha: 0.4)),
        ),
        child: Text(
          '#${_c.myQueuePosition}',
          style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: DnkColors.goldBright),
        ),
      );
    }
    if (_c.canModerate && _c.queueWaitingCount > 0) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
        decoration: const BoxDecoration(color: DnkColors.live, shape: BoxShape.circle),
        child: Text(
          '${_c.queueWaitingCount}',
          style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: Colors.white),
        ),
      );
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final isDj = _c.isDj;
    final canModerate = _c.canModerate;
    final requests = _c.pendingRequestCount;
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 12, 2),
              child: Row(
                children: [
                  GoldText('Tuỳ chọn', style: AppTheme.marcellus(13, color: DnkColors.gold)),
                  const Spacer(),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded, size: 20),
                  ),
                ],
              ),
            ),
            _ActionTile(
              icon: Icons.people_alt_rounded,
              label: 'Người đang nghe',
              trailing: Text(
                '${_c.viewerCount}',
                style: const TextStyle(fontSize: 12.5, color: DnkColors.textTertiary),
              ),
              onTap: () => _closeThen(() => showViewersSheet(context, controller: _c)),
            ),
            if (canModerate)
              _ActionTile(
                icon: Icons.how_to_reg_rounded,
                label: 'Yêu cầu lên ghế',
                trailing: requests > 0
                    ? Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                        decoration: const BoxDecoration(color: DnkColors.live, shape: BoxShape.circle),
                        child: Text(
                          '$requests',
                          style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: Colors.white),
                        ),
                      )
                    : null,
                onTap: () => _closeThen(() => showSeatRequestsSheet(context, controller: _c)),
              ),
            if (isDj)
              SwitchListTile.adaptive(
                value: _joinNotice,
                onChanged: _noticeBusy ? null : _toggleJoinNotice,
                activeThumbColor: DnkColors.gold,
                dense: true,
                contentPadding: const EdgeInsets.symmetric(horizontal: 20),
                secondary: const Icon(Icons.campaign_outlined, size: 20, color: DnkColors.gold),
                title: const Text('Thông báo tham gia phòng', style: TextStyle(fontSize: 13.5)),
                subtitle: const Text(
                  'Chỉ chủ phòng (DJ) đổi được',
                  style: TextStyle(fontSize: 11, color: DnkColors.textTertiary),
                ),
              ),
            // Android only, and only where the OS supports PiP: float the room
            // over other apps. The home swipe does the same on Android 12+, so
            // this is the explicit route for older devices and for users who
            // never discover the swipe.
            if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android)
              _ActionTile(
                icon: Icons.picture_in_picture_alt_rounded,
                label: 'Thu nhỏ cửa sổ nổi',
                onTap: () => _closeThen(() => _enterPip(context)),
              ),
            _ActionTile(
              icon: Icons.ios_share_rounded,
              label: 'Chia sẻ phòng',
              onTap: () => _closeThen(() => showRoomShareSheet(context, controller: _c)),
            ),
            // Output routing. A radio room defaults to the loudspeaker; a
            // listener in a quiet room can move it to the earpiece without
            // leaving the room. Hidden where the platform cannot switch.
            if (_c.canSwitchSpeaker)
              SwitchListTile.adaptive(
                value: _speaker,
                onChanged: _toggleSpeaker,
                activeThumbColor: DnkColors.gold,
                dense: true,
                contentPadding: const EdgeInsets.symmetric(horizontal: 20),
                secondary: Icon(
                  _speaker ? Icons.volume_up_rounded : Icons.phone_in_talk_rounded,
                  size: 20,
                  color: DnkColors.gold,
                ),
                title: const Text('Nghe qua loa ngoài', style: TextStyle(fontSize: 13.5)),
                subtitle: Text(
                  _speaker ? 'Đang phát qua loa ngoài' : 'Đang phát qua loa tai',
                  style: const TextStyle(fontSize: 11, color: DnkColors.textTertiary),
                ),
              ),
            // ---- LIVE-PRO (wave 2): queue, moderation, schedule, gifts, history
            _ActionTile(
              icon: Icons.queue_music_rounded,
              label: 'Hàng chờ micro',
              trailing: _queueBadge(),
              onTap: () => _closeThen(() => showMicQueueSheet(context, controller: _c)),
            ),
            if (canModerate)
              _ActionTile(
                icon: Icons.shield_outlined,
                label: 'Quản lý phòng',
                trailing: (_c.isChatLocked || _c.isListenOnly)
                    ? const Icon(Icons.lock_rounded, size: 16, color: DnkColors.gold)
                    : null,
                onTap: () => _closeThen(() => showModerationSheet(context, controller: _c)),
              ),
            _ActionTile(
              icon: Icons.event_available_rounded,
              label: 'Lịch phát sóng',
              trailing: _c.upcomingSchedules.isEmpty
                  ? null
                  : Text(
                      '${_c.upcomingSchedules.length}',
                      style: const TextStyle(fontSize: 12.5, color: DnkColors.gold),
                    ),
              onTap: () => _closeThen(() => showScheduleSheet(context, controller: _c)),
            ),
            _ActionTile(
              icon: Icons.emoji_events_outlined,
              label: 'Bảng quà tặng',
              onTap: () => _closeThen(() => showGiftLeaderboardSheet(context, controller: _c)),
            ),
            Builder(
              builder: (ctx) {
                final settings = ctx.watch<AppSettings?>();
                if (settings == null) return const SizedBox.shrink();
                return SwitchListTile.adaptive(
                  value: settings.giftSfxEnabled,
                  onChanged: (v) => unawaited(settings.setGiftSfx(v)),
                  activeThumbColor: DnkColors.gold,
                  dense: true,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 20),
                  secondary: Icon(
                    settings.giftSfxEnabled ? Icons.music_note_rounded : Icons.music_off_rounded,
                    size: 20,
                    color: DnkColors.gold,
                  ),
                  title: const Text('Âm thanh quà tặng', style: TextStyle(fontSize: 13.5)),
                  subtitle: Text(
                    settings.giftSfxEnabled ? 'Đang bật tiếng hiệu ứng quà' : 'Đã tắt tiếng quà, chỉ xem hiệu ứng',
                    style: const TextStyle(fontSize: 11, color: DnkColors.textTertiary),
                  ),
                );
              },
            ),
            _ActionTile(
              icon: Icons.headset_mic_rounded,
              label: 'Chọn nguồn Micro (Tai nghe / Bluetooth)',
              onTap: () => _closeThen(
                () => showModalBottomSheet<void>(
                  context: context,
                  backgroundColor: DnkColors.surface,
                  builder: (_) => MicInputSelectorSheet(
                    router: _c.audioDeviceRouter,
                    onDeviceSelected: () => unawaited(_c.refreshAudioInput()),
                  ),
                ),
              ),
            ),
            if (isDj)
              _ActionTile(
                icon: Icons.tune_rounded,
                label: 'Bàn trộn DJ Soundboard & Opus Stereo 128k',
                onTap: () => _closeThen(
                  () => showModalBottomSheet<void>(
                    context: context,
                    backgroundColor: DnkColors.surface,
                    builder: (_) => DjSoundboardSheet(
                      currentMode: _c.broadcastMode,
                      onModeChanged: (m) {
                        _c.setAudioBroadcastMode(m);
                        Navigator.of(context).maybePop();
                      },
                      onTriggerFx: (fx) => _c.triggerSoundboardFx(fx),
                    ),
                  ),
                ),
              ),
            _ActionTile(
              icon: Icons.extension_rounded,
              label: 'Mini-game Nối từ đêm khuya',
              onTap: () => _closeThen(() => _openWordChainDialog(context, _c)),
            ),
            _ActionTile(
              icon: Icons.bedtime_outlined,
              label: 'Hẹn giờ tắt âm khi ngủ',
              trailing: _c.sleepTimer.isActive
                  ? Text(
                      '${(_c.sleepTimer.remainingSeconds / 60).ceil()}p',
                      style: const TextStyle(fontSize: 12, color: DnkColors.goldBright),
                    )
                  : null,
              onTap: () => _closeThen(() => _openSleepTimerSheet(context, _c)),
            ),
            _ActionTile(
              icon: Icons.history_rounded,
              label: 'Lịch sử phòng',
              onTap: () => _closeThen(() => showRoomHistorySheet(context, controller: _c)),
            ),
            _ActionTile(
              icon: Icons.flag_outlined,
              label: 'Báo cáo phòng Live',
              danger: true,
              onTap: () {
                final hostContext = Navigator.of(context).context;
                Navigator.of(context).pop();
                showQuickReportSheet(
                  hostContext,
                  targetType: 'room',
                  targetId: _c.roomId,
                  targetLabel: _c.room?.title,
                );
              },
            ),
            if (isDj)
              _ActionTile(
                icon: Icons.stop_circle_rounded,
                label: 'Kết thúc phòng Live',
                danger: true,
                onTap: _endRoom,
              ),
            if (!isDj) ...[
              const Divider(height: 16),
              _ActionTile(
                icon: Icons.logout_rounded,
                label: 'Rời phòng',
                danger: true,
                onTap: () async {
                  Navigator.of(context).pop();
                  await context.dnk.miniPlayer.leaveRoom();
                },
              ),
            ],
            const SizedBox(height: 14),
          ],
        ),
      ),
    );
  }
}

class _ActionTile extends StatelessWidget {
  const _ActionTile({
    required this.icon,
    required this.label,
    this.onTap,
    this.danger = false,
    this.trailing,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final bool danger;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final color = danger ? DnkColors.danger : DnkColors.textPrimary;
    return ListTile(
      onTap: onTap,
      contentPadding: const EdgeInsets.symmetric(horizontal: 20),
      leading: Icon(icon, size: 21, color: danger ? DnkColors.danger : DnkColors.gold),
      title: Text(
        label,
        style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: color),
      ),
      trailing: trailing,
    );
  }
}

/// DJ-only bottom sheet for pending seat requests (accept / decline).
Future<void> showSeatRequestsSheet(BuildContext context, {required LiveRoomController controller}) {
  return DnkBottomSheet.show<void>(
    context,
    child: _SeatRequestsSheet(controller: controller),
  );
}

class _SeatRequestsSheet extends StatefulWidget {
  const _SeatRequestsSheet({required this.controller});

  final LiveRoomController controller;

  @override
  State<_SeatRequestsSheet> createState() => _SeatRequestsSheetState();
}

class _SeatRequestsSheetState extends State<_SeatRequestsSheet> {
  late List<SeatRequest> _requests = widget.controller.pendingSeatRequests;

  Future<void> _accept(SeatRequest request) async {
    setState(() => _requests = _requests.where((r) => r != request).toList());
    await widget.controller.acceptSeatRequest(request);
    if (!mounted) return;
    setState(() => _requests = widget.controller.pendingSeatRequests);
    if (_requests.isEmpty) Navigator.of(context).pop();
  }

  Future<void> _decline(SeatRequest request) async {
    setState(() => _requests = _requests.where((r) => r != request).toList());
    await widget.controller.declineSeatRequest(request);
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 12, 4),
              child: Row(
                children: [
                  GoldText('Yêu cầu lên ghế', style: AppTheme.marcellus(13, color: DnkColors.gold)),
                  const Spacer(),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded, size: 20),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Flexible(
              child: _requests.isEmpty
                  ? const EmptyState(
                      compact: true,
                      icon: Icons.how_to_reg_rounded,
                      title: 'Chưa có yêu cầu nào',
                      message: 'Khi có người xin lên ghế, yêu cầu sẽ xuất hiện ở đây.',
                    )
                  : ListView.builder(
                      shrinkWrap: true,
                      padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
                      itemCount: _requests.length,
                      itemBuilder: (context, index) {
                        final request = _requests[index];
                        return ListTile(
                          contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                          leading: DnkAvatar(
                            imageUrl: request.user.avatarUrl,
                            initials: request.user.initials,
                            size: 40,
                          ),
                          title: Text(
                            request.user.displayName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                          ),
                          subtitle: Text(
                            'Ghế ${request.seatIndex + 1} · @${request.user.username}',
                            style: const TextStyle(fontSize: 11.5),
                          ),
                          onTap: () {
                            Navigator.of(context).pop();
                            showQuickProfileSheet(
                              context,
                              user: request.user,
                              controller: widget.controller,
                              seatIndex: request.seatIndex,
                              canModerate: true,
                            );
                          },
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                tooltip: 'Từ chối',
                                onPressed: () => _decline(request),
                                icon: const Icon(Icons.close_rounded, size: 20, color: DnkColors.textTertiary),
                              ),
                              IconButton(
                                tooltip: 'Đồng ý',
                                onPressed: () => _accept(request),
                                icon: const Icon(Icons.check_rounded, size: 22, color: DnkColors.gold),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}


Future<void> _openWordChainDialog(
  BuildContext context,
  LiveRoomController controller,
) async {
  final ctrl = TextEditingController();
  final phrase = await showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: DnkColors.surface2,
      title: const Text('Mini-game Nối từ đêm khuya'),
      content: TextField(
        controller: ctrl,
        maxLength: 40,
        decoration: const InputDecoration(
          labelText: 'Nhập cụm từ tiếng Việt 2 tiếng (VD: đêm khuya)',
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(),
          child: const Text('Đóng'),
        ),
        ElevatedButton(
          onPressed: () => Navigator.of(ctx).pop(ctrl.text.trim()),
          child: const Text('Gửi từ nối'),
        ),
      ],
    ),
  );
  ctrl.dispose();
  if (phrase != null && phrase.isNotEmpty) {
    await controller.submitWordChain(phrase);
  }
}

Future<void> _openSleepTimerSheet(
  BuildContext context,
  LiveRoomController controller,
) async {
  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: DnkColors.surface,
    builder: (ctx) => SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Hẹn giờ tắt âm thanh khi ngủ',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 6),
            const Text(
              'Tự động tắt âm phòng Live khi hết giờ để bạn ngủ ngon không lo tốn pin.',
              style: TextStyle(fontSize: 12, color: DnkColors.textTertiary),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final mins in const [15, 30, 45, 60])
                  ActionChip(
                    avatar: const Icon(Icons.bedtime_rounded, size: 16),
                    label: Text('$mins phút'),
                    onPressed: () {
                      controller.sleepTimer.startMinutes(mins);
                      Navigator.of(ctx).pop();
                      AppNav.snack('Đã hẹn giờ tắt âm sau $mins phút.');
                    },
                  ),
                if (controller.sleepTimer.isActive)
                  ActionChip(
                    avatar: const Icon(Icons.close_rounded, size: 16),
                    label: const Text('Tắt hẹn giờ'),
                    onPressed: () {
                      controller.sleepTimer.cancel();
                      Navigator.of(ctx).pop();
                      AppNav.snack('Đã huỷ hẹn giờ ngủ.');
                    },
                  ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}
