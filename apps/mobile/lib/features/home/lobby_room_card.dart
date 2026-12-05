import 'package:flutter/material.dart';

import '../../core/models/models.dart';
import '../../core/state/live_presence_state.dart';
import '../../core/theme/app_colors.dart';
import '../common/motion.dart';
import '../live/live_pro_api.dart';
import 'lobby_facade.dart';

/// Rich lobby room card. [featured] is the large first card (16:9 cover, big
/// title); otherwise a compact row (arch cover left, info right). Both show the
/// glowing LIVE pill, listener count, mic-seat dots (occupied/empty), seated
/// avatars, hearts + gifts counters and a gold “Vào phòng” button. Only real
/// room fields are rendered.
class LobbyRoomCard extends StatelessWidget {
  const LobbyRoomCard({super.key, required this.room, required this.onTap, this.featured = false});

  final Room room;
  final VoidCallback onTap;
  final bool featured;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: LivePresence.instance,
      builder: (context, _) {
        if (LivePresence.instance.isRoomEnded(room.id)) return const SizedBox.shrink();
        return Semantics(
          button: true,
          excludeSemantics: true,
          label: 'Phòng Live: ${room.title}. DJ ${room.dj?.displayName ?? 'DJ'}. ${room.listenerCount} người đang nghe.',
          child: PressableScale(
            onTap: onTap,
            scale: 0.985,
            child: RepaintBoundary(child: featured ? _featured(context) : _compact(context)),
          ),
        );
      },
    );
  }

  BoxDecoration get _frame => BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        color: DnkColors.surface2.withValues(alpha: 0.72),
        border: Border.all(color: DnkColors.gold.withValues(alpha: featured ? 0.42 : 0.2)),
        boxShadow: featured
            ? [BoxShadow(color: DnkColors.gold.withValues(alpha: 0.14), blurRadius: 18, offset: const Offset(0, 6))]
            : null,
      );

  TextStyle _t(double s, {FontWeight w = FontWeight.w500, Color c = DnkColors.textPrimary, double? h}) =>
      TextStyle(fontFamily: 'BeVietnamPro', fontSize: s, fontWeight: w, color: c, height: h);

  Widget _featured(BuildContext context) {
    final topic = (room.topic ?? '').trim();
    return Container(
      decoration: _frame,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(19),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AspectRatio(
              aspectRatio: 16 / 8.2,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  LobbyCover(seed: room.id, url: room.coverUrl),
                  DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Colors.black.withValues(alpha: 0.15), Colors.transparent, DnkColors.surface2.withValues(alpha: 0.98)],
                        stops: const [0, 0.4, 1],
                      ),
                    ),
                  ),
                  const Positioned(top: 10, left: 10, child: LobbyLivePill()),
                  Positioned(top: 10, right: 10, child: _listeners()),
                  Positioned(
                    left: 14,
                    right: 14,
                    bottom: 6,
                    child: Text(room.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: _t(19, w: FontWeight.w800, h: 1.15)),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 4, 14, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [
                    LobbyAvatar(user: room.dj, size: 22, ring: true),
                    const SizedBox(width: 7),
                    Flexible(
                      child: Text(room.dj?.displayName ?? 'DJ',
                          maxLines: 1, overflow: TextOverflow.ellipsis, style: _t(12, c: DnkColors.textSecondary)),
                    ),
                    if (topic.isNotEmpty) ...[
                      const SizedBox(width: 8),
                      _topicChip(topic),
                    ],
                  ]),
                  const SizedBox(height: 10),
                  Row(children: [
                    _seatsBlock(),
                    const Spacer(),
                    _counters(),
                  ]),
                  const SizedBox(height: 10),
                  Row(children: [
                    Expanded(child: _enterButton(fullWidth: true)),
                  ]),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _compact(BuildContext context) {
    final topic = (room.topic ?? '').trim();
    return Container(
      decoration: _frame,
      padding: const EdgeInsets.all(8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          SizedBox(
            width: 64,
            height: 64,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned.fill(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: LobbyCover(seed: room.id, url: room.coverUrl),
                  ),
                ),
                const Positioned(bottom: 3, left: 0, right: 0, child: Center(child: LobbyLivePill(compact: true))),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  Expanded(
                    child: Text(room.title,
                        maxLines: 1, overflow: TextOverflow.ellipsis, style: _t(13.5, w: FontWeight.w800, h: 1.2)),
                  ),
                  const SizedBox(width: 6),
                  _listeners(),
                ]),
                const SizedBox(height: 3),
                Row(children: [
                  LobbyAvatar(user: room.dj, size: 16),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(room.dj?.displayName ?? 'DJ',
                        maxLines: 1, overflow: TextOverflow.ellipsis, style: _t(11.5, c: DnkColors.textSecondary)),
                  ),
                  if (topic.isNotEmpty) ...[const SizedBox(width: 6), Flexible(child: _topicChip(topic))],
                ]),
                const SizedBox(height: 5),
                Row(children: [
                  Flexible(
                    child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: _seatsBlock()),
                  ),
                  const Spacer(),
                  Flexible(child: FittedBox(fit: BoxFit.scaleDown, child: _counters())),
                  const SizedBox(width: 8),
                  _enterButton(),
                ]),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _topicChip(String topic) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(
          color: DnkColors.gold.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(9),
          border: Border.all(color: DnkColors.gold.withValues(alpha: 0.35), width: 0.6),
        ),
        child: Text(LiveCategories.labelOf(topic),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: _t(10, w: FontWeight.w700, c: DnkColors.goldBright)),
      );

  Widget _listeners() => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.4),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.headphones_rounded, size: 12, color: DnkColors.goldBright),
          const SizedBox(width: 4),
          Text('${room.listenerCount}', style: _t(11, w: FontWeight.w800, c: DnkColors.goldBright)),
        ]),
      );

  /// Seated avatars (up to 4) and one dot per mic seat: filled = occupied.
  Widget _seatsBlock() {
    final seats = room.seats.where((s) => !s.isLocked).toList(growable: false);
    if (seats.isEmpty) return const SizedBox.shrink();
    final seated = seats.where((s) => s.isOccupied && s.user != null).take(4).toList(growable: false);
    return Row(mainAxisSize: MainAxisSize.min, children: [
      if (seated.isNotEmpty)
        SizedBox(
          width: 18.0 * seated.length + 8,
          height: 24,
          child: Stack(children: [
            for (var i = 0; i < seated.length; i++)
              Positioned(
                left: i * 16.0,
                child: Container(
                  decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: DnkColors.surface2, width: 1.5)),
                  child: LobbyAvatar(user: seated[i].user, size: 22),
                ),
              ),
          ]),
        ),
      const SizedBox(width: 4),
      Row(mainAxisSize: MainAxisSize.min, children: [
        for (final s in seats.take(9))
          Container(
            width: 6,
            height: 6,
            margin: const EdgeInsets.only(right: 3),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: s.isOccupied ? DnkColors.gold : Colors.transparent,
              border: Border.all(color: s.isOccupied ? DnkColors.gold : DnkColors.textTertiary.withValues(alpha: 0.6), width: 1),
            ),
          ),
      ]),
    ]);
  }

  Widget _counters() => Row(mainAxisSize: MainAxisSize.min, children: [
        if (room.likeTotal > 0) ...[
          const Icon(Icons.favorite_rounded, size: 12, color: DnkColors.heart),
          const SizedBox(width: 3),
          Text(_k(room.likeTotal), style: _t(11, c: DnkColors.textSecondary)),
        ],
        if (room.giftDiamondTotal > 0) ...[
          const SizedBox(width: 9),
          const Icon(Icons.card_giftcard_rounded, size: 12, color: DnkColors.goldBright),
          const SizedBox(width: 3),
          Text(_k(room.giftDiamondTotal), style: _t(11, c: DnkColors.textSecondary)),
        ],
      ]);

  String _k(int n) => n >= 1000 ? '${(n / 1000).toStringAsFixed(1)}K' : '$n';

  Widget _enterButton({bool fullWidth = false}) => Container(
        alignment: Alignment.center,
        padding: EdgeInsets.symmetric(horizontal: fullWidth ? 0 : 11, vertical: fullWidth ? 8 : 5),
        decoration: BoxDecoration(
          gradient: DnkColors.goldGradient,
          borderRadius: BorderRadius.circular(20),
          boxShadow: [BoxShadow(color: DnkColors.gold.withValues(alpha: 0.3), blurRadius: 10)],
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.play_arrow_rounded, size: 16, color: DnkColors.textOnGold),
          const SizedBox(width: 3),
          Text('Vào phòng', style: _t(12, w: FontWeight.w800, c: DnkColors.textOnGold)),
        ]),
      );
}
