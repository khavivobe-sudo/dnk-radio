import 'dart:io';
import 'dart:ui' as ui;

import 'package:dnk_radio/features/profile/reading_girl_scene.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> _capture(
  WidgetTester tester,
  GlobalKey key,
  String outPath,
) async {
  final boundary =
      key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final img = await boundary.toImage(pixelRatio: 2.0);
  final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
  img.dispose();
  await File(outPath).parent.create(recursive: true);
  await File(outPath).writeAsBytes(bytes!.buffer.asUint8List());
}

void main() {
  testWidgets(
    'ReadingGirlScene renders calm banner, wind gust banner, square closeup & portrait cleanly',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      // Ensure the bundled Reading Girl artwork is decoded BEFORE capture #1 so
      // even the very first wide banner render shows the complete painting.
      await tester.runAsync(() => ReadingGirlArtworkCache.ensureLoaded());

      // 1. Calm breeze wide header banner (780x440 @2x)
      final bannerKey = GlobalKey();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: RepaintBoundary(
                key: bannerKey,
                child: const SizedBox(
                  width: 390,
                  height: 220,
                  child: ReadingGirlScene(height: 220, fixedSeconds: 2.0),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.runAsync(
        () => _capture(tester, bannerKey, r'C:\dnk\scratch\reading_banner.png'),
      );
      expect(tester.takeException(), isNull);

      // 2. Wind gust wide header banner (780x440 @2x)
      final windKey = GlobalKey();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: RepaintBoundary(
                key: windKey,
                child: const SizedBox(
                  width: 390,
                  height: 220,
                  child: ReadingGirlScene(height: 220, fixedSeconds: 6.5),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.runAsync(
        () => _capture(tester, windKey, r'C:\dnk\scratch\reading_wind.png'),
      );
      expect(tester.takeException(), isNull);

      // 3. Square close-up inspection (780x780 @2x)
      final squareKey = GlobalKey();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: RepaintBoundary(
                key: squareKey,
                child: const SizedBox(
                  width: 390,
                  height: 390,
                  child: ReadingGirlScene(height: 390, fixedSeconds: 4.0),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.runAsync(
        () => _capture(tester, squareKey, r'C:\dnk\scratch\reading_square.png'),
      );
      expect(tester.takeException(), isNull);

      // 4. Tall portrait / fullScreen + reduce-motion sanity check (780x1200 @2x)
      final portraitKey = GlobalKey();
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(
              size: Size(390, 600),
              disableAnimations: true,
            ),
            child: Scaffold(
              body: Center(
                child: RepaintBoundary(
                  key: portraitKey,
                  child: const SizedBox(
                    width: 390,
                    height: 600,
                    child: ReadingGirlScene(
                      fullScreen: true,
                      fixedSeconds: 6.5,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.runAsync(
        () => _capture(
          tester,
          portraitKey,
          r'C:\dnk\scratch\reading_portrait.png',
        ),
      );
      expect(tester.takeException(), isNull);
    },
  );
}
