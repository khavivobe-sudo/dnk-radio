import 'package:dnk_radio/core/api/clock_sync.dart';
import 'package:dnk_radio/features/live/live_music_controller.dart';
import 'package:flutter_test/flutter_test.dart';

/// v3.5.0 — R2 "chọn nhạc nền từ trong điện thoại".
///
/// The interesting logic is not the widget: it is the *arithmetic* that makes two
/// phones play the same song at the same moment, and the lifecycle of the player.
///
/// Both are testable without a platform audio plugin, which is exactly why
/// [LiveMusicController] takes a [RoomMusicPlayer]: the real `audioplayers`
/// implementation talks to a platform channel that does not answer under
/// `flutter test`, so any `await` on it would hang until the 30 s timeout. The
/// fake below records what the controller *asked* the audio layer to do, which
/// is the part a regression would actually break.
class FakeMusicPlayer implements RoomMusicPlayer {
  final List<String> calls = <String>[];
  final List<String> sources = <String>[];
  final List<Duration> seeks = <Duration>[];
  final List<double> volumes = <double>[];
  int resumes = 0;
  int pauses = 0;
  int stops = 0;
  int disposes = 0;

  /// When true every method throws — proves a dead codec/URL is swallowed.
  bool fail = false;

  @override
  Future<void> setSourceUrl(String url) async {
    if (fail) throw StateError('bad source');
    calls.add('source');
    sources.add(url);
  }

  @override
  Future<void> seek(Duration position) async {
    if (fail) throw StateError('cannot seek');
    calls.add('seek');
    seeks.add(position);
  }

  @override
  Future<void> setVolume(double volume) async {
    if (fail) throw StateError('cannot set volume');
    calls.add('volume');
    volumes.add(volume);
  }

  @override
  Future<void> resume() async {
    if (fail) throw StateError('cannot resume');
    calls.add('resume');
    resumes += 1;
  }

  @override
  Future<void> pause() async {
    if (fail) throw StateError('cannot pause');
    calls.add('pause');
    pauses += 1;
  }

  @override
  Future<void> stop() async {
    if (fail) throw StateError('cannot stop');
    calls.add('stop');
    stops += 1;
  }

  @override
  Future<void> dispose() async {
    calls.add('dispose');
    disposes += 1;
  }
}

void main() {
  RoomMusicState state({
    String url = '/uploads/2026/11/bai-hat.mp3',
    String title = 'Bài hát',
    int durationMs = 180000,
    int startedAtMs = 1000000,
    int positionMs = 0,
    bool playing = true,
    double volume = 1,
    String djId = 'dj-1',
    String djName = 'DJ Nhạc',
  }) {
    return RoomMusicState(
      roomId: 'room-1',
      url: url,
      title: title,
      durationMs: durationMs,
      startedAtMs: startedAtMs,
      positionMs: positionMs,
      playing: playing,
      volume: volume,
      djId: djId,
      djName: djName,
      updatedAtMs: 1000000,
    );
  }

  group('RoomMusicState.tryParse', () {
    test('parses the full server row', () {
      final parsed = RoomMusicState.tryParse(const {
        'roomId': 'room-9',
        'url': 'https://cdn.dnk/bai.mp3',
        'title': 'Đêm Hà Nội',
        'durationMs': 240000,
        'startedAtMs': 1700000000000,
        'positionMs': 15000,
        'playing': true,
        'volume': 0.65,
        'djId': 'u-1',
        'djName': 'Lân Ngọc',
        'updatedAt': 1700000000000,
      });
      expect(parsed, isNotNull);
      expect(parsed!.roomId, 'room-9');
      expect(parsed.url, 'https://cdn.dnk/bai.mp3');
      expect(parsed.title, 'Đêm Hà Nội');
      expect(parsed.durationMs, 240000);
      expect(parsed.startedAtMs, 1700000000000);
      expect(parsed.positionMs, 15000);
      expect(parsed.playing, isTrue);
      expect(parsed.volume, closeTo(0.65, 1e-9));
      expect(parsed.djId, 'u-1');
      expect(parsed.djName, 'Lân Ngọc');
      expect(parsed.hasKnownDuration, isTrue);
    });

    test('returns null when there is no track (the empty-room case)', () {
      expect(RoomMusicState.tryParse(null), isNull);
      expect(RoomMusicState.tryParse(<String, dynamic>{}), isNull);
      // A row without a url cannot be played — treat it as "no music" rather
      // than handing a broken source to the player.
      expect(RoomMusicState.tryParse(const {'title': 'x'}), isNull);
      expect(RoomMusicState.tryParse('not a map'), isNull);
    });

    test('tolerates strings, numbers-as-strings and missing optional fields', () {
      final parsed = RoomMusicState.tryParse(const {
        'url': '/uploads/a.mp3',
        'title': '',
        'durationMs': '90000',
        'startedAtMs': '1700000000000',
        'positionMs': '5000',
        'volume': '0.4',
        // no djId/djName/updatedAt at all
      });
      expect(parsed, isNotNull);
      expect(parsed!.durationMs, 90000);
      expect(parsed.startedAtMs, 1700000000000);
      expect(parsed.positionMs, 5000);
      expect(parsed.volume, closeTo(0.4, 1e-9));
      // An empty title falls back to the Vietnamese default, never blank UI.
      expect(parsed.title, 'Nhạc nền');
      expect(parsed.playing, isFalse, reason: 'absent playing must not be assumed true');
      expect(parsed.djName, '');
    });

    test('a duration of 0 means "unknown", not "zero seconds"', () {
      final parsed = RoomMusicState.tryParse(const {
        'url': '/uploads/a.mp3',
        'title': 'A',
        'durationMs': 0,
      });
      expect(parsed, isNotNull);
      expect(parsed!.hasKnownDuration, isFalse);
    });

    test('clamps an out-of-range volume instead of trusting the server blindly', () {
      final loud = RoomMusicState.tryParse(const {'url': '/a.mp3', 'volume': 3.5});
      final quiet = RoomMusicState.tryParse(const {'url': '/a.mp3', 'volume': -1});
      expect(loud!.volume, 1.0);
      expect(quiet!.volume, 0.0);
    });

    test('accepts the compact `track` shape (byUserId instead of djId)', () {
      final parsed = RoomMusicState.tryParse(const {
        'url': '/uploads/x.mp3',
        'title': 'T',
        'durationMs': 1000,
        'startedAtMs': 5,
        'byUserId': 'u-7',
      });
      expect(parsed!.djId, 'u-7');
    });
  });

  group('synchronised position', () {
    test('playing advances with the server clock', () {
      final s = state(startedAtMs: 1000000, positionMs: 0, playing: true);
      expect(s.positionAt(1000000), 0);
      expect(s.positionAt(1003000), 3000);
      expect(s.positionAt(1060000), 60000);
    });

    test('positionMs is the offset the run started from', () {
      // After a seek to 42 s the server rewrites the anchor and the offset.
      final s = state(startedAtMs: 1000000, positionMs: 42000, playing: true);
      expect(s.positionAt(1000000), 42000);
      expect(s.positionAt(1002000), 44000);
    });

    test('paused does not advance, however long the device waits', () {
      final s = state(startedAtMs: 1000000, positionMs: 30000, playing: false);
      expect(s.positionAt(1000000), 30000);
      expect(s.positionAt(1600000), 30000);
      expect(s.positionAt(99999999), 30000);
    });

    test('a late joiner lands exactly where the DJ is', () {
      // DJ started at T; a listener walks in 30 s later and computes the same
      // position the DJ's own player reports.
      final s = state(startedAtMs: 1000000, positionMs: 0, playing: true);
      expect(s.positionAt(1030000), 30000);
    });

    test('a clock behind the server clamps to positionMs, not below zero', () {
      final s = state(startedAtMs: 1000000, positionMs: 5000, playing: true);
      // Device thinks it is 2 s BEFORE the anchor (cold start, unsynced clock).
      expect(s.positionAt(998000), 5000);
    });

    test('never runs past the end of the track', () {
      final s = state(durationMs: 60000, startedAtMs: 1000000, playing: true);
      expect(s.positionAt(2000000), 60000);
    });

    test('an unknown duration does not clamp the position to 0', () {
      final s = state(durationMs: 0, startedAtMs: 1000000, positionMs: 0);
      expect(s.positionAt(1090000), 90000);
    });

    test('clockOffsetMs shifts the derived position', () {
      // The room shares ClockSync, so the offset must be applied exactly once.
      final s = state(startedAtMs: 1000000, positionMs: 0);
      // Server is 2 s ahead of the device: a device timestamp of 1028000 must
      // map to the same instant the server calls 1030000.
      expect(s.positionAt(1028000, clockOffsetMs: 2000), 30000);
    });
  });

  group('copyWith', () {
    test('preserves the fields it is not given', () {
      final s = state(title: 'A', durationMs: 1234, positionMs: 10, volume: 0.5);
      final paused = s.copyWith(playing: false, positionMs: 20);
      expect(paused.title, 'A');
      expect(paused.durationMs, 1234);
      expect(paused.positionMs, 20);
      expect(paused.volume, 0.5);
      expect(paused.playing, isFalse);
      expect(paused.url, s.url);
    });
  });

  group('formatTrackTime', () {
    test('renders m:ss and never shows a negative clock', () {
      expect(formatTrackTime(0), '0:00');
      expect(formatTrackTime(-500), '0:00');
      expect(formatTrackTime(1000), '0:01');
      expect(formatTrackTime(61000), '1:01');
      expect(formatTrackTime(240000), '4:00');
      expect(formatTrackTime(3661000), '61:01');
    });
  });

  group('LiveMusicController lifecycle', () {
    test('constructs without a player and picks up a state', () async {
      final player = FakeMusicPlayer();
      final clock = ClockSync()..applyServerTime(DateTime.now().millisecondsSinceEpoch);
      final controller = LiveMusicController(clock: clock, player: player);
      addTearDown(controller.dispose);

      expect(controller.hasTrack, isFalse);
      expect(controller.positionMs, 0);
      expect(controller.progress, isNull);
      expect(controller.isEnabled, isTrue);
      // Nothing is created until there is something to play.
      expect(player.calls, isEmpty);

      await controller.applyState(state(startedAtMs: clock.nowMs, positionMs: 0));
      expect(controller.hasTrack, isTrue);
      expect(controller.isPlaying, isTrue);
      expect(controller.durationMs, 180000);
      expect(controller.progress, isNotNull);
      expect(player.sources, ['/uploads/2026/11/bai-hat.mp3']);
      expect(player.resumes, 1, reason: 'a playing state must actually start playback');
    });

    test('seeks to the synchronised position before resuming', () async {
      final player = FakeMusicPlayer();
      final clock = ClockSync()..applyServerTime(DateTime.now().millisecondsSinceEpoch);
      final controller = LiveMusicController(clock: clock, player: player);
      addTearDown(controller.dispose);

      // The server says the run began 30 s ago.
      await controller.applyState(state(startedAtMs: clock.nowMs - 30000, positionMs: 0));
      expect(player.seeks, isNotEmpty);
      final target = player.seeks.last.inMilliseconds;
      expect(target, greaterThanOrEqualTo(29500));
      expect(target, lessThanOrEqualTo(31000));
      // seek must happen BEFORE resume so the first audible sample is correct.
      expect(player.calls.indexOf('seek'), lessThan(player.calls.indexOf('resume')));
    });

    test('a paused state seeks and pauses instead of resuming', () async {
      final player = FakeMusicPlayer();
      final controller = LiveMusicController(player: player);
      addTearDown(controller.dispose);

      await controller.applyState(state(
        startedAtMs: DateTime.now().millisecondsSinceEpoch - 5000,
        positionMs: 12000,
        playing: false,
      ));
      expect(player.pauses, 1);
      expect(player.resumes, 0);
      expect(player.seeks.last.inMilliseconds, greaterThanOrEqualTo(12000));
    });

    test('a new track re-opens the source; a volume change does not', () async {
      final player = FakeMusicPlayer();
      final controller = LiveMusicController(player: player);
      addTearDown(controller.dispose);

      await controller.applyState(state(url: '/a.mp3', volume: 1));
      expect(player.sources, ['/a.mp3']);

      // Same URL, same anchor, lower volume: no re-open, no re-seek.
      final current = controller.state!;
      final seeksBefore = player.seeks.length;
      await controller.applyState(state(
        url: '/a.mp3',
        volume: 0.2,
        startedAtMs: current.startedAtMs,
        positionMs: current.positionMs,
      ));
      expect(player.sources, ['/a.mp3'], reason: 'a volume slider must not restart the song');
      expect(player.seeks.length, seeksBefore);

      // Different URL ⇒ new source.
      await controller.applyState(state(url: '/b.mp3'));
      expect(player.sources, ['/a.mp3', '/b.mp3']);
    });

    test('progress is null when the duration is unknown, and clamped otherwise', () async {
      final controller = LiveMusicController(player: FakeMusicPlayer());
      addTearDown(controller.dispose);

      await controller.applyState(state(durationMs: 0));
      expect(controller.progress, isNull, reason: 'the UI shows an indeterminate bar');

      await controller.applyState(state(durationMs: 100000, startedAtMs: 0, positionMs: 0));
      // Anchored at epoch 0 ⇒ effectively "at the end"; must clamp to 1.0.
      expect(controller.progress, 1.0);
    });

    test('a null state clears the track', () async {
      final player = FakeMusicPlayer();
      final controller = LiveMusicController(player: player);
      addTearDown(controller.dispose);
      await controller.applyState(state());
      expect(controller.hasTrack, isTrue);
      await controller.applyState(null);
      expect(controller.hasTrack, isFalse);
      expect(controller.state, isNull);
      expect(player.stops, greaterThanOrEqualTo(1));
    });

    test('local volume and enable are per-device and clamped', () async {
      final player = FakeMusicPlayer();
      final controller = LiveMusicController(player: player);
      addTearDown(controller.dispose);
      await controller.applyState(state());

      await controller.setLocalVolume(0.5);
      expect(controller.localVolume, closeTo(0.5, 1e-9));
      expect(player.volumes.last, closeTo(0.5, 1e-9), reason: 'the local multiplier reaches the player');

      await controller.setLocalVolume(5);
      expect(controller.localVolume, 1.0);
      expect(player.volumes.last, closeTo(1.0, 1e-9));

      await controller.setLocalVolume(-2);
      expect(controller.localVolume, 0.0);

      // Muting this device silences the player without any server call.
      await controller.setEnabled(false);
      expect(controller.isEnabled, isFalse);
      expect(player.volumes.last, 0.0, reason: 'disabled means silence on this device only');

      // Re-enabling restores exactly the local level that was set before.
      await controller.setLocalVolume(0.5);
      await controller.setEnabled(true);
      expect(controller.isEnabled, isTrue);
      expect(player.volumes.last, closeTo(0.5, 1e-9));
    });

    test('a dead source is swallowed, never thrown at the room', () async {
      final player = FakeMusicPlayer()..fail = true;
      final controller = LiveMusicController(player: player);
      addTearDown(controller.dispose);
      // The whole point: a bad URL / unsupported codec must not take the room
      // down — the DJ's UI still shows the track, only local playback fails.
      await expectLater(controller.applyState(state()), completes);
      expect(controller.hasTrack, isTrue, reason: 'state is still shown even when playback fails');
    });

    test('ducking is reversible', () async {
      final controller = LiveMusicController(player: FakeMusicPlayer());
      addTearDown(controller.dispose);
      await controller.applyState(state());
      await controller.setDucked(true);
      expect(controller.isDucked, isTrue);
      await controller.setDucked(false);
      expect(controller.isDucked, isFalse);
    });

    test('dispose is safe to call twice and disposes the player once', () async {
      final player = FakeMusicPlayer();
      final controller = LiveMusicController(player: player);
      await controller.applyState(state(playing: true));
      controller.dispose();
      // A second dispose must be a no-op, not a "ChangeNotifier used after
      // dispose" crash: the room controller can dispose twice on a fast pop.
      expect(controller.dispose, returnsNormally);
      expect(controller.isDisposed, isTrue);
      expect(player.disposes, 1);
    });

    test('applyState after dispose is ignored instead of throwing', () async {
      final controller = LiveMusicController(player: FakeMusicPlayer());
      controller.dispose();
      await expectLater(controller.applyState(state()), completes);
      expect(controller.hasTrack, isFalse);
    });

    test('local toggles after dispose do not throw', () async {
      final controller = LiveMusicController(player: FakeMusicPlayer());
      controller.dispose();
      await expectLater(controller.setLocalVolume(0.5), completes);
      await expectLater(controller.setEnabled(false), completes);
      await expectLater(controller.setDucked(true), completes);
      await expectLater(controller.setEnabledAndApply(true), completes);
    });
  });
}
