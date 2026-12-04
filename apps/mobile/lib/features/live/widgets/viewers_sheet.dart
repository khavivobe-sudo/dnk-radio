import 'package:flutter/material.dart';

import '../../../core/models/models.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/brand.dart';
import '../../../core/widgets/common.dart';
import '../live_room_controller.dart';
import 'quick_profile_sheet.dart';

/// The “who is listening” sheet, opened from the viewer-count pill.
Future<void> showViewersSheet(BuildContext context, {required LiveRoomController controller}) {
  return DnkBottomSheet.show<void>(
    context,
    child: _ViewersSheet(controller: controller),
  );
}

class _ViewersSheet extends StatefulWidget {
  const _ViewersSheet({required this.controller});

  final LiveRoomController controller;

  @override
  State<_ViewersSheet> createState() => _ViewersSheetState();
}

class _ViewersSheetState extends State<_ViewersSheet> {
  late Future<List<User>> _future;

  @override
  void initState() {
    super.initState();
    _future = widget.controller.fetchViewers();
  }

  void _reload() {
    setState(() => _future = widget.controller.fetchViewers());
  }

  Future<void> _invite(User user, BuildContext tileContext) async {
    final emptySeat = widget.controller.seats.where((s) => s.isEmpty).toList();
    if (emptySeat.isEmpty) {
      showSnack(tileContext, 'Tất cả ghế khách đều đã có người.', isError: true);
      return;
    }
    await widget.controller.inviteToSeat(emptySeat.first.index, user.id);
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.62),
        child: AnimatedBuilder(
          animation: controller,
          builder: (context, _) {
            final isDj = controller.isDj;
            final canModerateRoom = controller.canModerate;
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 6, 10, 6),
                  child: Row(
                    children: [
                      GoldText('Người đang nghe', style: AppTheme.marcellus(13, color: DnkColors.gold)),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(
                          color: DnkColors.surface3,
                          borderRadius: BorderRadius.circular(DnkRadius.pill),
                        ),
                        child: Text(
                          '${controller.viewerCount}',
                          style: const TextStyle(
                            fontFamily: 'BeVietnamPro',
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: DnkColors.goldBright,
                          ),
                        ),
                      ),
                      const Spacer(),
                      IconButton(
                        onPressed: _reload,
                        icon: const Icon(Icons.refresh_rounded, size: 20),
                        tooltip: 'Làm mới',
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                Flexible(
                  child: FutureBuilder<List<User>>(
                    future: _future,
                    builder: (context, snapshot) {
                      if (snapshot.connectionState == ConnectionState.waiting) {
                        return const Padding(
                          padding: EdgeInsets.symmetric(vertical: 40),
                          child: LoadingView(label: 'Đang tải người nghe…'),
                        );
                      }
                      final users = snapshot.data ?? const <User>[];
                      if (users.isEmpty) {
                        return const EmptyState(
                          compact: true,
                          icon: Icons.headphones_rounded,
                          title: 'Chưa có ai trong danh sách',
                          message: 'Chưa có thính giả nào hiển thị trong danh sách này.',
                        );
                      }
                      return ListView.separated(
                        shrinkWrap: true,
                        padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
                        itemCount: users.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 2),
                        itemBuilder: (context, index) {
                          final user = users[index];
                          final isUserManager = controller.isUserManager(user.id);
                          final isUserDj = controller.isUserDj(user.id);
                          final canModerateThis = controller.canModerateTarget(user.id);
                          final canToggleManager = isDj && !isUserDj && user.id != controller.myId;
                          return _ViewerTile(
                            user: user,
                            isManager: isUserManager,
                            canModerate: canModerateThis || canToggleManager,
                            onTap: () {
                              Navigator.of(context).pop();
                              showQuickProfileSheet(
                                context,
                                user: user,
                                controller: controller,
                                canModerate: canModerateThis,
                              );
                            },
                            onInvite: canModerateRoom && !isUserDj && user.id != controller.myId
                                ? () => _invite(user, context)
                                : null,
                            onToggleManager: canToggleManager
                                ? () async {
                                    if (isUserManager) {
                                      await controller.removeManager(user.id);
                                    } else {
                                      await controller.appointManager(user.id);
                                    }
                                  }
                                : null,
                            onKick: canModerateThis
                                ? () async {
                                    Navigator.of(context).pop();
                                    final confirmed = await confirmDialog(
                                      context,
                                      title: 'Mời ra khỏi phòng?',
                                      message: '${user.displayName} sẽ bị ngắt khỏi phòng Live.',
                                      confirmLabel: 'Mời ra',
                                      destructive: true,
                                    );
                                    if (confirmed) await controller.kickUser(user.id);
                                  }
                                : null,
                          );
                        },
                      );
                    },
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

class _ViewerTile extends StatelessWidget {
  const _ViewerTile({
    required this.user,
    required this.isManager,
    required this.canModerate,
    this.onTap,
    this.onInvite,
    this.onToggleManager,
    this.onKick,
  });

  final User user;
  final bool isManager;
  final bool canModerate;
  final VoidCallback? onTap;
  final VoidCallback? onInvite;
  final VoidCallback? onToggleManager;
  final VoidCallback? onKick;

  @override
  Widget build(BuildContext context) {
    final hasMenu = onInvite != null || onToggleManager != null || onKick != null;
    return ListTile(
      dense: true,
      onTap: onTap,
      contentPadding: const EdgeInsets.symmetric(horizontal: 8),
      leading: DnkAvatar(imageUrl: user.avatarUrl, initials: user.initials, size: 36),
      title: Row(
        children: [
          Flexible(
            child: Text(
              user.displayName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
            ),
          ),
          if (isManager) ...[
            const SizedBox(width: 6),
            const RoomManagerBadge(),
          ],
          if (user.isLive) ...[
            const SizedBox(width: 6),
            const LiveDot(size: 5),
          ],
        ],
      ),
      subtitle: Text('@${user.username}', style: const TextStyle(fontSize: 11.5)),
      trailing: canModerate && hasMenu
          ? PopupMenuButton<String>(
              icon: const Icon(Icons.more_vert_rounded, size: 18),
              color: DnkColors.surface2,
              onSelected: (value) {
                if (value == 'invite') onInvite?.call();
                if (value == 'manager') onToggleManager?.call();
                if (value == 'kick') onKick?.call();
              },
              itemBuilder: (context) => [
                if (onInvite != null)
                  const PopupMenuItem(value: 'invite', child: Text('Mời lên ghế', style: TextStyle(fontSize: 13.5))),
                if (onToggleManager != null)
                  PopupMenuItem(
                    value: 'manager',
                    child: Text(
                      isManager ? 'Gỡ quyền Quản lý' : 'Chỉ định Quản lý',
                      style: const TextStyle(fontSize: 13.5, color: DnkColors.goldBright),
                    ),
                  ),
                if (onKick != null)
                  const PopupMenuItem(
                    value: 'kick',
                    child: Text('Mời ra khỏi phòng', style: TextStyle(fontSize: 13.5, color: DnkColors.danger)),
                  ),
              ],
            )
          : null,
    );
  }
}

/// Subtle badge displayed on room managers appointed by the DJ.
class RoomManagerBadge extends StatelessWidget {
  const RoomManagerBadge({super.key, this.fontSize = 9.5});

  final double fontSize;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
      decoration: BoxDecoration(
        color: DnkColors.jade.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(DnkRadius.pill),
        border: Border.all(color: DnkColors.jade.withValues(alpha: 0.45)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.shield_outlined, size: fontSize + 1, color: DnkColors.jade),
          const SizedBox(width: 3),
          Text(
            'Quản lý',
            style: TextStyle(
              fontFamily: 'BeVietnamPro',
              fontSize: fontSize,
              fontWeight: FontWeight.w700,
              color: DnkColors.jade,
              height: 1.1,
            ),
          ),
        ],
      ),
    );
  }
}
