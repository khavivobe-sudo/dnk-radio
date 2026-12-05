import 'dart:io';
import 'dart:ui' as ui;

import 'package:dnk_radio/features/gift/gift_density_governor.dart';
import 'package:dnk_radio/features/gift/vfx/plates.dart';
import 'package:dnk_radio/features/gift/vfx/scenes_campfire.dart';
import 'package:dnk_radio/features/gift/vfx/vfx_common.dart';
import 'package:dnk_radio/features/gift/vfx/vip_finale.dart';
import 'package:dnk_radio/features/gift/vfx/vip_timeline.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> _loadTestFonts() async {
  final loader = FontLoader('BeVietnamPro');
  for (final path in const [
    'assets/fonts/BeVietnamPro-Regular.ttf',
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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('lantern count is scaled by the density governor (320 high / 130 low)', () {
    expect(VipFinale.lanternCountFor(GiftDensityGovernor()), 320);
    final low = GiftDensityGovernor();
    for (var i = 0; i < 40; i++) {
      low.report(40);
    }
    expect(VipFinale.lanternCountFor(low), 130);
  });

  test('timeline: 12s 4-Act milestones, accelerating 0.6..8.2s beats, 1.15 Hz finale pulse', () {
    expect(kVipDurationMs, 12000);
    expect(kVipSeconds, 12.0);
    expect(kVipLaunchSec, 6.2);
    expect(kVipRevealSec, 8.8);

    final b = kVipBeatSeconds;
    expect(b.first, closeTo(0.6, 1e-6));
    expect(b.last, lessThanOrEqualTo(8.2 + 1e-6));
    expect(b.last, greaterThan(7.8));
    expect(b.length, greaterThanOrEqualTo(12));

    // Strictly accelerating intervals from ~0.88s down toward ~0.30s
    final firstGap = b[1] - b[0];
    final lastGap = b.last - b[b.length - 2];
    expect(firstGap, closeTo(0.88, 0.01));
    expect(lastGap, greaterThanOrEqualTo(0.30));
    expect(lastGap, lessThan(0.36));
    for (var i = 2; i < b.length; i++) {
      expect(b[i] - b[i - 1], lessThan(b[i - 1] - b[i - 2]));
    }

    // Settled warm lub-dub heartbeat at 1.15 Hz during 8.8–11.8 s
    expect(vipHeartbeat(3.0), 0);
    expect(vipHeartbeat(kVipRevealSec), closeTo(1.0, 1e-6));
    expect(vipHeartbeat(kVipRevealSec + 1.0 / 1.15), closeTo(1.0, 1e-4));
    expect(vipHeartbeat(12.0), 0);
  });

  testWidgets('12s 4-Act VIP pumps cleanly, bounded atlas entries, exports 3 showcase PNGs', (tester) async {
    tester.view.physicalSize = const Size(810, 1440);
    tester.view.devicePixelRatio = 1.5;
    addTearDown(tester.view.reset);

    await tester.runAsync(() async {
      await _loadTestFonts();
      for (final n in ['couple_plate', 'campfire_plate', 'meteor_plate']) {
        final f = File('assets/gifts/plates/$n.png');
        if (f.existsSync()) {
          await PlateCache.putBytes(n, f.readAsBytesSync());
        }
      }
    });

    final dir = Directory(r'C:\dnk\scratch')..createSync(recursive: true);

    for (final tier in ['high', 'low']) {
      final gov = GiftDensityGovernor();
      if (tier == 'low') {
        for (var i = 0; i < 40; i++) {
          gov.report(40);
        }
      }
      final scene = CampfireMeteorScene(governor: gov);
      final key = GlobalKey();
      final prog = AnimationController(vsync: const TestVSync());
      await tester.pumpWidget(Directionality(
        textDirection: TextDirection.ltr,
        child: RepaintBoundary(
          key: key,
          child: Container(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0xFF0A071A), Color(0xFF130B28), Color(0xFF090516)],
              ),
            ),
            child: CustomPaint(
              size: Size.infinite,
              painter: VfxPainter(scene: scene, progress: prog, durationMs: kVipDurationMs),
            ),
          ),
        ),
      ));

      final maxN = tier == 'high' ? 320 : 130;
      expect(scene.finale.lanternCount, maxN);

      for (var s = 0.0; s <= kVipSeconds; s += 0.25) {
        prog.value = s / kVipSeconds;
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(scene.finale.lastDrawnEntries, lessThanOrEqualTo(320 + 26 + 18 + 56));
      }

      // At Act IV reveal every lantern + auras + sparkles are drawn in one atlas call
      prog.value = 9.8 / kVipSeconds;
      await tester.pump();
      expect(scene.finale.lastDrawnEntries, greaterThanOrEqualTo(maxN));

      if (tier == 'high') {
        const exports = [
          (4.8, 'vip12_act2_4_8s.png'),
          (7.4, 'vip12_act3_7_4s.png'),
          (9.8, 'vip12_act4_9_8s.png'),
        ];
        for (final exp in exports) {
          prog.value = exp.$1 / kVipSeconds;
          await tester.pump();
          await tester.runAsync(() async {
            final b = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
            final img = await b.toImage(pixelRatio: 1.5);
            final bd = await img.toByteData(format: ui.ImageByteFormat.png);
            File('${dir.path}\\${exp.$2}').writeAsBytesSync(bd!.buffer.asUint8List());
          });
        }
      }
    }
  });
}
