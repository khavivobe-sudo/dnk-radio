import 'package:dnk_radio/core/theme/app_colors.dart';
import 'package:dnk_radio/features/live/widgets/mic_level_bar.dart';
import 'package:dnk_radio/features/live/widgets/speaking_ring.dart';
import 'package:dnk_radio/features/live/widgets/connection_banner.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Renders the new live/mic widgets to PNG so a human can judge them.
///
/// Widget tests prove "does not throw"; they cannot prove "looks right". A level bar
/// at 0.9 that is visually identical to 0.5 passes every assertion but is useless.
/// This harness paints each widget at several levels and writes an image per case,
/// which is the only way to catch that class of defect offline.
///
/// Run: flutter test --run-skipped test/live_visual_test.dart
void main() {
  const outDir = 'test/goldens/live';

  Future<void> shoot(
    WidgetTester tester,
    String name,
    Widget child, {
    Size size = const Size(320, 120),
    Brightness brightness = Brightness.dark,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(brightness: brightness),
        home: Scaffold(
          backgroundColor: brightness == Brightness.dark ? DnkColors.ink : Colors.white,
          body: Center(child: child),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 400));

    await expectLater(
      find.byType(Scaffold),
      matchesGoldenFile('$outDir/$name.png'),
    );
  }

  testWidgets('opt-in: render mic level bars at every level', (tester) async {
    for (final level in <double>[0.0, 0.15, 0.35, 0.55, 0.72, 0.88, 1.0]) {
      await shoot(
        tester,
        'level_bar_${(level * 100).round().toString().padLeft(3, '0')}',
        Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(
              'level ${level.toStringAsFixed(2)}',
              style: const TextStyle(color: DnkColors.textSecondary, fontSize: 11),
            ),
            const SizedBox(height: 8),
            MicLevelBar(level: level, width: 120, height: 8, bars: 5),
          ],
        ),
      );
    }
  }, skip: true);

  testWidgets('opt-in: render speaking rings at several levels', (tester) async {
    for (final level in <double>[0.0, 0.3, 0.65, 1.0]) {
      await shoot(
        tester,
        'ring_${(level * 100).round().toString().padLeft(3, '0')}',
        SpeakingRing(
          dimension: 110,
          speaking: level > 0,
          connected: true,
          level: level,
          child: Container(
            width: 92,
            height: 92,
            decoration: const BoxDecoration(
              shape: BoxShape.circle,
              gradient: DnkColors.goldGradient,
            ),
            child: const Center(
              child: Text('DJ', style: TextStyle(color: DnkColors.ink, fontWeight: FontWeight.bold)),
            ),
          ),
        ),
        size: const Size(180, 180),
      );
    }
  }, skip: true);

  testWidgets('opt-in: render connection banners', (tester) async {
    await shoot(
      tester,
      'banner_connected',
      ConnectionBanner(connected: true),
      size: const Size(360, 70),
    );
    await shoot(
      tester,
      'banner_reconnecting',
      ConnectionBanner(connected: false, retryCount: 1),
      size: const Size(360, 70),
    );
    await shoot(
      tester,
      'banner_retry_available',
      ConnectionBanner(connected: false, retryCount: 3, onRetry: () {}),
      size: const Size(360, 70),
    );
    await shoot(
      tester,
      'banner_failed',
      ConnectionBanner(connected: false, retryCount: 4, onRetry: () {}),
      size: const Size(360, 70),
    );
  }, skip: true);

  testWidgets('opt-in: render level bar light theme', (tester) async {
    await shoot(
      tester,
      'level_bar_light_070',
      MicLevelBar(level: 0.7, width: 120, height: 8, bars: 5),
      size: const Size(200, 60),
      brightness: Brightness.light,
    );
  }, skip: true);
}
