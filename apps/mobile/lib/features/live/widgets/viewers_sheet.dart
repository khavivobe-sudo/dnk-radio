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
      showSnack(tileContext, 'Cả 3 ghế đều đã có người.', isError: true);
      return;
    }
    await widget.controller.inviteToSeat(emptySeat.first.index, user.id);
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final isDj = controller.isDj;
    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.62),
        child: Column(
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
                      message: 'Người xem ẩn danh (ghost) sẽ không xuất hiện ở đây.',
                    );
                  }
                  return ListView.separated(
                    shrinkWrap: true,
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
                    itemCount: users.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 2),
                    itemBuilder: (context, index) {
                      final user = users[index];
                      return _ViewerTile(
                        user: user,
                        canModerate: isDj || controller.isAdmin,
                        onTap: () {
                          Navigator.of(context).pop();
                          showQuickProfileSheet(
                            context,
                            user: user,
                            controller: controller,
                            canModerate: isDj,
                          );
                        },
                        onInvite: isDj ? () => _invite(user, context) : null,
                        onKick: isDj || controller.isAdmin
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
        ),
      ),
    );
  }
}

class _ViewerTile extends StatelessWidget {
  const _ViewerTile({
    required this.user,
    required this.canModerate,
    this.onTap,
    this.onInvite,
    this.onKick,
  });

  final User user;
  final bool canModerate;
  final VoidCallback? onTap;
  final VoidCallback? onInvite;
  final VoidCallback? onKick;

  @override
  Widget build(BuildContext context) {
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
          if (user.isAdmin) ...[
            const SizedBox(width: 6),
            RoleBadge(role: user.role, fontSize: 7.5),
          ],
          if (user.isLive) ...[
            const SizedBox(width: 6),
            const LiveDot(size: 5),
          ],
        ],
      ),
      subtitle: Text('@${user.username}', style: const TextStyle(fontSize: 11.5)),
      trailing: canModerate
          ? PopupMenuButton<String>(
              icon: const Icon(Icons.more_vert_rounded, size: 18),
              color: DnkColors.surface2,
              onSelected: (value) {
                if (value == 'invite') onInvite?.call();
                if (value == 'kick') onKick?.call();
              },
              itemBuilder: (context) => [
                if (onInvite != null)
                  const PopupMenuItem(value: 'invite', child: Text('Mời lên ghế', style: TextStyle(fontSize: 13.5))),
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
