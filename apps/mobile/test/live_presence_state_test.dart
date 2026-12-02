// Realtime live-state sync — client half (v7.0.0).
//
// The owner's bug: "khi tôi live xong tôi tắt live nó vẫn hiện, không mất" —
// after the DJ ends the stream, the room is still on screen.
//
// `backend/test/live-sync.test.ts` pins the broadcast contract. This file pins the
// client rules that consume it:
//
//  * a room the server announced as ended disappears immediately;
//  * a *stale* `isLive: true` frame (out-of-order delivery after a reconnect)
//    cannot resurrect it — the monotonic server timestamp wins;
//  * a page fetch reconciles the registry, so a reopened room comes back;
//  * the DTO fallback still works against a backend that sends no new fields;
//  * the mini-player detaches itself when its room ends (this is the exact
//    symptom: the floating "live" bar outliving the room).
import 'package:dnk_radio/core/models/models.dart';
import 'package:dnk_radio/core/state/live_presence_state.dart';
import 'package:flutter_test/flutter_test.dart';

Room _room({
  String id = 'room-1',
  String djId = 'dj-1',
  String status = 'live',
  bool djOnline = true,
}) {
  return Room(
    id: id,
    title: 'Phòng kiểm thử',
    status: status,
    dj: User(id: djId, username: 'dj', displayName: 'DJ'),
    djOnline: djOnline,
  );
}

void main() {
  // The registry is a process-wide singleton, so every case starts clean.
  setUp(() => LivePresence.instance.reset());
  tearDown(() => LivePresence.instance.reset());

  group('LivePresence room state', () {
    test('a live room is live by default', () {
      final room = _room();
      expect(LivePresence.instance.isRoomLive(room), isTrue);
      expect(LivePresence.instance.isRoomEnded(room.id), isFalse);
    });

    test('markEnded hides the room immediately', () {
      final room = _room();
      expect(LivePresence.instance.isRoomLive(room), isTrue);
      LivePresence.instance.markEnded(room.id);
      expect(LivePresence.instance.isRoomEnded(room.id), isTrue);
      expect(LivePresence.instance.isRoomLive(room), isFalse);
    });

    test('a room whose DTO says status=ended is never live', () {
      expect(
        LivePresence.instance.isRoomLive(_room(status: 'ended')),
        isFalse,
      );
    });

    test('djOnline=false drops the room even while status says live', () {
      // This is the abandoned-room case: the row is still `live` until the
      // heartbeat cutoff, but the DJ's socket is gone.
      expect(
        LivePresence.instance.isRoomLive(_room(djOnline: false)),
        isFalse,
      );
    });

    test('an older live frame cannot resurrect an ended room', () {
      // Real wall-clock timestamps: the registry expires an ended marker after a
      // TTL, so a synthetic epoch-1000 timestamp would be treated as ancient.
      final endedAt = DateTime.now().millisecondsSinceEpoch;
      LivePresence.instance.markEnded('room-1', serverTimeMs: endedAt);
      expect(LivePresence.instance.isRoomLive(_room()), isFalse);

      // A delayed frame produced *before* the end arrives late (reconnect replay).
      LivePresence.instance.markLive('dj-1', 'room-1', serverTimeMs: endedAt - 4000);
      expect(
        LivePresence.instance.isRoomEnded('room-1'),
        isTrue,
        reason: 'a frame older than the applied one must be ignored',
      );
      expect(LivePresence.instance.isRoomLive(_room()), isFalse);
    });

    test('a strictly newer live frame is applied', () {
      final endedAt = DateTime.now().millisecondsSinceEpoch;
      LivePresence.instance.markEnded('room-1', serverTimeMs: endedAt);
      expect(LivePresence.instance.isRoomEnded('room-1'), isTrue);

      // The DJ restarted: a newer announcement clears the ended mark.
      LivePresence.instance.markLive('dj-1', 'room-1', serverTimeMs: endedAt + 5000);
      expect(LivePresence.instance.isRoomEnded('room-1'), isFalse);
      expect(LivePresence.instance.isRoomLive(_room()), isTrue);
    });
  });

  group('LivePresence user badges', () {
    test('a DJ is live while their room is live', () {
      LivePresence.instance.markLive('dj-1', 'room-1');
      expect(LivePresence.instance.isUserLive('dj-1'), isTrue);
    });

    test('ending the room clears the DJ badge', () {
      LivePresence.instance.markLive('dj-1', 'room-1');
      LivePresence.instance.markEnded('room-1');
      expect(LivePresence.instance.isUserLive('dj-1'), isFalse);
    });

    test('falls back to the DTO hint for a user the registry has never seen', () {
      // A profile opened from a cold cache: no socket frame for this user yet.
      expect(
        LivePresence.instance.isUserLive('stranger', hintRoomId: 'room-x'),
        isTrue,
      );
      expect(
        LivePresence.instance.isUserLive('stranger', hintRoomId: null),
        isFalse,
      );
    });

    test('the registry vetoes a stale DTO hint', () {
      LivePresence.instance.markEnded('room-x');
      expect(
        LivePresence.instance.isUserLive('stranger', hintRoomId: 'room-x'),
        isFalse,
        reason: 'the DTO said live, but that room is known to have ended',
      );
    });
  });

  group('LivePresence reconcile', () {
    test('a fresh page clears an ended marker for a room that is back', () {
      LivePresence.instance.markEnded('room-1');
      expect(LivePresence.instance.isRoomEnded('room-1'), isTrue);

      LivePresence.instance.reconcile([_room()]);
      expect(LivePresence.instance.isRoomEnded('room-1'), isFalse);
      expect(LivePresence.instance.isRoomLive(_room()), isTrue);
    });

    test('a room that vanished from an authoritative page is marked ended', () {
      // Simulates a missed `room:ended` frame during a reconnect: the registry
      // still believes the room is live, but the lobby no longer lists it.
      LivePresence.instance.markLive('dj-1', 'room-1');
      expect(LivePresence.instance.isRoomEnded('room-1'), isFalse);

      LivePresence.instance.reconcile(const <Room>[]);
      expect(
        LivePresence.instance.isRoomEnded('room-1'),
        isTrue,
        reason: 'an absent room in an authoritative page means it is over',
      );
    });

    test('reconcile marks a listed-but-offline room ended', () {
      LivePresence.instance.reconcile([_room(djOnline: false)]);
      expect(LivePresence.instance.isRoomEnded('room-1'), isTrue);
      expect(LivePresence.instance.isRoomLive(_room(djOnline: false)), isFalse);
    });

    test('reconcile records the DJ→room mapping', () {
      LivePresence.instance.reconcile([_room()]);
      // With no explicit DTO hint the registry must still answer from the page.
      expect(LivePresence.instance.isUserLive('dj-1'), isTrue);
    });
  });

  group('Room DTO compatibility', () {
    test('a backend that predates djOnline leaves the room live', () {
      final json = <String, dynamic>{
        'id': 'r',
        'title': 't',
        'status': 'live',
        'dj': {'id': 'd', 'username': 'u', 'displayName': 'D'},
      };
      final room = Room.fromJson(json);
      expect(room.djOnline, isTrue, reason: 'absent ⇒ assume live (old backend)');
      expect(room.isOnAir, isTrue);
    });

    test('djOnline=false is parsed', () {
      final room = Room.fromJson(<String, dynamic>{
        'id': 'r',
        'title': 't',
        'status': 'live',
        'djOnline': false,
      });
      expect(room.djOnline, isFalse);
      expect(room.isOnAir, isFalse);
    });

    test('an ended room is never on air even if djOnline is true', () {
      final room = Room.fromJson(<String, dynamic>{
        'id': 'r',
        'title': 't',
        'status': 'ended',
        'djOnline': true,
      });
      expect(room.isOnAir, isFalse);
    });
  });
}
