import 'package:flutter/material.dart';

import '../../core/app_services.dart';
import '../../core/models/models.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/premium_list.dart';

/// Avatar + identity row used by search, followers, blocked-users and admin
/// user management.
///
/// Premium list rhythm: arched leading thumbnail, one-line name + one-line
/// subtitle, press-scale + haptic and a right-aligned trailing slot.
class UserRow extends StatelessWidget {
  const UserRow({
    super.key,
    required this.user,
    this.trailing,
    this.onTap,
    this.subtitle,
    this.meta,
    this.showLevel = true,
    this.padding = const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
  });

  final User user;
  final Widget? trailing;

  /// Optional right-aligned meta line above [trailing] (e.g. “3 giờ trước”).
  final Widget? meta;

  final VoidCallback? onTap;
  final String? subtitle;
  final bool showLevel;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final row = Row(
      children: [
        ArchThumb(
          imageUrl: context.api.absoluteUrl(user.avatarUrl),
          initials: user.initials,
          size: 46,
          badge: user.isLive
              ? Container(
                  width: 12,
                  height: 12,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: DnkColors.live,
                    border: Border.all(color: DnkColors.ink, width: 1.5),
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
                  Flexible(
                    child: Text(
                      user.displayName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontFamily: 'BeVietnamPro',
                        fontSize: 14,
                        height: 1.2,
                        fontWeight: FontWeight.w600,
                        color: DnkColors.textPrimary,
                      ),
                    ),
                  ),
                  if (user.isAdmin) ...[
                    const SizedBox(width: 6),
                    RoleBadge(role: user.role, fontSize: 8.5),
                  ],
                  if (showLevel) ...[
                    const SizedBox(width: 6),
                    LevelBadge(level: user.level),
                  ],
                ],
              ),
              const SizedBox(height: 3),
              Text(
                subtitle ??
                    '@${user.username}${user.isLive ? ' · Đang live' : ''}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: 'BeVietnamPro',
                  fontSize: 12,
                  height: 1.3,
                  color: user.isLive ? DnkColors.live : DnkColors.textTertiary,
                ),
              ),
            ],
          ),
        ),
        if (meta != null || trailing != null) const SizedBox(width: 10),
        if (meta != null || trailing != null)
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              ?meta,
              if (meta != null && trailing != null) const SizedBox(height: 6),
              ?trailing,
            ],
          ),
      ],
    );

    if (onTap == null) return Padding(padding: padding, child: row);
    return PressableListRow(onTap: onTap, padding: padding, child: row);
  }
}
