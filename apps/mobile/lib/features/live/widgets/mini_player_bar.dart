import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/app_services.dart';
import '../../../core/models/models.dart';
import '../../../core/router/routes.dart';
import '../../../core/state/mini_player.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/brand.dart';
import '../../../core/widgets/common.dart';
import '../live_room_controller.dart';
import 'live_badge.dart';
import 'speaking_ring.dart';

/// The floating in-app “still listening” bar rendered by the shell above the
/// bottom navigation while a live room is alive but its full screen is closed.
///
/// Height 62, glass surface, gold hairline border, drop shadow. The shell
/// supplies the outer 10 px margins (`Positioned(left: 10, right: 10, ...)`), so
/// this widget is margin-free. Reads [MiniPlayerState] from the app-wide
/// provider and renders `SizedBox.shrink()` when there is nothing to show.
class MiniPlayerBar extends StatelessWidget {
  const MiniPlayerBar({super.key});

  void _openRoom(BuildContext context, MiniPlayerState mini) {
    if (!mini.hasSession || mini.isExpanded) return;
    // Wake the session: the controller re-pushes the live-room route itself…
    mini.expand();
    // …and we only push if no session took ownership of that (defensive guard
    // against a double push from two different implementations).
    if (LiveRoomController.routeOpenOrOpening) return;
    final room = mini.room;
    if (room != null) {
      AppNav.push(Routes.liveRoom, args: LiveRoomArgs(roomId: room.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    final mini = context.watch<MiniPlayerState>();
    final session = mini.session;
    if (session == null || mini.isExpanded) return const SizedBox.shrink();
    final room = session.room;
    if (room == null) return const SizedBox.shrink();

    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: () => _openRoom(context, mini),
        child: Container(
          height: 62,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xF216111E), Color(0xF20D0A12)],
            ),
            border: Border.all(color: DnkColors.gold.withValues(alpha: 0.34), width: 0.9),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.5),
                blurRadius: 18,
                offset: const Offset(0, 8),
              ),
              BoxShadow(
                color: DnkColors.gold.withValues(alpha: 0.10),
                blurRadius: 16,
                spreadRadius: -4,
              ),
            ],
          ),
          child: Row(
            children: [
              _RotatingAvatar(room: room),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const LiveDot(size: 6),
                        const SizedBox(width: 5),
                        Flexible(
                          child: Text(
                            room.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontFamily: 'BeVietnamPro',
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                              color: DnkColors.textPrimary,
                              height: 1.2,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    if (session is LiveRoomController)
                      ValueListenableBuilder<int>(
                        valueListenable: session.viewerCountNotifier,
                        builder: (_, liveCount, _) => Text(
                          session.isReconnecting
                              ? 'Đang kết nối lại…'
                              : [
                                  if (room.dj?.displayName.isNotEmpty == true)
                                    room.dj!.displayName
                                  else
                                    'DNK Radio Live',
                                  if (liveCount > 0) '$liveCount đang nghe',
                                ].join(' · '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w500,
                            color: session.isReconnecting ? DnkColors.gold : DnkColors.textSecondary,
                            height: 1.2,
                          ),
                        ),
                      )
                    else
                      Text(
                        session.isReconnecting
                            ? 'Đang kết nối lại…'
                            : [
                                if (room.dj?.displayName.isNotEmpty == true)
                                  room.dj!.displayName
                                else
                                  'DNK Radio Live',
                                if (room.listenerCount > 0)
                                  '${room.listenerCount} đang nghe',
                              ].join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w500,
                          color: session.isReconnecting ? DnkColors.gold : DnkColors.textSecondary,
                          height: 1.2,
                        ),
                      ),
                  ],
                ),
              ),
              if (session.isReconnecting)
                const Padding(
                  padding: EdgeInsets.only(right: 2),
                  child: ReconnectingPill(compact: true),
                )
              else
                Padding(
                  padding: const EdgeInsets.only(right: 4),
                  child: MiniEqualizer(playing: session.isConnected && !session.isMuted),
                ),
              if (session is LiveRoomController && session.canPublish)
                IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: session.isMicOn ? 'Tắt micro của bạn' : 'Bật micro của bạn',
                  onPressed: () => session.toggleMic(!session.isMicOn),
                  icon: Icon(
                    session.isMicOn ? Icons.mic_rounded : Icons.mic_off_rounded,
                    size: 20,
                    color: session.isMicOn ? DnkColors.live : DnkColors.textTertiary,
                  ),
                ),
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: session.isMuted ? 'Bật âm thanh' : 'Tắt âm thanh',
                onPressed: () => session.setMuted(!session.isMuted),
                icon: Icon(
                  session.isMuted ? Icons.volume_off_rounded : Icons.volume_up_rounded,
                  size: 20,
                  color: session.isMuted ? DnkColors.textTertiary : DnkColors.goldBright,
                ),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: (session is LiveRoomController && session.isDj)
                    ? 'Kết thúc phòng Live'
                    : 'Rời phòng',
                onPressed: () async {
                  if (session is LiveRoomController && session.isDj) {
                    final confirmed = await confirmDialog(
                      context,
                      title: 'Kết thúc phòng Live?',
                      message:
                          'Tất cả khán giả trong phòng sẽ nhận được thông báo phòng đã kết thúc.',
                      confirmLabel: 'Kết thúc Live',
                      destructive: true,
                    );
                    if (!confirmed) return;
                    await session.endRoom();
                    await mini.leaveRoom();
                    return;
                  }
                  await mini.leaveRoom();
                },
                icon: const Icon(Icons.close_rounded, size: 19, color: DnkColors.textSecondary),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Very slow vinyl-like rotation of the DJ avatar.
class _RotatingAvatar extends StatefulWidget {
  const _RotatingAvatar({required this.room});

  final Room room;

  @override
  State<_RotatingAvatar> createState() => _RotatingAvatarState();
}

class _RotatingAvatarState extends State<_RotatingAvatar> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 18),
  )..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dj = widget.room.dj;
    return SizedBox(
      width: 44,
      height: 44,
      child: Stack(
        alignment: Alignment.center,
        children: [
          RotationTransition(
            turns: _c,
            child: Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: DnkColors.gold.withValues(alpha: 0.5), width: 1),
              ),
              child: CustomPaint(painter: _VinylGroovePainter()),
            ),
          ),
          DnkAvatar(
            imageUrl: dj?.avatarUrl,
            initials: dj?.initials ?? 'DJ',
            size: 34,
            ring: true,
          ),
          Positioned(
            bottom: 0,
            right: 0,
            child: Container(
              width: 9,
              height: 9,
              decoration: BoxDecoration(
                color: DnkColors.live,
                shape: BoxShape.circle,
                border: Border.all(color: DnkColors.ink, width: 1.4),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _VinylGroovePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.8
      ..color = DnkColors.gold.withValues(alpha: 0.16);
    for (var r = 8.0; r < size.shortestSide / 2; r += 3.5) {
      canvas.drawCircle(center, r, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _VinylGroovePainter oldDelegate) => false;
}
