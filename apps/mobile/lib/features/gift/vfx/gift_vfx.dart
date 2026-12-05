import 'package:flutter/widgets.dart';

import 'scenes_bicycle_fireworks.dart';
import 'scenes_campfire.dart';
import 'scenes_countryside.dart';
import 'vfx_common.dart';

const Set<String> _vfxGifts = {
  'gift_bicycle',
  'gift_fireworks',
  'gift_countryside_couple',
  'gift_campfire_meteor_vip',
};

bool giftHasVfx(String giftId) => _vfxGifts.contains(giftId);

VfxScene? vfxSceneFor(String giftId) {
  switch (giftId) {
    case 'gift_bicycle':
      return BicycleScene();
    case 'gift_fireworks':
      return FireworksScene();
    case 'gift_countryside_couple':
      return CountrysideScene();
    case 'gift_campfire_meteor_vip':
      return CampfireMeteorScene();
  }
  return null;
}

/// Transparent, pass-through scene for [giftId]; [progress] is 0..1 over
/// [durationMs]. Includes vignette feathering and fade in/out.
Widget buildGiftVfx({
  required String giftId,
  required Animation<double> progress,
  required int durationMs,
}) {
  final scene = vfxSceneFor(giftId);
  if (scene == null) return const SizedBox.shrink();
  return IgnorePointer(
    child: RepaintBoundary(
      child: CustomPaint(
        size: Size.infinite,
        painter: VfxPainter(
          scene: scene,
          progress: progress,
          durationMs: durationMs,
        ),
      ),
    ),
  );
}
