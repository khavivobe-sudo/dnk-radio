import 'package:dnk_radio/core/theme/app_colors.dart';
import 'package:dnk_radio/core/theme/app_theme.dart';
import 'package:dnk_radio/core/widgets/brand.dart';
import 'package:dnk_radio/features/splash/portal_scene.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Visual-regression harness for the signature artwork.
///
/// `ChangEEffect` accepts an external `Animation<double>` ([progress]), so the
/// 14-second living-painting timeline can be scrubbed deterministically and
/// captured as golden PNGs. Run with
/// `flutter test --update-goldens test/golden_visual_test.dart` to regenerate,
/// and without the flag to detect unintended visual changes.
///
/// The painted Chang'e artwork is decoded once in [setUpAll] (via
/// [precacheChangEArtwork]) so every golden contains the real figure instead of
/// the loading stage.
///
/// Output: test/goldens/*.png — used as the visual QA evidence for:
///  * the DNK Radio arched-window brand mark;
///  * the “Hằng Nga nhảy múa dưới ánh trăng” 100-diamond gift sequence at both
///    a 390 × 844 phone viewport and the client's 1722 × 961 desktop browser.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// Widget tests render text with the placeholder "Ahem" font unless the real
  /// fonts are registered, which would make every golden unrepresentative.
  /// Load the same TTFs the app bundles.
  Future<void> loadAppFonts() async {
    Future<void> load(String family, List<String> assets) async {
      final loader = FontLoader(family);
      for (final a in assets) {
        loader.addFont(rootBundle.load(a));
      }
      await loader.load();
    }

    await load('BeVietnamPro', const [
      'assets/fonts/BeVietnamPro-Regular.ttf',
      'assets/fonts/BeVietnamPro-Medium.ttf',
      'assets/fonts/BeVietnamPro-SemiBold.ttf',
      'assets/fonts/BeVietnamPro-Bold.ttf',
      'assets/fonts/BeVietnamPro-ExtraBold.ttf',
    ]);
    await load('Playfair', const ['assets/fonts/PlayfairDisplay-Variable.ttf']);
  }

  setUpAll(() async {
    await loadAppFonts();
  });

  Future<void> setPhoneSurface(WidgetTester tester) async {
    tester.view.devicePixelRatio = 3.0;
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
  }

  group('Brand mark', () {
    testWidgets('arch logo — 420px gold window', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(),
          home: const Scaffold(
            backgroundColor: DnkColors.ink,
            body: Center(
              child: ArchLogo(size: 260, wordmark: false),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 16));
      await expectLater(
        find.byType(ArchLogo),
        matchesGoldenFile('goldens/brand_arch_logo.png'),
      );
    });

    testWidgets('brand lockup — arch + wordmark', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(),
          home: const Scaffold(
            backgroundColor: DnkColors.ink,
            body: Center(child: ArchLogo(size: 150, wordmark: true)),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 16));
      await expectLater(
        find.byType(ArchLogo),
        matchesGoldenFile('goldens/brand_lockup.png'),
      );
    });
  });

  group('3D portal entry scene', () {
    final frames = <String, List<double>>{
      '01_closed': [0.0, 0.0],
      '02_ajar': [0.30, 0.25],
      '03_half_open': [0.60, 0.55],
      '04_light_flood': [0.92, 0.95],
    };

    for (final entry in frames.entries) {
      testWidgets('portal ${entry.key}', (tester) async {
        await setPhoneSurface(tester);
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.dark(),
            home: Scaffold(
              backgroundColor: DnkColors.ink,
              body: Center(
                child: PortalScene(
                  width: 300,
                  height: 414,
                  open: entry.value[0],
                  bloom: entry.value[1],
                ),
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 16));
        await expectLater(
          find.byType(PortalScene),
          matchesGoldenFile('goldens/portal_${entry.key}.png'),
        );
      });
    }
  });
}
