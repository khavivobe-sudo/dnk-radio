import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/app_services.dart';
import '../../../core/config/feature_flags.dart';
import '../../../core/theme/app_colors.dart';
import '../../../services/audio/audio_level_monitor.dart';
import '../../../services/audio/live_audio_engine.dart';
import '../../../services/audio/livekit_audio_engine.dart';

/// Live audio diagnostics panel, pinned to the top-right of the live room.
///
/// ## Why this exists
///
/// The engine has always measured `rttMs`, `latencyEstimateMs`, room/mic levels
/// and the detected level scale — and **nothing displayed them**, so nobody could
/// tell their microphone was bad, or that a device reports a level scale other
/// than `linear`. QA on a real phone had no way to distinguish "sounds fine to
/// me" from "the numbers are wrong".
///
/// This overlay is a developer tool, not a product surface, and is gated twice:
///
///  1. [FeatureFlag.developerOptions] must be on (compile-time on in debug, off in
///     release unless a remote/local override enables it);
///  2. the room must explicitly toggle it by long-pressing the DJ avatar.
///
/// ## Update rate
///
/// **1 Hz**, not 10 Hz. The levels themselves update at 10 Hz for the meters (a
/// human needs that smoothness to judge loudness), but a text table re-rendered
/// ten times a second is unreadable and burns frames for no information — nobody
/// can read a number that changes every 100 ms. Sampling once a second also means
/// the panel costs one rebuild per second even while audio is streaming.
///
/// ## Null tolerance is the point
///
/// On a real device `rttMs`/`latencyEstimateMs` may be permanently null (the
/// platform does not expose the stat), and `levels.scaleDebug` reports `unknown`
/// for the first two seconds until 20 samples have arrived. Every field therefore
/// renders `-` rather than throwing: a diagnostics tool that crashes the room it
/// is diagnosing is worse than no tool at all.

/// Reads the developer flag without requiring the whole `AppServices` container.
///
/// The overlay's only dependency is a boolean. Depending on `Provider<AppServices>`
/// forced every caller (and every test) to build the entire service graph, which is
/// how the feature-gate tests ended up unable to mount the widget at all.
bool _developerFlagOn(BuildContext context) {
  final direct = context.read<FeatureFlags?>();
  if (direct != null) return direct.isOn(FeatureFlag.developerOptions);
  return context.flag(FeatureFlag.developerOptions);
}


class AudioDebugOverlay extends StatefulWidget {
  const AudioDebugOverlay({
    super.key,
    required this.engine,
    this.position = Alignment.topRight,
    this.ignoreFeatureFlag = false,
  });

  final LiveAudioEngine engine;

  /// Where to pin the panel (default: top-right, under the HUD).
  final Alignment position;

  /// Bypass the [FeatureFlag.developerOptions] gate.
  ///
  /// Only for tests and an explicit developer entry point that has already
  /// checked the flag. Production call sites leave it `false`, so a stray mount
  /// cannot leak diagnostics into a release build.
  final bool ignoreFeatureFlag;

  @override
  State<AudioDebugOverlay> createState() => AudioDebugOverlayState();
}

/// Public so a widget test can drive the ticker without waiting a real second.
class AudioDebugOverlayState extends State<AudioDebugOverlay> {
  Timer? _ticker;

  /// The snapshot rendered right now. Rebuilt from the engine once per second.
  late List<(String, String)> _rows = _sample();

  @override
  void initState() {
    super.initState();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _ticker = null;
    super.dispose();
  }

  /// Refresh the snapshot. Called by the 1 Hz ticker; exposed for tests so they
  /// do not have to wait a wall-clock second.
  void refresh() => _tick();

  void _tick() {
    if (!mounted) return;
    setState(() => _rows = _sample());
  }

  /// Build the 11 rows from the engine, tolerating every null/absent value.
  List<(String, String)> _sample() {
    final engine = widget.engine;

    // `levels` is lazy: the getter creates the monitor on first access. That is
    // safe here, but a disposed engine could still be holding this widget, so the
    // whole sample is defensive.
    AudioLevelMonitor? levels;
    try {
      levels = engine.levels;
    } catch (_) {
      levels = null;
    }

    double? rtt = engine.rttMs;
    double? jitter = engine.latencyEstimateMs;
    final latencyMode = engine.latencyMode;

    return <(String, String)>[
      ('Transport', engine is LiveKitAudioEngine ? 'LiveKit HD' : 'WebRTC P2P'),
      ('RTT', _ms(rtt)),
      ('Jitter', _ms(jitter)),
      // The governor's live target, with a mark when the path is stressed:
      // `90 ms !` means the engine has already raised the buffer and the user is
      // hearing more delay *for a reason*, which is the first thing to check
      // when someone reports "the room sounds laggy".
      ('Buf target', '${engine.adaptiveJitterTargetMs} ms'
          '${engine.networkStressed ? ' !' : ''}'),
      ('Peers', '${engine.connectedPeers}/${engine.peers}'),
      // The codec is a fixed part of the transport contract (Opus, 48 kHz mono)
      // and is not exposed by `getStats()` on every platform, so it is reported
      // as the known constant rather than guessed from a partial stat set.
      ('Codec', 'opus/48k'),
      ('Bitrate', '${(latencyMode.opusMaxBitrate / 1000).toStringAsFixed(0)} kbps'),
      ('Level', _level(levels?.roomLevel)),
      ('Mic level', _level(levels?.micLevel)),
      ('Scale', _scale(levels?.scaleDebug)),
      ('Mode', latencyMode.name),
      // Single source of truth: the engine's own lifecycle state. This is the
      // same value the reconnect banner reads, so the two can never disagree.
      ('State', engine.state.name),
      ('Retry', '${engine.retryCount}/${engine.maxReconnectAttempts}'),
      // Two extras that matter when diagnosing a bad report, cheap to show.
      ('Clip', (levels?.isClipping ?? false) ? 'YES' : '-'),
      ('Speaking', _speaking(levels?.currentSpeaking)),
    ];
  }

  static String _ms(double? value) {
    if (value == null || !value.isFinite) return '-';
    return '${value.toStringAsFixed(0)} ms';
  }

  static String _level(double? value) {
    if (value == null || !value.isFinite) return '-';
    return value.toStringAsFixed(3);
  }

  /// `scaleDebug` is already a formatted string per monitor row
  /// (`linear [0.000..0.900] n=20`). Show the self row, else the first peer row.
  static String _scale(Map<String, String>? debug) {
    if (debug == null || debug.isEmpty) return '-';
    return debug['self'] ?? debug.values.first;
  }

  static String _speaking(Set<String>? speaking) {
    if (speaking == null || speaking.isEmpty) return '-';
    if (speaking.length == 1) {
      final only = speaking.first;
      return only == 'self' ? 'self' : '${speaking.length} peer';
    }
    return '${speaking.length} sources';
  }

  @override


  Widget build(BuildContext context) {
    // Gated on the developer flag: the caller also gates the toggle, but checking
    // here means a stray `AudioDebugOverlay` can never leak diagnostics into a
    // production build.
    if (!widget.ignoreFeatureFlag && !_developerFlagOn(context)) {
      return const SizedBox.shrink();
    }

    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final content = _panel();

    return SafeArea(
      minimum: const EdgeInsets.only(top: 8, right: 8),
      child: Align(
        alignment: widget.position,
        child: IgnorePointer(
          child: Padding(
            padding: const EdgeInsets.all(DnkSpacing.sm),
            child: reduceMotion
                ? content
                : TweenAnimationBuilder<double>(
                    tween: Tween<double>(begin: 0.88, end: 1),
                    duration: DnkDurations.fast,
                    curve: Curves.easeOutCubic,
                    builder: (context, scale, child) =>
                        Transform.scale(scale: scale, child: child),
                    child: content,
                  ),
          ),
        ),
      ),
    );
  }

  Widget _panel() {
    // Green-on-black is the classic terminal palette and reads instantly against
    // the warm live-room art: no guessing which pixels are the overlay.
    const green = Color(0xFF7CFFB2);
    const dimGreen = Color(0xFF3FA36E);

    return Container(
      constraints: const BoxConstraints(maxWidth: 268),
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.78),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: green.withValues(alpha: 0.28)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(width: 5, height: 5, decoration: const BoxDecoration(color: green, shape: BoxShape.circle)),
              const SizedBox(width: 5),
              const Text(
                'AUDIO DEBUG',
                style: TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 9,
                  height: 1.2,
                  letterSpacing: 1.1,
                  fontWeight: FontWeight.w700,
                  color: green,
                ),
              ),
              if (widget.engine is LiveKitAudioEngine) ...[
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                  decoration: BoxDecoration(
                    color: green.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(color: green.withValues(alpha: 0.55)),
                  ),
                  child: const Text(
                    'LiveKit HD',
                    style: TextStyle(
                      fontFamily: 'BeVietnamPro',
                      fontSize: 8.5,
                      fontWeight: FontWeight.w700,
                      color: green,
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 5),
          // `FontFeature.tabularFigures` aligns every digit to the same width, so
          // the values do not jitter horizontally as they change each second.
          // Combined with a monospace family this stays perfectly columnar.
          for (final (label, value) in _rows)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 0.8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 66,
                    child: Text(
                      label,
                      style: TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 9.5,
                        height: 1.28,
                        color: dimGreen,
                      ),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      value,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 9.5,
                        height: 1.28,
                        fontWeight: FontWeight.w600,
                        color: green,
                        fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// Long-press affordance: a tiny wrapper that toggles a debug panel on the room.
///
/// Kept separate from [AudioDebugOverlay] so the room page can wrap only the DJ
/// avatar (long-press is also the gesture for other things) without importing the
/// whole panel into its build.
class AudioDebugTapTarget extends StatefulWidget {
  const AudioDebugTapTarget({
    super.key,
    required this.engine,
    required this.child,
    this.enabled,
  });

  final LiveAudioEngine engine;
  final Widget child;

  /// Override the feature-flag gate (tests / explicit developer entry points).
  final bool? enabled;

  @override
  State<AudioDebugTapTarget> createState() => _AudioDebugTapTargetState();
}

class _AudioDebugTapTargetState extends State<AudioDebugTapTarget> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final allowed = widget.enabled ?? _developerFlagOn(context);
    if (!allowed) return widget.child;

    return Stack(
      children: [
        GestureDetector(
          // `onLongPress` only: a plain tap must keep doing whatever the avatar
          // does (open the DJ profile), so the debug toggle cannot steal it.
          onLongPress: () {
            Haptics.tap();
            setState(() => _open = !_open);
            if (_open) {
              ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                const SnackBar(
                  content: Text('Audio debug: bật'),
                  duration: Duration(milliseconds: 900),
                ),
              );
            }
          },
          child: widget.child,
        ),
        if (_open)
          Positioned.fill(
            child: IgnorePointer(
              child: AudioDebugOverlay(engine: widget.engine),
            ),
          ),
      ],
    );
  }
}
