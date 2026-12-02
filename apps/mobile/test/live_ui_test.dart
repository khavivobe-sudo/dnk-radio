// Live-room UI upgrade tests (v3.10.0, task-14).
//
// Pure widget/model coverage for the new live-room surface: floating reactions,
// the speaking waveform, the header countdown, room themes, the viewer marquee
// and the queue ETA copy. No network, no room controller — every widget here is
// driven by explicit inputs so the assertions are deterministic.
import 'package:dnk_radio/core/models/models.dart';
import 'package:dnk_radio/features/live/live_pro_api.dart' show QueueEntry;
import 'package:dnk_radio/features/live/widgets/floating_reactions.dart';
import 'package:dnk_radio/features/live/widgets/live_room_hud.dart';
import 'package:dnk_radio/features/live/widgets/mic_queue_sheet.dart' show queueWaitLabel;
import 'package:dnk_radio/features/live/widgets/room_themes.dart';
import 'package:dnk_radio/features/live/widgets/viewer_marquee.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _host(Widget child, {bool reduceMotion = false}) {
  return MaterialApp(
    home: MediaQuery(
      data: MediaQueryData(disableAnimations: reduceMotion),
      child: Scaffold(backgroundColor: Colors.black, body: Center(child: child)),
    ),
  );
}

void main() {
  group('FloatingReactionLayer', () {
    testWidgets('paints nothing until a tap arrives, then survives', (tester) async {
      final taps = ValueNotifier<LiveReactionTap?>(null);
      addTearDown(taps.dispose);
      await tester.pumpWidget(
        _host(
          SizedBox(
            width: 320,
            height: 480,
            child: FloatingReactionLayer(taps: taps),
          ),
        ),
      );
      expect(tester.takeException(), isNull);

      taps.value = const LiveReactionTap(emoji: '❤️', isMine: true);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));
      expect(tester.takeException(), isNull);
      expect(find.byType(FloatingReactionLayer), findsOneWidget);
    });

    testWidgets('honours the particle cap when spammed', (tester) async {
      final taps = ValueNotifier<LiveReactionTap?>(null);
      addTearDown(taps.dispose);
      await tester.pumpWidget(
        _host(
          SizedBox(
            width: 320,
            height: 480,
            child: FloatingReactionLayer(taps: taps, maxParticles: 6),
          ),
        ),
      );
      // 20 distinct taps × 5 copies each = far beyond the cap; must not throw.
      for (var i = 0; i < 20; i++) {
        taps.value = LiveReactionTap(
          emoji: kLiveReactionEmojis[i % kLiveReactionEmojis.length],
          count: 5,
          isMine: i.isEven,
        );
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('renders in reduce-motion without throwing', (tester) async {
      final taps = ValueNotifier<LiveReactionTap?>(
        const LiveReactionTap(emoji: '🔥', count: 3),
      );
      addTearDown(taps.dispose);
      await tester.pumpWidget(
        _host(
          SizedBox(width: 300, height: 300, child: FloatingReactionLayer(taps: taps)),
          reduceMotion: true,
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull);
    });

    test('the bot does not offer duplicate emoji', () {
      expect(kLiveReactionEmojis.toSet().length, kLiveReactionEmojis.length);
      expect(kLiveReactionEmojis, isNotEmpty);
      // Server validates 1..8 chars; keep the client honest about that.
      for (final emoji in kLiveReactionEmojis) {
        expect(emoji.length, lessThanOrEqualTo(8), reason: emoji);
        expect(emoji, isNotEmpty);
      }
    });
  });

  group('LiveReactionBar', () {
    testWidgets('tapping an emoji reports it once per tap', (tester) async {
      final tapped = <String>[];
      await tester.pumpWidget(
        _host(
          SizedBox(
            height: 60,
            child: LiveReactionBar(onTap: tapped.add),
          ),
        ),
      );
      final first = find.text(kLiveReactionEmojis.first);
      expect(first, findsOneWidget);
      await tester.tap(first);
      await tester.pumpAndSettle();
      expect(tapped, [kLiveReactionEmojis.first]);

      await tester.tap(first);
      await tester.pumpAndSettle();
      expect(tapped, [kLiveReactionEmojis.first, kLiveReactionEmojis.first]);
    });

    testWidgets('disabled bar swallows taps', (tester) async {
      final tapped = <String>[];
      await tester.pumpWidget(
        _host(
          SizedBox(
            height: 60,
            child: LiveReactionBar(onTap: tapped.add, enabled: false),
          ),
        ),
      );
      await tester.tap(find.text(kLiveReactionEmojis.first));
      await tester.pumpAndSettle();
      expect(tapped, isEmpty);
    });
  });

  group('SpeakingWaveform', () {
    testWidgets('animates while speaking and stills when disconnected', (tester) async {
      await tester.pumpWidget(
        _host(const SpeakingWaveform(speaking: true, connected: true, height: 22)),
      );
      await tester.pump(const Duration(milliseconds: 250));
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(
        _host(const SpeakingWaveform(speaking: false, connected: false, height: 22)),
      );
      await tester.pump(const Duration(milliseconds: 250));
      expect(tester.takeException(), isNull);
    });

    testWidgets('reduce-motion renders a static row', (tester) async {
      await tester.pumpWidget(
        _host(
          const SpeakingWaveform(speaking: true, connected: true, height: 22),
          reduceMotion: true,
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
    });
  });

  group('LiveRoomCountdown', () {
    test('formats mm:ss and h:mm:ss', () {
      expect(LiveRoomCountdown.formatRemaining(const Duration(minutes: 4, seconds: 32)), '4:32');
      expect(LiveRoomCountdown.formatRemaining(const Duration(seconds: 7)), '0:07');
      expect(LiveRoomCountdown.formatRemaining(const Duration(hours: 1, minutes: 2, seconds: 3)), '1:02:03');
      expect(LiveRoomCountdown.formatRemaining(Duration.zero), '0:00');
    });

    testWidgets('renders nothing when there is no expiry', (tester) async {
      await tester.pumpWidget(_host(const LiveRoomCountdown(expiresAtMs: null)));
      expect(find.byType(SizedBox), findsWidgets);
      expect(find.textContaining('còn '), findsNothing);
    });

    testWidgets('renders the remaining time and ticks down', (tester) async {
      var now = DateTime(2026, 11, 15, 12, 0, 0).millisecondsSinceEpoch;
      const remainingMs = 272 * 1000; // 4:32
      await tester.pumpWidget(
        _host(
          LiveRoomCountdown(
            expiresAtMs: now + remainingMs,
            nowMs: () => now,
          ),
        ),
      );
      expect(find.text('còn 4:32'), findsOneWidget);

      // Advance the injected clock past the 1 s tick.
      now += 1000;
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('còn 4:31'), findsOneWidget);
    });

    testWidgets('hides itself once expired', (tester) async {
      var now = DateTime(2026, 11, 15, 12, 0, 0).millisecondsSinceEpoch;
      await tester.pumpWidget(
        _host(LiveRoomCountdown(expiresAtMs: now - 1000, nowMs: () => now)),
      );
      expect(find.textContaining('còn '), findsNothing);
    });
  });

  group('RoomTheme', () {
    test('every theme has a unique id and three gradient stops', () {
      final ids = RoomTheme.values.map((t) => t.id).toSet();
      expect(ids.length, RoomTheme.values.length);
      expect(RoomTheme.values.length, greaterThanOrEqualTo(4));
      for (final theme in RoomTheme.values) {
        expect(theme.colors.length, 3, reason: theme.id);
        expect(theme.label, isNotEmpty);
        expect(theme.blurb, isNotEmpty);
      }
    });

    test('unknown or missing ids fall back to the default theme', () {
      expect(RoomTheme.fromId(null), RoomTheme.moonPalace);
      expect(RoomTheme.fromId(''), RoomTheme.moonPalace);
      expect(RoomTheme.fromId('khong_ton_tai'), RoomTheme.moonPalace);
      expect(RoomTheme.fromId('jade_river'), RoomTheme.jadeRiver);
    });

    testWidgets('renders every theme backdrop without throwing', (tester) async {
      for (final theme in RoomTheme.values) {
        await tester.pumpWidget(
          _host(
            SizedBox(width: 220, height: 320, child: RoomThemeBackdrop(theme: theme, animate: false)),
          ),
        );
        await tester.pump();
        expect(tester.takeException(), isNull, reason: theme.id);
      }
    });

    testWidgets('survives degenerate sizes', (tester) async {
      for (final size in const <Size>[Size.zero, Size(1, 1), Size(300, 2)]) {
        await tester.pumpWidget(
          _host(
            SizedBox(
              width: size.width,
              height: size.height,
              child: const RoomThemeBackdrop(theme: RoomTheme.starfall, animate: false),
            ),
          ),
        );
        await tester.pump();
        expect(tester.takeException(), isNull, reason: '$size');
      }
    });
  });

  group('ViewerMarquee', () {
    List<User> users(int count) => [
      for (var i = 0; i < count; i++)
        User(id: 'u$i', username: 'user$i', displayName: 'Người $i'),
    ];

    testWidgets('renders nothing when the room is empty', (tester) async {
      await tester.pumpWidget(_host(const ViewerMarquee(viewers: [])));
      expect(find.byType(ViewerMarquee), findsOneWidget);
      expect(find.textContaining('Người'), findsNothing);
    });

    testWidgets('renders faces and scrolls when there are several viewers', (tester) async {
      await tester.pumpWidget(_host(ViewerMarquee(viewers: users(3), sectionWidth: 70)));
      await tester.pump(const Duration(milliseconds: 400));
      // The strip is duplicated for a seamless loop, so each name appears twice.
      expect(find.text('Người 0'), findsNWidgets(2));
      expect(tester.takeException(), isNull);
    });

    testWidgets('reduce-motion shows a still strip', (tester) async {
      await tester.pumpWidget(
        _host(ViewerMarquee(viewers: users(3), sectionWidth: 70), reduceMotion: true),
      );
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Người 1'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('ViewerStack caps the faces and reports the overflow', (tester) async {
      await tester.pumpWidget(_host(ViewerStack(viewers: users(9), max: 3)));
      await tester.pump();
      expect(find.text('+6'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('queue ETA copy', () {
    QueueEntry entry({int position = 1, DateTime? createdAt}) => QueueEntry(
      id: 'q-$position',
      position: position,
      user: const User(id: 'u', username: 'u', displayName: 'U'),
      createdAt: createdAt,
    );

    test('says "sắp tới lượt" when first in line and freshly queued', () {
      expect(queueWaitLabel(entry(), waitingAhead: 0), 'sắp tới lượt');
    });

    test('reports wait time and an estimate when others are ahead', () {
      final label = queueWaitLabel(
        entry(position: 3, createdAt: DateTime.now().subtract(const Duration(minutes: 2))),
        waitingAhead: 2,
      );
      expect(label, contains('đã chờ'));
      expect(label, contains('còn ~'));
    });

    test('coarsens the estimate instead of faking seconds precision', () {
      final label = queueWaitLabel(entry(), waitingAhead: 4); // 4 × 45 s = 3 min
      expect(label, contains('3 phút'));
      expect(label, isNot(contains('giây')));
    });
  });

  group('reaction model', () {
    test('LiveReactionTap defaults to a single copy and no name', () {
      const tap = LiveReactionTap(emoji: '🎉');
      expect(tap.count, 1);
      expect(tap.isMine, isFalse);
      expect(tap.displayName, isNull);
    });
  });
}
