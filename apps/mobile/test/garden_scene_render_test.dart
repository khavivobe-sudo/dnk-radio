import 'dart:io';
import 'dart:ui' as ui;

import 'package:dnk_radio/features/profile/garden_scene.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> _capture(WidgetTester tester, GlobalKey key, String outPath) async {
  final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final img = await boundary.toImage(pixelRatio: 2.0);
  final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
  img.dispose();
  await File(outPath).parent.create(recursive: true);
  await File(outPath).writeAsBytes(bytes!.buffer.asUint8List());
}

void main() {
  testWidgets('GardenScene renders swing beauty cleanly in header & full-screen fixed mode', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final fullKey = GlobalKey();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: RepaintBoundary(
            key: fullKey,
            child: const GardenScene(
              followers: 12,
              posts: 5,
              diamonds: 300,
              streak: 3,
              fullScreen: true,
              fixedSeconds: 0.95,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.runAsync(() => _capture(tester, fullKey, r'C:\dnk\scratch\garden_fullscreen.png'));
    expect(tester.takeException(), isNull);

    final headKey = GlobalKey();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: RepaintBoundary(
              key: headKey,
              child: const SizedBox(
                width: 390,
                height: 400,
                child: GardenScene(
                  followers: 12,
                  posts: 5,
                  diamonds: 300,
                  streak: 3,
                  height: 400,
                  fixedSeconds: 0.95,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.runAsync(() => _capture(tester, headKey, r'C:\dnk\scratch\garden_closeup.png'));
    expect(tester.takeException(), isNull);
  });
}
