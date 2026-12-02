import 'package:dnk_radio/core/api/clock_sync.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('ClockSync', () {
    test('starts unsynced with zero offset', () {
      final clock = ClockSync();
      expect(clock.isSynced, isFalse);
      expect(clock.offsetMs, 0);
      expect(clock.rttMs, 0);
    });

    test('applyServerTime captures a positive offset when the server is ahead', () {
      final clock = ClockSync();
      final serverNow = DateTime.now().millisecondsSinceEpoch + 4200;
      clock.applyServerTime(serverNow);
      expect(clock.isSynced, isTrue);
      // nowMs should track the server, within a generous scheduling tolerance.
      expect(clock.nowMs - DateTime.now().millisecondsSinceEpoch, greaterThan(3000));
      expect(clock.nowMs - DateTime.now().millisecondsSinceEpoch, lessThan(5400));
    });

    test('applyWithRtt subtracts half the round trip', () {
      final clock = ClockSync();
      final sent = DateTime.now().millisecondsSinceEpoch - 200; // pretend 200ms RTT
      final serverStamp = DateTime.now().millisecondsSinceEpoch + 1000;
      clock.applyWithRtt(serverStamp, sent);
      expect(clock.rttMs, greaterThanOrEqualTo(190));
      // offset should be ~ serverNow + rtt/2 - localNow ≈ 1000 + 100
      expect(clock.offsetMs, greaterThan(900));
      expect(clock.offsetMs, lessThan(1400));
    });

    test('delayUntil is the correction the gift overlay needs', () {
      final clock = ClockSync();
      clock.applyServerTime(DateTime.now().millisecondsSinceEpoch);
      final eventStart = clock.nowMs + 400;
      final delay = clock.delayUntil(eventStart);
      expect(delay, greaterThan(300));
      expect(delay, lessThan(600));

      final past = clock.nowMs - 500;
      expect(clock.delayUntil(past), lessThan(0));
    });

    test('reset clears state', () {
      final clock = ClockSync()
        ..applyServerTime(DateTime.now().millisecondsSinceEpoch + 5000)
        ..reset();
      expect(clock.isSynced, isFalse);
      expect(clock.offsetMs, 0);
    });
  });
}
