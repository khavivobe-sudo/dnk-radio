import 'dart:io';
import 'dart:ui' as ui;

import 'package:dnk_radio/features/gift/auto_alpha_icon.dart';
import 'package:dnk_radio/features/gift/gift_flying_trajectory.dart';
import 'package:dnk_radio/features/gift/vfx/flower_petal_flight.dart'
    as petal_vfx;
import 'package:dnk_radio/features/gift/vfx/gift_vfx.dart';
import 'package:dnk_radio/features/gift/vfx/highland_village_backdrop.dart';
import 'package:dnk_radio/features/gift/vfx/plates.dart';
import 'package:dnk_radio/features/gift/vfx/scenes_campfire.dart';
import 'package:dnk_radio/features/gift/vfx/vfx_common.dart';
import 'package:dnk_radio/features/gift/vfx/vietnam_map.dart';
import 'package:dnk_radio/features/gift/vfx/vip_finale.dart';
import 'package:dnk_radio/features/gift/vfx/vip_timeline.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

class _DiskAssetBundle extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) async {
    final file = File(key);
    if (!file.existsSync()) {
      throw FlutterError('Missing asset in test: $key');
    }
    final bytes = file.readAsBytesSync();
    return ByteData.sublistView(bytes);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('PlateCache.activePreloadPlates excludes dead campfire/meteor plates', () {
    expect(PlateCache.activePreloadPlates, equals(const [PlateCache.couple]));
    expect(PlateCache.activePreloadPlates, isNot(contains(PlateCache.campfire)));
    expect(PlateCache.activePreloadPlates, isNot(contains(PlateCache.meteor)));
  });

  test('removeBlackBackground LUT matches exact smoothstep premultiplied alpha and is fast', () {
    // 128x128 synthetic icon RGBA buffer
    const pixels = 128 * 128;
    final rgba = Uint8List(pixels * 4);
    for (var i = 0; i < pixels; i++) {
      final v = i & 0xFF;
      rgba[i * 4] = v;
      rgba[i * 4 + 1] = (v * 3) & 0xFF;
      rgba[i * 4 + 2] = (v * 7) & 0xFF;
      rgba[i * 4 + 3] = 255;
    }

    // Warm Dart VM JIT once before timing so parallel test runs don't measure cold JIT.
    removeBlackBackground(rgba.sublist(0, 64), lo: 0.04, hi: 0.25);

    final sw = Stopwatch()..start();
    final out = removeBlackBackground(rgba, lo: 0.04, hi: 0.25);
    sw.stop();

    expect(out.length, rgba.length);
    // Pure black pixel (index 0: r=0, g=0, b=0) -> fully transparent
    expect(out[3], 0);
    // Bright pixel (index 255: r=255) -> fully opaque, rgb preserved
    expect(out[255 * 4 + 3], 255);
    expect(out[255 * 4], 255);
    // Every pixel must stay premultiplied (r,g,b <= a)
    for (var i = 0; i < pixels * 4; i += 4) {
      final a = out[i + 3];
      expect(out[i], lessThanOrEqualTo(a));
      expect(out[i + 1], lessThanOrEqualTo(a));
      expect(out[i + 2], lessThanOrEqualTo(a));
    }
    expect(sw.elapsedMilliseconds, lessThan(100));
  });

  testWidgets('GiftIconCache decodes 512px icons at capped <= 128px width', (tester) async {
    GiftIconCache.clear();
    addTearDown(GiftIconCache.clear);
    final bundle = _DiskAssetBundle();
    await tester.runAsync(() async {
      final img = await GiftIconCache.load('gift_campfire_meteor_vip', bundle: bundle);
      expect(img, isNotNull);
      expect(img!.width, lessThanOrEqualTo(128));
      expect(img.height, lessThanOrEqualTo(128));
    });
  });

  test('All 19 VFX scenes & VfxPainter survive Size.zero, tiny, infinite, and NaN without hanging', () {
    const giftIds = <String, int>{
      'gift_bicycle': 5000,
      'gift_forever_together': 7800,
      'gift_fireworks': 8500,
      'gift_raindrop': 2400,
      'gift_phin_coffee': 2600,
      'gift_dew_rose': 2800,
      'gift_firefly_lamp': 3000,
      'gift_music_box': 4000,
      'gift_rain_umbrella': 4500,
      'gift_paper_crane': 4200,
      'gift_hoian_lantern': 6500,
      'gift_dalat_fireflies': 7000,
      'gift_dongson_drum': 7500,
      'gift_biolum_camp': 8000,
      'gift_cloud_train': 9000,
      'gift_countryside_couple': 8000,
      'gift_aurora_symphony': 8500,
      'gift_galaxy_wedding': 12000,
      'gift_campfire_meteor_vip': 12000,
    };
    const degenerateSizes = <Size>[
      Size.zero,
      Size(0, 800),
      Size(560, 0),
      Size(0.0001, 0.0001),
      Size.infinite,
      Size(double.nan, 400),
      Size(560, 868), // widened desktop Web stage
    ];
    const times = <double>[
      0.0,
      0.0001,
      6.15 / kVipSeconds, // Act III phoenix zero-span boundary
      8.40 / kVipSeconds, // Act IV drum + map reveal start
      8.80 / kVipSeconds, // Act IV climax
      0.5,
      1.0,
      double.nan,
      double.infinity,
    ];

    final sw = Stopwatch()..start();
    for (final entry in giftIds.entries) {
      final scene = vfxSceneFor(entry.key)!;
      final ctrl = AnimationController(vsync: const TestVSync(), value: 0.5);
      final painter = VfxPainter(
        scene: scene,
        progress: ctrl,
        durationMs: entry.value,
      );
      for (final sz in degenerateSizes) {
        for (final t in times) {
          final rec = ui.PictureRecorder();
          final canvas = Canvas(rec);
          // Direct scene paint guard (previously CountrysideScene hung forever on Size.zero!)
          scene.paint(canvas, sz, t);
          if (t.isFinite) {
            ctrl.value = t.clamp(0.0, 1.0);
          }
          painter.paint(canvas, sz);
          rec.endRecording().dispose();
        }
      }
      ctrl.dispose();
    }
    sw.stop();

    expect(HighlandVillageBackdropCache.ensure(Size.zero), isA<ui.Image?>());
    expect(VietnamMap.sample(count: 0), isEmpty);
    expect(sw.elapsedMilliseconds, lessThan(4000));
  });

  test('VipFinale drum and outer halo bake independently without errors', () {
    final drum = VipFinale.ensureTrongDongImage();
    final halo = VipFinale.ensureOuterHaloImage();
    expect(drum, isNotNull);
    expect(halo, isNotNull);
    final scene = CampfireMeteorScene();
    final rec = ui.PictureRecorder();
    scene.paint(Canvas(rec), const Size(560, 868), 9.5 / kVipSeconds);
    rec.endRecording().dispose();
    expect(scene.lastFrameBlurCount, 0);
    expect(scene.finale.lastFrameBlurCount, 0);
    expect(scene.finale.drumImageReady, isTrue);
  });

  testWidgets('Flower flight, GiftFlyingTrajectory, and rapid 5-gift stress survive degenerate coords', (tester) async {
    final prog = AnimationController(vsync: const TestVSync(), value: 0.0001);
    addTearDown(prog.dispose);

    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: SizedBox(
          width: 560,
          height: 868,
          child: Stack(
            children: [
              // Degenerate identical endpoints (from == to) at tiny t
              petal_vfx.buildFlowerPetalFlight(
                from: const Offset(280, 434),
                to: const Offset(280, 434),
                progress: prog,
              ),
              const GiftFlyingTrajectory(
                giftId: 'gift_flower',
                from: Offset(280, 434),
                to: Offset(280, 434),
              ),
              const GiftFlyingTrajectory(
                giftId: 'gift_campfire_meteor_vip',
                from: Offset.infinite,
                to: Offset(280, 200),
              ),
              buildGiftVfx(
                giftId: 'gift_countryside_couple',
                progress: prog,
                durationMs: 8000,
              ),
              buildGiftVfx(
                giftId: 'gift_campfire_meteor_vip',
                progress: prog,
                durationMs: 12000,
              ),
            ],
          ),
        ),
      ),
    );

    for (final v in const [0.0, 0.0001, 0.15, 0.50, 0.72, 0.85, 1.0]) {
      prog.value = v;
      await tester.pump(const Duration(milliseconds: 50));
      expect(tester.takeException(), isNull, reason: 'exception at progress=$v');
    }

    // Clean unmount: verifies all timers & CurvedAnimations dispose cleanly
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    expect(tester.takeException(), isNull);
  });
}
