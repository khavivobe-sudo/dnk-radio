import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/app_services.dart';
import '../../core/models/models.dart';
import '../../core/router/routes.dart';
import '../../core/state/auth_state.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/brand.dart';
import '../../core/widgets/common.dart';
import '../chat/conversations_page.dart';
import '../chat/dm_inbox_state.dart';
import '../common/motion.dart';
import '../common/ui.dart';
import '../legal/disclaimer_page.dart';
import '../settings/blocked_users_page.dart';
import '../settings/feedback_page.dart';
import '../settings/settings_page.dart';
import '../vip/vip_badge.dart';
import '../wallet/wallet_page.dart';

/// Navigation drawer shared by the whole shell. Rendered as the shell
/// `Scaffold.drawer`; also usable standalone (it closes itself first).
class DnkDrawer extends StatelessWidget {
  const DnkDrawer({super.key});

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthState>();
    final user = auth.user;
    final dm = DmInboxState.ensure(
      api: context.api,
      socket: context.sock,
      myId: user?.id,
    );
    return Drawer(
      width: 306,
      backgroundColor: DnkColors.ink2,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.only(
          topRight: Radius.circular(DnkRadius.xl),
          bottomRight: Radius.circular(DnkRadius.xl),
        ),
      ),
      child: SafeArea(
        child: Column(
          children: [
            _header(context, user, auth),
            const GoldHairline(opacity: 0.22),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.symmetric(vertical: 8),
                children: [
                  _item(
                    context,
                    index: 0,
                    icon: Icons.chat_bubble_outline_rounded,
                    label: 'Tin nhắn',
                    trailing: AnimatedBuilder(
                      animation: dm,
                      builder: (context, _) {
                        final unread = dm.unreadTotal;
                        if (unread <= 0) return const SizedBox.shrink();
                        return _MiniTag(
                          text: unread > 99 ? '99+' : '$unread',
                          color: DnkColors.goldBright,
                        );
                      },
                    ),
                    onTap: () =>
                        _open(context, (_) => const ConversationsPage()),
                  ),
                  _item(
                    context,
                    index: 1,
                    icon: Icons.shield_moon_outlined,
                    label: 'Gia tộc (Team +5% Sao)',
                    onTap: () {
                      Navigator.of(context).pop();
                      AppNav.push(Routes.teams);
                    },
                  ),
                  _item(
                    context,
                    index: 1,
                    icon: Icons.tune_rounded,
                    label: 'Cài đặt',
                    onTap: () => _open(context, (_) => const SettingsPage()),
                  ),
                  _item(
                    context,
                    index: 1,
                    icon: Icons.person_off_outlined,
                    label: 'Người dùng bị chặn',
                    onTap: () =>
                        _open(context, (_) => const BlockedUsersPage()),
                  ),
                  _item(
                    context,
                    index: 2,
                    icon: Icons.mark_email_read_outlined,
                    label: 'Góp ý & phản hồi',
                    onTap: () => _open(context, (_) => const FeedbackPage()),
                  ),
                  _item(
                    context,
                    index: 3,
                    icon: Icons.gavel_rounded,
                    label: 'Tuyên bố miễn trừ',
                    onTap: () => _open(context, (_) => const DisclaimerPage()),
                  ),
                  const Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: DnkSpacing.lg,
                      vertical: 8,
                    ),
                    child: GoldHairline(opacity: 0.2),
                  ),
                  _item(
                    context,
                    index: 4,
                    icon: Icons.logout_rounded,
                    label: 'Đăng xuất',
                    danger: true,
                    onTap: () => _logout(context),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                DnkSpacing.lg,
                6,
                DnkSpacing.lg,
                14,
              ),
              child: Row(
                children: [
                  const ArchLogo(size: 20, glow: false),
                  const SizedBox(width: 7),
                  Text(
                    'DNK RADIO',
                    style: TextStyle(
                      fontFamily: 'BeVietnamPro',
                      fontSize: 9,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 1.9,
                      color: DnkColors.textTertiary.withValues(alpha: 0.75),
                    ),
                  ),
                  const Spacer(),
                  Text(
                    appVersionLabel,
                    style: const TextStyle(
                      fontSize: 9,
                      color: DnkColors.textTertiary,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _header(BuildContext context, User? user, AuthState auth) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        DnkSpacing.lg,
        DnkSpacing.lg,
        DnkSpacing.lg,
        DnkSpacing.md,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              DnkAvatar(
                imageUrl: context.api.absoluteUrl(user?.avatarUrl),
                initials: user?.initials ?? '?',
                size: 56,
                live: user?.isLive ?? false,
                ring: true,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      user?.displayName ?? 'Khách',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontFamily: 'BeVietnamPro',
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: DnkColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            '@${user?.username ?? 'guest'}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 11.5,
                              color: DnkColors.textTertiary,
                            ),
                          ),
                        ),
                        if (user != null && user.vipTier > 0) ...[
                          const SizedBox(width: 6),
                          VipBadge(level: user.vipTier, compact: true),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              DiamondChip(
                amount: user?.diamonds ?? 0,
                unlimited: user?.isUnlimitedDiamonds ?? false,
                onTap: () => _open(context, (_) => const WalletPage()),
              ),
              const Spacer(),
              if (auth.ghostMode)
                const _MiniTag(text: 'GHOST MODE', color: DnkColors.moon),
            ],
          ),
        ],
      ),
    );
  }

  Widget _item(
    BuildContext context, {
    required IconData icon,
    required String label,
    required VoidCallback onTap,
    int index = 0,
    Widget? trailing,
    bool danger = false,
  }) {
    return _DrawerItem(
      index: index,
      icon: icon,
      label: label,
      onTap: onTap,
      trailing: trailing,
      danger: danger,
    );
  }

  void _open(BuildContext context, WidgetBuilder builder) {
    final navigator = Navigator.of(context);
    navigator.pop();
    navigator.push(MaterialPageRoute<void>(builder: builder));
  }

  Future<void> _logout(BuildContext context) async {
    final auth = context.read<AuthState>();
    final navigator = Navigator.of(context);
    final ok = await confirmDialog(
      context,
      title: 'Đăng xuất?',
      message: 'Bạn sẽ cần đăng nhập lại để tiếp tục nghe và tương tác.',
      confirmLabel: 'Đăng xuất',
      destructive: true,
    );
    if (!ok) return;
    navigator.pop();
    await auth.logout();
    AppNav.root(Routes.login);
  }
}

class _MiniTag extends StatelessWidget {
  const _MiniTag({required this.text, required this.color});

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(5),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontFamily: 'BeVietnamPro',
          fontSize: 8.5,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.6,
          color: color,
        ),
      ),
    );
  }
}

/// One drawer entry: stumbles in with the drawer stagger, presses against the
/// finger and lights its gold “active” rail while held.
class _DrawerItem extends StatefulWidget {
  const _DrawerItem({
    required this.index,
    required this.icon,
    required this.label,
    required this.onTap,
    this.trailing,
    this.danger = false,
  });

  final int index;
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Widget? trailing;
  final bool danger;

  @override
  State<_DrawerItem> createState() => _DrawerItemState();
}

class _DrawerItemState extends State<_DrawerItem> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final danger = widget.danger;
    final color = danger ? DnkColors.danger : DnkColors.textSecondary;
    return FadeSlideIn(
      index: widget.index,
      offset: 0.22,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 1),
        child: PressableScale(
          onTap: widget.onTap,
          scale: 0.985,
          onPressedChanged: (down) {
            if (_pressed != down) setState(() => _pressed = down);
          },
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 11),
            decoration: BoxDecoration(
              color: _pressed
                  ? DnkColors.gold.withValues(alpha: 0.08)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(DnkRadius.sm),
              border: Border.all(
                color: _pressed
                    ? DnkColors.gold.withValues(alpha: 0.28)
                    : Colors.transparent,
              ),
            ),
            child: Row(
              children: [
                AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  width: 2.4,
                  height: 18,
                  decoration: BoxDecoration(
                    color: _pressed ? DnkColors.gold : Colors.transparent,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                const SizedBox(width: 9),
                Icon(
                  widget.icon,
                  size: 19,
                  color: danger ? DnkColors.danger : DnkColors.gold,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    widget.label,
                    style: TextStyle(
                      fontFamily: 'BeVietnamPro',
                      fontSize: 13.5,
                      fontWeight: FontWeight.w500,
                      color: _pressed && !danger
                          ? DnkColors.textPrimary
                          : color,
                    ),
                  ),
                ),
                ?widget.trailing,
              ],
            ),
          ),
        ),
      ),
    );
  }
}
