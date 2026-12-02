import 'dart:async';

import 'package:dnk_radio/core/api/clock_sync.dart';
import 'package:dnk_radio/core/models/models.dart';
import 'package:dnk_radio/features/gift/chang_e_effect.dart';
import 'package:dnk_radio/features/gift/gift3d_player.dart';
import 'package:dnk_radio/features/gift/gift_effect_host.dart';
import 'package:dnk_radio/features/gift/painted/painted_gift_scene.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Dispatch tests for [GiftEffectHost] — the layer that decides *which*
/// renderer a gift gets.
///
/// The registry tests in `painted_gifts_test.dart` prove a code maps to a scene,
/// and the paint tests prove a scene draws. Neither proves the host ever reaches
/// the painted branch: `_buildOverlay` tries reduced motion, then a verified
/// video tier, then painted, then `ChangEEffect`, then the legacy 3D sprite, and
/// finally a 2.5 s mini burst. Reordering those checks, or letting a code slip
/// out of the registry, produces a gift that is paid for and animates nothing —
/// with every existing test still green.
///
/// These tests mount the real host with a real `GiftEvent` and assert on the
/// widget that ends up on screen.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const sender = User(id: 'u-sender', username: 'minh', displayName: 'Minh');
  const receiver = User(id: 'u-receiver', username: 'linh', displayName: 'Linh');

  /// An event for [code] whose server duration deliberately disagrees with the
  /// scene's authored length, so the duration assertion below can only pass if
  /// the host used `scene.durationMs`.
  GiftEvent giftEvent(
    ClockSync clock, {
    required String code,
    required String name,
    String? effect,
    int diamonds = 499,
    int durationMs = 12000,
  }) =>
      GiftEvent(
        eventId: 'evt-$code',
        roomId: 'room-1',
        gift: GiftDef(
          code: code,
          name: name,
          diamonds: diamonds,
          effect: effect ?? 'painted_$code',
          rarity: 'legendary',
        ),
        sender: sender,
        receiver: receiver,
        // 100 ms in the past: inside the host's grace window, so it starts at
        // once instead of arming a start timer the test would have to drain.
        startsAtMs: clock.nowMs - 100,
        durationMs: durationMs,
      );

  /// Mounts the host with the video renderer disabled, so the only thing that
  /// can paint is the code path under test.
  Future<void> mountHost(
    WidgetTester tester,
    StreamController<GiftEvent> events,
    ClockSync clock,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: GiftEffectHost(
          events: events.stream,
          clock: clock,
          muted: true,
          enableVideo: false,
          child: const SizedBox.expand(),
        ),
      ),
    );
    await tester.pump();
  }

  /// Lets a streamed event reach the host.
  ///
  /// The host subscribes to a broadcast stream, which delivers on a microtask
  /// that the first `pump` drains; the `setState` it triggers then needs a
  /// second frame to build. One pump is not enough, and asserting on a single
  /// pump checks the tree one frame too early.
  Future<void> deliver(WidgetTester tester, GiftEvent event,
      StreamController<GiftEvent> events) async {
    events.add(event);
    await tester.pump(); // drain the microtask, run setState
    await tester.pump(const Duration(milliseconds: 16)); // build the overlay
  }

  /// Tears the host down so `_endTimer` and the player's ticker are cancelled
  /// before the test ends. `dispose` is what cancels them in production too.
  Future<void> unmountHost(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  }

  testWidgets('the three premium effects reach the painted renderer',
      (tester) async {
    const expected = <String, (String, int)>{
      'hangngamua': ('Hằng Nga múa', 8000),
      'phaohoa': ('Pháo hoa', 6000),
      'canhdong': ('Cánh đồng quê', 12000),
    };

    for (final entry in expected.entries) {
      final code = entry.key;
      final (name, sceneDuration) = entry.value;
      final clock = ClockSync()
        ..applyServerTime(DateTime.now().millisecondsSinceEpoch);
      final events = StreamController<GiftEvent>.broadcast();
      addTearDown(events.close);

      await mountHost(tester, events, clock);
      expect(find.byType(PaintedGiftPlayer), findsNothing,
          reason: '$code: nothing should be on screen before the event');

      await deliver(tester, giftEvent(clock, code: code, name: name), events);

      expect(find.byType(PaintedGiftPlayer), findsOneWidget,
          reason: '$code must be served by the painted renderer, not a burst');
      // The other full-screen branch must stay cold: ChangEEffect is the
      // legacy Hằng Nga dance and would have replaced this scene entirely.
      expect(find.byType(ChangEEffect), findsNothing,
          reason: '$code resolved to ChangEEffect instead of its own scene');
      expect(find.byType(Gift3dPlayer), findsNothing,
          reason: '$code resolved to the legacy 3D sprite');

      final player = tester.widget<PaintedGiftPlayer>(
        find.byType(PaintedGiftPlayer),
      );
      expect(player.scene.code, code,
          reason: '$code played the scene for "${player.scene.code}"');
      // The event asked for 12 s; a painted scene is authored to its own length
      // and the host must honour that, or the closing dissolve is cut off.
      expect(player.durationMs, sceneDuration,
          reason: '$code must keep its authored duration');

      await unmountHost(tester);
    }
  });

  testWidgets('an effect-name alias reaches the painted renderer too',
      (tester) async {
    // The server can re-skin a gift by changing only `effect`, without an app
    // release — as long as `painted_<code>` resolves. That path runs through
    // `sceneForEffect`, not `sceneFor`, so it needs its own proof.
    final clock = ClockSync()
      ..applyServerTime(DateTime.now().millisecondsSinceEpoch);
    final events = StreamController<GiftEvent>.broadcast();
    addTearDown(events.close);
    await mountHost(tester, events, clock);

    await deliver(
      tester,
      giftEvent(
        clock,
        code: 'khong_ton_tai',
        name: 'Pháo hoa',
        effect: 'painted_phaohoa',
      ),
      events,
    );

    expect(find.byType(PaintedGiftPlayer), findsOneWidget);
    expect(
      tester.widget<PaintedGiftPlayer>(find.byType(PaintedGiftPlayer)).scene.code,
      'phaohoa',
    );

    await unmountHost(tester);
  });

  testWidgets('a code with no scene still falls through to the mini burst',
      (tester) async {
    // Control case: if this ever starts finding a PaintedGiftPlayer, the two
    // tests above are passing for the wrong reason — every gift is reaching the
    // painted branch.
    final clock = ClockSync()
      ..applyServerTime(DateTime.now().millisecondsSinceEpoch);
    final events = StreamController<GiftEvent>.broadcast();
    addTearDown(events.close);
    await mountHost(tester, events, clock);

    await deliver(
      tester,
      giftEvent(
        clock,
        code: 'khong_ton_tai',
        name: 'Không tồn tại',
        effect: 'none',
        diamonds: 1,
      ),
      events,
    );

    expect(find.byType(PaintedGiftPlayer), findsNothing);
    expect(find.byType(ChangEEffect), findsNothing);
    expect(tester.takeException(), isNull);

    await unmountHost(tester);
  });
}
