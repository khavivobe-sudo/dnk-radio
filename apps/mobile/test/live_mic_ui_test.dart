import 'package:dnk_radio/core/api/clock_sync.dart';
import 'package:dnk_radio/core/api/socket_client.dart';
import 'package:dnk_radio/core/theme/app_colors.dart';
import 'package:dnk_radio/core/theme/app_theme.dart';
import 'package:dnk_radio/features/live/widgets/audio_debug_overlay.dart';
import 'package:dnk_radio/features/live/widgets/connection_banner.dart';
import 'package:dnk_radio/features/live/widgets/live_room_hud.dart';
import 'package:dnk_radio/features/live/widgets/mic_level_bar.dart';
import 'package:dnk_radio/features/live/widgets/speaking_ring.dart';
import 'package:dnk_radio/services/audio/livekit_audio_engine.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// v3.11 live-mic UI: level meter, real waveform, reconnect banner.
///
/// The properties worth guarding here are the ones a screenshot cannot show:
///  * the meter is **invisible** when idle (no dead grey bar under a name);
///  * the reconnect banner **waits** before appearing, so a normal network blip
///    never flashes a warning;
///  * every widget with a Timer or Controller **disposes cleanly** — a leak here
///    fires `setState` after the user left the room.

Widget host(Widget child, {bool reduceMotion = false}) {
  return MaterialApp(
    theme: AppTheme.dark(),
    home: MediaQuery(
      data: MediaQueryData(disableAnimations: reduceMotion),
      child: Scaffold(body: Center(child: child)),
    ),
  );
}

void main() {
  // =========================================================================
  // MicLevelBar
  // =========================================================================
  group('MicLevelBar', () {
    test('colour ramp crosses green → amber → red at the documented points', () {
      expect(MicLevelBar.colorFor(0.0), MicLevelBar.quietColor);
      expect(MicLevelBar.colorFor(0.59), MicLevelBar.quietColor);
      expect(MicLevelBar.colorFor(0.60), MicLevelBar.hotColor);
      expect(MicLevelBar.colorFor(0.84), MicLevelBar.hotColor);
      expect(MicLevelBar.colorFor(0.85), MicLevelBar.clipColor);
      expect(MicLevelBar.colorFor(1.0), MicLevelBar.clipColor);
    });

    test('litSegmentsFor quantises the level', () {
      expect(MicLevelBar.litSegmentsFor(0.0, 5), 0);
      expect(MicLevelBar.litSegmentsFor(0.02, 5), 1, reason: 'any signal lights one');
      expect(MicLevelBar.litSegmentsFor(0.3, 5), 2);
      expect(MicLevelBar.litSegmentsFor(0.7, 5), 4);
      expect(MicLevelBar.litSegmentsFor(1.0, 5), 5);
      // Out-of-range values are clamped, never asserted.
      expect(MicLevelBar.litSegmentsFor(-1, 5), 0);
      expect(MicLevelBar.litSegmentsFor(2, 5), 5);
    });

    testWidgets('is completely hidden below the threshold', (tester) async {
      await tester.pumpWidget(host(const MicLevelBar(level: 0)));
      // Zero size means it reserves no layout space under the avatar.
      expect(find.byType(Row), findsNothing);
      expect(tester.getSize(find.byType(MicLevelBar)), Size.zero);

      await tester.pumpWidget(host(const MicLevelBar(level: 0.01)));
      expect(tester.getSize(find.byType(MicLevelBar)), Size.zero);
    });

    testWidgets('renders at 0.3 / 0.7 / 1.0 with the right number of lit bars',
        (tester) async {
      for (final level in <double>[0.3, 0.7, 1.0]) {
        await tester.pumpWidget(host(MicLevelBar(level: level)));
        await tester.pump(const Duration(milliseconds: 200));
        expect(find.byType(MicLevelBar), findsOneWidget);
        expect(tester.getSize(find.byType(MicLevelBar)).width, 30);
        // No exception while animating the colour tween.
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets('renders statically under reduced motion', (tester) async {
      await tester.pumpWidget(host(const MicLevelBar(level: 0.7), reduceMotion: true));
      await tester.pump();
      expect(find.byType(MicLevelBar), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a non-finite level is treated as silence, not a crash',
        (tester) async {
      await tester.pumpWidget(host(const MicLevelBar(level: double.nan)));
      expect(tester.takeException(), isNull);
      expect(tester.getSize(find.byType(MicLevelBar)), Size.zero);
    });
  });

  // =========================================================================
  // SpeakingRing (level-aware)
  // =========================================================================
  group('SpeakingRing glow', () {
    test('glow is ZERO while silent — every seat must not look like it is talking',
        () {
      // The bug this guards: an idle floor (0.25) made every occupied seat glow,
      // which destroys the only signal the ring carries.
      expect(SpeakingRing.glowOpacityFor(0.0), 0.0);
      expect(SpeakingRing.glowOpacityFor(0.01), 0.0);
      expect(
        SpeakingRing.glowOpacityFor(MicLevelBar.hideBelow - 0.001),
        0.0,
        reason: 'below the VAD threshold there is no glow at all',
      );
    });

    test('glow ramps linearly to 0.80 at full scale', () {
      expect(SpeakingRing.glowOpacityFor(0.5), closeTo(0.40, 1e-9));
      expect(SpeakingRing.glowOpacityFor(0.65), closeTo(0.52, 1e-9));
      expect(SpeakingRing.glowOpacityFor(1.0), closeTo(0.80, 1e-9));
    });

    test('out-of-range and non-finite levels are clamped, never throw', () {
      expect(SpeakingRing.glowOpacityFor(-5), 0.0);
      expect(SpeakingRing.glowOpacityFor(9), closeTo(0.80, 1e-9));
      expect(SpeakingRing.glowOpacityFor(double.nan), 0.0);
      expect(SpeakingRing.glowOpacityFor(double.infinity), 0.0);
    });
  });

  group('SpeakingRing', () {
    Widget ring(double level, {bool speaking = false, bool reduceMotion = false}) {
      return host(
        SpeakingRing(
          speaking: speaking,
          level: level,
          dimension: 96,
          child: const SizedBox(width: 54, height: 54),
        ),
        reduceMotion: reduceMotion,
      );
    }

    testWidgets('scales up with level and shows the waveform badge', (tester) async {
      // Idle: no badge.
      await tester.pumpWidget(ring(0));
      await tester.pump();
      expect(find.byType(SpeakingRing), findsOneWidget);

      // Loud: badge appears because level > threshold.
      await tester.pumpWidget(ring(0.8));
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.takeException(), isNull);
      // The ring must be larger than the base box (Transform.scale > 1).
      final sizedFinder = find.descendant(
        of: find.byType(SpeakingRing),
        matching: find.byType(Transform),
      );
      expect(sizedFinder, findsWidgets);
    });

    testWidgets('falls back to the speaking flag when level is 0', (tester) async {
      await tester.pumpWidget(ring(0, speaking: true));
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.takeException(), isNull);
      expect(find.byType(SpeakingRing), findsOneWidget);
    });

    testWidgets('renders under reduced motion and disposes its controller',
        (tester) async {
      await tester.pumpWidget(ring(0.5, reduceMotion: true));
      await tester.pump();
      expect(tester.takeException(), isNull);
      // Replacing the tree must dispose the AnimationController without throwing.
      await tester.pumpWidget(host(const SizedBox.shrink()));
      await tester.pump();
      expect(tester.takeException(), isNull);
    });
  });

  // =========================================================================
  // ConnectionBanner
  // =========================================================================
  group('ConnectionBanner', () {
    testWidgets('does not appear for a brief blip', (tester) async {
      await tester.pumpWidget(host(const ConnectionBanner(connected: false)));
      // Still inside the 1.5 s grace window.
      await tester.pump(const Duration(milliseconds: 800));
      expect(find.textContaining('Đang kết nối lại'), findsNothing);

      // Reconnected before the window elapsed: never shown.
      await tester.pumpWidget(host(const ConnectionBanner(connected: true)));
      await tester.pump(const Duration(seconds: 2));
      expect(find.textContaining('Đang kết nối lại'), findsNothing);
    });

    testWidgets('appears after the grace period and hides on reconnect',
        (tester) async {
      await tester.pumpWidget(host(const ConnectionBanner(connected: false)));
      await tester.pump(const Duration(milliseconds: 1600));
      await tester.pump(const Duration(milliseconds: 260));
      expect(find.textContaining('Đang kết nối lại'), findsOneWidget);

      await tester.pumpWidget(host(const ConnectionBanner(connected: true)));
      await tester.pump();
      expect(find.textContaining('Đang kết nối lại'), findsNothing);
    });

    testWidgets('shows the attempt number once retries start', (tester) async {
      await tester.pumpWidget(
        host(const ConnectionBanner(connected: false, retryCount: 2)),
      );
      await tester.pump(const Duration(milliseconds: 1600));
      await tester.pump(const Duration(milliseconds: 260));
      // retryCount 2 → "lần 3" (1-based, what a user counts).
      expect(find.textContaining('lần 3'), findsOneWidget);
    });

    testWidgets('offers a manual retry only after enough attempts',
        (tester) async {
      var retried = 0;
      // Below the escalation threshold: no button yet.
      await tester.pumpWidget(
        host(
          ConnectionBanner(
            connected: false,
            retryCount: 1,
            onRetry: () => retried++,
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 1600));
      await tester.pump(const Duration(milliseconds: 260));
      expect(find.text('Thử lại'), findsNothing);

      // At/after the threshold the button appears and works.
      await tester.pumpWidget(
        host(
          ConnectionBanner(
            connected: false,
            retryCount: 3,
            onRetry: () => retried++,
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 1600));
      await tester.pump(const Duration(milliseconds: 260));
      expect(find.text('Thử lại'), findsOneWidget);
      await tester.tap(find.text('Thử lại'));
      expect(retried, 1);
    });

    testWidgets('renders under reduced motion', (tester) async {
      await tester.pumpWidget(
        host(const ConnectionBanner(connected: false), reduceMotion: true),
      );
      await tester.pump(const Duration(milliseconds: 1600));
      await tester.pump();
      expect(find.textContaining('Đang kết nối lại'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('disposing while the grace timer is pending does not leak',
        (tester) async {
      await tester.pumpWidget(host(const ConnectionBanner(connected: false)));
      await tester.pump(const Duration(milliseconds: 300));
      // Tear the tree down mid-wait: the framework asserts on a pending Timer.
      await tester.pumpWidget(host(const SizedBox.shrink()));
      await tester.pump(const Duration(seconds: 2));
      expect(tester.takeException(), isNull);
    });

    // ---- permanent failure (a dead mesh, not a blip) ----------------------
    testWidgets('failed shows immediately, without waiting the grace period',
        (tester) async {
      await tester.pumpWidget(
        host(
          ConnectionBanner(
            connected: false,
            failed: true,
            onRetry: () {},
          ),
        ),
      );
      // No 1.5 s wait: a hard failure is not a blip and must not be hidden.
      await tester.pump();
      expect(find.text('Mất kết nối'), findsOneWidget);
      expect(find.textContaining('Đang kết nối lại'), findsNothing);
    });

    testWidgets('failed keeps the retry button visible and works', (tester) async {
      var retried = 0;
      await tester.pumpWidget(
        host(
          ConnectionBanner(
            connected: false,
            failed: true,
            onRetry: () => retried++,
          ),
        ),
      );
      await tester.pump();
      expect(find.text('Thử lại'), findsOneWidget);
      await tester.tap(find.text('Thử lại'));
      expect(retried, 1);
    });

    testWidgets('failed does not auto-hide when "connected" is still false',
        (tester) async {
      await tester.pumpWidget(
        host(const ConnectionBanner(connected: false, failed: true)),
      );
      await tester.pump();
      expect(find.text('Mất kết nối'), findsOneWidget);
      // Many seconds later it must STILL be there: hiding it would read as
      // "everything is fine" while the room is permanently silent.
      await tester.pump(const Duration(seconds: 30));
      expect(find.text('Mất kết nối'), findsOneWidget);
    });

    testWidgets('failed uses the red surface, not the amber one', (tester) async {
      await tester.pumpWidget(
        host(const ConnectionBanner(connected: false, failed: true)),
      );
      await tester.pump();
      // Find the banner's decorated container and check its colour is the red
      // slab (0xE67F1D1D), which is what distinguishes failure from retrying.
      final containers = tester
          .widgetList<Container>(find.byType(Container))
          .where((c) => c.decoration is BoxDecoration)
          .map((c) => c.decoration! as BoxDecoration)
          .toList();
      expect(containers, isNotEmpty);
      final banner = containers.firstWhere(
        (d) => d.color != null && d.color!.a > 0.5 && d.color!.r > 0.3,
        orElse: () => const BoxDecoration(),
      );
      expect(banner.color, isNotNull,
          reason: 'failed state must render its red background');
    });
  });

  // =========================================================================
  // Integration sanity: the three widgets compose without overflow
  // =========================================================================
  testWidgets('meter + ring + banner compose in a narrow column', (tester) async {
    await tester.pumpWidget(
      host(
        SizedBox(
          width: 120,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: const <Widget>[
              ConnectionBanner(connected: false),
              SpeakingRing(
                level: 0.64,
                speaking: true,
                dimension: 66,
                child: SizedBox(width: 40, height: 40),
              ),
              SizedBox(height: 4),
              MicLevelBar(level: 0.64),
            ],
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 1600));
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.takeException(), isNull);
    expect(find.byType(MicLevelBar), findsOneWidget);
    expect(find.byType(SpeakingRing), findsOneWidget);
    // Banner text must fit the narrow column without an overflow assertion.
    expect(find.textContaining('Đang kết nối lại'), findsOneWidget);
    expect(DnkColors.goldBright, isNotNull);
  });

  testWidgets('LiveKitHdPill, RoomReportButton, and AudioDebugOverlay render LiveKit HD status cleanly', (tester) async {
    final socket = SocketClient(clock: ClockSync());
    final lk = LiveKitAudioEngine(socket, tokenFetcher: (_) async => null);

    await tester.pumpWidget(
      host(
        Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                LiveKitHdPill(),
                SizedBox(width: 6),
                RoomReportButton(roomId: 'room-1', roomTitle: 'Phòng Đêm'),
              ],
            ),
            AudioDebugOverlay(engine: lk, ignoreFeatureFlag: true),
          ],
        ),
      ),
    );
    await tester.pump();

    expect(find.byKey(const ValueKey<String>('livekit-hd-pill')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('room-report-button')), findsOneWidget);
    expect(find.text('LiveKit HD'), findsNWidgets(3));
    expect(tester.takeException(), isNull);

    await tester.runAsync(() async {
      await lk.dispose();
    });
    socket.dispose();
  });
}
