import 'package:flutter/material.dart';

import '../../../core/api/api_exception.dart';
import '../../../core/app_services.dart';
import '../../../core/models/models.dart';
import '../../../core/router/routes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/brand.dart';
import '../../../core/widgets/common.dart';
import '../../chat/dm_entry.dart';
import '../live_room_controller.dart';
import 'live_badge.dart';
import 'viewers_sheet.dart' show RoomManagerBadge;

/// Quick profile peek from the live room.
///
/// Reading the profile never touches the audio session: the mini-player keeps
/// playing behind the pushed profile route, and Back returns to the live room.
Future<void> showQuickProfileSheet(
  BuildContext context, {
  required User user,
  required LiveRoomController controller,
  int? seatIndex,
  bool canModerate = false,
}) {
  return DnkBottomSheet.show<void>(
    context,
    child: _QuickProfileSheet(
      user: user,
      controller: controller,
      seatIndex: seatIndex,
      canModerate: canModerate,
    ),
  );
}

class _QuickProfileSheet extends StatefulWidget {
  const _QuickProfileSheet({
    required this.user,
    required this.controller,
    this.seatIndex,
    this.canModerate = false,
  });

  final User user;
  final LiveRoomController controller;
  final int? seatIndex;
  final bool canModerate;

  @override
  State<_QuickProfileSheet> createState() => _QuickProfileSheetState();
}

class _QuickProfileSheetState extends State<_QuickProfileSheet> {
  late bool _following = widget.user.isFollowing;
  late double _peerVolume = widget.controller.peerVolume(widget.user.id);
  bool _busy = false;

  Future<void> _toggleFollow() async {
    if (_busy) return;
    setState(() => _busy = true);
    final api = context.api;
    try {
      final result = _following
          ? !(await api.unfollow(widget.user.id))
          : await api.follow(widget.user.id);
      if (!mounted) return;
      setState(() => _following = _following ? !result : result);
      Haptics.tap();
    } catch (e) {
      if (mounted) {
        showSnack(
          context,
          'Không cập nhật được theo dõi: ${ApiException.friendlyMessage(e)}',
          isError: true,
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _openProfile() {
    final navigator = Navigator.of(context);
    navigator.pop();
    AppNav.push(Routes.userProfile, args: widget.user.id);
  }

  @override
  Widget build(BuildContext context) {
    final user = widget.user;
    final controller = widget.controller;
    final isMe = user.id == controller.myId;
    final isManager = controller.isUserManager(user.id);
    final canModerateThis = widget.canModerate && controller.canModerateTarget(user.id);
    final canToggleManager = controller.isDj && !isMe && !controller.isUserDj(user.id);
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(22, 6, 22, 22),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                GoldText(
                  'Hồ sơ nhanh',
                  style: AppTheme.marcellus(13, color: DnkColors.gold),
                ),
                const Spacer(),
                IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close_rounded, size: 20),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Container(
              width: 78,
              height: 78,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: DnkColors.goldGradient,
                boxShadow: DnkColors.goldGlowShadow,
              ),
              child: Center(
                child: DnkAvatar(
                  imageUrl: user.avatarUrl,
                  initials: user.initials,
                  size: 68,
                ),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Flexible(
                  child: Text(
                    user.displayName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontFamily: 'BeVietnamPro',
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: DnkColors.textPrimary,
                    ),
                  ),
                ),
                if (isManager) ...[
                  const SizedBox(width: 6),
                  const RoomManagerBadge(fontSize: 10),
                ],
              ],
            ),
            Text(
              '@${user.username}',
              style: const TextStyle(fontSize: 12.5, color: DnkColors.textTertiary),
            ),
            if ((user.bio ?? '').trim().isNotEmpty) ...[
              const SizedBox(height: 10),
              Text(
                user.bio!,
                textAlign: TextAlign.center,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 13, height: 1.5, color: DnkColors.textSecondary),
              ),
            ],
            const SizedBox(height: 14),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: _Stat(label: 'Người theo dõi', value: '${user.followerCount}'),
                ),
                Expanded(
                  child: _Stat(label: 'Đang theo dõi', value: '${user.followingCount}'),
                ),
                Expanded(
                  child: _Stat(label: 'Cấp độ', value: 'Lv.${user.level}'),
                ),
              ],
            ),
            const SizedBox(height: 18),
            if (!isMe) ...[
              Container(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
                decoration: BoxDecoration(
                  color: DnkColors.surface2,
                  borderRadius: BorderRadius.circular(DnkRadius.md),
                  border: Border.all(color: DnkColors.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          _peerVolume <= 0.01
                              ? Icons.volume_off_rounded
                              : Icons.volume_up_rounded,
                          size: 16,
                          color: _peerVolume <= 0.01
                              ? DnkColors.danger
                              : DnkColors.goldBright,
                        ),
                        const SizedBox(width: 6),
                        const Expanded(
                          child: Text(
                            'Âm lượng riêng người này',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: DnkColors.textPrimary,
                            ),
                          ),
                        ),
                        Text(
                          _peerVolume <= 0.01
                              ? 'Đã tắt tiếng'
                              : '${(_peerVolume * 100).round()}%',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: _peerVolume <= 0.01
                                ? DnkColors.danger
                                : DnkColors.goldBright,
                          ),
                        ),
                        const SizedBox(width: 4),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                          tooltip: _peerVolume <= 0.01 ? 'Bật tiếng' : 'Tắt tiếng riêng',
                          icon: Icon(
                            _peerVolume <= 0.01
                                ? Icons.hearing_rounded
                                : Icons.hearing_disabled_rounded,
                            size: 16,
                            color: DnkColors.textSecondary,
                          ),
                          onPressed: () {
                            final next = _peerVolume <= 0.01 ? 1.0 : 0.0;
                            setState(() => _peerVolume = next);
                            widget.controller.setPeerVolume(user.id, next);
                          },
                        ),
                      ],
                    ),
                    SliderTheme(
                      data: SliderTheme.of(context).copyWith(
                        trackHeight: 3,
                        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
                        overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
                      ),
                      child: Slider(
                        value: _peerVolume.clamp(0.0, 1.5),
                        min: 0.0,
                        max: 1.5,
                        divisions: 15,
                        activeColor: DnkColors.goldBright,
                        onChanged: (v) {
                          setState(() => _peerVolume = v);
                          widget.controller.setPeerVolume(user.id, v);
                        },
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
            ],
            if (!isMe)
              SizedBox(
                width: double.infinity,
                child: _following
                    ? SecondaryButton(
                        label: 'Đang theo dõi',
                        icon: Icons.check_rounded,
                        onPressed: _busy ? null : _toggleFollow,
                      )
                    : PrimaryButton(
                        label: 'Theo dõi',
                        icon: Icons.person_add_alt_1_rounded,
                        loading: _busy,
                        onPressed: _toggleFollow,
                      ),
              ),
            const SizedBox(height: 10),
            if (!isMe) ...[
              SizedBox(
                width: double.infinity,
                child: SecondaryButton(
                  label: 'Nhắn tin',
                  icon: Icons.chat_bubble_outline_rounded,
                  // Keep this sheet open underneath: the DM route is pushed on
                  // top so Back returns to the profile peek (and the live audio
                  // keeps playing).
                  onPressed: () => openDmWithUser(context, userId: user.id, displayName: user.displayName),
                ),
              ),
              const SizedBox(height: 10),
            ],
            SizedBox(
              width: double.infinity,
              child: SecondaryButton(
                label: 'Xem trang cá nhân',
                icon: Icons.open_in_new_rounded,
                onPressed: _openProfile,
              ),
            ),
            if (canToggleManager) ...[
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: SecondaryButton(
                  label: isManager
                      ? 'Gỡ quyền Quản lý phòng'
                      : (controller.managerIds.length >= 3
                          ? 'Đã đủ 3/3 Quản lý phòng'
                          : 'Chỉ định làm Quản lý phòng (${controller.managerIds.length}/3)'),
                  icon: isManager ? Icons.remove_moderator_outlined : Icons.shield_outlined,
                  onPressed: (!isManager && controller.managerIds.length >= 3)
                      ? null
                      : () async {
                          final ok = isManager
                              ? await controller.removeManager(user.id)
                              : await controller.appointManager(user.id);
                          if (ok && mounted) setState(() {});
                        },
                ),
              ),
            ],
            if (canModerateThis || !isMe) ...[
              const SizedBox(height: 4),
              TextButton.icon(
                onPressed: () {
                  Navigator.of(context).pop();
                  AppNav.push(
                    Routes.report,
                    args: ReportArgs(targetType: 'user', targetId: user.id, targetLabel: user.displayName),
                  );
                },
                icon: const Icon(Icons.flag_outlined, size: 16, color: DnkColors.textTertiary),
                label: const Text(
                  'Báo cáo người dùng',
                  style: TextStyle(fontSize: 12.5, color: DnkColors.textTertiary),
                ),
              ),
            ],
            if (canModerateThis) _moderation(context),
          ],
        ),
      ),
    );
  }

  Widget _moderation(BuildContext context) {
    final controller = widget.controller;
    final seatIndex = widget.seatIndex;
    final onSeat = seatIndex != null && controller.seats.any((s) => s.index == seatIndex && s.state == 'occupied');
    return Column(
      children: [
        const Divider(height: 22),
        Row(
          children: [
            if (onSeat)
              Expanded(
                child: SecondaryButton(
                  label: 'Gỡ khỏi ghế',
                  icon: Icons.person_remove_alt_1_rounded,
                  onPressed: () async {
                    Navigator.of(context).pop();
                    await controller.removeFromSeat(seatIndex);
                  },
                ),
              ),
            if (onSeat) const SizedBox(width: 10),
            Expanded(
              child: SecondaryButton(
                label: 'Mời ra',
                icon: Icons.logout_rounded,
                danger: true,
                onPressed: () async {
                  Navigator.of(context).pop();
                  final confirmed = await confirmDialog(
                    context,
                    title: 'Mời ra khỏi phòng?',
                    message: 'Người dùng sẽ bị ngắt khỏi phòng Live ngay lập tức.',
                    confirmLabel: 'Mời ra',
                    destructive: true,
                  );
                  if (confirmed) await controller.kickUser(widget.user.id);
                },
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        SizedBox(
          width: double.infinity,
          child: SecondaryButton(
            label: 'Mời ra + Cấm',
            icon: Icons.block_rounded,
            danger: true,
            onPressed: () async {
              Navigator.of(context).pop();
              final confirmed = await confirmDialog(
                context,
                title: 'Cấm người dùng?',
                message: 'Tài khoản này sẽ không thể tham gia phòng của bạn nữa.',
                confirmLabel: 'Cấm',
                destructive: true,
              );
              if (confirmed) await controller.kickUser(widget.user.id, ban: true);
            },
          ),
        ),
        if (seatIndex != null) const SizedBox.shrink(),
        const SizedBox(height: 8),
        SizedBox(
          width: double.infinity,
          child: SecondaryButton(
            label: 'Tắt/Bật micro người này',
            icon: Icons.mic_off_rounded,
            onPressed: () async {
              Navigator.of(context).pop();
              final muted = controller.seats
                  .where((s) => s.user?.id == widget.user.id)
                  .map((s) => s.micMuted)
                  .fold<bool>(false, (a, b) => a || b);
              await controller.muteUser(widget.user.id, !muted);
            },
          ),
        ),
      ],
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Text(
          value,
          style: const TextStyle(
            fontFamily: 'BeVietnamPro',
            fontSize: 16,
            fontWeight: FontWeight.w700,
            color: DnkColors.goldBright,
          ),
        ),
        const SizedBox(height: 2),
        Text(label, style: const TextStyle(fontSize: 10.5, color: DnkColors.textTertiary)),
      ],
    );
  }
}

/// Fallback badge for the viewer list sheet header.
Widget viewerCountHeader(int count) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const LiveBadge(label: 'LIVE'),
        const SizedBox(width: 8),
        Text(
          '$count người đang nghe',
          style: const TextStyle(fontSize: 13, color: DnkColors.textSecondary),
        ),
      ],
    );
