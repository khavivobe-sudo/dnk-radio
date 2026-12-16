import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../services/audio/media_engine_adapter.dart';
import '../../../services/audio/mic_health.dart';

/// How long the sheet samples before it commits to a verdict.
///
/// Two seconds is the shortest window that lets someone react to "hãy nói thử"
/// and produce a usable sample, while short enough that they do not sit waiting
/// and wonder if it froze.
const Duration kMicTestSampleDuration = Duration(seconds: 2);

/// Rolling window handed to the analyzer: 2 s at 10 Hz.
const int kMicTestWindowSamples = 20;

/// Threshold line on the meter — the VAD onset used elsewhere in the room, so
/// "past the line" means the same thing here as it does to the seat ring.
const double kMicTestThreshold = 0.06;

/// Opens the pre-seat microphone check.
///
/// Resolves to `true` when the user confirms they want to continue to the seat,
/// `false`/`null` when they cancel. The caller only calls the seat API on `true`,
/// which is the whole point: the old flow went on air and *then* discovered the
/// mic was dead.
Future<bool?> showMicTestSheet(
  BuildContext context, {
  required Stream<double> levelStream,
  bool micPermissionGranted = true,
  String? seatLabel,
  String? confirmLabel,
  AudioDeviceRouter? deviceRouter,
  VoidCallback? onDeviceChanged,
}) {
  return showModalBottomSheet<bool>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    // A mic test is a decision, not a peek: tapping outside must not silently
    // skip it either way.
    isDismissible: true,
    builder: (_) => MicTestSheet(
      levelStream: levelStream,
      micPermissionGranted: micPermissionGranted,
      seatLabel: seatLabel,
      confirmLabel: confirmLabel,
      deviceRouter: deviceRouter,
      onDeviceChanged: onDeviceChanged,
    ),
  );
}

/// The microphone check itself, usable inside any host (sheet, page, test).
class MicTestSheet extends StatefulWidget {
  const MicTestSheet({
    super.key,
    required this.levelStream,
    this.micPermissionGranted = true,
    this.seatLabel,
    this.confirmLabel,
    this.analyzer = const MicHealthAnalyzer(),
    this.sampleDuration = kMicTestSampleDuration,
    this.onConfirmed,
    this.deviceRouter,
    this.onDeviceChanged,
  });

  /// Mic level samples, 0..1, ~10 Hz. The sheet never opens a device itself.
  final Stream<double> levelStream;

  /// False when the app knows the OS withheld the mic.
  final bool micPermissionGranted;

  /// e.g. "ghế 2" — shown in the CTA copy so the user knows what they accept.
  final String? seatLabel;

  /// Optional custom confirm CTA label (e.g. "Sẵn sàng phát sóng" on Create Room).
  final String? confirmLabel;

  final MicHealthAnalyzer analyzer;
  final Duration sampleDuration;

  /// Called with `true` when the user proceeds. When null the sheet pops `true`.
  final void Function(bool proceed)? onConfirmed;

  /// Optional audio input router to display & switch wired/Bluetooth headset mics.
  final AudioDeviceRouter? deviceRouter;

  /// Invoked after the user picks a different input device so the caller can
  /// restart an active mic preview or capture stream.
  final VoidCallback? onDeviceChanged;

  @override
  State<MicTestSheet> createState() => _MicTestSheetState();
}

class _MicTestSheetState extends State<MicTestSheet> {
  final List<double> _samples = <double>[];

  StreamSubscription<double>? _sub;
  Timer? _countdownTimer;

  /// Live level for the meter (smoothed by the engine already).
  double _level = 0;

  /// Peak-hold: decays slowly so a brief loud moment stays visible long enough
  /// to be read. A peak that vanishes in one frame is useless as feedback.
  double _peakHold = 0;
  Timer? _peakDecayTimer;

  /// Remaining countdown while sampling; null once the verdict is committed.
  Duration? _remaining;

  MicHealth? _health;
  AudioInputDevice? _activeDevice;

  @override
  void initState() {
    super.initState();
    _loadActiveDevice();
    // Seed the verdict immediately for the two "cannot even measure" cases, so
    // the user is not asked to talk into a mic we already know is unavailable.
    if (!widget.micPermissionGranted) {
      _health = widget.analyzer.analyze(
        recentLevels: const <double>[],
        claimMicPermissionGranted: false,
      );
      return;
    }
    _startSampling();
  }

  Future<void> _loadActiveDevice() async {
    final router = widget.deviceRouter;
    if (router == null) return;
    try {
      final devices = await router.listAudioInputs();
      if (!mounted || devices.isEmpty) return;
      final selected = devices.firstWhere(
        (d) => d.selected,
        orElse: () => AudioDeviceRouter.chooseBestHeadsetInput(devices) ?? devices.first,
      );
      setState(() => _activeDevice = selected);
    } catch (_) {}
  }

  Future<void> _pickMicDevice() async {
    final router = widget.deviceRouter;
    if (router == null) return;
    final picked = await showModalBottomSheet<AudioInputDevice>(
      context: context,
      backgroundColor: DnkColors.surface,
      builder: (_) => MicInputSelectorSheet(
        router: router,
        onDeviceSelected: widget.onDeviceChanged,
      ),
    );
    if (picked != null && mounted) {
      setState(() => _activeDevice = picked);
      _retry();
    }
  }

  @override
  void dispose() {
    _sub?.cancel();
    _countdownTimer?.cancel();
    _peakDecayTimer?.cancel();
    super.dispose();
  }

  void _startSampling() {
    _sub?.cancel();
    _sub = null;
    _countdownTimer?.cancel();
    _countdownTimer = null;
    _remaining = widget.sampleDuration;
    _samples.clear();

    _sub = widget.levelStream.listen(
      (level) {
        if (!mounted) return;
        // Ignore junk rather than letting one NaN poison the whole analysis.
        if (level.isNaN) return;
        final clamped = level.clamp(0.0, 1.0);
        setState(() {
          _level = clamped;
          if (clamped > _peakHold) _peakHold = clamped;
          _samples.add(clamped);
          if (_samples.length > kMicTestWindowSamples) {
            _samples.removeAt(0);
          }
        });
      },
      // A broken stream must not crash the sheet: we fall through to the
      // countdown, and the analyzer will report `unknown` from too few samples.
      onError: (_) {},
    );

    _peakDecayTimer ??= Timer.periodic(const Duration(milliseconds: 90), (_) {
      if (!mounted) return;
      if (_peakHold <= 0) return;
      setState(() => _peakHold = math.max(_level, _peakHold - 0.02));
    });

    // Tick every 100 ms so the countdown reads as a smooth "1.9 → 0.0" rather
    // than jumping once per second.
    const tick = Duration(milliseconds: 100);
    _countdownTimer = Timer.periodic(tick, (_) {
      if (!mounted) return;
      final next = (_remaining ?? Duration.zero) - tick;
      if (next > Duration.zero) {
        setState(() => _remaining = next);
        return;
      }
      _commitVerdict();
    });
  }

  void _commitVerdict() {
    _countdownTimer?.cancel();
    _countdownTimer = null;
    _sub?.cancel();
    _sub = null;
    if (!mounted) return;
    setState(() {
      _remaining = null;
      _health = widget.analyzer.analyze(
        recentLevels: _samples,
        claimMicPermissionGranted: widget.micPermissionGranted,
      );
      _level = 0;
      _peakHold = 0;
    });
  }

  void _retry() {
    setState(() {
      _health = null;
      _samples.clear();
      _level = 0;
      _peakHold = 0;
    });
    _startSampling();
  }

  void _confirm() {
    final health = _health;
    // Defensive: the CTA is disabled in these states, but a hardware keyboard
    // can still activate a disabled-looking row.
    if (health == null || health.verdict.blocksSeatRequest) return;
    widget.onConfirmed?.call(true);
    Navigator.of(context).pop(true);
  }

  void _cancel() {
    widget.onConfirmed?.call(false);
    Navigator.of(context).pop(false);
  }

  @override
  Widget build(BuildContext context) {
    final health = _health;
    final sampling = _remaining != null;
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final canConfirm = health != null && !health.verdict.blocksSeatRequest;

    return Container(
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 0),
      decoration: const BoxDecoration(
        color: DnkColors.surface,
        borderRadius: BorderRadius.vertical(top: Radius.circular(DnkRadius.xl)),
        border: Border(top: BorderSide(color: DnkColors.border)),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _handle(),
            const SizedBox(height: 10),
            Row(
              children: [
                Icon(
                  sampling ? Icons.graphic_eq_rounded : _iconFor(health),
                  size: 20,
                  color: sampling ? DnkColors.goldBright : _colorFor(health),
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Text(
                    sampling ? 'Đang kiểm tra mic…' : _titleFor(health),
                    style: const TextStyle(
                      fontFamily: 'BeVietnamPro',
                      fontSize: 15.5,
                      fontWeight: FontWeight.w700,
                      color: DnkColors.textPrimary,
                    ),
                  ),
                ),
                if (sampling)
                  Text(
                    _countdownText(_remaining!),
                    style: const TextStyle(
                      fontFamily: 'BeVietnamPro',
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: DnkColors.goldBright,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              sampling
                  ? 'Hãy nói thử vài câu bình thường — như khi bạn đang trò chuyện.'
                  : (health?.advice ?? ''),
              style: const TextStyle(
                fontFamily: 'BeVietnamPro',
                fontSize: 12.5,
                height: 1.45,
                color: DnkColors.textSecondary,
              ),
            ),
            const SizedBox(height: 16),
            // The meter stays mounted after the verdict so the user can keep
            // checking while they read the advice (it is live, not a snapshot).
            _MicMeter(
              level: _level,
              peakHold: _peakHold,
              animate: !reduceMotion,
            ),
            const SizedBox(height: 8),
            const _MeterLegend(),
            if (widget.deviceRouter != null) ...[
              const SizedBox(height: 12),
              InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: _pickMicDevice,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: DnkColors.surface2,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: DnkColors.borderSoft),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        switch (_activeDevice?.kind) {
                          AudioInputKind.wiredHeadset => Icons.headset_mic_rounded,
                          AudioInputKind.bluetoothHeadset => Icons.bluetooth_audio_rounded,
                          _ => Icons.mic_external_on_rounded,
                        },
                        size: 16,
                        color: DnkColors.goldBright,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Nguồn thu: ${_activeDevice?.label ?? 'Tự động ưu tiên tai nghe'}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 12, color: DnkColors.textSecondary),
                        ),
                      ),
                      const Text(
                        'Đổi mic',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: DnkColors.goldBright,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
            const SizedBox(height: 18),
            if (health != null) _VerdictBanner(health: health, seatLabel: widget.seatLabel),
            if (health != null) const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: SizedBox(
                    height: 46,
                    child: OutlinedButton(
                      onPressed: _cancel,
                      style: OutlinedButton.styleFrom(
                        side: const BorderSide(color: DnkColors.border),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(DnkRadius.md),
                        ),
                      ),
                      child: const Text(
                        'Huỷ',
                        style: TextStyle(
                          fontFamily: 'BeVietnamPro',
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: DnkColors.textSecondary,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  flex: 2,
                  child: SizedBox(
                    height: 46,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(DnkRadius.md),
                        gradient: canConfirm ? DnkColors.goldGradient : null,
                        color: canConfirm ? null : DnkColors.surface3,
                      ),
                      child: TextButton(
                        // Disabled for `noSignal` / `unknown`: going on air with a
                        // mic we could not hear is the exact embarrassment this
                        // sheet exists to stop.
                        onPressed: canConfirm ? _confirm : null,
                        child: Text(
                          health == null
                              ? 'Đang kiểm tra…'
                              : (health.verdict.blocksSeatRequest
                                    ? 'Không thể tiếp tục'
                                    : (widget.confirmLabel ??
                                        'Tiếp tục${widget.seatLabel == null ? ' lên ghế' : ' lên ${widget.seatLabel}'}')),
                          style: TextStyle(
                            fontFamily: 'BeVietnamPro',
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            color: canConfirm
                                ? DnkColors.textOnGold
                                : DnkColors.textTertiary,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
            if (health != null && health.verdict.blocksSeatRequest) ...[
              const SizedBox(height: 8),
              Center(
                child: TextButton(
                  onPressed: _retry,
                  child: const Text(
                    'Kiểm tra lại',
                    style: TextStyle(
                      fontFamily: 'BeVietnamPro',
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: DnkColors.goldBright,
                    ),
                  ),
                ),
              ),
            ],
            const SizedBox(height: 6),
          ],
        ),
      ),
    );
  }

  Widget _handle() {
    return Center(
      child: Container(
        width: 42,
        height: 4,
        decoration: BoxDecoration(
          color: DnkColors.border,
          borderRadius: BorderRadius.circular(2),
        ),
      ),
    );
  }

  String _countdownText(Duration remaining) {
    final tenths = (remaining.inMilliseconds / 100).ceil();
    return '${(tenths / 10).toStringAsFixed(1)}s';
  }

  String _titleFor(MicHealth? health) {
    switch (health?.verdict) {
      case MicVerdict.good:
        return 'Mic của bạn nghe rõ';
      case MicVerdict.tooQuiet:
        return 'Mic hơi nhỏ';
      case MicVerdict.tooLoud:
        return 'Mic hơi to';
      case MicVerdict.clipping:
        return 'Mic bị vỡ tiếng';
      case MicVerdict.noSignal:
        return 'Mic không nhận tín hiệu';
      case MicVerdict.unknown:
      case null:
        return 'Chưa kiểm tra được mic';
    }
  }

  IconData _iconFor(MicHealth? health) {
    switch (health?.verdict) {
      case MicVerdict.good:
        return Icons.mic_rounded;
      case MicVerdict.tooQuiet:
        return Icons.volume_down_rounded;
      case MicVerdict.tooLoud:
      case MicVerdict.clipping:
        return Icons.volume_up_rounded;
      case MicVerdict.noSignal:
        return Icons.mic_off_rounded;
      case MicVerdict.unknown:
      case null:
        return Icons.help_outline_rounded;
    }
  }

  Color _colorFor(MicHealth? health) {
    switch (health?.band) {
      case MicMeterBand.ok:
        return DnkColors.success;
      case MicMeterBand.low:
        return DnkColors.warning;
      case MicMeterBand.hot:
        return DnkColors.danger;
      case MicMeterBand.dead:
      case null:
        return DnkColors.textTertiary;
    }
  }
}

/// Horizontal level meter with a peak-hold marker and the VAD threshold line.
class _MicMeter extends StatelessWidget {
  const _MicMeter({
    required this.level,
    required this.peakHold,
    required this.animate,
  });

  final double level;
  final double peakHold;
  final bool animate;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        return SizedBox(
          height: 26,
          child: Stack(
            alignment: Alignment.centerLeft,
            children: [
              // Track.
              Container(
                height: 12,
                decoration: BoxDecoration(
                  color: DnkColors.ink,
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: DnkColors.borderSoft),
                ),
              ),
              // Fill: green → amber → red, clipped to the current level.
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: AnimatedContainer(
                  duration: animate ? const Duration(milliseconds: 90) : Duration.zero,
                  curve: Curves.easeOut,
                  height: 12,
                  width: math.max(0, width * level.clamp(0.0, 1.0)),
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        DnkColors.success,
                        DnkColors.jade,
                        DnkColors.warning,
                        DnkColors.danger,
                      ],
                      stops: [0.0, 0.45, 0.72, 1.0],
                    ),
                  ),
                ),
              ),
              // Threshold line at the VAD onset.
              Positioned(
                left: math.max(0, width * kMicTestThreshold - 1),
                child: Container(
                  width: 2,
                  height: 26,
                  decoration: BoxDecoration(
                    color: DnkColors.goldBright.withValues(alpha: 0.75),
                    borderRadius: BorderRadius.circular(1),
                  ),
                ),
              ),
              // Peak-hold marker.
              if (peakHold > 0.001)
                Positioned(
                  left: math.max(0, math.min(width - 2, width * peakHold - 1)),
                  child: Container(
                    width: 2,
                    height: 26,
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.85),
                      borderRadius: BorderRadius.circular(1),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _MeterLegend extends StatelessWidget {
  const _MeterLegend();

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 2,
          height: 10,
          color: DnkColors.goldBright.withValues(alpha: 0.75),
        ),
        const SizedBox(width: 5),
        const Text(
          'Ngưỡng nói',
          style: TextStyle(
            fontFamily: 'BeVietnamPro',
            fontSize: 10,
            color: DnkColors.textTertiary,
          ),
        ),
        const Spacer(),
        Container(
          width: 2,
          height: 10,
          color: Colors.white,
        ),
        const SizedBox(width: 5),
        const Text(
          'Đỉnh',
          style: TextStyle(
            fontFamily: 'BeVietnamPro',
            fontSize: 10,
            color: DnkColors.textTertiary,
          ),
        ),
      ],
    );
  }
}

/// The verdict + advice block. Advice is the reason this sheet exists, so it is
/// rendered in full (no ellipsis) rather than truncated to one line.
class _VerdictBanner extends StatelessWidget {
  const _VerdictBanner({required this.health, this.seatLabel});

  final MicHealth health;
  final String? seatLabel;

  @override
  Widget build(BuildContext context) {
    final color = switch (health.band) {
      MicMeterBand.ok => DnkColors.success,
      MicMeterBand.low => DnkColors.warning,
      MicMeterBand.hot => DnkColors.danger,
      MicMeterBand.dead => DnkColors.textTertiary,
    };
    final blocked = health.verdict.blocksSeatRequest;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(DnkRadius.md),
        border: Border.all(color: color.withValues(alpha: 0.42)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                blocked ? Icons.error_outline_rounded : Icons.tips_and_updates_outlined,
                size: 15,
                color: color,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  health.advice,
                  style: const TextStyle(
                    fontFamily: 'BeVietnamPro',
                    fontSize: 12.5,
                    height: 1.45,
                    fontWeight: FontWeight.w600,
                    color: DnkColors.textPrimary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          // Show the numbers: "too quiet" is much more actionable with the actual
          // level next to it, and it lets a power user know it is marginal.
          Text(
            'Mức trung bình ${(health.rms * 100).toStringAsFixed(1)}% · '
            'đỉnh ${(health.peak * 100).toStringAsFixed(1)}%'
            '${health.sampleCount > 0 ? ' · ${health.sampleCount} mẫu' : ''}',
            style: const TextStyle(
              fontFamily: 'BeVietnamPro',
              fontSize: 10,
              color: DnkColors.textTertiary,
            ),
          ),
        ],
      ),
    );
  }
}
