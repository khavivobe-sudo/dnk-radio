import 'package:dnk_radio/core/api/clock_sync.dart';
import 'package:dnk_radio/core/api/socket_client.dart';
import 'package:dnk_radio/core/config/feature_flags.dart';
import 'package:dnk_radio/features/live/widgets/audio_debug_overlay.dart';
import 'package:dnk_radio/services/audio/live_audio_engine.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

/// Tests for the live-audio diagnostics work (v3.9.2):
///
///  * `ReconnectPolicy` — the backoff schedule and budget, testable as pure
///    arithmetic (no socket, no WebRTC, no waiting);
///  * `retryCount` bookkeeping and the `onPermanentFailure` callback;
///  * `AudioDebugOverlay` — renders every field, tolerates null stats and a
///    disposed engine, and disposes its ticker cleanly;
///  * the developer-flag gate.
///
/// **What is NOT covered here (and cannot be, on this machine):** a real WebRTC
/// reconnection. There is no signalling server, no peer, and `flutter_webrtc` has
/// no test double. The retry *policy* is fully tested; the *transport* is not.
/// That gap is reported to the Lead rather than papered over.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// A real engine against a real (never-connected) SocketClient. Nothing is
  /// dialled: the constructor only subscribes to streams, and every WebRTC call in
  /// the engine is wrapped in try/catch, so this is safe in a widget test.
  LiveAudioEngine makeEngine({List<Duration>? backoff}) {
    final clock = ClockSync()..applyServerTime(DateTime.now().millisecondsSinceEpoch);
    return LiveAudioEngine(
      SocketClient(clock: clock),
      reconnectPolicy: backoff == null
          ? null
          : ReconnectPolicy(backoff: backoff, maxAttempts: backoff.length),
    );
  }

  group('ReconnectPolicy — schedule', () {
    test('the default schedule is 1s / 2s / 4s / 8s over 4 attempts', () {
      const policy = ReconnectPolicy();
      expect(ReconnectPolicy.defaultBackoff.length, 4);
      expect(policy.maxAttempts, 4);
      expect(policy.delayForAttempt(1), const Duration(seconds: 1));
      expect(policy.delayForAttempt(2), const Duration(seconds: 2));
      expect(policy.delayForAttempt(3), const Duration(seconds: 4));
      expect(policy.delayForAttempt(4), const Duration(seconds: 8));
      // The engine must expose the same schedule it actually uses.
      final engine = makeEngine();
      addTearDown(engine.dispose);
      expect(engine.reconnectBackoff, ReconnectPolicy.defaultBackoff);
      expect(engine.maxReconnectAttempts, 4);
    });

    test('delayForAttempt clamps instead of throwing on bad input', () {
      const policy = ReconnectPolicy();
      expect(policy.delayForAttempt(0), const Duration(seconds: 1));
      expect(policy.delayForAttempt(-5), const Duration(seconds: 1));
      // Overshooting returns the last step, never a RangeError: an arithmetic
      // slip must not be able to crash the engine.
      expect(policy.delayForAttempt(99), const Duration(seconds: 8));
    });

    test('the budget is exhausted exactly at maxAttempts', () {
      const policy = ReconnectPolicy();
      expect(policy.isExhausted(0), isFalse);
      expect(policy.isExhausted(1), isFalse);
      expect(policy.isExhausted(3), isFalse);
      expect(policy.isExhausted(4), isTrue);
      expect(policy.isExhausted(5), isTrue);
      expect(policy.shouldNotifyPermanentFailure(3), isFalse);
      expect(policy.shouldNotifyPermanentFailure(4), isTrue);
    });

    test('a custom schedule is honoured', () {
      const policy = ReconnectPolicy(
        backoff: <Duration>[Duration(milliseconds: 10), Duration(milliseconds: 20)],
        maxAttempts: 2,
      );
      expect(policy.delayForAttempt(1), const Duration(milliseconds: 10));
      expect(policy.delayForAttempt(2), const Duration(milliseconds: 20));
      expect(policy.isExhausted(1), isFalse);
      expect(policy.isExhausted(2), isTrue);
    });
  });

  group('Retry bookkeeping', () {
    test('retryCount starts at 0 and the callback is settable', () {
      final engine = makeEngine();
      addTearDown(engine.dispose);
      expect(engine.retryCount, 0);
      expect(engine.state, AudioEngineState.idle);
      var fired = 0;
      engine.onPermanentFailure = () => fired += 1;
      expect(fired, 0);
    });

    test('every attempt increments retryCount, then failure fires once and resets on live', () async {
      final engine = makeEngine(
        backoff: const <Duration>[
          Duration(milliseconds: 10),
          Duration(milliseconds: 10),
          Duration(milliseconds: 10),
          Duration(milliseconds: 10),
        ],
      );
      addTearDown(engine.dispose);

      var failures = 0;
      engine.onPermanentFailure = () => failures += 1;

      // Simulate the transport dropping. There is no peer to recover with, so the
      // scheduler walks the whole schedule and then gives up.
      expect(engine.debugBeginRetrySchedule(), isTrue);
      expect(engine.state, AudioEngineState.reconnecting);
      expect(engine.retryCount, 0, reason: 'the first delay has not elapsed yet');

      await Future<void>.delayed(const Duration(milliseconds: 40));
      expect(engine.retryCount, greaterThanOrEqualTo(1));

      await Future<void>.delayed(const Duration(milliseconds: 250));
      expect(engine.retryCount, 4, reason: 'all four attempts ran');
      expect(engine.state, AudioEngineState.failed);
      expect(failures, 1, reason: 'the terminal callback fires exactly once');

      // Recovery resets the budget. A real recovery needs a peer, so the `live`
      // transition is driven directly; that is the same code path `_setState`
      // uses in production.
      engine.debugMarkLiveForTest();
      expect(engine.state, AudioEngineState.live);
      expect(engine.retryCount, 0, reason: 'recovery clears the budget');
    });

    test('a live engine never starts a retry schedule', () {
      final engine = makeEngine();
      addTearDown(engine.dispose);
      engine.debugMarkLiveForTest();
      expect(engine.debugBeginRetrySchedule(), isFalse);
    });

    test('repeated drops do not accelerate the schedule (coalescing)', () async {
      final engine = makeEngine(
        backoff: const <Duration>[Duration(milliseconds: 60), Duration(milliseconds: 60)],
      );
      addTearDown(engine.dispose);

      expect(engine.debugBeginRetrySchedule(), isTrue);
      // A burst of flap events while the first delay is pending must be ignored:
      // otherwise a flapping network would burn the whole budget instantly and
      // declare a permanent failure for a recoverable interruption.
      for (var i = 0; i < 10; i += 1) {
        expect(engine.debugBeginRetrySchedule(), isFalse);
      }
      expect(engine.retryCount, 0);
      await Future<void>.delayed(const Duration(milliseconds: 90));
      expect(engine.retryCount, 1, reason: 'exactly one attempt ran, not eleven');
    });

    test('dispose cancels a pending retry', () async {
      final engine = makeEngine(
        backoff: const <Duration>[Duration(milliseconds: 80), Duration(milliseconds: 80)],
      );
      expect(engine.debugBeginRetrySchedule(), isTrue);
      await engine.dispose();
      await Future<void>.delayed(const Duration(milliseconds: 150));
      expect(engine.retryCount, 0, reason: 'the pending attempt was cancelled');
    });
  });

  group('AudioDebugOverlay — rendering', () {
    /// Mount the overlay directly, bypassing the flag gate, so the field table
    /// itself is under test (the gate has its own test below).
    Future<void> pumpOverlay(WidgetTester tester, LiveAudioEngine engine) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AudioDebugOverlay(engine: engine, ignoreFeatureFlag: true),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 16));
    }

    testWidgets('renders every documented field', (tester) async {
      final engine = makeEngine();
      addTearDown(engine.dispose);
      await pumpOverlay(tester, engine);

      for (final label in <String>[
        'RTT',
        'Jitter',
        'Peers',
        'Codec',
        'Bitrate',
        'Level',
        'Mic level',
        'Scale',
        'Mode',
        'State',
        'Retry',
      ]) {
        expect(find.text(label), findsOneWidget, reason: 'missing row "$label"');
      }

      // Values always available from the engine/config.
      expect(find.text('opus/48k'), findsOneWidget);
      expect(find.text('balanced'), findsOneWidget, reason: 'default latency mode');
      expect(find.text('idle'), findsOneWidget, reason: 'a fresh engine is idle');
      expect(find.textContaining('0/4'), findsOneWidget, reason: 'retry counter');
      expect(find.text('0/0'), findsOneWidget, reason: 'peers render as connected/total');
    });

    testWidgets('null stats render as "-" instead of crashing', (tester) async {
      final engine = makeEngine();
      addTearDown(engine.dispose);
      await pumpOverlay(tester, engine);

      expect(find.text('RTT'), findsOneWidget);
      expect(find.text('-'), findsWidgets, reason: 'null fields must degrade to a dash');
      expect(tester.takeException(), isNull);
    });

    testWidgets('dispose cancels the ticker without throwing', (tester) async {
      final engine = makeEngine();
      addTearDown(engine.dispose);
      await pumpOverlay(tester, engine);
      expect(find.text('AUDIO DEBUG'), findsOneWidget);

      // Replacing the tree disposes the overlay: the periodic timer must be
      // cancelled, or the test framework reports a pending timer at teardown.
      await tester.pumpWidget(const MaterialApp(home: Scaffold(body: SizedBox())));
      await tester.pump(const Duration(seconds: 2));
      expect(tester.takeException(), isNull);
      expect(find.text('AUDIO DEBUG'), findsNothing);
    });

    testWidgets('the panel survives repeated 1 Hz ticks', (tester) async {
      final engine = makeEngine();
      addTearDown(engine.dispose);
      await pumpOverlay(tester, engine);

      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      expect(tester.takeException(), isNull);
      expect(find.text('AUDIO DEBUG'), findsOneWidget);
    });

    testWidgets('shows the in-flight reconnect state after a drop', (tester) async {
      // A one-step schedule with a long delay: the engine stays `reconnecting` for the
      // whole pump window, so the assertion observes the state it names instead of
      // racing the budget to `failed`.
      final engine = makeEngine(
        backoff: const <Duration>[Duration(seconds: 30)],
      );
      addTearDown(engine.dispose);
      await pumpOverlay(tester, engine);

      expect(engine.debugBeginRetrySchedule(), isTrue);
      expect(engine.state, AudioEngineState.reconnecting);
      await tester.pump(const Duration(milliseconds: 100));
      // Let the 1 Hz ticker pick up the new state.
      await tester.pump(const Duration(seconds: 1));

      expect(find.text('reconnecting'), findsOneWidget, reason: 'state column reflects the engine');
      expect(tester.takeException(), isNull);

      // Dispose here, not in addTearDown: the binding asserts no timer outlives the
      // tree, and `addTearDown` runs after that check. The 30 s retry timer must be
      // cancelled before the test body returns.
      await engine.dispose();
    });
  });

  group('AudioDebugOverlay — feature gate', () {
    testWidgets('is hidden when developer options are off', (tester) async {
      final engine = makeEngine();
      addTearDown(engine.dispose);
      final flags = FeatureFlags();
      await flags.setLocal(FeatureFlag.developerOptions, false);

      await tester.pumpWidget(
        MultiProvider(
          providers: [Provider<FeatureFlags>.value(value: flags)],
          child: MaterialApp(
            home: Scaffold(body: AudioDebugOverlay(engine: engine)),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 16));

      // Gated off: the panel collapses to nothing, so no diagnostics can leak
      // into a release build even if the widget is mounted by mistake.
      expect(find.text('AUDIO DEBUG'), findsNothing);
    });

    testWidgets('is visible when developer options are on', (tester) async {
      final engine = makeEngine();
      addTearDown(engine.dispose);
      final flags = FeatureFlags();
      await flags.setLocal(FeatureFlag.developerOptions, true);

      await tester.pumpWidget(
        MultiProvider(
          providers: [Provider<FeatureFlags>.value(value: flags)],
          child: MaterialApp(
            home: Scaffold(body: AudioDebugOverlay(engine: engine)),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 16));
      expect(find.text('AUDIO DEBUG'), findsOneWidget);
    });
  });

  group('AudioDebugOverlay — engine disposal safety', () {
    testWidgets('a disposed engine does not crash the panel', (tester) async {
      final engine = makeEngine();
      await engine.dispose();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AudioDebugOverlay(engine: engine, ignoreFeatureFlag: true),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 16));
      await tester.pump(const Duration(seconds: 1));
      expect(tester.takeException(), isNull);
    });
  });
}
