import 'dart:io';
import 'dart:ui' as ui;

import 'package:dnk_radio/features/gift/vfx/flower_petal_flight.dart';
import 'package:dnk_radio/features/gift/vfx/gift_vfx.dart';
import 'package:dnk_radio/features/gift/vfx/plates.dart';
import 'package:dnk_radio/features/gift/vfx/scenes_campfire.dart';
import 'package:dnk_radio/features/gift/vfx/vfx_common.dart';
import 'package:dnk_radio/features/gift/vfx/vietnam_map.dart';
import 'package:dnk_radio/features/gift/vfx/vip_finale.dart';
import 'package:dnk_radio/features/gift/vfx/vip_timeline.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const String _kExportEnvVar = 'DNK_EXPORT_SHOWCASE_DIR';

Future<void> _loadFonts() async {
  final loader = FontLoader('BeVietnamPro');
  for (final path in const [
    'assets/fonts/BeVietnamPro-Regular.ttf',
    'assets/fonts/BeVietnamPro-SemiBold.ttf',
    'assets/fonts/BeVietnamPro-Bold.ttf',
    'assets/fonts/BeVietnamPro-ExtraBold.ttf',
  ]) {
    final file = File(path);
    if (file.existsSync()) {
      final bytes = file.readAsBytesSync();
      loader.addFont(Future<ByteData>.value(ByteData.sublistView(bytes)));
    }
  }
  await loader.load();
}

Future<void> _capturePng(
  GlobalKey key,
  String filename, {
  double pixelRatio = 1.5,
}) async {
  final boundary =
      key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final img = await boundary.toImage(pixelRatio: pixelRatio);
  final bd = await img.toByteData(format: ui.ImageByteFormat.png);
  img.dispose();
  expect(bd, isNotNull);
  final bytes = bd!.buffer.asUint8List();
  expect(bytes.length, greaterThan(1024));

  final exportDir = Platform.environment[_kExportEnvVar]?.trim();
  if (exportDir != null && exportDir.isNotEmpty) {
    final dir = Directory(exportDir);
    await dir.create(recursive: true);
    await File('${dir.path}${Platform.pathSeparator}$filename')
        .writeAsBytes(bytes);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await _loadFonts();
  });

  test('VipFinale layout locks Trống Đồng Bronze Drum & S-Map dead-center across all phone sizes', () {
    for (final size in const [
      Size(360, 800),
      Size(390, 844),
      Size(430, 932),
      Size(540, 960),
    ]) {
      final layout = VipFinale.computeLayout(size);
      // 1. Exact screen horizontal centerline symmetry
      expect(layout.center.dx, closeTo(size.width * 0.5, 0.01));
      // 2. S-Map visual center locked identically onto Bronze Drum center
      expect((layout.mapVisualCenter - layout.center).distance, lessThan(0.01));
      // 3. Mainland S-Map (Lũng Cú .. Mũi Cà Mau) nests cleanly inside Bronze Drum
      final topY = layout.oy + 0.011 * layout.mapH;
      final botY = layout.oy + 0.990 * layout.mapH;
      expect(topY, greaterThan(layout.center.dy - layout.drumRadius));
      expect(botY, lessThan(layout.center.dy + layout.drumRadius));
      // 4. Hoàng Sa & Trường Sa framed harmoniously inside Bronze Drum + Halo
      final hs = Offset(
        layout.ox + VietnamMap.hoangSaCenter.dx * layout.mapW,
        layout.oy + VietnamMap.hoangSaCenter.dy * layout.mapH,
      );
      final ts = Offset(
        layout.ox + VietnamMap.truongSaCenter.dx * layout.mapW,
        layout.oy + VietnamMap.truongSaCenter.dy * layout.mapH,
      );
      expect((hs - layout.center).distance, lessThan(layout.drumRadius * 0.95));
      expect((ts - layout.center).distance, lessThan(layout.drumRadius * 1.02));
    }
  });

  testWidgets('Round 2 Visual Proof: 12s VIP Festival (4.5s) + Unified Drum/S-Map Finale (9.5s & 11.2s)', (tester) async {
    tester.view.physicalSize = const Size(540, 960);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final scene = CampfireMeteorScene();
    final key = GlobalKey();
    final prog = AnimationController(vsync: const TestVSync());
    addTearDown(prog.dispose);

    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: RepaintBoundary(
          key: key,
          child: Container(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0xFF0A071A), Color(0xFF150E2D), Color(0xFF090516)],
              ),
            ),
            child: CustomPaint(
              size: Size.infinite,
              painter: VfxPainter(
                scene: scene,
                progress: prog,
                durationMs: kVipDurationMs,
              ),
            ),
          ),
        ),
      ),
    );

    // 1. Act II Highland Festival Peak (4.5s)
    prog.value = 4.5 / kVipSeconds;
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(scene.lastFrameBlurCount, 0);
    await tester.runAsync(() => _capturePng(key, 'r2_vip_festival_4_5s.png'));

    // 2. Act IV Unified Bronze Drum + Vietnam S-Map Finale (9.5s)
    prog.value = 9.5 / kVipSeconds;
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(scene.finale.lastFrameBlurCount, 0);
    expect(scene.finale.drumImageReady, isTrue);
    await tester.runAsync(() => _capturePng(key, 'r2_vip_finale_9_5s.png'));

    // 3. Act IV Late Final Seconds (11.2s) — Drum & S-Map remain 100% united & centered!
    prog.value = 11.2 / kVipSeconds;
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(scene.finale.lastFrameBlurCount, 0);
    await tester.runAsync(() => _capturePng(key, 'r2_vip_finale_11_2s.png'));
  });

  testWidgets('Round 2 Visual Proof: Upgraded Saigon Fireworks (100), Countryside Couple (200), Flower & Bicycle (1-10)', (tester) async {
    tester.view.physicalSize = const Size(540, 960);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.runAsync(() async {
      final f = File('assets/gifts/plates/couple_plate.png');
      if (f.existsSync()) {
        await PlateCache.putBytes(PlateCache.couple, f.readAsBytesSync());
      }
    });

    final key = GlobalKey();
    final prog = AnimationController(vsync: const TestVSync(), value: 0.5);
    addTearDown(prog.dispose);

    // 1. Saigon Riverfront Fireworks (100 💎) — Grand Triple-Salvo Finale (t = 0.77)
    prog.value = 0.77;
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: RepaintBoundary(
          key: key,
          child: Container(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0xFF0A081A), Color(0xFF160E2E), Color(0xFF090616)],
              ),
            ),
            child: buildGiftVfx(
              giftId: 'gift_fireworks',
              progress: prog,
              durationMs: 7000,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(tester.takeException(), isNull);
    await tester.runAsync(() => _capturePng(key, 'r2_gift_fireworks_saigon.png'));

    // 2. Countryside Couple (200 💎) — Moon, Heart Constellation, Bamboo, Lotus Pond & Hoa Đăng (t = 0.55)
    prog.value = 0.55;
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: RepaintBoundary(
          key: key,
          child: Container(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0xFF100A24), Color(0xFF1E1133), Color(0xFF0D081B)],
              ),
            ),
            child: buildGiftVfx(
              giftId: 'gift_countryside_couple',
              progress: prog,
              durationMs: 8000,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(tester.takeException(), isNull);
    await tester.runAsync(() => _capturePng(key, 'r2_gift_countryside_couple.png'));

    // 3. Flower (1 💎) + Bicycle (10 💎) dual showcase panel
    final pFlowerMid = AnimationController(vsync: const TestVSync(), value: 0.44);
    final pFlowerBloom = AnimationController(vsync: const TestVSync(), value: 0.78);
    final pBike = AnimationController(vsync: const TestVSync(), value: 0.50);
    addTearDown(pFlowerMid.dispose);
    addTearDown(pFlowerBloom.dispose);
    addTearDown(pBike.dispose);

    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: RepaintBoundary(
          key: key,
          child: Container(
            width: 540,
            height: 960,
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0xFF110B26), Color(0xFF1C1236), Color(0xFF0C071B)],
              ),
            ),
            child: Column(
              children: [
                // Top half: Flower (1 💎) — mid-flight lotus/rose trail + grand arrival bouquet bloom
                SizedBox(
                  width: 540,
                  height: 360,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      buildFlowerPetalFlight(
                        from: const Offset(70, 300),
                        to: const Offset(270, 140),
                        progress: pFlowerMid,
                      ),
                      buildFlowerPetalFlight(
                        from: const Offset(260, 310),
                        to: const Offset(415, 165),
                        progress: pFlowerBloom,
                      ),
                    ],
                  ),
                ),
                // Bottom 600px: Vietnamese Twilight Bicycle (10 💎)
                Expanded(
                  child: buildGiftVfx(
                    giftId: 'gift_bicycle',
                    progress: pBike,
                    durationMs: 5000,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(tester.takeException(), isNull);
    await tester.runAsync(() => _capturePng(key, 'r2_gift_flower_and_bicycle.png'));
  });
}
