import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb, kProfileMode, kReleaseMode;
import 'package:flutter/widgets.dart';

import 'scenes_bicycle_fireworks.dart';
import 'scenes_campfire.dart';
import 'scenes_countryside.dart';
import 'scenes_forever_together.dart';
import 'scenes_saigon_fireworks.dart';
import 'vfx_common.dart';
import 'vip_finale.dart';

const Set<String> _vfxGifts = {
  'gift_bicycle',
  'gift_forever_together',
  'gift_fireworks',
  'gift_countryside_couple',
  'gift_campfire_meteor_vip',
};

bool giftHasVfx(String giftId) => _vfxGifts.contains(giftId);

VfxScene? vfxSceneFor(String giftId) {
  switch (giftId) {
    case 'gift_bicycle':
      return BicycleScene();
    case 'gift_forever_together':
      return ForeverTogetherScene();
    case 'gift_fireworks':
      return SaigonFireworksScene();
    case 'gift_countryside_couple':
      return CountrysideScene();
    case 'gift_campfire_meteor_vip':
      return CampfireMeteorScene();
  }
  return null;
}

/// Transparent, pass-through scene for [giftId]; [progress] is 0..1 over
/// [durationMs]. Includes vignette feathering and fade in/out, and caches the
/// [VfxScene] instance across parent rebuilds so particle/sprite buffers are
/// never re-allocated mid-flight.
Widget buildGiftVfx({
  required String giftId,
  required Animation<double> progress,
  required int durationMs,
}) {
  if (!giftHasVfx(giftId)) return const SizedBox.shrink();
  return _CachedGiftVfx(
    giftId: giftId,
    progress: progress,
    durationMs: durationMs,
  );
}

class _CachedGiftVfx extends StatefulWidget {
  const _CachedGiftVfx({
    required this.giftId,
    required this.progress,
    required this.durationMs,
  });

  final String giftId;
  final Animation<double> progress;
  final int durationMs;

  @override
  State<_CachedGiftVfx> createState() => _CachedGiftVfxState();
}

class _CachedGiftVfxState extends State<_CachedGiftVfx> {
  VfxScene? _scene;
  final List<Timer> _warmupTimers = <Timer>[];

  @override
  void initState() {
    super.initState();
    _scene = vfxSceneFor(widget.giftId);
    _scheduleWebWarmup(widget.giftId);
  }

  @override
  void didUpdateWidget(covariant _CachedGiftVfx oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.giftId != widget.giftId) {
      _cancelWarmup();
      _scene = vfxSceneFor(widget.giftId);
      _scheduleWebWarmup(widget.giftId);
    }
  }

  void _cancelWarmup() {
    for (final t in _warmupTimers) {
      t.cancel();
    }
    _warmupTimers.clear();
  }

  /// On Flutter Web CanvasKit and release/profile mobile phones, stagger
  /// sprite + Act IV Trống Đồng + Outer Halo texture baking across calm Act I
  /// slices so NO two `toImageSync` calls ever collide on Frame 0 or 8.4 s.
  void _scheduleWebWarmup(String giftId) {
    if (!(kIsWeb || kReleaseMode || kProfileMode) ||
        giftId != 'gift_campfire_meteor_vip') {
      return;
    }
    _warmupTimers.add(Timer(const Duration(milliseconds: 500), () {
      if (!mounted) return;
      VipFinale.ensureSprite();
    }));
    _warmupTimers.add(Timer(const Duration(milliseconds: 1800), () {
      if (!mounted) return;
      VipFinale.ensureTrongDongImage();
    }));
    _warmupTimers.add(Timer(const Duration(milliseconds: 2800), () {
      if (!mounted) return;
      VipFinale.ensureOuterHaloImage();
    }));
  }

  @override
  void dispose() {
    _cancelWarmup();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scene = _scene;
    if (scene == null) return const SizedBox.shrink();
    return IgnorePointer(
      child: RepaintBoundary(
        child: CustomPaint(
          size: Size.infinite,
          painter: VfxPainter(
            scene: scene,
            progress: widget.progress,
            durationMs: widget.durationMs,
          ),
        ),
      ),
    );
  }
}
