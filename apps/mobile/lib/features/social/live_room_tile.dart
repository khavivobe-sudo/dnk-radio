import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/app_services.dart';
import '../../core/models/models.dart';
import '../../core/state/auth_state.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/common.dart';
import '../common/dnk_ui.dart';
import '../common/motion.dart';

/// Compact live-room card for the horizontal rails (Discover, people-nearby,
/// activity). Tapping it joins the room through the normal route so the audio
/// session, mini-player and presence all behave exactly as from the lobby.
class LiveRoomTile extends StatelessWidget {
  const LiveRoomTile({super.key, required this.room, this.width = 216});

  static const double height = 132;

  final Room room;
  final double width;

  void _open(BuildContext context) {
    Haptics.tap();
    final me = context.read<AuthState>().user;
    // Guarded: an ended room must not be enterable from a cached tile.
    unawaited(
      AppNav.openLiveRoom(
        room.id,
        isHost: me != null && me.id == room.dj?.id,
        room: room,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final dj = room.dj;
    return SizedBox(
      width: width,
      height: height,
      child: PressableScale(
        onTap: () => _open(context),
        scale: 0.975,
        haptic: false,
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(DnkRadius.lg),
            color: DnkColors.surface2,
            border: Border.all(
              color: DnkColors.live.withValues(alpha: 0.28),
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.32),
                blurRadius: 16,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          clipBehavior: Clip.antiAlias,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if ((room.coverUrl ?? '').isNotEmpty)
                RemoteImage(url: room.coverUrl)
              else
                const _TileBackdrop(),
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Color(0x33000000),
                      Color(0xAA000000),
                      Color(0xF00A0710),
                    ],
                    stops: [0.0, 0.55, 1.0],
                  ),
                ),
              ),
              Positioned(
                left: 9,
                top: 9,
                child: LiveBadge(startedAt: room.startedAt, dense: true),
              ),
              Positioned(
                right: 9,
                top: 9,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(999),
                    color: Colors.black.withValues(alpha: 0.45),
                    border: Border.all(color: Colors.white24),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.headphones_rounded,
                        size: 10,
                        color: Colors.white,
                      ),
                      const SizedBox(width: 3),
                      Text(
                        '${room.listenerCount}',
                        style: const TextStyle(
                          fontFamily: 'BeVietnamPro',
                          fontSize: 9,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Positioned(
                left: 10,
                right: 10,
                bottom: 9,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      room.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontFamily: 'BeVietnamPro',
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        if (dj != null) ...[
                          DnkAvatar(
                            imageUrl: context.api.absoluteUrl(dj.avatarUrl),
                            initials: dj.initials,
                            size: 16,
                            borderColor: Colors.white30,
                          ),
                          const SizedBox(width: 5),
                          Expanded(
                            child: Text(
                              dj.displayName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontFamily: 'BeVietnamPro',
                                fontSize: 9.5,
                                color: Colors.white.withValues(alpha: 0.86),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Warm generated cover used when the DJ did not upload one.
class _TileBackdrop extends StatelessWidget {
  const _TileBackdrop();

  @override
  Widget build(BuildContext context) {
    return const DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF2B2035), Color(0xFF160F20), Color(0xFF2A1A18)],
        ),
      ),
      child: Center(
        child: Icon(
          Icons.graphic_eq_rounded,
          size: 30,
          color: Color(0x33F5E9D2),
        ),
      ),
    );
  }
}
