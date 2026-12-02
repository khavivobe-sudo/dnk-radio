import 'package:flutter/material.dart';

import '../../core/api/api_exception.dart';
import '../../core/app_services.dart';
import '../../core/models/models.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/day_phase.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/delight.dart';
import '../../core/widgets/premium_list.dart';
import '../../core/widgets/skeletons.dart';
import '../common/dnk_ui.dart';
import '../common/motion.dart';
import '../profile/user_profile_page.dart';

/// Blocked users with instant unblock.
class BlockedUsersPage extends StatefulWidget {
  const BlockedUsersPage({super.key});

  @override
  State<BlockedUsersPage> createState() => _BlockedUsersPageState();
}

class _BlockedUsersPageState extends State<BlockedUsersPage> {
  bool _loading = true;
  Object? _error;
  List<User> _users = const [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load({bool silent = false}) async {
    if (!mounted) return;
    if (!silent) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final users = await context.api.blockedUsers();
      if (!mounted) return;
      setState(() {
        _users = users;
        _loading = false;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e;
      });
    }
  }

  Future<void> _unblock(User user) async {
    Haptics.tap();
    final ok = await confirmDialog(
      context,
      title: 'Bỏ chặn ${user.displayName}?',
      message: 'Họ sẽ có thể xem trang cá nhân và tương tác với bạn trở lại.',
      confirmLabel: 'Bỏ chặn',
    );
    if (!ok || !mounted) return;
    try {
      await context.api.unblock(user.id);
      if (!mounted) return;
      setState(() => _users = _users.where((u) => u.id != user.id).toList());
      SuccessBurst.show(context, message: 'Đã bỏ chặn ${user.displayName}');
      showSnack(context, 'Đã bỏ chặn ${user.displayName}');
    } on ApiException catch (e) {
      if (!mounted) return;
      showSnack(context, e.friendly, isError: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = DayPhaseScope.paletteOf(context);
    return Scaffold(
      backgroundColor: palette.ink,
      appBar: AppBar(title: const Text('Người dùng bị chặn')),
      body: _loading
          ? const SkeletonList(rows: 5, leadingSize: 46)
          : _error != null
          ? ErrorPane(error: _error!, onRetry: _load)
          : ArchRefresh(
              onRefresh: () => _load(silent: true),
              child: _users.isEmpty
                  ? ListView(
                      physics: const AlwaysScrollableScrollPhysics(
                        parent: BouncingScrollPhysics(),
                      ),
                      children: const [
                        SizedBox(height: 60),
                        EmptyState(
                          icon: Icons.shield_outlined,
                          title: 'Danh sách chặn đang trống',
                          message: 'Khi bạn chặn ai đó, họ sẽ xuất hiện tại đây để bạn có thể bỏ chặn.',
                        ),
                      ],
                    )
                  : ListView.separated(
                      physics: const AlwaysScrollableScrollPhysics(
                        parent: BouncingScrollPhysics(),
                      ),
                      padding: const EdgeInsets.only(
                        bottom: 24 + DnkSpacing.lg,
                      ),
                      itemCount: _users.length,
                      separatorBuilder: (_, _) =>
                          const GoldHairline(opacity: 0.1),
                      itemBuilder: (context, index) {
                        final user = _users[index];
                        return FadeSlideIn(
                          index: index % 10,
                          child: UserRow(
                            user: user,
                            onTap: () => Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) =>
                                    UserProfilePage(userId: user.id),
                              ),
                            ),
                            trailing: TextButton(
                              onPressed: () => _unblock(user),
                              style: TextButton.styleFrom(
                                visualDensity: VisualDensity.compact,
                                foregroundColor: DnkColors.gold,
                              ),
                              child: const Text(
                                'Bỏ chặn',
                                style: TextStyle(fontSize: 12),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
            ),
    );
  }
}
