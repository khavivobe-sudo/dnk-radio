/// Frame-time governor: lowers VFX particle density when frames run long.
library;


import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/scheduler.dart';

class GiftDensityGovernor {
  GiftDensityGovernor({this.budgetMs = 16.0, this.minDensity = 0.35, double initial = 1.0})
      : _density = initial.clamp(minDensity, 1.0);

  /// Shared instance used by the VFX scenes. Starts lean on Flutter Web (`0.55`)
  /// so CanvasKit WASM stays silky smooth from frame 0 without waiting for slow
  /// frames to downscale particle counts.
  static final GiftDensityGovernor instance =
      GiftDensityGovernor(initial: kIsWeb ? 0.55 : 1.0);

  final double budgetMs;
  final double minDensity;
  double _density;
  int _slow = 0;
  int _fast = 0;
  bool _attached = false;

  double get density => _density;

  /// Scales a particle count, never below 1 for positive counts.
  int scale(int n) => n <= 0 ? 0 : (n * _density).round().clamp(1, n);

  /// Feed one frame's total time in ms. Drops fast, recovers slowly.
  void report(double frameMs) {
    if (frameMs > budgetMs) {
      _fast = 0;
      if (++_slow >= 2) {
        _slow = 0;
        _density = (_density * 0.8).clamp(minDensity, 1.0);
      }
    } else {
      _slow = 0;
      if (++_fast >= 90) {
        _fast = 0;
        _density = (_density + 0.1).clamp(minDensity, 1.0);
      }
    }
  }

  void _onTimings(List<FrameTiming> t) {
    for (final f in t) {
      report(f.totalSpan.inMicroseconds / 1000.0);
    }
  }

  void attach() {
    if (_attached) return;
    _attached = true;
    SchedulerBinding.instance.addTimingsCallback(_onTimings);
  }

  void detach() {
    if (!_attached) return;
    _attached = false;
    SchedulerBinding.instance.removeTimingsCallback(_onTimings);
  }
}
