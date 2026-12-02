import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/brand.dart';
import '../../../core/widgets/common.dart';
import '../live_pro_api.dart';
import '../live_room_controller.dart';

/// Room history + ended-room recap.
///
/// * **Recap** — right after a room ends, the stats come from the real room
///   record (`GET /rooms/:id`: title, DJ, start/end → duration, likes, diamonds)
///   plus the peak listener count observed live by the controller.
/// * **History** — the caller's past rooms from `GET /rooms/history` when the
///   backend provides it; if that endpoint 404s the sheet still shows the real
///   record of the current/last room instead of inventing entries.
Future<void> showRoomHistorySheet(BuildContext context, {required LiveRoomController controller}) {
  return DnkBottomSheet.show<void>(
    context,
    child: _RoomHistorySheet(controller: controller),
  );
}

/// Post-room recap card (used by the live room when the stream ends).
Future<void> showRoomRecapSheet(BuildContext context, {required LiveRoomController controller}) {
  return DnkBottomSheet.show<void>(
    context,
    child: _RoomHistorySheet(controller: controller, recapOnly: true),
  );
}

class _RoomHistorySheet extends StatefulWidget {
  const _RoomHistorySheet({required this.controller, this.recapOnly = false});

  final LiveRoomController controller;
  final bool recapOnly;

  @override
  State<_RoomHistorySheet> createState() => _RoomHistorySheetState();
}

class _RoomHistorySheetState extends State<_RoomHistorySheet> {
  @override
  void initState() {
    super.initState();
    if (!widget.recapOnly) widget.controller.loadHistory();
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.84),
        child: AnimatedBuilder(
          animation: widget.controller,
          builder: (context, _) {
            final controller = widget.controller;
            final recap = controller.lastRecap;
            final history = controller.roomHistory;
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 4, 10, 4),
                  child: Row(
                    children: [
                      GoldText(
                        widget.recapOnly ? 'Tổng kết phòng Live' : 'Lịch sử phòng Live',
                        style: const TextStyle(fontFamily: 'Playfair', fontSize: 13, letterSpacing: 2.4),
                      ),
                      const Spacer(),
                      if (!widget.recapOnly)
                        IconButton(
                          onPressed: () => controller.loadHistory(),
                          icon: const Icon(Icons.refresh_rounded, size: 19),
                          tooltip: 'Làm mới',
                        ),
                      IconButton(
                        onPressed: () => Navigator.of(context).pop(),
                        icon: const Icon(Icons.close_rounded, size: 20),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                Flexible(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 22),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (recap != null) ...[
                          _RecapCard(entry: recap, live: controller.isDj ? 'DJ' : null),
                          const SizedBox(height: 10),
                        ],
                        if (widget.recapOnly) ...[
                          const Text(
                            'Cảm ơn bạn đã đồng hành cùng phòng Live này.',
                            textAlign: TextAlign.center,
                            style: TextStyle(fontSize: 12.5, color: DnkColors.textSecondary),
                          ),
                          const SizedBox(height: 14),
                          SizedBox(
                            width: double.infinity,
                            child: PrimaryButton(
                              label: 'Đóng',
                              onPressed: () => Navigator.of(context).pop(),
                            ),
                          ),
                        ] else if (history.isEmpty && recap == null)
                          const EmptyState(
                            compact: true,
                            icon: Icons.history_rounded,
                            title: 'Chưa có lịch sử phòng',
                            message: 'Các phòng Live đã kết thúc sẽ được lưu lại tại đây kèm thời lượng, lượt thích và kim cương nhận được.',
                          )
                        else
                          for (final entry in history.where((e) => e.id != recap?.id))
                            _HistoryTile(entry: entry),
                        if (!widget.recapOnly && !controller.historyAvailable && recap != null)
                          const Padding(
                            padding: EdgeInsets.only(top: 8),
                            child: Text(
                              'Máy chủ chưa bật lịch sử phòng — đang hiển thị bản ghi thật của phòng gần nhất.',
                              textAlign: TextAlign.center,
                              style: TextStyle(fontSize: 10.5, color: DnkColors.textTertiary),
                            ),
                          ),
                      ],
                    ),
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

class _RecapCard extends StatelessWidget {
  const _RecapCard({required this.entry, this.live});

  final RoomHistoryEntry entry;
  final String? live;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [DnkColors.goldDeep.withValues(alpha: 0.24), DnkColors.surface2],
        ),
        borderRadius: BorderRadius.circular(DnkRadius.md),
        border: Border.all(color: DnkColors.gold.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              DnkAvatar(
                imageUrl: entry.dj?.avatarUrl,
                initials: entry.dj?.initials ?? 'DJ',
                size: 40,
                ring: true,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      entry.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: DnkColors.textPrimary),
                    ),
                    Text(
                      '${entry.dj?.displayName ?? 'DJ'} · ${_dateLabel(entry.startedAt)}',
                      style: const TextStyle(fontSize: 11.5, color: DnkColors.textTertiary),
                    ),
                  ],
                ),
              ),
              const LiveBadgeSmall(),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              _Stat(icon: Icons.timer_outlined, label: 'Thời lượng', value: entry.durationLabel),
              _Stat(icon: Icons.people_alt_outlined, label: 'Cao nhất', value: formatCount(entry.peakListeners)),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              _Stat(icon: Icons.favorite_rounded, label: 'Lượt thích', value: formatCount(entry.likeTotal)),
              _Stat(icon: Icons.diamond_rounded, label: 'Kim cương', value: formatCount(entry.giftDiamondTotal)),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            'Tổng điểm phòng: ${formatCount(entry.score)}',
            style: const TextStyle(fontSize: 11.5, color: DnkColors.goldBright),
          ),
        ],
      ),
    );
  }

  static String _dateLabel(DateTime? at) {
    if (at == null) return '';
    return '${at.day.toString().padLeft(2, '0')}/${at.month.toString().padLeft(2, '0')}/${at.year}';
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.icon, required this.label, required this.value});

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Row(
        children: [
          Icon(icon, size: 15, color: DnkColors.gold),
          const SizedBox(width: 5),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(value, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: DnkColors.textPrimary)),
              Text(label, style: const TextStyle(fontSize: 9.5, color: DnkColors.textTertiary)),
            ],
          ),
        ],
      ),
    );
  }
}

class _HistoryTile extends StatelessWidget {
  const _HistoryTile({required this.entry});

  final RoomHistoryEntry entry;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: DnkColors.surface2,
        borderRadius: BorderRadius.circular(DnkRadius.md),
        border: Border.all(color: DnkColors.borderSoft),
      ),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: DnkColors.gold.withValues(alpha: 0.35)),
            ),
            child: DnkAvatar(
              imageUrl: entry.dj?.avatarUrl,
              initials: entry.dj?.initials ?? 'DJ',
              size: 40,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  entry.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 2),
                Text(
                  '${entry.durationLabel} · ${formatCount(entry.peakListeners)} người · ${formatCount(entry.likeTotal)} tim',
                  style: const TextStyle(fontSize: 11, color: DnkColors.textTertiary),
                ),
              ],
            ),
          ),
          const Icon(Icons.diamond_rounded, size: 12, color: DnkColors.gold),
          const SizedBox(width: 3),
          Text(
            formatCount(entry.giftDiamondTotal),
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: DnkColors.goldBright),
          ),
        ],
      ),
    );
  }
}

/// Tiny LIVE-ish pill used inside the recap card.
class LiveBadgeSmall extends StatelessWidget {
  const LiveBadgeSmall({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
      decoration: BoxDecoration(
        color: DnkColors.gold.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(DnkRadius.pill),
        border: Border.all(color: DnkColors.gold.withValues(alpha: 0.4)),
      ),
      child: const Text(
        'ĐÃ KẾT THÚC',
        style: TextStyle(
          fontFamily: 'BeVietnamPro',
          fontSize: 8.5,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.6,
          color: DnkColors.goldBright,
        ),
      ),
    );
  }
}
