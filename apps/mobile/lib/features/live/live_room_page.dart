import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:provider/provider.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../../core/api/api_exception.dart';
import '../../core/app_services.dart';
import '../../core/models/models.dart';
import '../../core/platform/live_pip.dart';
import '../../core/router/routes.dart';
import '../../core/state/app_settings.dart';
import '../../core/state/mini_player.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/brand.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/premium_motion.dart';
import '../../features/gift/gift_exports.dart';
import '../chat/dm_entry.dart';
import '../chat/dm_recorder.dart';
import '../social/decree147_gate.dart';
import '../../services/audio/live_audio_engine.dart' show AudioEngineState;
import '../../services/audio/media_engine_adapter.dart'
    show MicInputSelectorSheet;
import '../../services/audio/mic_permission.dart' show MicPermissionResult;
import '../../services/audio/mic_profile.dart' show VoicePreset;
import 'live_room_controller.dart';
import 'live_pro_api.dart';
import 'widgets/category_chips.dart';
import 'widgets/connection_banner.dart';
import 'widgets/chat_overlay.dart';
import 'widgets/floating_reactions.dart';
import 'widgets/gift_leaderboard_sheet.dart';
import 'widgets/hearts_layer.dart';
import 'widgets/live_badge.dart';
import 'widgets/live_controls.dart';
import 'widgets/live_room_hud.dart';
import 'widgets/live_toast_layer.dart';
import 'widgets/mic_queue_sheet.dart';
import 'widgets/mic_test_sheet.dart';
import 'widgets/petal_fairy_banner.dart';
import 'widgets/quick_action_bar.dart';
import 'widgets/quick_profile_sheet.dart';
import 'widgets/room_history_sheet.dart';
import 'widgets/room_more_menu.dart';
import 'widgets/room_share_sheet.dart';
import 'widgets/live_room_cover_backdrop.dart';
import 'widgets/room_themes.dart';
import 'widgets/schedule_sheet.dart';
import 'widgets/viewer_marquee.dart';
import 'live_music_controller.dart';
import 'music_sheet.dart';
import 'widgets/seat_widget.dart';
import 'widgets/speaking_ring.dart';
import 'widgets/viewers_sheet.dart';

/// The immersive live-room screen (route `Routes.liveRoom`).
///
/// The widget itself is intentionally stateless: the actual session
/// ([LiveRoomController]) is owned above the route via [MiniPlayerState], so
/// popping this screen keeps the audio alive and drops into the mini-player.
/// The stateful [_LiveRoomView] only owns ephemeral UI (scroll/input/dialogs).
class LiveRoomPage extends StatelessWidget {
  const LiveRoomPage({
    super.key,
    required this.args,
    @visibleForTesting this.controllerOverride,
    @visibleForTesting this.coverImageOverride,
    @visibleForTesting this.fixedSceneSeconds,
  });

  final LiveRoomArgs args;
  final LiveRoomController? controllerOverride;
  final ImageProvider? coverImageOverride;
  final double? fixedSceneSeconds;

  @override
  Widget build(BuildContext context) => _LiveRoomView(
        args: args,
        controllerOverride: controllerOverride,
        coverImageOverride: coverImageOverride,
        fixedSceneSeconds: fixedSceneSeconds,
      );
}

class _LiveRoomView extends StatefulWidget {
  const _LiveRoomView({
    required this.args,
    this.controllerOverride,
    this.coverImageOverride,
    this.fixedSceneSeconds,
  });

  final LiveRoomArgs args;
  final LiveRoomController? controllerOverride;
  final ImageProvider? coverImageOverride;
  final double? fixedSceneSeconds;

  @override
  State<_LiveRoomView> createState() => _LiveRoomViewState();
}

class _LiveRoomViewState extends State<_LiveRoomView> {
  LiveRoomController? _controller;
  bool _booting = true;
  bool _endedHandled = false;
  bool _permissionSheetShown = false;
  bool _inviteSheetOpen = false;
  bool _seatSheetOpen = false;
  final ValueNotifier<bool> _effectActive = ValueNotifier<bool>(false);
  final ValueNotifier<bool> _giftDrawerOpen = ValueNotifier<bool>(false);
  LiveCoverDisplayConfig _coverConfig = const LiveCoverDisplayConfig();
  bool _themeOverridden = false;
  Timer? _audioPreloadTimer;

  /// v3.5.0 - room background music.
  ///
  /// The *player* lives on [LiveRoomController] so it survives this route being
  /// popped into the mini-player; the page only mirrors "is something playing"
  /// into the top-bar dot. `_musicSub` follows the controller's stream purely to
  /// rebuild that indicator.
  StreamSubscription<RoomMusicState?>? _musicSub;
  bool _musicPlaying = false;

  /// v3.10.0 — the DJ's chosen backdrop. Local-only for now: the backend has no
  /// `room.theme` column yet, so the selection is a per-session mood rather than
  /// a synced room setting (a listener sees their own default).
  RoomTheme _roomTheme = RoomTheme.moonPalace;
  StreamSubscription<ScheduledRoom>? _scheduleReminderSub;
  StreamSubscription<ApiException>? _decree147Sub;
  bool _decree147SheetOpen = false;
  bool? _djFollowing;
  String? _djFollowTrackedId;
  bool _djFollowBusy = false;
  VoiceRecorder? _voiceRecorder;
  Timer? _recordTimer;
  int _recordSeconds = 0;
  bool _recording = false;
  bool _voiceStarting = false;
  bool _voiceStopping = false;
  bool _voiceHoldActive = false;
  bool _voiceCancelGesture = false;
  DateTime? _recordStartedAt;
  double _voiceHoldStartDx = 0;
  bool _mediaBusy = false;

  /// True while the Android host is showing us in a floating PiP window. Drives
  /// the compact layout in [_buildPip]; never true on other platforms.
  final ValueNotifier<bool> _inPip = LivePip.instance.inPip;

  static const int _maxVoiceSeconds = 60;

  final TextEditingController _chatController = TextEditingController();
  final FocusNode _chatFocus = FocusNode();

  @override
  void initState() {
    super.initState();
    // Keep the screen awake while the room is on top (best-effort, web-safe).
    unawaited(_enableWakelock());
    // Arm Android picture-in-picture for the whole visit: a home swipe then
    // floats the room instead of hiding it (no-op off Android / before 12).
    unawaited(LivePip.instance.arm(enabled: true));
    WidgetsBinding.instance.addPostFrameCallback((_) => _boot());
  }

  Future<void> _enableWakelock() async {
    try {
      if (!kIsWeb) await WakelockPlus.enable();
    } catch (_) {
      // plugin unavailable (tests/desktop) — the room still works
    }
  }

  Future<void> _disableWakelock() async {
    try {
      if (!kIsWeb) await WakelockPlus.disable();
    } catch (_) {
      // ignore
    }
  }

  Future<void> _boot() async {
    if (!mounted) return;
    if (widget.controllerOverride == null && widget.args.roomId.trim().isEmpty) {
      AppNav.root(Routes.shell);
      return;
    }
    try {
      final override = widget.controllerOverride;
      LiveRoomController controller;
      if (override != null) {
        controller = override;
      } else {
        final mini = context.dnk.miniPlayer;
        final existing = mini.session;
        if (existing is LiveRoomController &&
            existing.roomId == widget.args.roomId &&
            !existing.isClosed &&
            !existing.isEnded) {
          // Re-opening from the mini-player: reuse the live session (audio keeps
          // playing, no re-join, no gap).
          controller = existing;
        } else {
          controller = await LiveRoomController.open(context, widget.args);
        }
      }
      if (!mounted) return;
      _controller = controller;
      final alreadyEnded = controller.isEnded;
      _endedHandled = alreadyEnded;
      if (alreadyEnded) {
        _coverConfig = LiveCoverPrefs.forUrl(controller.coverUrl);
        setState(() => _booting = false);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _handleEnded(controller);
        });
        return;
      }
      controller.attachPage();
      controller.addListener(_onControllerChanged);
      _coverConfig = LiveCoverPrefs.forUrl(controller.coverUrl);
      _syncDjFollowState(controller.room?.dj);
      setState(() => _booting = false);
      _watchMusic(controller);
      // Defer gift WAV priming by 2 s on native mobile so WebRTC voice
      // handshake & initial room render run completely uncontested.
      // On Flutter Web (`kIsWeb`), skip eager room-boot audio/plate preloads
      // completely so we never allocate 5 idle `web.AudioContext`s or run
      // heavy image decodes before the user opens the gift drawer.
      if (widget.controllerOverride == null && !kIsWeb) {
        _audioPreloadTimer?.cancel();
        _audioPreloadTimer = Timer(const Duration(seconds: 2), () {
          if (!mounted || controller.isClosed || controller.isEnded) return;
          unawaited(controller.giftAudio.preload());
          if (GiftIconCache.peek(kGiftFlower) == null) {
            unawaited(preloadGiftIcons(context));
          }
        });
      }
      // 15-minute "sắp lên sóng" reminder for scheduled rooms.
      _scheduleReminderSub?.cancel();
      _scheduleReminderSub = controller.scheduleReminders.listen((schedule) {
        if (mounted) unawaited(showScheduleReminder(context, schedule));
      });
      // Decree 147 phone-OTP gate triggered by chat / seat / image / gift errors.
      _decree147Sub?.cancel();
      _decree147Sub = controller.decree147Required.listen((err) {
        if (!mounted || _decree147SheetOpen) return;
        _decree147SheetOpen = true;
        unawaited(
          handleDecree147Error(context, err).whenComplete(() {
            _decree147SheetOpen = false;
          }),
        );
      });
      _maybeShowInvite();
      _maybeShowPermissionSheet();
    } catch (e) {
      if (!mounted) return;
      setState(() => _booting = false);
      AppNav.snack(
        'Không mở được phòng Live: ${ApiException.friendlyMessage(e)}',
        isError: true,
      );
    }
  }

  // ------------------------------------------------------------- room music
  /// Mirrors the room's music state into the top-bar indicator dot.
  void _watchMusic(LiveRoomController controller) {
    _musicPlaying = controller.roomMusic?.playing ?? false;
    _musicSub?.cancel();
    _musicSub = controller.roomMusicStream.listen((state) {
      if (!mounted) return;
      final playing = state?.playing ?? false;
      if (playing == _musicPlaying) return;
      setState(() => _musicPlaying = playing);
    });
  }

  Future<void> _openMusicSheet(LiveRoomController controller) async {
    Haptics.tap();
    await showMusicSheet(context, controller: controller);
  }

  void _syncDjFollowState(User? dj) {
    if (dj == null || dj.id.isEmpty) return;
    if (_djFollowTrackedId != dj.id) {
      _djFollowTrackedId = dj.id;
      _djFollowing = dj.isFollowing;
    }
  }

  Future<void> _toggleFollowDj(User dj) async {
    if (_djFollowBusy) return;
    final currentlyFollowing = _djFollowing ?? dj.isFollowing;
    setState(() => _djFollowBusy = true);
    Haptics.tap();
    try {
      final nowFollowing = currentlyFollowing
          ? !(await context.api.unfollow(dj.id))
          : await context.api.follow(dj.id);
      if (!mounted) return;
      setState(() {
        _djFollowing = currentlyFollowing ? !nowFollowing : nowFollowing;
      });
    } on ApiException catch (e) {
      if (mounted) showSnack(context, e.friendly, isError: true);
    } catch (_) {
      if (mounted) showSnack(context, 'Không cập nhật được theo dõi.', isError: true);
    } finally {
      if (mounted) setState(() => _djFollowBusy = false);
    }
  }

  @override
  void dispose() {
    // Never leave auto-PiP armed after the room closes: the next home swipe from
    // Home or Profile must behave normally.
    unawaited(LivePip.instance.arm(enabled: false));
    unawaited(_disableWakelock());
    unawaited(_scheduleReminderSub?.cancel());
    unawaited(_decree147Sub?.cancel());
    _audioPreloadTimer?.cancel();
    _audioPreloadTimer = null;
    _effectActive.dispose();
    _giftDrawerOpen.dispose();
    _recordTimer?.cancel();
    if (_recording) unawaited(_voiceRecorder?.cancel() ?? Future<void>.value());
    _chatController.dispose();
    _chatFocus.dispose();
    unawaited(_musicSub?.cancel());
    _musicSub = null;
    final controller = _controller;
    if (controller != null && !controller.isClosed) {
      controller.removeListener(_onControllerChanged);
      controller.detachPage();
    }
    super.dispose();
  }

  void _onControllerChanged() {
    final controller = _controller;
    if (controller == null) return;
    _syncDjFollowState(controller.room?.dj);
    if (controller.isEnded && !_endedHandled) {
      _endedHandled = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => _handleEnded(controller));
      return;
    }
    _maybeShowPermissionSheet();
    _maybeShowInvite();
    _maybeShowSeatSheet();
    if (mounted) setState(() {});
  }

  // ------------------------------------------------------------------ dialogs
  Future<void> _handleEnded(LiveRoomController controller) async {
    if (!mounted) return;
    if (controller.leftVoluntarily) {
      await _exitToShell();
      return;
    }
    final kicked = controller.wasKicked;
    final djName = controller.room?.dj?.displayName.trim() ?? controller.djName.trim();
    final roomTitle = controller.title.trim();
    final title = kicked
        ? 'Bạn đã bị mời ra khỏi phòng'
        : (controller.endedByAdmin ? 'Phòng Live đã bị dừng' : 'Phòng Live đã kết thúc');
    final defaultClosedMsg = djName.isNotEmpty
        ? 'DJ $djName đã đóng phòng${roomTitle.isNotEmpty ? ' "$roomTitle"' : ''}. Cảm ơn bạn đã lắng nghe, hẹn gặp bạn ở phòng tiếp theo!'
        : 'DJ đã kết thúc phòng Live. Cảm ơn bạn đã lắng nghe, hẹn gặp bạn ở phòng tiếp theo!';
    final message = controller.endMessage ??
        (kicked
            ? 'Bạn đã bị mời ra khỏi phòng Live này.'
            : (controller.endedByAdmin
                ? 'Ban quản trị đã dừng phòng Live này.'
                : defaultClosedMsg));
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        backgroundColor: DnkColors.surface2,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(DnkRadius.lg),
          side: BorderSide(
            color: (kicked || controller.endedByAdmin)
                ? DnkColors.danger.withValues(alpha: 0.45)
                : DnkColors.gold.withValues(alpha: 0.45),
          ),
        ),
        icon: Container(
          width: 52,
          height: 52,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: ((kicked || controller.endedByAdmin) ? DnkColors.danger : DnkColors.gold)
                .withValues(alpha: 0.14),
            border: Border.all(
              color: ((kicked || controller.endedByAdmin) ? DnkColors.danger : DnkColors.gold)
                  .withValues(alpha: 0.42),
            ),
          ),
          child: Icon(
            kicked
                ? (controller.kickedBanned ? Icons.block_rounded : Icons.person_off_rounded)
                : (controller.endedByAdmin ? Icons.gavel_rounded : Icons.radio_rounded),
            color: (kicked || controller.endedByAdmin) ? DnkColors.danger : DnkColors.goldBright,
            size: 26,
          ),
        ),
        title: Text(
          title,
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontFamily: 'BeVietnamPro',
            fontWeight: FontWeight.w700,
            color: DnkColors.textPrimary,
          ),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontFamily: 'BeVietnamPro',
                fontSize: 13.5,
                height: 1.45,
                color: DnkColors.textSecondary,
              ),
            ),
            if (!kicked && !controller.endedByAdmin && roomTitle.isNotEmpty) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: DnkColors.ink.withValues(alpha: 0.45),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: DnkColors.borderSoft),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.graphic_eq_rounded, size: 15, color: DnkColors.gold),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        djName.isNotEmpty ? '$roomTitle · DJ $djName' : roomTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontFamily: 'BeVietnamPro',
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: DnkColors.goldBright,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
        actionsAlignment: MainAxisAlignment.center,
        actions: [
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: (kicked || controller.endedByAdmin)
                  ? DnkColors.danger
                  : DnkColors.gold,
              foregroundColor: (kicked || controller.endedByAdmin)
                  ? Colors.white
                  : DnkColors.textOnGold,
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 10),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
            ),
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text(
              'Về sảnh chính',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
    if (!mounted) return;
    if (!kicked) {
      // LIVE-PRO: show the real ended-room recap (title, DJ, duration, peak,
      // likes, diamonds) when the record is available — never fabricated.
      try {
        for (var i = 0; i < 6 && controller.lastRecap == null; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 300));
          if (!mounted) return;
        }
        if (mounted && controller.lastRecap != null) {
          await showRoomRecapSheet(context, controller: controller);
        }
      } catch (e) {
        debugPrint('LiveRoomPage recap failed: $e');
      }
    }
    if (!mounted) return;
    await _leaveSession(controller);
    if (!mounted) return;
    await _exitToShell();
  }

  Future<void> _leaveSession(LiveRoomController controller) async {
    final mini = context.dnk.miniPlayer;
    try {
      if (identical(mini.session, controller)) {
        await mini.leaveRoom();
      } else {
        await controller.leaveRoom();
      }
    } catch (_) {
      // best effort
    }
  }

  Future<void> _exitToShell() async {
    if (!mounted) return;
    final navigator = Navigator.of(context);
    if (navigator.canPop()) {
      navigator.pop();
    } else {
      AppNav.root(Routes.shell);
    }
  }

  void _maybeShowPermissionSheet() {
    final controller = _controller;
    if (controller == null) return;
    if (!controller.micPermissionDenied) {
      // Permission recovered: allow sheet to guide again if revoked later.
      _permissionSheetShown = false;
      return;
    }
    if (_permissionSheetShown) return;
    _permissionSheetShown = true;
    WidgetsBinding.instance.addPostFrameCallback((_) => _showPermissionSheet());
  }

  Future<void> _showPermissionSheet() async {
    if (!mounted) return;
    final controller = _controller;
    final initialStatus = controller?.micPermissionResult ?? MicPermissionResult.denied;
    await DnkBottomSheet.show<void>(
      context,
      child: _MicPermissionSheetContent(
        controller: controller,
        initialStatus: initialStatus,
        onGranted: () {
          if (controller != null && controller.canPublish && !controller.isMicOn) {
            unawaited(controller.toggleMic(true));
          }
          if (mounted) {
            showSnack(context, 'Đã cấp quyền micro! Bạn có thể lên ghế hoặc bật mic ngay.');
          }
        },
      ),
    );
    _permissionSheetShown = true;
  }

  void _maybeShowInvite() {
    final controller = _controller;
    if (controller == null || _inviteSheetOpen) return;
    final invite = controller.pendingInvite;
    if (invite == null) return;
    _inviteSheetOpen = true;
    WidgetsBinding.instance.addPostFrameCallback((_) => _showInviteSheet(controller, invite));
  }

  Future<void> _showInviteSheet(LiveRoomController controller, SeatInvite invite) async {
    if (!mounted) return;
    final accept = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        backgroundColor: DnkColors.surface2,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(DnkRadius.lg),
          side: const BorderSide(color: DnkColors.border),
        ),
        icon: const Icon(Icons.how_to_reg_rounded, color: DnkColors.gold, size: 30),
        title: const Text('Lời mời lên ghế'),
        content: Text(
          '${invite.by.displayName} mời bạn lên ghế ${invite.seatIndex + 1} để cùng trò chuyện.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Từ chối', style: TextStyle(color: DnkColors.textTertiary)),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Lên ghế', style: TextStyle(color: DnkColors.gold, fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    );
    _inviteSheetOpen = false;
    if (!mounted || accept == null) {
      await controller.declineSeatInvite();
      return;
    }
    if (accept) {
      await controller.acceptSeatInvite(invite);
    } else {
      await controller.declineSeatInvite();
    }
  }

  void _maybeShowSeatSheet() {
    final controller = _controller;
    if (controller == null || !controller.canModerate || _seatSheetOpen) return;
    if (controller.pendingSeatRequests.isEmpty) return;
    _seatSheetOpen = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      await showSeatRequestsSheet(context, controller: controller);
      _seatSheetOpen = false;
    });
  }

  // ------------------------------------------------------------------ actions
  void _onSeatTap(Seat seat) {
    final controller = _controller!;
    final user = seat.user;
    if (seat.isOccupied && user != null) {
      showQuickProfileSheet(
        context,
        user: user,
        controller: controller,
        seatIndex: seat.index,
        canModerate: controller.canModerateTarget(user.id),
      );
      return;
    }
    if (seat.isRequested) {
      if (controller.canModerate) {
        showSeatRequestsSheet(context, controller: controller);
      } else {
        showSnack(context, 'Yêu cầu lên ghế của bạn đang chờ DJ duyệt.');
      }
      return;
    }
    // Locked seat.
    if (seat.isLocked) {
      if (controller.canModerate) {
        _onSeatLongPress(seat);
      } else {
        showSnack(context, 'Ghế #${seat.index + 1} đang được DJ tạm khoá.');
      }
      return;
    }
    // Empty seat.
    if (controller.isDj) {
      _onSeatLongPress(seat);
      return;
    }
    if (controller.mySeatIndex >= 0) {
      showSnack(context, 'Bạn đang ở ghế ${controller.mySeatIndex + 1}.');
      return;
    }
    if (controller.pendingInvite != null) {
      _maybeShowInvite();
      return;
    }
    // LIVE-PRO: with a real queue available, "Xin lên ghế" joins the queue
    // (position badge + auto-seat when a seat opens). Otherwise keep the
    // existing direct seat-request behaviour.
    if (controller.queueAvailable) {
      unawaited(showMicQueueSheet(context, controller: controller));
      return;
    }
    unawaited(_requestSeatWithMicTest(controller, seat.index));
  }

  /// Seat request with a microphone check first (v3.11.0).
  Future<void> _requestSeatWithMicTest(
    LiveRoomController controller,
    int seatIndex,
  ) async {
    if (!mounted) return;
    _permissionSheetShown = false;
    await controller.testMicThenRequestSeat(
      seatIndex,
      confirm: (levelStream, permissionGranted) => showMicTestSheet(
        context,
        levelStream: levelStream,
        micPermissionGranted: permissionGranted,
        seatLabel: 'ghế ${seatIndex + 1}',
        deviceRouter: controller.audioDeviceRouter,
        onDeviceChanged: () => unawaited(controller.refreshAudioInput()),
      ),
    );
  }

  void _onSeatLongPress(Seat seat) {
    final controller = _controller!;
    final user = seat.user;
    if (user == null) {
      if (!controller.canModerate) return;
      DnkBottomSheet.actions(
        context,
        title: 'Quản lý ghế #${seat.index + 1}',
        actions: [
          SheetAction(
            label: seat.isLocked ? 'Mở khoá ghế #${seat.index + 1}' : 'Khoá ghế #${seat.index + 1}',
            icon: seat.isLocked ? Icons.lock_open_rounded : Icons.lock_outline_rounded,
            onTap: () => controller.toggleSeatLock(seat.index, !seat.isLocked),
          ),
          if (!seat.isLocked)
            SheetAction(
              label: 'Mời thính giả lên ghế #${seat.index + 1}',
              icon: Icons.person_add_alt_1_rounded,
              onTap: () => showViewersSheet(context, controller: controller),
            ),
        ],
      );
      return;
    }
    final mine = user.id == controller.myId;
    final canModThis = controller.canModerateTarget(user.id);
    final actions = <SheetAction>[
      SheetAction(
        label: 'Xem hồ sơ',
        icon: Icons.person_outline_rounded,
        onTap: () => showQuickProfileSheet(
          context,
          user: user,
          controller: controller,
          seatIndex: seat.index,
          canModerate: canModThis,
        ),
      ),
      if (!mine)
        SheetAction(
          label: 'Nhắn tin riêng',
          icon: Icons.chat_bubble_outline_rounded,
          onTap: () => openDmWithUser(context, userId: user.id, displayName: user.displayName),
        ),
      if (canModThis && seat.isOccupied) ...[
        SheetAction(
          label: seat.hostMuted
              ? 'Mở khoá micro khách (Host Unmute)'
              : 'Tạm tắt micro khách (Host Mute)',
          icon: seat.hostMuted ? Icons.mic_rounded : Icons.voice_over_off_rounded,
          onTap: () => controller.toggleSeatHostMute(seat.index, !seat.hostMuted),
        ),
        SheetAction(
          label: 'Mời xuống ghế',
          icon: Icons.person_remove_alt_1_rounded,
          danger: true,
          onTap: () => controller.removeFromSeat(seat.index),
        ),
      ],
    ];
    DnkBottomSheet.actions(context, title: user.displayName, actions: actions);
  }

  Future<void> _sendChat() async {
    final controller = _controller;
    if (controller == null) return;
    final text = _chatController.text.trim();
    if (text.isEmpty) return;
    _chatController.clear();
    controller.sendText(text);
  }

  /// Chat image: gallery **or** camera → `/media` (purpose `live`, falling back
  /// to `chat` on older servers) → `chat:send {type:'image'}`.
  Future<void> _sendImage() async {
    final controller = _controller;
    if (controller == null || _mediaBusy) return;
    Haptics.tap();
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) => Container(
        decoration: const BoxDecoration(
          color: DnkColors.surface,
          borderRadius: BorderRadius.vertical(top: Radius.circular(DnkRadius.xl)),
          border: Border(top: BorderSide(color: DnkColors.border)),
        ),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 6),
                child: Row(
                  children: [
                    GoldText(
                      'Gửi ảnh vào phòng',
                      style: const TextStyle(fontFamily: 'Playfair', fontSize: 13, letterSpacing: 2.0),
                    ),
                  ],
                ),
              ),
              ListTile(
                leading: const Icon(Icons.photo_library_outlined, color: DnkColors.gold),
                title: const Text('Chọn từ thư viện', style: TextStyle(fontSize: 14)),
                onTap: () => Navigator.of(sheetContext).pop(ImageSource.gallery),
              ),
              if (!kIsWeb)
                ListTile(
                  leading: const Icon(Icons.photo_camera_outlined, color: DnkColors.gold),
                  title: const Text('Chụp ảnh mới', style: TextStyle(fontSize: 14)),
                  onTap: () => Navigator.of(sheetContext).pop(ImageSource.camera),
                ),
              const SizedBox(height: 10),
            ],
          ),
        ),
      ),
    );
    if (source == null || !mounted) return;
    if (source == ImageSource.camera && !kIsWeb) {
      final status = await Permission.camera.request();
      if (!status.isGranted) {
        if (mounted) showSnack(context, 'Cần quyền camera để chụp ảnh.', isError: true);
        return;
      }
    }
    setState(() => _mediaBusy = true);
    try {
      final picked = await pickImageBytesSafely(
        source: kIsWeb ? ImageSource.gallery : source,
        maxDimension: 1440,
      );
      if (picked == null || !mounted) return;
      await controller.sendImageBytes(picked.bytes, mimeType: picked.mimeType);
    } catch (e) {
      if (mounted) {
        showSnack(
          context,
          'Không gửi được ảnh: ${ApiException.friendlyMessage(e)}',
          isError: true,
        );
      }
    } finally {
      if (mounted) setState(() => _mediaBusy = false);
    }
  }

  Future<void> _startVoiceRecording(
    LiveRoomController controller, {
    required bool isHold,
    double startDx = 0,
  }) async {
    if (_recording || _voiceStarting || _voiceStopping || _mediaBusy || !controller.joined) {
      return;
    }
    if (controller.isChatLocked && !controller.isDj) {
      showSnack(context, 'Chủ phòng đã khoá chat.', isError: true);
      return;
    }
    _voiceStarting = true;
    _voiceHoldActive = isHold;
    _voiceCancelGesture = false;
    _voiceHoldStartDx = startDx;
    Haptics.heavy();
    try {
      if (!kIsWeb) {
        final perm = await Permission.microphone.request();
        if (!perm.isGranted) {
          _voiceStarting = false;
          _voiceHoldActive = false;
          if (mounted) {
            showSnack(context, 'Cần cấp quyền Micro để gửi bình luận ghi âm.', isError: true);
          }
          return;
        }
      }
      // If user already released the finger while permission/recorder was booting, abort cleanly.
      if (isHold && !_voiceHoldActive) {
        _voiceStarting = false;
        return;
      }
      final recorder = _voiceRecorder ??= createVoiceRecorder();
      await recorder.start();
      if (!mounted) {
        _voiceStarting = false;
        unawaited(recorder.cancel());
        return;
      }
      if (isHold && !_voiceHoldActive) {
        _voiceStarting = false;
        await recorder.cancel();
        return;
      }
      _voiceStarting = false;
      _recordStartedAt = DateTime.now();
      setState(() {
        _recording = true;
        _recordSeconds = 0;
      });
      _recordTimer?.cancel();
      _recordTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted || !_recording) return;
        setState(() => _recordSeconds += 1);
        if (_recordSeconds >= _maxVoiceSeconds) {
          unawaited(_stopVoiceRecording(controller, send: true));
        }
      });
    } catch (e) {
      _voiceStarting = false;
      _voiceHoldActive = false;
      if (!mounted) return;
      final unsupported = e is UnsupportedError;
      showSnack(
        context,
        unsupported
            ? 'Thiết bị này chưa hỗ trợ ghi âm trong trình duyệt.'
            : 'Không mở được micro để ghi âm: ${ApiException.friendlyMessage(e)}',
        isError: true,
      );
      unawaited(_voiceRecorder?.cancel() ?? Future<void>.value());
    }
  }

  Future<void> _stopVoiceRecording(LiveRoomController controller, {required bool send}) async {
    _voiceHoldActive = false;
    // If finger was released before async start() completed, _startVoiceRecording will abort cleanly.
    if (_voiceStarting) return;
    if (!_recording || _voiceStopping) return;
    _voiceStopping = true;
    _recordTimer?.cancel();
    _recordTimer = null;
    final elapsedMs = _recordStartedAt == null
        ? _recordSeconds * 1000
        : DateTime.now().difference(_recordStartedAt!).inMilliseconds;
    _recordStartedAt = null;
    final cancelledBySlide = _voiceCancelGesture;
    _voiceCancelGesture = false;
    if (mounted) {
      setState(() {
        _recording = false;
        _recordSeconds = 0;
      });
    }
    final recorder = _voiceRecorder;
    if (recorder == null) {
      _voiceStopping = false;
      return;
    }
    if (!send || cancelledBySlide || elapsedMs < 450) {
      try {
        await recorder.cancel();
      } finally {
        _voiceStopping = false;
      }
      if (mounted && send && !cancelledBySlide && elapsedMs < 450) {
        showSnack(context, 'Ghi âm quá ngắn — giữ hoặc chạm mic lâu hơn chút nhé.');
      }
      return;
    }
    Haptics.impact();
    try {
      final clip = await recorder.stop();
      if (clip == null || clip.bytes.isEmpty) {
        if (mounted) showSnack(context, 'Không thu được âm thanh.', isError: true);
        return;
      }
      final durationMs = elapsedMs.clamp(450, _maxVoiceSeconds * 1000);
      if (mounted) setState(() => _mediaBusy = true);
      await controller.sendVoiceBytes(clip.bytes, mimeType: clip.mimeType, durationMs: durationMs);
    } catch (e) {
      if (mounted) {
        showSnack(
          context,
          'Không gửi được tin nhắn thoại: ${ApiException.friendlyMessage(e)}',
          isError: true,
        );
      }
    } finally {
      _voiceStopping = false;
      if (mounted) setState(() => _mediaBusy = false);
    }
  }

  Future<void> _openGift() async {
    final controller = _controller;
    if (controller == null) return;
    Haptics.tap();
    controller.giftSender.syncIfIdle(controller.me?.diamonds, controller.me?.isUnlimitedDiamonds);
    if (widget.controllerOverride == null && GiftIconCache.peek(kGiftFlower) == null) {
      unawaited(preloadGiftIcons(context));
    }
    if (mounted && !_giftDrawerOpen.value) _giftDrawerOpen.value = true;
  }

  Future<void> _toggleMic() async {
    final controller = _controller;
    if (controller == null) return;
    Haptics.tap();
    if (!controller.canPublish) {
      final empty = controller.seats.where((s) => s.isEmpty).toList();
      if (empty.isEmpty) {
        showSnack(context, 'Tất cả ghế khách mời hiện đã có người ngồi.', isError: true);
        return;
      }
      await _requestSeatWithMicTest(controller, empty.first.index);
      return;
    }
    if (!controller.isMicOn) _permissionSheetShown = false;
    await controller.toggleMic(!controller.isMicOn);
  }

  Future<void> _seatActions() async {
    final controller = _controller;
    if (controller == null) return;
    if (!controller.isSeated) return;
    final leave = await confirmDialog(
      context,
      title: 'Rời ghế?',
      message: 'Bạn sẽ tắt micro và trở lại làm người nghe.',
      confirmLabel: 'Rời ghế',
      destructive: true,
    );
    if (leave) await controller.leaveSeat();
  }

  // ------------------------------------------------------------------ build
  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    return ValueListenableBuilder<bool>(
      valueListenable: _giftDrawerOpen,
      builder: (context, drawerOpen, child) => PopScope(
        canPop: !drawerOpen,
        // Collapsing (back gesture, the chevron, or a PiP restore that pops) must
        // flip the shared state *before* the shell rebuilds, so the mini-player
        // bar slides up in the same frame the room disappears.
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) {
            if (_giftDrawerOpen.value) {
              _giftDrawerOpen.value = false;
            }
            return;
          }
          final c = _controller;
          if (c != null && !c.isEnded && !c.isClosed) c.setRouteOpen(false);
        },
        child: child!,
      ),
      child: Scaffold(
        backgroundColor: DnkColors.ink,
        resizeToAvoidBottomInset: true,
        body: ValueListenableBuilder<bool>(
          valueListenable: _inPip,
          builder: (context, inPip, _) {
            if (controller == null || _booting || (controller.joining && !controller.joined)) {
              return const RoomLoadingView();
            }
            if (controller.fatal && !controller.joined) {
              return RoomErrorView(controller: controller);
            }
            // If the room already ended before/during mount (coordinator already
            // disposed), keep a clean backdrop so the DJ-ended dialog mounts
            // cleanly without touching disposed GiftCoordinator ValueNotifiers.
            if (controller.isEnded && controller.giftCoordinator.isDisposed) {
              return _background(controller);
            }
            // The floating window is a few hundred px wide: the full room layout
            // (top bar + stage + chat + controls) would overflow it, so it gets a
            // dedicated surface built for that size.
            if (inPip) return _buildPip(controller);
            return _buildRoom(context, controller);
          },
        ),
      ),
    );
  }

  /// The layout shown while Android holds the room in its picture-in-picture
  /// window. Deliberately three elements — who is live, that it is live, and one
  /// tap target to get back — because everything else is unreadable at ~200 px.
  Widget _buildPip(LiveRoomController controller) {
    final dj = controller.room?.dj;
    return Stack(
      fit: StackFit.expand,
      children: [
        _background(controller),
        SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    SpeakingRing(
                      dimension: 54,
                      strokeWidth: 2,
                      speaking: controller.isConnected,
                      child: DnkAvatar(
                        imageUrl: dj?.avatarUrl,
                        initials: dj?.initials ?? 'DJ',
                        size: 44,
                      ),
                    ),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const LiveBadge(compact: true),
                          const SizedBox(height: 3),
                          Text(
                            dj?.displayName ?? controller.djName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontFamily: 'BeVietnamPro',
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: DnkColors.textPrimary,
                              height: 1.15,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const Spacer(),
                Row(
                  children: [
                    Expanded(
                      child: ValueListenableBuilder<int>(
                        valueListenable: controller.viewerCountNotifier,
                        builder: (_, count, _) => Text(
                          '$count đang nghe',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 11, color: DnkColors.textSecondary),
                        ),
                      ),
                    ),
                    _PipIconButton(
                      icon: controller.isMuted ? Icons.volume_off_rounded : Icons.volume_up_rounded,
                      onTap: () => controller.setMuted(!controller.isMuted),
                    ),
                    const SizedBox(width: 6),
                    // Leaving from the floating window must also dismiss the
                    // route underneath; if the user is the DJ, end the room so
                    // every viewer receives the DJ-closed notification.
                    _PipIconButton(
                      icon: Icons.close_rounded,
                      onTap: () {
                        final navigator = Navigator.of(context);
                        final mini = context.dnk.miniPlayer;
                        final Future<void> action = controller.isDj
                            ? controller.endRoom().then((_) => mini.leaveRoom())
                            : mini.leaveRoom();
                        unawaited(action.whenComplete(() {
                          if (mounted) navigator.maybePop();
                        }));
                      },
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildRoom(BuildContext context, LiveRoomController controller) {
    final soundEnabled = context.select<AppSettings, bool>((s) => s.soundEnabled);
    final giftSfxEnabled = context.select<AppSettings, bool>((s) => s.giftSfxEnabled);
    final hasCover = widget.coverImageOverride != null || controller.coverUrl.trim().isNotEmpty;

    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: kIsWeb
          ? (_) {
              if (controller.needsAudioGestureNotifier.value) {
                unawaited(controller.resumeLiveAudio());
              }
            }
          : null,
      child: Stack(
      fit: StackFit.expand,
      children: [
        GiftEffectHost(
          coordinator: controller.giftCoordinator,
          audio: controller.giftAudio,
          localUserId: controller.myId,
          roomTitle: controller.title,
          audioLevelListenable: controller.audioLevelNotifier,
          muted: !(soundEnabled && giftSfxEnabled),
          onEffectStart: (_) {
            controller.setGiftVfxDucking(true);
            if (mounted && !_effectActive.value) _effectActive.value = true;
          },
          onEffectEnd: (_) {
            if (controller.giftCoordinator.queue.waiting.isEmpty) {
              controller.setGiftVfxDucking(false);
            }
            if (mounted &&
                _effectActive.value &&
                controller.giftCoordinator.queue.waiting.isEmpty) {
              _effectActive.value = false;
            }
          },
          child: Stack(
            fit: StackFit.expand,
            children: [
              ValueListenableBuilder<bool>(
                valueListenable: _effectActive,
                builder: (_, active, child) => Stack(
                  fit: StackFit.expand,
                  children: [
                    // Pause animated room backdrop ticker while a fullscreen gift
                    // VFX plays so 100% of WebGL/Skia GPU budget goes to the gift,
                    // and dim with a single zero-saveLayer scrim instead of an
                    // offscreen AnimatedOpacity saveLayer.
                    TickerMode(enabled: !active, child: child!),
                    IgnorePointer(
                      child: AnimatedContainer(
                        duration: DnkDurations.normal,
                        color: active
                            ? const Color(0x47000000)
                            : Colors.transparent,
                      ),
                    ),
                  ],
                ),
                child: _background(controller),
              ),
              // Isolate the static room HUD/stage/chat into its own GPU layer
              // so Skia reuses the cached texture during 60 FPS gift VFX frames.
              RepaintBoundary(
                child: SafeArea(
                  bottom: false,
                  child: Column(
                    children: [
                      _topBar(controller),
                      // v3.11 — honest reconnect state driven by a narrow
                      // `ValueNotifier<LiveConnectionState>` so initial connect
                      // and WebRTC/socket recovery ALWAYS dismiss the banner in
                      // 0 ms without depending on full-page `notifyListeners()`.
                      ValueListenableBuilder<LiveConnectionState>(
                        valueListenable: controller.connectionStateNotifier,
                        builder: (_, conn, _) => ConnectionBanner(
                          connected: conn.bannerConnected,
                          failed: conn.engineState == AudioEngineState.failed,
                          retryCount: conn.retryCount,
                          onRetry: () => unawaited(controller.retry()),
                        ),
                      ),
                      Expanded(
                        child: Align(
                          // When the DJ uploaded a custom cover photo, tuck the
                          // compact stage cleanly toward the lower edge so the
                          // hero photo shines completely unobstructed!
                          alignment: hasCover ? Alignment.bottomCenter : Alignment.center,
                          child: Padding(
                            padding: hasCover
                                ? const EdgeInsets.only(bottom: 6)
                                : EdgeInsets.zero,
                            // Scale down instead of overflowing on short devices.
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: _stage(controller, compactForCover: hasCover),
                            ),
                          ),
                        ),
                      ),
                      _chatArea(controller),
                      _bottomBar(controller),
                    ],
                  ),
                ),
              ),
              Positioned(
                right: 4,
                bottom: 92,
                child: HeartsLayer(pulses: controller.heartPulses),
              ),
              // v3.10.0 — floating emoji reactions. Full-height so an emoji can
              // travel the whole stage; IgnorePointer inside keeps the tap surface
              // belonging to the room controls underneath.
              Positioned.fill(
                child: FloatingReactionLayer(taps: controller.reactionTap),
              ),
              // v3.4.0 — live reaction toasts (gift banner / milestone /
              // legendary / seat + mic). Placed above the stage but below the
              // reconnect pill, and it is IgnorePointer internally so it can never
              // eat a tap meant for the room.
              Positioned(
                top: 74,
                left: 0,
                right: 0,
                child: LiveToastLayer(toasts: controller.liveToasts),
              ),
              // v3.10.0 — quick actions (share / music / queue / theme). Collapsed
              // by default so the primary bar keeps its full width on small phones.
              Positioned(
                right: 8,
                bottom: 96,
                child: QuickActionBar(
                  actions: [
                    QuickAction(
                      icon: Icons.ios_share_rounded,
                      label: 'Chia sẻ phòng',
                      onPressed: () => showRoomShareSheet(context, controller: controller),
                    ),
                    QuickAction(
                      icon: Icons.music_note_rounded,
                      label: 'Nhạc nền',
                      onPressed: () => _openMusicSheet(controller),
                    ),
                    QuickAction(
                      icon: Icons.queue_music_rounded,
                      label: 'Hàng chờ mic',
                      badge: controller.canModerate ? controller.queueWaitingCount : controller.myQueuePosition,
                      onPressed: () => showMicQueueSheet(context, controller: controller),
                    ),
                    if (hasCover) ...[
                      QuickAction(
                        icon: Icons.tune_rounded,
                        label: 'Chỉnh ảnh nền',
                        onPressed: () => _openCoverAdjustSheet(controller),
                      ),
                      QuickAction(
                        icon: Icons.zoom_in_rounded,
                        label: 'Xem ảnh gốc',
                        onPressed: () => _openCoverLightbox(controller),
                      ),
                    ],
                    if (controller.isDj)
                      QuickAction(
                        icon: Icons.palette_outlined,
                        label: 'Đổi nền phòng',
                        gold: true,
                        onPressed: () => _pickTheme(controller),
                      ),
                  ],
                ),
              ),
              Positioned(
                top: 6,
                left: 0,
                right: 0,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ValueListenableBuilder<LiveConnectionState>(
                      valueListenable: controller.connectionStateNotifier,
                      builder: (_, conn, _) {
                        if (!conn.reconnecting) return const SizedBox.shrink();
                        return const Center(child: ReconnectingPill());
                      },
                    ),
                    if (kIsWeb)
                      ValueListenableBuilder<bool>(
                        valueListenable: controller.needsAudioGestureNotifier,
                        builder: (_, needed, _) {
                          if (!needed) return const SizedBox.shrink();
                          return Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: ActionChip(
                              avatar: const Icon(Icons.volume_up_rounded, size: 16),
                              label: const Text('Chạm để bật âm thanh'),
                              onPressed: () => unawaited(controller.resumeLiveAudio()),
                            ),
                          );
                        },
                      ),
                  ],
                ),
              ),
              // Inline LuxuryGiftDrawer sits UNDER GiftEffectHost's VFX overlay
              // so rose petals, bicycle, forever-together, fireworks, countryside
              // & VIP meteor VFX always render 100% unobstructed ABOVE the drawer!
              // Narrow ValueListenableBuilder ensures opening/closing the drawer
              // NEVER triggers a full LiveRoomPage rebuild on Frame 0 of VFX.
              Positioned.fill(
                child: ValueListenableBuilder<bool>(
                  valueListenable: _giftDrawerOpen,
                  builder: (_, open, _) {
                    if (!open) return const SizedBox.shrink();
                    return Stack(
                      fit: StackFit.expand,
                      children: [
                        Positioned.fill(
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () => _giftDrawerOpen.value = false,
                            child: ColoredBox(
                              color: Colors.black.withValues(alpha: 0.24),
                            ),
                          ),
                        ),
                        Align(
                          alignment: Alignment.bottomCenter,
                          child: LuxuryGiftDrawer(
                            gifts: controller.gifts,
                            targets: controller.giftTargets(),
                            excludeUserId: controller.myId,
                            balance: controller.giftSender.balance,
                            unlimited: controller.giftSender.unlimited,
                            onClose: () => _giftDrawerOpen.value = false,
                            onSend: (gift, target) =>
                                controller.sendGiftTo(gift, target.id),
                            onTopUp: () {
                              _giftDrawerOpen.value = false;
                              if (mounted) {
                                Navigator.of(context).pushNamed(Routes.topup);
                              }
                            },
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ],
          ),
        ),
        // v8.2 — TikTok-style combo banner stack (max 2 slots), positioned cleanly
        // below PetalFairyBanner / VIPMeteorRibbon even on compact 390px screens.
        Positioned(
          left: 12,
          top: MediaQuery.viewPaddingOf(context).top + 132,
          child: IgnorePointer(
            child: TikTokComboBanner(coordinator: controller.giftCoordinator),
          ),
        ),
        // v8.1 — Single coordinated top elongated PetalFairyBanner slot (above VFX & drawer):
        // Renders Admin 15s global broadcast, cross-room VIP gift, or VIP 6–10 entrance
        // when active; otherwise falls back to the in-room VIPMeteorRibbon so two banners
        // NEVER overlap on top of each other.
        Positioned(
          top: MediaQuery.viewPaddingOf(context).top + 52,
          left: 12,
          right: 12,
          child: ValueListenableBuilder<GlobalBannerItem?>(
            valueListenable: controller.activeGlobalBanner,
            builder: (context, bannerItem, _) {
              if (bannerItem != null) {
                return PetalFairyBanner(
                  key: ValueKey('global-banner-${bannerItem.id}'),
                  item: bannerItem,
                  currentRoomId: controller.roomId,
                  onExpired: controller.dismissActiveGlobalBanner,
                  onTapRoom: (targetRoomId, targetTitle) {
                    if (targetRoomId.isEmpty || targetRoomId == controller.roomId) return;
                    if (controller.isDj) {
                      showSnack(
                        context,
                        'Bạn đang phát sóng trực tiếp — hãy kết thúc phòng trước khi chuyển sang phòng khác.',
                      );
                      return;
                    }
                    Haptics.tap();
                    Navigator.of(context).pushReplacementNamed(
                      Routes.liveRoom,
                      arguments: LiveRoomArgs(roomId: targetRoomId, isHost: false),
                    );
                  },
                );
              }
              return IgnorePointer(
                child: VIPMeteorRibbon(coordinator: controller.giftCoordinator),
              );
            },
          ),
        ),
      ],
      ),
    );
  }

  // ------------------------------------------------------------------ background
  Widget _background(LiveRoomController controller) {
    return LiveRoomCoverBackdrop(
      coverUrl: controller.coverUrl,
      imageOverride: widget.coverImageOverride,
      containMode: _coverConfig.containMode,
      frameScale: _coverConfig.frameScale,
      ultraHdSharpness: _coverConfig.sharpness,
      theme: _roomTheme,
      useCustomThemeBackdrop: _themeOverridden,
      fixedSceneSeconds: widget.fixedSceneSeconds,
    );
  }

  void _openCoverAdjustSheet(LiveRoomController controller) {
    Haptics.tap();
    unawaited(
      showLiveCoverAdjustSheet(
        context,
        initial: _coverConfig,
        onChanged: (next) {
          if (!mounted) return;
          setState(() => _coverConfig = next);
          LiveCoverPrefs.remember(
            url: controller.coverUrl,
            frameScale: next.frameScale,
            sharpness: next.sharpness,
            containMode: next.containMode,
          );
        },
        onViewOriginal: () => _openCoverLightbox(controller),
      ),
    );
  }

  void _openCoverLightbox(LiveRoomController controller) {
    Haptics.tap();
    unawaited(
      showLiveCoverLightbox(
        context,
        coverUrl: controller.coverUrl,
        imageOverride: widget.coverImageOverride,
        ultraHdSharpness: _coverConfig.sharpness,
      ),
    );
  }

  // ------------------------------------------------------------------ top bar
  Widget _topBar(LiveRoomController controller) {
    final dj = controller.room?.dj;
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 6, 8, 4),
      child: Row(
        children: [
          GlassIconButton(
            icon: Icons.keyboard_arrow_down_rounded,
            tooltip: 'Thu nhỏ',
            size: 28,
            onTap: () => Navigator.of(context).maybePop(),
          ),
          const SizedBox(width: 4),
          Stack(
            clipBehavior: Clip.none,
            children: [
              GestureDetector(
                onLongPress: (dj != null && dj.id != controller.myId)
                    ? () => openDmWithUser(context, userId: dj.id, displayName: dj.displayName)
                    : null,
                child: DnkAvatar(
                  imageUrl: dj?.avatarUrl,
                  initials: dj?.initials ?? 'DJ',
                  size: 34,
                  ring: true,
                ),
              ),
              Positioned(
                bottom: -1,
                right: -1,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 1),
                  decoration: BoxDecoration(
                    color: DnkColors.live,
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(color: DnkColors.ink, width: 1.2),
                  ),
                  child: const Text(
                    'DJ',
                    style: TextStyle(
                      fontSize: 7,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                      letterSpacing: 0.3,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        dj?.displayName ?? 'DNK Radio',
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
                    if (dj != null && !controller.isDj && dj.id != controller.myId) ...[
                      const SizedBox(width: 4),
                      Flexible(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: _HeaderFollowPill(
                            following: _djFollowing ?? dj.isFollowing,
                            busy: _djFollowBusy,
                            onTap: () => _toggleFollowDj(dj),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 2),
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        (controller.room?.topic ?? '').trim().isEmpty
                            ? controller.title
                            : '${controller.title} · ${LiveCategories.labelOf(controller.room!.topic)}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 11.5,
                          color: DnkColors.textSecondary,
                          height: 1.2,
                        ),
                      ),
                    ),
                    if (controller.usingLiveKit) ...[
                      const SizedBox(width: 4),
                      const Flexible(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: LiveKitHdPill(),
                        ),
                      ),
                    ],
                  ],
                ),
                // v3.10.0 — sliding listener faces. Sits under the topic line and
                // is clipped to the column, so a long strip can never push the
                // header buttons off screen.
                Padding(
                  padding: const EdgeInsets.only(top: 3),
                  child: ValueListenableBuilder<List<User>>(
                    valueListenable: controller.marqueeViewers,
                    builder: (context, viewers, _) => SizedBox(
                      height: 22,
                      child: ViewerMarquee(
                        viewers: viewers,
                        height: 22,
                        avatarSize: 18,
                        sectionWidth: 78,
                        onTap: (user) => showQuickProfileSheet(
                          context,
                          user: user,
                          controller: controller,
                          canModerate: controller.canModerateTarget(user.id),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 4),
          ValueListenableBuilder<int>(
            valueListenable: controller.viewerCountNotifier,
            builder: (_, count, _) => ViewerCountPill(
              count: count,
              onTap: () => showViewersSheet(context, controller: controller),
            ),
          ),
          const SizedBox(width: 3),
          // v3.5.0 - background music. Always visible (a listener needs it to turn
          // the music down); the sheet itself decides what the user may change.
          Stack(
            clipBehavior: Clip.none,
            children: [
              GlassIconButton(
                icon: Icons.music_note_rounded,
                tooltip: 'Nhạc nền phòng',
                size: 28,
                onTap: () => _openMusicSheet(controller),
              ),
              if (_musicPlaying)
                Positioned(
                  right: 2,
                  top: 2,
                  child: Container(
                    width: 8,
                    height: 8,
                    decoration: const BoxDecoration(
                      shape: BoxShape.circle,
                      color: DnkColors.goldBright,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(width: 3),
          if (!controller.isDj) ...[
            RoomReportButton(
              roomId: controller.roomId,
              roomTitle: controller.room?.title,
              size: 28,
            ),
            const SizedBox(width: 3),
          ],
          GlassIconButton(
            icon: Icons.more_horiz_rounded,
            tooltip: 'Tuỳ chọn',
            size: 28,
            onTap: () => showRoomMoreMenu(context, controller: controller),
          ),
          const SizedBox(width: 3),
          GlassIconButton(
            icon: Icons.close_rounded,
            tooltip: controller.isDj ? 'Kết thúc phòng Live' : 'Rời phòng',
            size: 28,
            onTap: () => _confirmCloseOrLeave(controller),
          ),
        ],
      ),
    );
  }

  Future<void> _confirmCloseOrLeave(LiveRoomController controller) async {
    Haptics.tap();
    if (controller.isDj) {
      final confirmed = await confirmDialog(
        context,
        title: 'Kết thúc phòng Live?',
        message: 'Tất cả khán giả trong phòng sẽ nhận được thông báo phòng đã kết thúc.',
        confirmLabel: 'Kết thúc Live',
        destructive: true,
      );
      if (!confirmed || !mounted) return;
      await controller.endRoom();
      return;
    }
    await _leaveSession(controller);
    if (mounted) await _exitToShell();
  }

  // ------------------------------------------------------------------ stage
  Widget _stage(LiveRoomController controller, {bool compactForCover = false}) {
    final dj = controller.room?.dj;
    final isDjSelf = controller.isDj;
    final speaking = controller.isConnected && (!isDjSelf || controller.isMicOn);
    final canPublish = controller.canPublish;
    final requestCounts = <int, int>{};
    for (final request in controller.pendingSeatRequests) {
      requestCounts[request.seatIndex] = (requestCounts[request.seatIndex] ?? 0) + 1;
    }

    return DnkRise(
      // The stage rises ~20 px and settles with a soft scale, so opening a room
      // feels like stepping in rather than a hard cut.
      offset: 22,
      scaleFrom: 0.94,
      duration: const Duration(milliseconds: 520),
      child: Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (!compactForCover) ...[
            GestureDetector(
              onLongPress: (dj != null && dj.id != controller.myId)
                  ? () => openDmWithUser(context, userId: dj.id, displayName: dj.displayName)
                  : null,
              child: SpeakingRing(
                dimension: 132,
                strokeWidth: 2.8,
                speaking: speaking,
                child: GiftTargetAnchor(
                  userId: dj?.id,
                  child: DnkAvatar(
                    imageUrl: dj?.avatarUrl,
                    initials: dj?.initials ?? 'DJ',
                    size: 112,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 10),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  dj?.displayName ?? controller.djName,
                  style: const TextStyle(
                    fontFamily: 'BeVietnamPro',
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: DnkColors.textPrimary,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
          ] else ...[
            // Sleek compact DJ speaking anchor pill when a DJ cover photo is active,
            // keeping GiftTargetAnchor live while leaving the hero image unobstructed!
            GestureDetector(
              onLongPress: (dj != null && dj.id != controller.myId)
                  ? () => openDmWithUser(context, userId: dj.id, displayName: dj.displayName)
                  : null,
              child: Container(
                padding: const EdgeInsets.fromLTRB(5, 4, 12, 4),
                decoration: BoxDecoration(
                  color: DnkColors.ink.withValues(alpha: 0.56),
                  borderRadius: BorderRadius.circular(DnkRadius.pill),
                  border: Border.all(color: DnkColors.gold.withValues(alpha: 0.42)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SpeakingRing(
                      dimension: 46,
                      strokeWidth: 2.0,
                      speaking: speaking,
                      showWaveform: false,
                      child: GiftTargetAnchor(
                        userId: dj?.id,
                        child: DnkAvatar(
                          imageUrl: dj?.avatarUrl,
                          initials: dj?.initials ?? 'DJ',
                          size: 34,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      dj?.displayName ?? controller.djName,
                      style: const TextStyle(
                        fontFamily: 'BeVietnamPro',
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: DnkColors.textPrimary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 6),
          ],
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (controller.categoryCode.isNotEmpty) ...[
                RoomCategoryLabel(code: controller.categoryCode),
                const SizedBox(width: 8),
              ],
              LiveBadge(),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: DnkColors.ink.withValues(alpha: 0.42),
                  borderRadius: BorderRadius.circular(DnkRadius.pill),
                  border: Border.all(color: DnkColors.borderSoft),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.timer_outlined, size: 12, color: DnkColors.goldBright),
                    const SizedBox(width: 4),
                    ValueListenableBuilder<Duration>(
                      valueListenable: controller.elapsedNotifier,
                      builder: (_, d, _) {
                        final h = d.inHours;
                        final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
                        final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
                        final label = h > 0 ? '${h.toString().padLeft(2, '0')}:$m:$s' : '$m:$s';
                        return Text(
                          label,
                          style: const TextStyle(
                            fontFamily: 'BeVietnamPro',
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: DnkColors.goldBright,
                            letterSpacing: 0.4,
                            height: 1.1,
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        );
                      },
                    ),
                  ],
                ),
              ),
              ValueListenableBuilder<int>(
                valueListenable: controller.giftDiamondTotalNotifier,
                builder: (_, diamonds, _) {
                  if (diamonds <= 0) return const SizedBox.shrink();
                  return Padding(
                    padding: const EdgeInsets.only(left: 8),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: DnkColors.ink.withValues(alpha: 0.62),
                        borderRadius: BorderRadius.circular(DnkRadius.pill),
                        border: Border.all(color: DnkColors.gold.withValues(alpha: 0.45)),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.diamond_rounded, size: 11, color: DnkColors.goldBright),
                          const SizedBox(width: 4),
                          Text(
                            formatCount(diamonds),
                            style: const TextStyle(
                              fontFamily: 'BeVietnamPro',
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: DnkColors.goldBright,
                              height: 1.1,
                              fontFeatures: [FontFeature.tabularFigures()],
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
              // v3.10.0 — "còn 4:32" until the server force-ends the room.
              // Renders nothing when the backend does not publish an expiry.
              if (controller.room?.expiresAtMs != null) ...[
                const SizedBox(width: 8),
                LiveRoomCountdown(expiresAtMs: controller.room!.expiresAtMs),
              ],
              if (isDjSelf) ...[
                const SizedBox(width: 8),
                Icon(
                  controller.isMicOn ? Icons.mic_rounded : Icons.mic_off_rounded,
                  size: 14,
                  color: controller.isMicOn ? DnkColors.success : DnkColors.textTertiary,
                ),
              ],
            ],
          ),
          if (canPublish || controller.rttMs != null) ...[
            const SizedBox(height: 6),
            GestureDetector(
              onTap: canPublish ? () => _openMicStudioSheet(controller) : null,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: DnkColors.surface2.withValues(alpha: 0.72),
                  borderRadius: BorderRadius.circular(DnkRadius.pill),
                  border: Border.all(color: DnkColors.gold.withValues(alpha: 0.28)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.graphic_eq_rounded,
                      size: 13,
                      color: controller.networkStressed
                          ? DnkColors.warning
                          : DnkColors.success,
                    ),
                    const SizedBox(width: 5),
                    Text(
                      [
                        if (controller.rttMs != null) '${controller.rttMs!.round()} ms',
                        if (canPublish)
                          controller.broadcastMode.wireValue == 'dj_music_stereo'
                              ? 'Stereo 128k'
                              : 'Mono 48k',
                        if (canPublish) 'Studio Mic ›',
                      ].join(' · '),
                      style: const TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        color: DnkColors.goldBright,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
          if (controller.isListenOnly && !isDjSelf) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: DnkColors.warning.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(DnkRadius.pill),
                border: Border.all(color: DnkColors.warning.withValues(alpha: 0.45)),
              ),
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.hearing_rounded, size: 12, color: DnkColors.warning),
                  SizedBox(width: 5),
                  Text(
                    'Chế độ chỉ nghe',
                    style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: DnkColors.warning),
                  ),
                ],
              ),
            ),
          ],
          if (controller.isChatLocked && !controller.isDj) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: DnkColors.surface2.withValues(alpha: 0.8),
                borderRadius: BorderRadius.circular(DnkRadius.pill),
                border: Border.all(color: DnkColors.borderSoft),
              ),
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.lock_outline_rounded, size: 11, color: DnkColors.textTertiary),
                  SizedBox(width: 5),
                  Text(
                    'Chủ phòng đã khoá chat',
                    style: TextStyle(fontSize: 10, color: DnkColors.textSecondary),
                  ),
                ],
              ),
            ),
          ],
          if (canPublish && controller.isSeated) ...[
            const SizedBox(height: 4),
            TextButton(
              onPressed: _seatActions,
              child: const Text(
                'Rời ghế',
                style: TextStyle(fontSize: 11.5, color: DnkColors.textTertiary),
              ),
            ),
          ],
          const SizedBox(height: 14),
          if (controller.canModerate && controller.queueWaitingCount > 0) ...[
            GestureDetector(
              onTap: () => showMicQueueSheet(context, controller: controller),
              behavior: HitTestBehavior.opaque,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: DnkColors.gold.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(DnkRadius.pill),
                  border: Border.all(color: DnkColors.gold.withValues(alpha: 0.38)),
                ),
                child: Text(
                  '${controller.queueWaitingCount} người đang chờ micro · duyệt',
                  style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: DnkColors.goldBright),
                ),
              ),
            ),
            const SizedBox(height: 8),
          ] else if (!controller.canModerate && controller.isInQueue) ...[
            GestureDetector(
              onTap: () => showMicQueueSheet(context, controller: controller),
              behavior: HitTestBehavior.opaque,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: DnkColors.gold.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(DnkRadius.pill),
                  border: Border.all(color: DnkColors.gold.withValues(alpha: 0.38)),
                ),
                child: Text(
                  'Hàng chờ micro: vị trí #${controller.myQueuePosition}',
                  style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: DnkColors.goldBright),
                ),
              ),
            ),
            const SizedBox(height: 8),
          ],
          _smartSeatBar(controller, requestCounts),
        ],
      ),
    ),
  );
  }

  /// v8.0.0 — Smart Dynamic Floating Seat Bar.
  ///
  /// Replaces the bulky permanent 8-seat grid on the live canvas: only actively
  /// occupied guest speakers float as compact luminous pills alongside a single
  /// smart seat-control pill that opens the full 8-seat panel on demand.
  Widget _smartSeatBar(LiveRoomController controller, Map<int, int> requestCounts) {
    final seats = controller.seats;
    final occupied = seats.where((s) => s.isOccupied && s.user != null).toList(growable: false);
    final pendingTotal = controller.pendingRequestCount;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: StreamBuilder<Map<String, double>>(
        stream: controller.peerLevels,
        initialData: controller.peerLevelsSnapshot,
        builder: (context, snap) {
          final peerLevels = controller.isConnected
              ? (snap.data ?? const <String, double>{})
              : const <String, double>{};
          return Wrap(
            alignment: WrapAlignment.center,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final seat in occupied)
                GestureDetector(
                  onTap: () => _onSeatTap(seat),
                  onLongPress: () => _onSeatLongPress(seat),
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(5, 4, 10, 4),
                    decoration: BoxDecoration(
                      color: DnkColors.ink.withValues(alpha: 0.62),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: ((peerLevels[seat.user!.id] ?? 0) > 0.08 && !seat.micMuted)
                            ? DnkColors.goldBright
                            : DnkColors.gold.withValues(alpha: 0.35),
                        width: ((peerLevels[seat.user!.id] ?? 0) > 0.08 && !seat.micMuted) ? 1.4 : 0.9,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        GiftTargetAnchor(
                          userId: seat.user!.id,
                          child: DnkAvatar(
                            imageUrl: seat.user!.avatarUrl,
                            initials: seat.user!.initials,
                            size: 26,
                          ),
                        ),
                        const SizedBox(width: 6),
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 74),
                          child: Text(
                            seat.user!.displayName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontFamily: 'BeVietnamPro',
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: DnkColors.textPrimary,
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                        Icon(
                          seat.micMuted ? Icons.mic_off_rounded : Icons.mic_rounded,
                          size: 12,
                          color: seat.micMuted ? DnkColors.textTertiary : DnkColors.success,
                        ),
                      ],
                    ),
                  ),
                ),
              GestureDetector(
                onTap: () => _openSmartSeatsSheet(controller),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                  decoration: BoxDecoration(
                    color: DnkColors.ink.withValues(alpha: 0.66),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(
                      color: pendingTotal > 0 ? DnkColors.goldBright : DnkColors.gold.withValues(alpha: 0.42),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        controller.canModerate ? Icons.event_seat_rounded : Icons.mic_external_on_rounded,
                        size: 14,
                        color: DnkColors.goldBright,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        controller.canModerate
                            ? 'Ghế khách (${occupied.length}/${seats.length})'
                            : (controller.isSeated
                                ? 'Ghế #${controller.mySeatIndex + 1} (${occupied.length}/${seats.length})'
                                : 'Lên ghế mic (${occupied.length}/${seats.length})'),
                        style: const TextStyle(
                          fontFamily: 'BeVietnamPro',
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: DnkColors.goldBright,
                        ),
                      ),
                      if (controller.canModerate && pendingTotal > 0) ...[
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 5.5, vertical: 1),
                          decoration: BoxDecoration(
                            color: DnkColors.live,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            '$pendingTotal',
                            style: const TextStyle(fontSize: 9.5, fontWeight: FontWeight.w800, color: Colors.white),
                          ),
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
    );
  }

  Future<void> _openSmartSeatsSheet(LiveRoomController controller) async {
    Haptics.tap();
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: DnkColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
        side: BorderSide(color: DnkColors.border),
      ),
      builder: (ctx) => AnimatedBuilder(
        animation: controller,
        builder: (ctx, _) {
          final requestCounts = <int, int>{};
          for (final request in controller.pendingSeatRequests) {
            requestCounts[request.seatIndex] = (requestCounts[request.seatIndex] ?? 0) + 1;
          }
          return SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 38,
                    height: 4,
                    decoration: BoxDecoration(color: DnkColors.border, borderRadius: BorderRadius.circular(2)),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      const Icon(Icons.event_seat_rounded, color: DnkColors.goldBright, size: 18),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          controller.canModerate ? 'Quản lý ghế khách mời' : 'Chọn ghế trò chuyện cùng DJ',
                          style: const TextStyle(
                            fontFamily: 'BeVietnamPro',
                            fontSize: 14.5,
                            fontWeight: FontWeight.w800,
                            color: DnkColors.textPrimary,
                          ),
                        ),
                      ),
                      if (controller.isSeated)
                        TextButton(
                          onPressed: () {
                            Navigator.of(ctx).pop();
                            unawaited(_seatActions());
                          },
                          child: const Text('Rời ghế', style: TextStyle(color: DnkColors.danger, fontSize: 12)),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  SeatRow(
                    seats: controller.seats,
                    myId: controller.myId,
                    isDjViewer: controller.isDj,
                    mySeatIndex: controller.mySeatIndex,
                    speakingUserIds: controller.isConnected
                        ? controller.seats
                            .where((s) => s.isOccupied && s.user != null && !s.micMuted)
                            .map((s) => s.user!.id)
                            .toSet()
                        : const <String>{},
                    requestCounts: requestCounts,
                    pendingRequestCount: controller.pendingRequestCount,
                    peerLevels: controller.isConnected
                        ? controller.peerLevelsSnapshot
                        : const <String, double>{},
                    onSeatTap: (seat) {
                      Navigator.of(ctx).pop();
                      _onSeatTap(seat);
                    },
                    onSeatLongPress: (seat) {
                      Navigator.of(ctx).pop();
                      _onSeatLongPress(seat);
                    },
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  // ------------------------------------------------------------------ chat
  Widget _chatArea(LiveRoomController controller) {
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: ChatOverlay(
        messages: controller.messagesListenable,
        playback: controller.voicePlayback,
        myId: controller.myId,
        maxHeight: 196,
        onTapUser: (user) => showQuickProfileSheet(
          context,
          user: user,
          controller: controller,
          canModerate: controller.canModerateTarget(user.id),
        ),
        onLongPressUser: (user) => openDmWithUser(context, userId: user.id, displayName: user.displayName),
      ),
    );
  }

  // ------------------------------------------------------------------ bottom bar
  Widget _bottomBar(LiveRoomController controller) {
    final canPublish = controller.canPublish;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Colors.transparent, DnkColors.ink.withValues(alpha: 0.92)],
        ),
      ),
      padding: EdgeInsets.only(bottom: bottomInset > 0 ? 6 : 0),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 4, 10, 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // v3.10.0 — the floating-reaction row. Above the composer so it is
              // reachable one-thumb, and hidden while typing (the keyboard already
              // covers that space).
              if (bottomInset == 0 && !_recording)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6, left: 2),
                  child: Row(
                    children: [
                      Expanded(
                        child: LiveReactionBar(
                          enabled: controller.isConnected && !controller.isEnded,
                          onTap: controller.sendReaction,
                        ),
                      ),
                      const SizedBox(width: 6),
                      // DJ-only theme switch, tucked next to the emoji row so it
                      // does not compete with the primary actions.
                      if (controller.isDj)
                        GestureDetector(
                          onTap: () => _pickTheme(controller),
                          behavior: HitTestBehavior.opaque,
                          child: Container(
                            width: 30,
                            height: 30,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: DnkColors.ink.withValues(alpha: 0.52),
                              border: Border.all(color: DnkColors.gold.withValues(alpha: 0.34)),
                            ),
                            child: const Icon(
                              Icons.palette_outlined,
                              size: 15,
                              color: DnkColors.goldBright,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              if (canPublish && controller.isMicOn && controller.pushToTalkEnabled)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: GestureDetector(
                    onTapDown: (_) {
                      Haptics.impact();
                      controller.setPushToTalkPressed(true);
                    },
                    onTapUp: (_) => controller.setPushToTalkPressed(false),
                    onTapCancel: () => controller.setPushToTalkPressed(false),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 120),
                      height: 44,
                      decoration: BoxDecoration(
                        gradient: controller.pushToTalkPressed
                            ? DnkColors.goldGradient
                            : null,
                        color: controller.pushToTalkPressed
                            ? null
                            : DnkColors.ink.withValues(alpha: 0.72),
                        borderRadius: BorderRadius.circular(DnkRadius.pill),
                        border: Border.all(
                          color: controller.pushToTalkPressed
                              ? DnkColors.goldBright
                              : DnkColors.gold.withValues(alpha: 0.45),
                          width: controller.pushToTalkPressed ? 1.5 : 1,
                        ),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            controller.pushToTalkPressed
                                ? Icons.mic_rounded
                                : Icons.touch_app_rounded,
                            size: 18,
                            color: controller.pushToTalkPressed
                                ? DnkColors.textOnGold
                                : DnkColors.goldBright,
                          ),
                          const SizedBox(width: 8),
                          Text(
                            controller.pushToTalkPressed
                                ? 'ĐANG PHÁT GIỌNG NÓI · Thả tay để tắt'
                                : 'NHẤN GIỮ ĐỂ NÓI (Push-to-Talk)',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.4,
                              color: controller.pushToTalkPressed
                                  ? DnkColors.textOnGold
                                  : DnkColors.goldBright,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              Row(
                children: [
                  Expanded(child: _chatInput(controller)),
                  const SizedBox(width: 6),
                  HeartActionButton(controller: controller),
                  const SizedBox(width: 6),
                  RoundActionButton(
                    icon: Icons.card_giftcard_rounded,
                    tooltip: 'Tặng quà · giữ để xem BXH quà',
                    gold: true,
                    onTap: _openGift,
                    onLongPress: () => showGiftLeaderboardSheet(context, controller: controller),
                  ),
                  const SizedBox(width: 6),
                  MicActionButton(
                    micOn: controller.isMicOn,
                    canPublish: canPublish,
                    seated: controller.isSeated,
                    onTap: _toggleMic,
                    onLongPress: controller.isSeated ? _seatActions : null,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// DJ-only backdrop picker (v3.10.0).
  Future<void> _pickTheme(LiveRoomController controller) async {
    if (!controller.isDj) return;
    final picked = await showRoomThemePicker(context, current: _roomTheme);
    if (!mounted || picked == null) return;
    setState(() {
      _roomTheme = picked;
      _themeOverridden = true;
    });
    showSnack(context, 'Đã đổi nền phòng: ${picked.label}');
  }

  Future<void> _openMicStudioSheet(LiveRoomController controller) async {
    Haptics.tap();
    var preset = controller.voicePreset;
    var ptt = controller.pushToTalkEnabled;
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: DnkColors.surface,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          final diagnostics = controller.peerDiagnostics;
          final connectedCount = diagnostics.where((d) => d.connected).length;
          return SafeArea(
            top: false,
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 22),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.graphic_eq_rounded, color: DnkColors.goldBright, size: 20),
                      const SizedBox(width: 8),
                      const Expanded(
                        child: Text(
                          'Phòng thu Micro & Âm thanh Live',
                          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                        ),
                      ),
                      if (controller.rttMs != null)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: (controller.networkStressed
                                    ? DnkColors.warning
                                    : DnkColors.success)
                                .withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(DnkRadius.pill),
                          ),
                          child: Text(
                            '${controller.rttMs!.round()} ms',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: controller.networkStressed
                                  ? DnkColors.warning
                                  : DnkColors.success,
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  // Live Audio Mesh Health Card
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: DnkColors.surface2,
                      borderRadius: BorderRadius.circular(DnkRadius.md),
                      border: Border.all(color: DnkColors.border),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          connectedCount > 0 || diagnostics.isEmpty
                              ? Icons.podcasts_rounded
                              : Icons.sync_problem_rounded,
                          size: 18,
                          color: connectedCount > 0 || diagnostics.isEmpty
                              ? DnkColors.success
                              : DnkColors.warning,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Opus 48 kHz + RED/FEC · ${(preset.targetBitrate / 1000).round()} kbps',
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: DnkColors.textPrimary,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                'Kết nối thoại: $connectedCount/${diagnostics.length} kênh · Đệm ${controller.adaptiveJitterTargetMs} ms',
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: DnkColors.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        TextButton.icon(
                          onPressed: () {
                            Haptics.tap();
                            unawaited(controller.repairAudioMesh());
                          },
                          icon: const Icon(Icons.refresh_rounded, size: 15),
                          label: const Text('Làm mới', style: TextStyle(fontSize: 11.5)),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  const Text(
                    'Bộ lọc giọng phòng thu (Studio Vocal Preset)',
                    style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: VoicePreset.values.map((p) {
                      final selected = preset == p;
                      return ChoiceChip(
                        selected: selected,
                        label: Text(p.label),
                        selectedColor: DnkColors.gold.withValues(alpha: 0.24),
                        side: BorderSide(
                          color: selected ? DnkColors.goldBright : DnkColors.border,
                        ),
                        labelStyle: TextStyle(
                          fontSize: 12,
                          fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                          color: selected ? DnkColors.goldBright : DnkColors.textPrimary,
                        ),
                        onSelected: (_) {
                          Haptics.tap();
                          setSheetState(() => preset = p);
                          unawaited(controller.setVoicePreset(p));
                        },
                      );
                    }).toList(growable: false),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    preset.subtitle,
                    style: const TextStyle(fontSize: 11.5, color: DnkColors.textSecondary),
                  ),
                  const SizedBox(height: 12),
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    activeTrackColor: DnkColors.gold,
                    title: const Text(
                      'Chế độ Nhấn giữ để nói (Push-to-Talk)',
                      style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                    ),
                    subtitle: const Text(
                      'Tự động giữ im lặng khi không giữ nút, tránh lọt tạp âm khi nhiều người cùng ghế.',
                      style: TextStyle(fontSize: 11, color: DnkColors.textSecondary),
                    ),
                    value: ptt,
                    onChanged: (v) {
                      setSheetState(() => ptt = v);
                      controller.setPushToTalkMode(v);
                    },
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: SecondaryButton(
                          label: 'Đổi nguồn Mic',
                          icon: Icons.headset_mic_rounded,
                          onPressed: () {
                            Navigator.of(ctx).pop();
                            showModalBottomSheet<void>(
                              context: context,
                              backgroundColor: DnkColors.surface,
                              builder: (_) => MicInputSelectorSheet(
                                router: controller.audioDeviceRouter,
                                onDeviceSelected: () => unawaited(controller.refreshAudioInput()),
                              ),
                            );
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: PrimaryButton(
                          label: 'Kiểm tra Mic 2s',
                          icon: Icons.mic_external_on_rounded,
                          onPressed: () async {
                            Navigator.of(ctx).pop();
                            final started = await controller.startMicPreview();
                            try {
                              if (!mounted) return;
                              await showMicTestSheet(
                                context,
                                levelStream: controller.micLevelStream,
                                micPermissionGranted: controller.hasMicPermission,
                                deviceRouter: controller.audioDeviceRouter,
                                onDeviceChanged: () => unawaited(controller.refreshAudioInput()),
                              );
                            } finally {
                              if (started) {
                                unawaited(controller.stopMicPreview().catchError((Object _) {}));
                              }
                            }
                          },
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _chatInput(LiveRoomController controller) {
    final locked = controller.isChatLocked && !controller.isDj;
    if (locked && !_recording) {
      // Server-driven chat lock: the composer is disabled with a clear notice.
      return GestureDetector(
        onTap: () => showSnack(context, 'Chủ phòng đã khoá chat.', isError: true),
        behavior: HitTestBehavior.opaque,
        child: Container(
          height: 42,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(
            color: DnkColors.ink.withValues(alpha: 0.5),
            borderRadius: BorderRadius.circular(DnkRadius.pill),
            border: Border.all(color: DnkColors.borderSoft),
          ),
          child: const Row(
            children: [
              Icon(Icons.lock_outline_rounded, size: 16, color: DnkColors.textTertiary),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Chủ phòng đã khoá chat',
                  style: TextStyle(fontSize: 12.5, color: DnkColors.textTertiary),
                ),
              ),
            ],
          ),
        ),
      );
    }

    final seconds = _recordSeconds;
    final timeLabel = '${(seconds ~/ 60)}:${(seconds % 60).toString().padLeft(2, '0')}';

    // CRITICAL FIX: Keep `Row.children` at a CONSTANT 2-slot structure
    // `[Expanded(...), ListenableBuilder(key: ValueKey('live-composer-actions'))]`
    // so flipping `_recording` from false -> true NEVER shifts `ListenableBuilder`
    // to another child index or unmounts the mic `GestureDetector` mid-long-press!
    return Container(
      height: 42,
      padding: EdgeInsets.only(left: _recording ? 10 : 14, right: 6),
      decoration: BoxDecoration(
        color: _recording
            ? (_voiceCancelGesture
                ? DnkColors.danger.withValues(alpha: 0.24)
                : DnkColors.heart.withValues(alpha: 0.18))
            : DnkColors.ink.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(DnkRadius.pill),
        border: Border.all(
          color: _recording
              ? (_voiceCancelGesture
                  ? DnkColors.danger.withValues(alpha: 0.75)
                  : DnkColors.heart.withValues(alpha: 0.60))
              : DnkColors.borderSoft,
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: _recording
                ? Row(
                    children: [
                      GestureDetector(
                        key: const Key('live-voice-cancel'),
                        onTap: () => unawaited(_stopVoiceRecording(controller, send: false)),
                        behavior: HitTestBehavior.opaque,
                        child: const Padding(
                          padding: EdgeInsets.symmetric(horizontal: 4, vertical: 6),
                          child: Icon(Icons.close_rounded, size: 18, color: DnkColors.textSecondary),
                        ),
                      ),
                      const SizedBox(width: 4),
                      const LivePulsingDot(color: DnkColors.heart),
                      const SizedBox(width: 6),
                      Text(
                        timeLabel,
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w800,
                          color: DnkColors.heart,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          _voiceCancelGesture
                              ? 'Thả để huỷ'
                              : (_voiceHoldActive ? '← Trượt huỷ · Thả gửi' : 'Nhấn ↑ để gửi'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 10.8,
                            fontWeight: FontWeight.w600,
                            color: _voiceCancelGesture ? DnkColors.danger : DnkColors.textSecondary,
                          ),
                        ),
                      ),
                      GestureDetector(
                        key: const Key('live-voice-send'),
                        onTap: () => unawaited(_stopVoiceRecording(controller, send: true)),
                        behavior: HitTestBehavior.opaque,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                          decoration: BoxDecoration(
                            gradient: DnkColors.goldGradient,
                            borderRadius: BorderRadius.circular(DnkRadius.pill),
                          ),
                          child: const Icon(Icons.arrow_upward_rounded, size: 15, color: DnkColors.textOnGold),
                        ),
                      ),
                      const SizedBox(width: 4),
                    ],
                  )
                : TextField(
                    controller: _chatController,
                    focusNode: _chatFocus,
                    maxLength: 200,
                    maxLines: 1,
                    textInputAction: TextInputAction.send,
                    onSubmitted: (_) => _sendChat(),
                    style: const TextStyle(fontSize: 13.5, color: DnkColors.textPrimary),
                    cursorColor: DnkColors.gold,
                    decoration: const InputDecoration(
                      counterText: '',
                      isCollapsed: true,
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      hintText: 'Nói gì đó…',
                      hintStyle: TextStyle(fontSize: 13.5, color: DnkColors.textTertiary),
                    ),
                  ),
          ),
          ListenableBuilder(
            key: const ValueKey<String>('live-composer-actions'),
            listenable: _chatController,
            builder: (context, _) {
              final typing = !_recording && _chatController.text.trim().isNotEmpty;
              if (typing) {
                return GestureDetector(
                  onTap: _sendChat,
                  behavior: HitTestBehavior.opaque,
                  child: const Padding(
                    padding: EdgeInsets.all(8),
                    child: Icon(Icons.send_rounded, size: 20, color: DnkColors.gold),
                  ),
                );
              }
              return Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (!_recording)
                    GestureDetector(
                      key: const Key('live-image-btn'),
                      onTap: _sendImage,
                      behavior: HitTestBehavior.opaque,
                      child: const Padding(
                        padding: EdgeInsets.all(7),
                        child: Icon(Icons.image_outlined, size: 20, color: DnkColors.gold),
                      ),
                    ),
                  GestureDetector(
                    key: const Key('live-voice-mic-btn'),
                    onTap: () {
                      if (_recording) {
                        unawaited(_stopVoiceRecording(controller, send: true));
                      } else {
                        unawaited(_startVoiceRecording(controller, isHold: false));
                      }
                    },
                    onLongPressStart: (details) => unawaited(
                      _startVoiceRecording(
                        controller,
                        isHold: true,
                        startDx: details.globalPosition.dx,
                      ),
                    ),
                    onLongPressMoveUpdate: (details) {
                      if (!_recording || !_voiceHoldActive) return;
                      final shouldCancel = (details.globalPosition.dx - _voiceHoldStartDx) < -48;
                      if (shouldCancel != _voiceCancelGesture && mounted) {
                        setState(() => _voiceCancelGesture = shouldCancel);
                      }
                    },
                    onLongPressEnd: (_) => unawaited(
                      _stopVoiceRecording(controller, send: !_voiceCancelGesture),
                    ),
                    onLongPressCancel: () => unawaited(
                      _stopVoiceRecording(controller, send: false),
                    ),
                    behavior: HitTestBehavior.opaque,
                    child: Container(
                      padding: const EdgeInsets.all(7),
                      decoration: _recording
                          ? BoxDecoration(
                              shape: BoxShape.circle,
                              color: DnkColors.heart.withValues(alpha: 0.25),
                            )
                          : null,
                      child: Icon(
                        _recording ? Icons.mic_rounded : Icons.mic_none_rounded,
                        size: 20,
                        color: _recording ? DnkColors.heart : DnkColors.gold,
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

/// Compact Spoon/Hakuna-style follow pill next to the DJ name in the room header.
class _HeaderFollowPill extends StatelessWidget {
  const _HeaderFollowPill({
    required this.following,
    required this.busy,
    required this.onTap,
  });

  final bool following;
  final bool busy;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: busy ? null : onTap,
      behavior: HitTestBehavior.opaque,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
        decoration: BoxDecoration(
          gradient: following ? null : DnkColors.goldGradient,
          color: following ? DnkColors.ink.withValues(alpha: 0.5) : null,
          borderRadius: BorderRadius.circular(DnkRadius.pill),
          border: Border.all(
            color: following
                ? DnkColors.gold.withValues(alpha: 0.45)
                : Colors.transparent,
          ),
        ),
        child: Text(
          following ? 'Đang theo dõi' : '+ Theo dõi',
          style: TextStyle(
            fontFamily: 'BeVietnamPro',
            fontSize: 9.5,
            fontWeight: FontWeight.w700,
            color: following ? DnkColors.goldBright : DnkColors.textOnGold,
            height: 1.1,
          ),
        ),
      ),
    );
  }
}

/// One square glass button for the PiP surface. Kept local (and tiny) because
/// the PiP layout must not depend on the full-size control widgets.
class _PipIconButton extends StatelessWidget {
  const _PipIconButton({required this.icon, required this.onTap});

  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkResponse(
        onTap: onTap,
        radius: 20,
        child: Container(
          width: 32,
          height: 32,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: DnkColors.ink.withValues(alpha: 0.55),
            border: Border.all(color: DnkColors.borderSoft),
          ),
          child: Icon(icon, size: 17, color: DnkColors.goldBright),
        ),
      ),
    );
  }
}

class _MicPermissionSheetContent extends StatefulWidget {
  const _MicPermissionSheetContent({
    required this.controller,
    required this.initialStatus,
    required this.onGranted,
  });

  final LiveRoomController? controller;
  final MicPermissionResult initialStatus;
  final VoidCallback onGranted;

  @override
  State<_MicPermissionSheetContent> createState() =>
      _MicPermissionSheetContentState();
}

class _MicPermissionSheetContentState extends State<_MicPermissionSheetContent>
    with WidgetsBindingObserver {
  late MicPermissionResult _permResult = widget.initialStatus;
  bool _checking = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_silentResumeCheck());
    }
  }

  Future<void> _silentResumeCheck() async {
    final c = widget.controller;
    if (c == null || !mounted) return;
    final res = await c.refreshMicPermissionFromResume();
    if (!mounted) return;
    if (res == MicPermissionResult.granted) {
      Navigator.of(context).pop();
      widget.onGranted();
    } else if (res != _permResult) {
      setState(() => _permResult = res);
    }
  }

  Future<void> _retry() async {
    final c = widget.controller;
    if (c == null) return;
    setState(() => _checking = true);
    final res = await c.retryMicPermission();
    if (!mounted) return;
    if (res == MicPermissionResult.granted) {
      Navigator.of(context).pop();
      widget.onGranted();
      return;
    }
    setState(() {
      _permResult = res;
      _checking = false;
    });
  }

  String _buildGuidance(MicPermissionResult status) {
    final isIosWeb = kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;
    if (status == MicPermissionResult.unsupported) {
      return 'Không tìm thấy micro khả dụng trên thiết bị này. Bạn vẫn có thể nghe phòng Live và gửi quà bình thường.';
    }
    if (status == MicPermissionResult.denied) {
      return 'DNK Radio chỉ dùng micro khi bạn lên ghế phát biểu hoặc hát. Bạn có thể cấp quyền ngay hoặc tiếp tục nghe bình thường.';
    }
    if (isIosWeb) {
      return 'Bạn vẫn nghe Live bình thường. Để bật micro trên iPhone/iPad Safari, vào Cài đặt › Safari › Micro › Cho phép, rồi bấm "Đã bật xong, thử lại".';
    }
    if (kIsWeb) {
      return 'Bạn vẫn nghe Live bình thường. Để nói trên trình duyệt, bấm biểu tượng ổ khoá cạnh thanh địa chỉ › Micro › Cho phép, rồi bấm "Đã bật xong, thử lại".';
    }
    return 'Bạn vẫn nghe Live bình thường. Để nói chuyện, hãy mở Cài đặt › Quyền ứng dụng › Micro › Cho phép cho DNK Radio.';
  }

  @override
  Widget build(BuildContext context) {
    final isUnsupported = _permResult == MicPermissionResult.unsupported;
    final canRetryDirectly = _permResult == MicPermissionResult.denied;
    return Padding(
      padding: const EdgeInsets.fromLTRB(22, 6, 22, 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 62,
            height: 62,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: DnkColors.gold.withValues(alpha: 0.12),
              border: Border.all(color: DnkColors.gold.withValues(alpha: 0.4)),
            ),
            child: Icon(
              isUnsupported ? Icons.headset_rounded : Icons.mic_none_rounded,
              color: DnkColors.gold,
              size: 28,
            ),
          ),
          const SizedBox(height: 14),
          Text(
            isUnsupported ? 'Chế độ nghe không cần micro' : 'Cần quyền truy cập micro',
            style: const TextStyle(
              fontFamily: 'BeVietnamPro',
              fontSize: 16,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            _buildGuidance(_permResult),
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 13,
              height: 1.5,
              color: DnkColors.textSecondary,
            ),
          ),
          const SizedBox(height: 18),
          if (!isUnsupported && widget.controller != null) ...[
            if (canRetryDirectly || kIsWeb) ...[
              PrimaryButton(
                label: canRetryDirectly ? 'Cấp quyền Micro ngay' : 'Đã bật xong, thử lại',
                icon: Icons.mic_rounded,
                loading: _checking,
                onPressed: _retry,
              ),
              const SizedBox(height: 10),
            ],
            if (!kIsWeb && _permResult == MicPermissionResult.permanentlyDenied) ...[
              PrimaryButton(
                label: 'Mở cài đặt thiết bị',
                icon: Icons.settings_rounded,
                onPressed: () async {
                  try {
                    await openAppSettings();
                  } catch (_) {
                    AppNav.snack('Không mở được cài đặt hệ thống.', isError: true);
                  }
                },
              ),
              const SizedBox(height: 10),
              SecondaryButton(
                label: 'Đã bật xong, thử lại',
                onPressed: _retry,
              ),
              const SizedBox(height: 10),
            ],
          ],
          SecondaryButton(
            label: 'Tiếp tục nghe (không dùng mic)',
            onPressed: () => Navigator.of(context).pop(),
          ),
        ],
      ),
    );
  }
}

