import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../../../core/models/models.dart';
import 'painted_gift_scene.dart';
import 'painted_registry.dart';

/// Developer/QA playground for the painted gift scenes.
///
/// Route: `/#/dev/painted` (or `/#/dev/painted?code=canhdong` on web). Why this
/// exists on top of `/#/dev/gift`: that page previews the *legacy* `ChangEEffect`
/// and has no painted player on it, so there was no way to watch — or measure —
/// a painted scene the way the live room plays it.
///
/// It plays a scene through the real [PaintedGiftPlayer] and reports the gap
/// between presented frames, sampled with [SchedulerBinding.addPostFrameCallback].
/// `addTimingsCallback` would be the obvious source, but it reports 0/0 on the
/// web engine, and the web build is where this gets measured — a stopwatch
/// reading zero is worse than no reading. Frame gaps come from the engine's own
/// vsync timestamps, so the resulting FPS is the real presented rate rather than
/// the cost of `paint()`.
class PaintedPreviewPage extends StatefulWidget {
  const PaintedPreviewPage({super.key, this.code});

  /// Gift code to play. Defaults to `canhdong` (the newest scene).
  final String? code;

  @override
  State<PaintedPreviewPage> createState() => _PaintedPreviewPageState();
}

class _PaintedPreviewPageState extends State<PaintedPreviewPage> {
  static const _codes = <String>['canhdong', 'phaohoa', 'hangngamua'];

  late String _code = _resolveInitial();

  /// Frame samples for the current run, in milliseconds.
  final List<double> _buildMs = <double>[];
  final List<double> _rasterMs = <double>[];

  /// Wall-clock gap between consecutive presented frames.
  final List<double> _frameGaps = <double>[];
  Duration? _lastFrameStamp;

  int _frames = 0;
  final bool _showStats = true;
  Timer? _reportTimer;

  String _resolveInitial() {
    final requested = widget.code?.toLowerCase().trim();
    if (requested != null && PaintedGiftAssets.has(requested)) return requested;
    // The app uses hash routing, so `/#/dev/painted?code=phaohoa` puts the
    // query *inside the fragment* — `Uri.base.queryParameters` is empty for it.
    // Read the fragment's own query as well.
    final fromFragment = Uri.base.fragment;
    final qIndex = fromFragment.indexOf('?');
    if (qIndex >= 0) {
      final q = Uri.splitQueryString(fromFragment.substring(qIndex + 1))['code']
          ?.toLowerCase()
          .trim();
      if (q != null && PaintedGiftAssets.has(q)) return q;
    }
    return 'canhdong';
  }

  @override
  void initState() {
    super.initState();
    // `SchedulerBinding.addTimingsCallback` reports 0/0 on the web engine (it
    // is only wired up for the mobile embedders), so the frame cost here is
    // measured from the vsync stamps themselves: the gap between consecutive
    // `addPostFrameCallback` runs *is* the presentation interval, and a scene
    // that cannot keep up shows up as a gap above 16.7 ms.
    SchedulerBinding.instance.addTimingsCallback(_onTimings);
    SchedulerBinding.instance.addPostFrameCallback(_onFrame);
    // Print a summary every 3 s so a headless run can read the numbers out of
    // the browser console without a human watching the overlay.
    _reportTimer = Timer.periodic(const Duration(seconds: 3), (_) => _report());
  }

  @override
  void dispose() {
    _reportTimer?.cancel();
    SchedulerBinding.instance.removeTimingsCallback(_onTimings);
    super.dispose();
  }

  void _onTimings(List<FrameTiming> timings) {
    for (final t in timings) {
      _buildMs.add(t.buildDuration.inMicroseconds / 1000.0);
      _rasterMs.add(t.rasterDuration.inMicroseconds / 1000.0);
    }
  }

  void _onFrame(Duration stamp) {
    final last = _lastFrameStamp;
    if (last != null) {
      final gapMs = (stamp - last).inMicroseconds / 1000.0;
      // Discard the first frame and anything absurd (a tab that was just
      // backgrounded): one 2 s gap would sink the median on its own.
      if (gapMs > 0 && gapMs < 500) _frameGaps.add(gapMs);
    }
    _lastFrameStamp = stamp;
    _frames++;
    if (mounted) SchedulerBinding.instance.addPostFrameCallback(_onFrame);
  }

  void _report() {
    if (_frames == 0) return;
    final gaps = List<double>.of(_frameGaps)..sort();
    final build = List<double>.of(_buildMs)..sort();
    final raster = List<double>.of(_rasterMs)..sort();
    double med(List<double> v) => v.isEmpty ? 0.0 : v[v.length ~/ 2];
    double p95(List<double> v) =>
        v.isEmpty ? 0.0 : v[(v.length * 0.95).floor().clamp(0, v.length - 1)];
    final gapMed = med(gaps);
    // ignore: avoid_print
    print('PAINTED_PERF code=$_code frames=$_frames '
        'gap_med=${gapMed.toStringAsFixed(2)} '
        'gap_p95=${p95(gaps).toStringAsFixed(2)} '
        'fps=${gapMed > 0 ? (1000 / gapMed).toStringAsFixed(1) : 'n/a'} '
        'build_med=${med(build).toStringAsFixed(2)} '
        'raster_med=${med(raster).toStringAsFixed(2)}');
    if (mounted) setState(() {});
  }

  void _restart(String code) {
    setState(() {
      _code = code;
      _buildMs.clear();
      _rasterMs.clear();
      _frameGaps.clear();
      _lastFrameStamp = null;
      _frames = 0;
    });
  }

  @override
  Widget build(BuildContext context) {
    final scene = PaintedGiftAssets.sceneFor(_code);
    const viewer = User(id: 'preview', username: 'preview', displayName: 'QA');
    final event = GiftEvent(
      eventId: 'preview-${DateTime.now().millisecondsSinceEpoch}',
      roomId: 'preview',
      gift: GiftDef(
        code: _code,
        name: scene?.name ?? _code,
        emoji: '🌾',
        diamonds: 249,
      ),
      sender: viewer,
      receiver: viewer,
      startsAtMs: DateTime.now().millisecondsSinceEpoch,
      durationMs: scene?.durationMs ?? 12000,
    );

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          if (scene != null)
            PaintedGiftPlayer(
              key: ValueKey('${_code}_$_frames'),
              scene: scene,
              event: event,
              onFinished: () => _restart(_code),
            ),
          if (scene == null)
            Center(child: Text('Không có cảnh cho "$_code"',
                style: const TextStyle(color: Colors.white))),
          if (_showStats) _statsOverlay(),
          Positioned(
            left: 8,
            right: 8,
            top: 8,
            child: SafeArea(
              child: Wrap(
                spacing: 6,
                children: [
                  for (final c in _codes)
                    TextButton(
                      onPressed: () => _restart(c),
                      style: TextButton.styleFrom(
                        foregroundColor: Colors.white,
                        backgroundColor: c == _code
                            ? Colors.white24
                            : Colors.black38,
                      ),
                      child: Text(c),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _statsOverlay() {
    final gaps = List<double>.of(_frameGaps)..sort();
    final gap = gaps.isEmpty ? 0.0 : gaps[gaps.length ~/ 2];
    final fps = gap > 0 ? 1000 / gap : 0.0;
    return Positioned(
      left: 8,
      right: 8,
      bottom: 8,
      child: SafeArea(
        child: IgnorePointer(
          child: Container(
            padding: const EdgeInsets.all(10),
            color: Colors.black54,
            child: Text(
              'frames $_frames\n'
              'frame  ${gap.toStringAsFixed(2)} ms\n'
              'fps    ${fps.toStringAsFixed(1)}',
              style: const TextStyle(
                color: Colors.white,
                fontFamily: 'monospace',
                fontSize: 13,
                height: 1.35,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
