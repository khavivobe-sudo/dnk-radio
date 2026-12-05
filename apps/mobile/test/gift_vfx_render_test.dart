import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:dnk_radio/features/gift/vfx/flower_petal_flight.dart';
import 'package:dnk_radio/features/gift/vfx/gift_vfx.dart';
import 'package:dnk_radio/features/gift/vfx/plates.dart';

const _ids = [
  'gift_bicycle',
  'gift_fireworks',
  'gift_countryside_couple',
  'gift_campfire_meteor_vip',
];
const _dur = {
  'gift_bicycle': 5000,
  'gift_fireworks': 7000,
  'gift_countryside_couple': 8000,
  'gift_campfire_meteor_vip': 12000,
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('render review PNGs', (tester) async {
    final dir = Directory(r'D:\dnk-review\vfx')..createSync(recursive: true);
    tester.view.physicalSize = const Size(540, 960);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.runAsync(() async {
      for (final n in ['couple_plate', 'campfire_plate', 'meteor_plate']) {
        await PlateCache.putBytes(n, File('assets/gifts/plates/$n.png').readAsBytesSync());
      }
    });
    final key = GlobalKey();
    final prog = AnimationController(vsync: const TestVSync(), value: 0.5);
    for (final id in _ids) {
      await tester.pumpWidget(Directionality(
        textDirection: TextDirection.ltr,
        child: RepaintBoundary(
          key: key,
          child: Container(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0xFF1B1030), Color(0xFF2A1740), Color(0xFF120A22)],
              ),
            ),
            child: buildGiftVfx(
                giftId: id, progress: prog, durationMs: _dur[id]!),
          ),
        ),
      ));
      for (final t in [0.1, 0.3, 0.5, 0.7, 0.9]) {
        prog.value = t;
        await tester.pump();
        await tester.runAsync(() async {
          final b = key.currentContext!.findRenderObject()!
              as RenderRepaintBoundary;
          final img = await b.toImage();
          final bd = await img.toByteData(format: ui.ImageByteFormat.png);
          File('${dir.path}\\${id}_${(t * 10).round()}.png')
              .writeAsBytesSync(bd!.buffer.asUint8List());
        });
      }
    }
    // bright background proof of transparency for plate scenes
    for (final id in ['gift_countryside_couple', 'gift_campfire_meteor_vip']) {
      await tester.pumpWidget(Directionality(
        textDirection: TextDirection.ltr,
        child: RepaintBoundary(
          key: key,
          child: Container(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0xFF5FA8A8), Color(0xFF8A9A9A), Color(0xFF6A8090)],
              ),
            ),
            child: buildGiftVfx(giftId: id, progress: prog, durationMs: _dur[id]!),
          ),
        ),
      ));
      for (final t in [0.5, 0.8]) {
        prog.value = t;
        await tester.pump();
        await tester.runAsync(() async {
          final b = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
          final img = await b.toImage();
          final bd = await img.toByteData(format: ui.ImageByteFormat.png);
          File('${dir.path}\\${id}_bright_${(t * 10).round()}.png')
              .writeAsBytesSync(bd!.buffer.asUint8List());
        });
      }
    }
    // flower flight
    final p2 = AnimationController(vsync: const TestVSync(), value: 0.5);
    await tester.pumpWidget(Directionality(
      textDirection: TextDirection.ltr,
      child: RepaintBoundary(
        key: key,
        child: Container(
          color: const Color(0xFF1B1030),
          child: buildFlowerPetalFlight(
              from: const Offset(80, 800),
              to: const Offset(420, 300),
              progress: p2),
        ),
      ),
    ));
    for (final t in [0.3, 0.6, 0.85]) {
      p2.value = t;
      await tester.pump();
      await tester.runAsync(() async {
        final b =
            key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final img = await b.toImage();
        final bd = await img.toByteData(format: ui.ImageByteFormat.png);
        File('${dir.path}\\gift_flower_${(t * 100).round()}.png')
            .writeAsBytesSync(bd!.buffer.asUint8List());
      });
    }
  });
}





