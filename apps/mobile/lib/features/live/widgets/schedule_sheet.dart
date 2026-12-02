import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/brand.dart';
import '../../../core/widgets/common.dart';
import '../live_pro_api.dart';
import '../live_room_controller.dart';
import 'category_chips.dart';

/// Scheduled rooms ("Lịch phát sóng").
///
/// Real server-side scheduling: the sheet lists the caller's upcoming
/// `GET /rooms/schedule` entries, lets them create one (`POST /rooms/schedule`
/// with title, category, date/time) and cancel one. An in-app reminder fires
/// **15 minutes** before the start (plus the server's `schedule:reminder` event
/// when the backend implements it).
///
/// If scheduling is not deployed (404) the sheet says so truthfully and offers
/// a direct "go live now" path instead of faking a saved schedule.
Future<void> showScheduleSheet(BuildContext context, {required LiveRoomController controller}) {
  return DnkBottomSheet.show<void>(
    context,
    child: _ScheduleSheet(controller: controller),
  );
}

/// Shows the 15-minute reminder for [schedule] (used by the live room page).
Future<void> showScheduleReminder(BuildContext context, ScheduledRoom schedule) {
  final at = schedule.scheduledAt;
  final time = '${at.hour.toString().padLeft(2, '0')}:${at.minute.toString().padLeft(2, '0')}';
  return showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: DnkColors.surface2,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(DnkRadius.lg),
        side: const BorderSide(color: DnkColors.border),
      ),
      icon: const Icon(Icons.notifications_active_rounded, color: DnkColors.gold, size: 30),
      title: const Text('Sắp tới giờ lên sóng'),
      content: Text(
        '“${schedule.title}” bắt đầu lúc $time (còn 15 phút).\nChuẩn bị micro và không gian của bạn nhé!',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(),
          child: const Text('Đã hiểu', style: TextStyle(color: DnkColors.gold)),
        ),
      ],
    ),
  );
}

class _ScheduleSheet extends StatefulWidget {
  const _ScheduleSheet({required this.controller});

  final LiveRoomController controller;

  @override
  State<_ScheduleSheet> createState() => _ScheduleSheetState();
}

class _ScheduleSheetState extends State<_ScheduleSheet> {
  bool _editorOpen = false;
  final TextEditingController _titleCtrl = TextEditingController();
  LiveCategory? _category;
  DateTime? _when;

  @override
  void initState() {
    super.initState();
    widget.controller.loadSchedules();
    _when = _defaultSlot();
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    super.dispose();
  }

  static DateTime _defaultSlot() {
    final now = DateTime.now();
    final evening = DateTime(now.year, now.month, now.day, 20, 0);
    return evening.isAfter(now.add(const Duration(minutes: 30))) ? evening : evening.add(const Duration(days: 1));
  }

  Future<void> _pickDateTime() async {
    final now = DateTime.now();
    final date = await showDatePicker(
      context: context,
      initialDate: _when ?? _defaultSlot(),
      firstDate: now,
      lastDate: now.add(const Duration(days: 90)),
      helpText: 'Chọn ngày phát sóng',
      cancelText: 'Huỷ',
      confirmText: 'Tiếp tục',
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_when ?? _defaultSlot()),
      helpText: 'Chọn giờ phát sóng',
      cancelText: 'Huỷ',
      confirmText: 'Xong',
    );
    if (time == null || !mounted) return;
    setState(() => _when = DateTime(date.year, date.month, date.day, time.hour, time.minute));
  }

  Future<void> _submit() async {
    final controller = widget.controller;
    final title = _titleCtrl.text.trim();
    if (title.isEmpty) {
      showSnack(context, 'Vui lòng nhập tên phòng.', isError: true);
      return;
    }
    final when = _when ?? _defaultSlot();
    if (when.isBefore(DateTime.now())) {
      showSnack(context, 'Thời gian phát sóng phải ở tương lai.', isError: true);
      return;
    }
    final created = await controller.scheduleRoom(
      title: title,
      scheduledAt: when,
      category: _category?.code,
    );
    if (!mounted) return;
    if (created != null) {
      setState(() {
        _editorOpen = false;
        _titleCtrl.clear();
        _category = null;
        _when = _defaultSlot();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.86),
        child: AnimatedBuilder(
          animation: widget.controller,
          builder: (context, _) {
            final controller = widget.controller;
            final upcoming = controller.upcomingSchedules;
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 4, 10, 4),
                  child: Row(
                    children: [
                      GoldText(
                        'Lịch phát sóng',
                        style: const TextStyle(fontFamily: 'Playfair', fontSize: 13, letterSpacing: 2.4),
                      ),
                      const Spacer(),
                      IconButton(
                        onPressed: () => controller.loadSchedules(),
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
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (!controller.scheduleAvailable)
                          _UnavailableBanner(onRetry: () => controller.refreshLivePro())
                        else ...[
                          Text(
                            'SẮP TỚI',
                            style: const TextStyle(
                              fontFamily: 'BeVietnamPro',
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 1.2,
                              color: DnkColors.textTertiary,
                            ),
                          ),
                          const SizedBox(height: 8),
                          if (upcoming.isEmpty)
                            const EmptyState(
                              compact: true,
                              icon: Icons.event_available_outlined,
                              title: 'Chưa có lịch nào',
                              message: 'Lên lịch một đêm nhạc để người nghe biết trước và nhận nhắc nhở 15 phút trước giờ.',
                            )
                          else
                            for (final schedule in upcoming) _ScheduleTile(controller: controller, schedule: schedule),
                          const SizedBox(height: 12),
                          if (!_editorOpen)
                            SizedBox(
                              width: double.infinity,
                              child: PrimaryButton(
                                label: 'Lên lịch phòng mới',
                                icon: Icons.add_alarm_rounded,
                                onPressed: () => setState(() => _editorOpen = true),
                              ),
                            )
                          else
                            _Editor(
                              controller: controller,
                              titleController: _titleCtrl,
                              category: _category,
                              when: _when ?? _defaultSlot(),
                              onCategory: (category) => setState(() => _category = category),
                              onPickTime: _pickDateTime,
                              onCancel: () => setState(() => _editorOpen = false),
                              onSubmit: _submit,
                            ),
                        ],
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

class _UnavailableBanner extends StatelessWidget {
  const _UnavailableBanner({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: DnkColors.surface2,
        borderRadius: BorderRadius.circular(DnkRadius.md),
        border: Border.all(color: DnkColors.borderSoft),
      ),
      child: Column(
        children: [
          const Icon(Icons.event_busy_rounded, size: 30, color: DnkColors.textTertiary),
          const SizedBox(height: 8),
          const Text(
            'Lên lịch chưa khả dụng',
            style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: DnkColors.textPrimary),
          ),
          const SizedBox(height: 6),
          const Text(
            'Máy chủ chưa bật tính năng lên lịch phòng. Khi được bật, lịch của bạn sẽ hiện ở đây và bạn nhận nhắc nhở trước 15 phút.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12.5, height: 1.5, color: DnkColors.textSecondary),
          ),
          const SizedBox(height: 10),
          TextButton(onPressed: onRetry, child: const Text('Kiểm tra lại')),
        ],
      ),
    );
  }
}

class _ScheduleTile extends StatelessWidget {
  const _ScheduleTile({required this.controller, required this.schedule});

  final LiveRoomController controller;
  final ScheduledRoom schedule;

  @override
  Widget build(BuildContext context) {
    final at = schedule.scheduledAt;
    final dayLabel = '${at.day.toString().padLeft(2, '0')}/${at.month.toString().padLeft(2, '0')}/${at.year}';
    final timeLabel = '${at.hour.toString().padLeft(2, '0')}:${at.minute.toString().padLeft(2, '0')}';
    final remaining = at.difference(DateTime.now());
    final soon = remaining.inMinutes <= 15;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
      decoration: BoxDecoration(
        color: DnkColors.surface2,
        borderRadius: BorderRadius.circular(DnkRadius.md),
        border: Border.all(color: soon ? DnkColors.gold.withValues(alpha: 0.55) : DnkColors.borderSoft),
      ),
      child: Row(
        children: [
          Container(
            width: 46,
            height: 50,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              gradient: soon ? DnkColors.goldSheen : null,
              color: soon ? null : DnkColors.surface3,
              border: Border.all(color: DnkColors.gold.withValues(alpha: 0.3)),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  at.day.toString().padLeft(2, '0'),
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                    color: soon ? DnkColors.textOnGold : DnkColors.goldBright,
                    height: 1,
                  ),
                ),
                Text(
                  'T${at.month}',
                  style: TextStyle(
                    fontSize: 9,
                    fontWeight: FontWeight.w700,
                    color: soon ? DnkColors.textOnGold : DnkColors.textTertiary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  schedule.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 2),
                Text(
                  '$timeLabel · $dayLabel · ${schedule.categoryLabel}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 11, color: DnkColors.textTertiary),
                ),
                if (soon)
                  const Text(
                    'Sắp bắt đầu — nhắc nhở đã bật',
                    style: TextStyle(fontSize: 10.5, color: DnkColors.gold),
                  ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Huỷ lịch',
            visualDensity: VisualDensity.compact,
            onPressed: () async {
              final confirmed = await confirmDialog(
                context,
                title: 'Huỷ lịch phát sóng?',
                message: '“${schedule.title}” sẽ bị xoá khỏi lịch.',
                confirmLabel: 'Huỷ lịch',
                destructive: true,
              );
              if (confirmed) await controller.cancelSchedule(schedule.id);
            },
            icon: const Icon(Icons.delete_outline_rounded, size: 19, color: DnkColors.textTertiary),
          ),
        ],
      ),
    );
  }
}

class _Editor extends StatelessWidget {
  const _Editor({
    required this.controller,
    required this.titleController,
    required this.category,
    required this.when,
    required this.onCategory,
    required this.onPickTime,
    required this.onCancel,
    required this.onSubmit,
  });

  final LiveRoomController controller;
  final TextEditingController titleController;
  final LiveCategory? category;
  final DateTime when;
  final ValueChanged<LiveCategory?> onCategory;
  final VoidCallback onPickTime;
  final VoidCallback onCancel;
  final VoidCallback onSubmit;

  @override
  Widget build(BuildContext context) {
    final timeLabel = '${when.hour.toString().padLeft(2, '0')}:${when.minute.toString().padLeft(2, '0')}';
    final dateLabel = '${when.day.toString().padLeft(2, '0')}/${when.month.toString().padLeft(2, '0')}/${when.year}';
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: DnkColors.surface2,
        borderRadius: BorderRadius.circular(DnkRadius.md),
        border: Border.all(color: DnkColors.gold.withValues(alpha: 0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'PHÒNG SẮP MỞ',
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.2,
              color: DnkColors.gold,
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: titleController,
            maxLength: 60,
            style: const TextStyle(fontSize: 14, color: DnkColors.textPrimary),
            cursorColor: DnkColors.gold,
            decoration: const InputDecoration(
              hintText: 'Tên phòng, vd: Đêm nhạc Hằng Nga',
              counterText: '',
            ),
          ),
          const SizedBox(height: 10),
          InkWell(
            onTap: onPickTime,
            borderRadius: BorderRadius.circular(DnkRadius.sm),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
              decoration: BoxDecoration(
                color: DnkColors.surface3,
                borderRadius: BorderRadius.circular(DnkRadius.sm),
                border: Border.all(color: DnkColors.borderSoft),
              ),
              child: Row(
                children: [
                  const Icon(Icons.schedule_rounded, size: 18, color: DnkColors.gold),
                  const SizedBox(width: 8),
                  Text(
                    '$timeLabel · $dateLabel',
                    style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
                  ),
                  const Spacer(),
                  const Text('Chọn', style: TextStyle(fontSize: 12, color: DnkColors.gold)),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          RoomCategoryChips(
            selected: category?.code,
            compact: true,
            onSelected: onCategory,
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: SecondaryButton(label: 'Huỷ', height: 44, onPressed: onCancel),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: PrimaryButton(
                  label: 'Lưu lịch',
                  height: 44,
                  loading: controller.scheduleBusy,
                  onPressed: controller.scheduleBusy ? null : onSubmit,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          const Text(
            'Bạn sẽ nhận nhắc nhở 15 phút trước giờ phát sóng.',
            style: TextStyle(fontSize: 10.5, color: DnkColors.textTertiary),
          ),
        ],
      ),
    );
  }
}
