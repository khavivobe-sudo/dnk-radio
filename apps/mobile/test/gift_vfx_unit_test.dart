import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:dnk_radio/features/gift/auto_alpha_icon.dart';
import 'package:dnk_radio/features/gift/vfx/flower_petal_flight.dart';
import 'package:dnk_radio/features/gift/vfx/gift_vfx.dart';
import 'package:dnk_radio/features/gift/vfx/plates.dart';
import 'package:dnk_radio/features/gift/vfx/vfx_common.dart';

const _dur = {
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

Future<ui.Image> _render(String id, double t, {int w = 270, int h = 480}) async {
  final p = AnimationController(vsync: const TestVSync(), value: t);
  final scene = vfxSceneFor(id)!;
  final rec = ui.PictureRecorder();
  final canvas = Canvas(rec);
  VfxPainter(
    scene: scene,
    progress: p,
    durationMs: _dur[id]!,
    sceneContext: const VfxSceneContext(
      senderName: 'Nguyễn Thị Thùy Duyên',
      receiverName: 'DJ Thiên Kim',
      senderInitials: 'TD',
      receiverInitials: 'TK',
      roomName: 'Tâm Sự Đêm Khuya',
      senderOffset: Offset(54, 210),
      receiverOffset: Offset(216, 160),
    ),
  ).paint(canvas, Size(w.toDouble(), h.toDouble()));
  return rec.endRecording().toImage(w, h);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('giftHasVfx map', () {
    for (final id in _dur.keys) {
      expect(giftHasVfx(id), isTrue);
    }
    expect(giftHasVfx('gift_flower'), isFalse);
    expect(giftHasVfx('nope'), isFalse);
  });

  test('envelope boundaries', () {
    expect(vfxEnvelope(0, 5000), 0);
    expect(vfxEnvelope(1, 5000), 0);
    expect(vfxEnvelope(0.5, 5000), 1);
  });

  test('vignette alpha 0 at corners, 1 at centre', () {
    const s = Size(400, 800);
    expect(vfxVignetteAlpha(Offset.zero, s), 0);
    expect(vfxVignetteAlpha(const Offset(400, 800), s), 0);
    expect(vfxVignetteAlpha(const Offset(200, 0), s), 0);
    expect(vfxVignetteAlpha(const Offset(200, 400), s), 1);
  });

  testWidgets('t=0 and t=1 fully transparent; edges transparent mid-way',
      (tester) async {
    await tester.runAsync(() async {
      for (final id in _dur.keys) {
        for (final t in [0.0, 1.0, 0.5]) {
          final img = await _render(id, t);
          final bd = (await img.toByteData())!;
          final w = img.width, h = img.height;
          var maxA = 0;
          var edgeA = 0;
          for (var y = 0; y < h; y++) {
            for (var x = 0; x < w; x++) {
              final a = bd.getUint8((y * w + x) * 4 + 3);
              if (a > maxA) maxA = a;
              if (x == 0 || y == 0 || x == w - 1 || y == h - 1) {
                if (a > edgeA) edgeA = a;
              }
            }
          }
          if (t == 0 || t == 1) expect(maxA, 0, reason: '$id t=$t');
          expect(edgeA, 0, reason: '$id edge t=$t');
          if (t == 0.5) expect(maxA, greaterThan(20), reason: '$id has content');
        }
      }
    });
  });

  testWidgets('plate mode: edges transparent, t=0/1 transparent', (tester) async {
    await tester.runAsync(() async {
      for (final n in ['couple_plate', 'campfire_plate', 'meteor_plate']) {
        final f = File('assets/gifts/plates/$n.png');
        if (f.existsSync()) await PlateCache.putBytes(n, f.readAsBytesSync());
      }
      for (final id in ['gift_countryside_couple', 'gift_campfire_meteor_vip']) {
        for (final t in [0.0, 0.7, 1.0]) {
          final img = await _render(id, t);
          final bd = (await img.toByteData())!;
          var maxA = 0, edgeA = 0;
          for (var y = 0; y < img.height; y++) {
            for (var x = 0; x < img.width; x++) {
              final a = bd.getUint8((y * img.width + x) * 4 + 3);
              if (a > maxA) maxA = a;
              if (x == 0 || y == 0 || x == img.width - 1 || y == img.height - 1) {
                if (a > edgeA) edgeA = a;
              }
            }
          }
          if (t != 0.7) expect(maxA, 0);
          expect(edgeA, 0, reason: '$id $t');
        }
      }
    });
  });
  testWidgets('plate black area is transparent (couple top-centre)', (tester) async {
    await tester.runAsync(() async {
      await PlateCache.putBytes('couple_plate',
          File('assets/gifts/plates/couple_plate.png').readAsBytesSync());
      final img = await _render('gift_countryside_couple', 0.5);
      final bd = (await img.toByteData())!;
      var maxA = 0;
      for (var y = (img.height * 0.04).round(); y < img.height * 0.12; y++) {
        for (var x = (img.width * 0.4).round(); x < img.width * 0.6; x++) {
          final a = bd.getUint8((y * img.width + x) * 4 + 3);
          if (a > maxA) maxA = a;
        }
      }
      expect(maxA, lessThan(40));
    });
  });
  test('no exception across t and frame cost smoke (all 19 VFX scenes + LRU plate cap)', () {
    VfxPlateLruCache.clear();
    for (final id in _dur.keys) {
      final p = AnimationController(vsync: const TestVSync(), value: 0);
      final painter = VfxPainter(
          scene: vfxSceneFor(id)!,
          progress: p,
          durationMs: _dur[id]!,
          sceneContext: const VfxSceneContext(
            senderName: 'Nguyễn Thị Thùy Duyên',
            receiverName: 'Minh Anh',
            senderOffset: Offset(80, 320),
            receiverOffset: Offset(310, 220),
          ));
      final sw = Stopwatch()..start();
      for (var i = 0; i <= 60; i++) {
        p.value = i / 60;
        final rec = ui.PictureRecorder();
        painter.paint(Canvas(rec), const Size(390, 844));
        rec.endRecording().dispose();
      }
      sw.stop();
      expect(sw.elapsedMilliseconds, lessThan(4000), reason: id);
    }
  });

  testWidgets('widgets build', (tester) async {
    final p = AnimationController(vsync: const TestVSync(), value: 0.5);
    await tester.pumpWidget(Directionality(
      textDirection: TextDirection.ltr,
      child: Stack(children: [
        buildGiftVfx(giftId: 'gift_fireworks', progress: p, durationMs: 8500),
        buildGiftVfx(giftId: 'gift_flower', progress: p, durationMs: 3000),
        buildFlowerPetalFlight(
            from: const Offset(10, 10), to: const Offset(200, 200), progress: p),
        SeatAuraRipple(progress: p),
        const AutoAlphaIcon(giftId: 'missing_id'),
      ]),
    ));
    await tester.pump(const Duration(milliseconds: 50));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  test('alpha extraction on synthetic black bg', () {
    final px = Uint8List.fromList([
      0, 0, 0, 255, // black -> transparent
      255, 128, 0, 255, // bright -> opaque, same rgb
      30, 0, 0, 255, // dim (max .1176) partially transparent, rgb boosted
    ]);
    final out = removeBlackBackground(px);
    expect(out[3], 0);
    expect(out[4], 255);
    expect(out[5], 128); // fully opaque keeps rgb
    expect(out[7], 255);
    expect(out[11], inInclusiveRange(1, 254));
    expect(out[8], lessThanOrEqualTo(out[11])); // premultiplied
  });

  test('AuroraSymphonyScene reacts to live audioLevel', () async {
    final scene = vfxSceneFor('gift_aurora_symphony')!;
    final p = AnimationController(vsync: const TestVSync(), value: 0.5);
    final level = ValueNotifier<double>(0.0);
    Future<ByteData> renderLevel(double v) async {
      level.value = v;
      final rec = ui.PictureRecorder();
      VfxPainter(
        scene: scene,
        progress: p,
        durationMs: 8500,
        sceneContext: const VfxSceneContext(
          senderName: 'Lan',
          receiverName: 'Minh',
          senderOffset: Offset(50, 200),
          receiverOffset: Offset(220, 200),
        ),
        audioLevelListenable: level,
      ).paint(Canvas(rec), const Size(270, 480));
      final img = await rec.endRecording().toImage(270, 480);
      return (await img.toByteData())!;
    }

    final quiet = await renderLevel(0.0);
    final loud = await renderLevel(0.95);
    var diffs = 0;
    for (var i = 0; i < quiet.lengthInBytes; i += 4) {
      if (quiet.getUint32(i) != loud.getUint32(i)) diffs++;
    }
    expect(diffs, greaterThan(500));
    level.dispose();
  });
}




