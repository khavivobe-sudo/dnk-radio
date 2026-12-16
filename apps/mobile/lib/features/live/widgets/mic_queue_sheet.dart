import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/brand.dart';
import '../../../core/widgets/common.dart';
import '../live_pro_api.dart';
import '../live_room_controller.dart';

/// The mic-seat queue.
///
/// * **Listener mode** — "Xin lên ghế" joins the queue and shows the live
///   position badge; "Rời hàng" leaves it.
/// * **DJ mode** — approve / skip each waiting listener. Approved listeners who
///   cannot sit yet (no free seat) automatically take the next seat that opens
///   (handled by the controller).
///
/// When the backend has no queue endpoint (404), the sheet truthfully says so
/// and falls back to the existing direct seat-request flow.
Future<void> showMicQueueSheet(BuildContext context, {required LiveRoomController controller}) {
  return DnkBottomSheet.show<void>(
    context,
    child: _MicQueueSheet(controller: controller),
  );
}

class _MicQueueSheet extends StatefulWidget {
  const _MicQueueSheet({required this.controller});

  final LiveRoomController controller;

  @override
  State<_MicQueueSheet> createState() => _MicQueueSheetState();
}

class _MicQueueSheetState extends State<_MicQueueSheet> {
  @override
  void initState() {
    super.initState();
    final controller = widget.controller;
    if (controller.queueAvailable) {
      unawaitedRefresh(controller);
    }
  }

  Future<void> unawaitedRefresh(LiveRoomController controller) async {
    await controller.refreshQueue();
  }

  Future<void> _ensureQueueSupport(LiveRoomController controller) async {
    await controller.refreshLivePro();
    if (mounted) setState(() {});
  }

  void _requestSeatFallback() {
    final controller = widget.controller;
    final empty = controller.seats.where((s) => s.isEmpty).toList();
    if (empty.isEmpty) {
      showSnack(context, 'Tất cả ghế khách đều đã có người.', isError: true);
      return;
    }
    Navigator.of(context).pop();
    controller.requestSeat(empty.first.index);
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.74),
        child: AnimatedBuilder(
          animation: widget.controller,
          builder: (context, _) {
            final controller = widget.controller;
            final canManageQueue = controller.canModerate;
            final myEntry = controller.myQueueEntry;
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 4, 10, 4),
                  child: Row(
                    children: [
                      GoldText('Hàng chờ micro', style: Theme.of(context).textTheme.titleSmall?.copyWith(
                            fontFamily: 'Playfair',
                            letterSpacing: 1.6,
                            color: DnkColors.gold,
                          )),
                      const SizedBox(width: 8),
                      if (controller.queueWaitingCount > 0)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                          decoration: BoxDecoration(
                            color: DnkColors.goldDeep.withValues(alpha: 0.22),
                            borderRadius: BorderRadius.circular(DnkRadius.pill),
                            border: Border.all(color: DnkColors.gold.withValues(alpha: 0.4)),
                          ),
                          child: Text(
                            '${controller.queueWaitingCount} đang chờ',
                            style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: DnkColors.goldBright),
                          ),
                        ),
                      const Spacer(),
                      IconButton(
                        onPressed: () => controller.refreshLivePro(),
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
                if (!controller.queueAvailable)
                  _UnavailablePanel(onDirectRequest: _requestSeatFallback, onRetry: () => _ensureQueueSupport(controller))
                else if (!canManageQueue)
                  _ListenerPanel(controller: controller, myEntry: myEntry)
                else
                  _DjPanel(controller: controller),
                const SizedBox(height: 14),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _UnavailablePanel extends StatelessWidget {
  const _UnavailablePanel({required this.onDirectRequest, required this.onRetry});

  final VoidCallback onDirectRequest;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
      child: Column(
        children: [
          Container(
            width: 54,
            height: 54,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: DnkColors.surface3,
              border: Border.all(color: DnkColors.border),
            ),
            child: const Icon(Icons.hourglass_disabled_rounded, color: DnkColors.textTertiary),
          ),
          const SizedBox(height: 10),
          const Text(
            'Hàng chờ chưa khả dụng',
            style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: DnkColors.textPrimary),
          ),
          const SizedBox(height: 6),
          const Text(
            'Máy chủ chưa bật hàng chờ micro. Bạn vẫn có thể xin lên ghế trực tiếp như bình thường.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12.5, height: 1.5, color: DnkColors.textSecondary),
          ),
          const SizedBox(height: 14),
          PrimaryButton(label: 'Xin lên ghế trực tiếp', icon: Icons.mic_rounded, onPressed: onDirectRequest),
          const SizedBox(height: 6),
          TextButton(onPressed: onRetry, child: const Text('Thử lại')),
        ],
      ),
    );
  }
}

/// Approximate turnaround for one queue slot.
///
/// There is no server-side ETA and inventing a precise number would be a lie, so
/// this is an explicit *estimate* built from the only honest inputs available:
/// how long the person has already waited, how many people are ahead, and a
/// nominal 45 s per turn (roughly one song segment on a mic seat).
const Duration kQueueSlotEstimate = Duration(seconds: 45);

/// Number of waiting entries ahead of [entry] in the current queue.
int _waitingAhead(LiveRoomController controller, QueueEntry entry) {
  var ahead = 0;
  for (final other in controller.queue) {
    if (!other.isWaiting) continue;
    if (other.position < entry.position) ahead++;
  }
  return ahead;
}

/// Human copy for the queue row: `đã chờ 2 phút · còn ~3 phút`.
String queueWaitLabel(QueueEntry entry, {required int waitingAhead}) {
  final waited = entry.createdAt == null
      ? null
      : DateTime.now().difference(entry.createdAt!);
  final parts = <String>[];
  if (waited != null && waited.inSeconds >= 30) {
    parts.add('đã chờ ${_coarseDuration(waited)}');
  }
  if (waitingAhead > 0) {
    final eta = kQueueSlotEstimate * waitingAhead;
    parts.add('còn ~${_coarseDuration(eta)}');
  } else if (waited == null || waited.inSeconds < 30) {
    parts.add('sắp tới lượt');
  }
  return parts.join(' · ');
}

/// `45 giây` / `3 phút` / `1 giờ 5 phút` — rounded, never seconds-level false
/// precision on an estimate.
String _coarseDuration(Duration d) {
  if (d.inSeconds < 60) return '${d.inSeconds} giây';
  if (d.inMinutes < 60) return '${d.inMinutes} phút';
  final hours = d.inHours;
  final minutes = d.inMinutes % 60;
  return minutes == 0 ? '$hours giờ' : '$hours giờ $minutes phút';
}

class _ListenerPanel extends StatelessWidget {
  const _ListenerPanel({required this.controller, required this.myEntry});

  final LiveRoomController controller;
  final QueueEntry? myEntry;

  @override
  Widget build(BuildContext context) {
    final entry = myEntry;
    final canAsk = !controller.isListenOnly && !controller.isSeated;
    return Flexible(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (entry != null)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [DnkColors.goldDeep.withValues(alpha: 0.28), DnkColors.surface2],
                  ),
                  borderRadius: BorderRadius.circular(DnkRadius.md),
                  border: Border.all(color: DnkColors.gold.withValues(alpha: 0.38)),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 46,
                      height: 46,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: DnkColors.goldGradient,
                        boxShadow: [BoxShadow(color: DnkColors.gold.withValues(alpha: 0.3), blurRadius: 12)],
                      ),
                      child: Text(
                        '#${entry.position}',
                        style: const TextStyle(
                          fontFamily: 'BeVietnamPro',
                          fontWeight: FontWeight.w800,
                          fontSize: 16,
                          color: DnkColors.textOnGold,
                        ),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            entry.isApproved ? 'Bạn đã được duyệt!' : 'Bạn đang trong hàng chờ',
                            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: DnkColors.textPrimary),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            entry.isApproved
                                ? 'Ghế sẽ tự động mở cho bạn ngay khi có người rời ghế.'
                                : 'Giữ vị trí #${entry.position}. DJ sẽ duyệt khi có ghế.',
                            style: const TextStyle(fontSize: 11.5, height: 1.4, color: DnkColors.textSecondary),
                          ),
                          // v3.10.0 — waiting time + rough ETA so the queue feels
                          // finite instead of an open-ended "chờ nhé".
                          if (!entry.isApproved) ...[
                            const SizedBox(height: 5),
                            Row(
                              children: [
                                const Icon(
                                  Icons.schedule_rounded,
                                  size: 11,
                                  color: DnkColors.textTertiary,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  queueWaitLabel(entry, waitingAhead: _waitingAhead(controller, entry)),
                                  style: const TextStyle(
                                    fontSize: 10.5,
                                    color: DnkColors.textTertiary,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Rời hàng chờ',
                      onPressed: controller.queueBusy ? null : () => controller.leaveQueue(),
                      icon: const Icon(Icons.exit_to_app_rounded, size: 20, color: DnkColors.textTertiary),
                    ),
                  ],
                ),
              )
            else
              Column(
                children: [
                  const Icon(Icons.groups_2_outlined, size: 34, color: DnkColors.gold),
                  const SizedBox(height: 8),
                  const Text(
                    'Chưa có ai trong hàng chờ',
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: DnkColors.textPrimary),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    controller.isSeated
                        ? 'Bạn đang ngồi ghế ${controller.mySeatIndex + 1}.'
                        : 'Bấm bên dưới để xin lên ghế. DJ sẽ duyệt và ghế tự mở khi trống.',
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 12.5, height: 1.5, color: DnkColors.textSecondary),
                  ),
                  const SizedBox(height: 14),
                  PrimaryButton(
                    label: controller.isSeated ? 'Bạn đã có ghế' : 'Xin lên ghế',
                    icon: Icons.queue_play_next_rounded,
                    loading: controller.queueBusy,
                    onPressed: controller.isSeated || !canAsk
                        ? null
                        : () async {
                            final ok = await controller.requestQueue();
                            if (!ok && controller.micPermissionDenied && context.mounted) {
                              Navigator.of(context).pop();
                            }
                          },
                  ),
                ],
              ),
            const SizedBox(height: 16),
            if (controller.queue.isNotEmpty) ...[
              Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  'Danh sách chờ',
                  style: TextStyle(
                    fontFamily: 'BeVietnamPro',
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: DnkColors.textTertiary,
                  ),
                ),
              ),
              const SizedBox(height: 6),
              for (final item in controller.queue.take(12).where((e) => e.isWaiting || e.isApproved))
                _QueueRow(
                  entry: item,
                  trailing: item.isApproved
                      ? const Icon(Icons.check_circle_rounded, size: 17, color: DnkColors.success)
                      : null,
                ),
            ],
          ],
        ),
      ),
    );
  }
}

class _DjPanel extends StatelessWidget {
  const _DjPanel({required this.controller});

  final LiveRoomController controller;

  @override
  Widget build(BuildContext context) {
    final waiting = controller.queue.where((e) => e.isWaiting).toList();
    return Flexible(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (controller.isListenOnly)
              Container(
                width: double.infinity,
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: DnkColors.warning.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(DnkRadius.sm),
                  border: Border.all(color: DnkColors.warning.withValues(alpha: 0.4)),
                ),
                child: const Text(
                  'Phòng đang ở chế độ chỉ nghe — hãy tắt chế độ này trước khi duyệt người lên ghế.',
                  style: TextStyle(fontSize: 12, height: 1.4, color: DnkColors.warning),
                ),
              ),
            if (waiting.isEmpty)
              const EmptyState(
                compact: true,
                icon: Icons.queue_music_rounded,
                title: 'Hàng chờ đang trống',
                message: 'Người nghe xin lên ghế sẽ xuất hiện ở đây để bạn duyệt hoặc bỏ qua.',
              )
            else ...[
              for (final entry in waiting)
                Container(
                  margin: const EdgeInsets.only(bottom: 6),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  decoration: BoxDecoration(
                    color: DnkColors.surface2,
                    borderRadius: BorderRadius.circular(DnkRadius.md),
                    border: Border.all(color: DnkColors.borderSoft),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 26,
                        height: 26,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: DnkColors.gold.withValues(alpha: 0.14),
                          border: Border.all(color: DnkColors.gold.withValues(alpha: 0.35)),
                        ),
                        child: Text(
                          '#${entry.position}',
                          style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: DnkColors.goldBright),
                        ),
                      ),
                      const SizedBox(width: 10),
                      DnkAvatar(imageUrl: entry.user.avatarUrl, initials: entry.user.initials, size: 34),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              entry.user.displayName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: 'Bỏ qua',
                        visualDensity: VisualDensity.compact,
                        onPressed: controller.queueBusy ? null : () => controller.skipQueueEntry(entry),
                        icon: const Icon(Icons.close_rounded, size: 19, color: DnkColors.textTertiary),
                      ),
                      IconButton(
                        tooltip: 'Duyệt lên ghế',
                        visualDensity: VisualDensity.compact,
                        onPressed: controller.queueBusy ? null : () => controller.approveQueueEntry(entry),
                        icon: const Icon(Icons.check_circle_rounded, size: 22, color: DnkColors.gold),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: 8),
              Text(
                controller.seats.any((s) => s.isEmpty)
                    ? 'Có ghế trống — người được duyệt sẽ lên ghế ngay.'
                    : 'Hết ghế trống — người được duyệt sẽ tự lên ghế khi có người rời.',
                style: const TextStyle(fontSize: 11.5, color: DnkColors.textTertiary),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _QueueRow extends StatelessWidget {
  const _QueueRow({required this.entry, this.trailing});

  final QueueEntry entry;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          SizedBox(
            width: 24,
            child: Text(
              '#${entry.position}',
              style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: DnkColors.gold),
            ),
          ),
          DnkAvatar(imageUrl: entry.user.avatarUrl, initials: entry.user.initials, size: 28),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              entry.user.displayName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12.5, color: DnkColors.textPrimary),
            ),
          ),
          if (trailing != null) ...[trailing!],
        ],
      ),
    );
  }
}
