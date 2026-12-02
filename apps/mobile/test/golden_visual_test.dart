import 'package:dnk_radio/core/models/models.dart';
import 'package:dnk_radio/core/theme/app_colors.dart';
import 'package:dnk_radio/core/theme/app_theme.dart';
import 'package:dnk_radio/core/widgets/brand.dart';
import 'package:dnk_radio/features/gift/chang_e_effect.dart';
import 'package:dnk_radio/features/gift/gift3d_player.dart';
import 'package:dnk_radio/features/gift/gift_banner.dart';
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
GiftEvent _sampleEvent() => GiftEvent(
      eventId: 'golden-1',
      roomId: 'room-1',
      gift: const GiftDef(
        code: 'hangnga',
        name: 'Hằng Nga nhảy múa dưới ánh trăng',
        diamonds: 100,
        emoji: '🌙',
        effect: 'chang_e_fullscreen',
        rarity: 'legendary',
      ),
      sender: const User(id: 's1', username: 'lan_ngoc', displayName: 'Lân Ngọc'),
      receiver: const User(id: 'r1', username: 'dj_moon', displayName: 'DJ Moon'),
      startsAtMs: 1793000000000,
      count: 1,
      durationMs: 12000,
    );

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
    // Decode the client's painted artwork once for the whole file (real async,
    // outside the fake-async test bodies) so the figure appears in every frame.
    await precacheChangEArtwork();
    // The MediaPipe-derived choreography asset was REMOVED for copyright reasons
    // (2026-11-03 — see 03-docs/ASSET_LICENSE_AUDIT.md). Its absence is expected:
    // the puppet then uses `_fallbackPose()`, a procedurally generated sway.
    // Guard the call so the suite documents the state instead of hard-failing on
    // a legally mandated deletion.
    try {
      await precacheChangEMotion();
    } catch (error) {
      debugPrint(
        'golden_visual_test: choreography asset absent (non-fatal, '
        'copyright removal): $error',
      );
    }
    // …and the first frame of the 3D-rendered moon-gate stage.
    await precacheGift3dStage();
  });

  Future<void> setPhoneSurface(WidgetTester tester) async {
    tester.view.devicePixelRatio = 3.0;
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
  }

  /// The client watches on a desktop browser: 1722 × 961 landscape. The
  /// previous effect only showed a light beam there, so this viewport has its
  /// own goldens.
  Future<void> setDesktopSurface(WidgetTester tester) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(1722, 961);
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

  group("Hằng Nga gift effect — timeline", () {
    final event = _sampleEvent();
    // Scene seconds → normalized progress over the 14 s beat sheet.
    final frames = <String, double>{
      '01_moonrise': 1.45 / 14.0,
      '02_sky_and_moon': 2.95 / 14.0,
      '03_figure_appears': 5.05 / 14.0,
      '04_full_dance': 7.45 / 14.0,
      '05_ribbons_and_petals': 11.10 / 14.0,
      '06_finale_title': 13.45 / 14.0,
    };

    for (final entry in frames.entries) {
      testWidgets('frame ${entry.key} @ t=${entry.value}', (tester) async {
        await setPhoneSurface(tester);
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.dark(),
            home: Scaffold(
              backgroundColor: Colors.black,
              body: ChangEEffect(
                event: event,
                progress: AlwaysStoppedAnimation<double>(entry.value),
                showTitle: true,
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 32));
        await expectLater(
          find.byType(ChangEEffect),
          matchesGoldenFile('goldens/chang_e_${entry.key}.png'),
        );
      });
    }

    // The client's desktop browser (1722 × 961). This exact frame caused the
    // rejection of the previous effect: only a light beam and no character.
    // It must always show the painted figure large and clearly lit.
    testWidgets('landscape 1722x961 mid-dance', (tester) async {
      await setDesktopSurface(tester);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(),
          home: Scaffold(
            backgroundColor: Colors.black,
            body: ChangEEffect(
              event: event,
              progress: const AlwaysStoppedAnimation<double>(7.45 / 14.0),
              showTitle: true,
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 32));
      await expectLater(
        find.byType(ChangEEffect),
        matchesGoldenFile('goldens/chang_e_landscape_04.png'),
      );
    });

    testWidgets('golden-moon variant mid-dance', (tester) async {
      await setPhoneSurface(tester);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(),
          home: Scaffold(
            backgroundColor: Colors.black,
            body: ChangEEffect(
              event: event,
              progress: const AlwaysStoppedAnimation<double>(7.7 / 14.0),
              goldenMoon: true,
              showTitle: true,
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 32));
      await expectLater(
        find.byType(ChangEEffect),
        matchesGoldenFile('goldens/chang_e_golden_moon.png'),
      );
    });
  });

  group('Gift banner', () {
    testWidgets('celebration banner', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(),
          home: Scaffold(
            backgroundColor: DnkColors.ink,
            body: Center(
              child: GiftBanner(
                senderName: 'Lân Ngọc',
                receiverName: 'DJ Moon',
                giftName: 'Hằng Nga nhảy múa dưới ánh trăng',
                giftCode: 'hangnga',
                count: 1,
                diamonds: 100,
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 16));
      await expectLater(
        find.byType(GiftBanner),
        matchesGoldenFile('goldens/gift_banner.png'),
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
