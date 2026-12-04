import 'dart:async';
import 'dart:convert';

import 'package:dnk_radio/core/api/api_client.dart';
import 'package:dnk_radio/core/api/api_exception.dart';
import 'package:dnk_radio/core/api/clock_sync.dart';
import 'package:dnk_radio/core/api/socket_client.dart';
import 'package:dnk_radio/core/app_services.dart';
import 'package:dnk_radio/core/config/feature_flags.dart';
import 'package:dnk_radio/core/models/models.dart';
import 'package:dnk_radio/core/router/routes.dart';
import 'package:dnk_radio/core/state/app_settings.dart';
import 'package:dnk_radio/core/state/auth_state.dart';
import 'package:dnk_radio/core/state/connectivity_state.dart';
import 'package:dnk_radio/core/state/mini_player.dart';
import 'package:dnk_radio/core/storage/local_store.dart';
import 'package:dnk_radio/features/gift/vap_pag_gift_queue.dart';
import 'package:dnk_radio/features/live/live_pro_api.dart';
import 'package:dnk_radio/features/live/live_room_controller.dart';
import 'package:dnk_radio/features/live/widgets/room_share_sheet.dart';
import 'package:dnk_radio/features/social/decree147_gate.dart';
import 'package:dnk_radio/features/wallet/topup_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeSocketClient extends SocketClient {
  _FakeSocketClient() : super(clock: ClockSync());

  final List<({String event, dynamic data})> emitted =
      <({String event, dynamic data})>[];
  final Map<String, StreamController<Map<String, dynamic>>> _mapStreams =
      <String, StreamController<Map<String, dynamic>>>{};
  final StreamController<void> _authStream = StreamController<void>.broadcast();
  final StreamController<SocketStatus> _statusStream =
      StreamController<SocketStatus>.broadcast();

  bool connected = true;

  @override
  bool get isConnected => connected;

  @override
  Future<void> connect(String token) async {}

  @override
  void disconnect() {}

  @override
  Stream<void> get authenticated => _authStream.stream;

  @override
  Stream<SocketStatus> get statusStream => _statusStream.stream;

  @override
  Stream<Map<String, dynamic>> onMap(String event) => _mapStreams
      .putIfAbsent(event, () => StreamController<Map<String, dynamic>>.broadcast())
      .stream;

  @override
  void emit(String event, [dynamic data]) {
    emitted.add((event: event, data: data));
  }

  void push(String event, Map<String, dynamic> payload) {
    _mapStreams[event]?.add(payload);
  }

  void pushAuthenticated() => _authStream.add(null);

  @override
  void dispose() {
    for (final c in _mapStreams.values) {
      unawaited(c.close());
    }
    _mapStreams.clear();
    unawaited(_authStream.close());
    unawaited(_statusStream.close());
    super.dispose();
  }
}

class _RecordedHttp {
  _RecordedHttp(this.method, this.uri, this.body);

  final String method;
  final Uri uri;
  final String body;
}

User _makeUser({
  required String id,
  required String displayName,
  String role = 'user',
  String? avatarUrl,
}) {
  return User(
    id: id,
    username: id,
    displayName: displayName,
    role: role,
    avatarUrl: avatarUrl,
  );
}

Map<String, dynamic> _roomJson({
  String id = 'room-1',
  String djId = 'dj-1',
  String djName = 'DJ Đêm Khuya',
  List<String> managerIds = const <String>[],
  List<Map<String, dynamic>>? seats,
}) {
  return <String, dynamic>{
    'id': id,
    'title': 'Radio Chữa Lành',
    'topic': 'chua_lanh',
    'status': 'live',
    'maxListeners': 50,
    'listenerCount': 12,
    'likeTotal': 40,
    'managerIds': managerIds,
    'dj': <String, dynamic>{
      'id': djId,
      'username': djId,
      'displayName': djName,
      'role': 'user',
    },
    'seats': seats ??
        <Map<String, dynamic>>[
          <String, dynamic>{'index': 0, 'state': 'empty'},
          <String, dynamic>{'index': 1, 'state': 'empty'},
          <String, dynamic>{'index': 2, 'state': 'empty'},
        ],
  };
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<
      ({
        LocalStore store,
        AppSettings settings,
        ApiClient api,
        _FakeSocketClient socket,
        AuthState auth,
        MiniPlayerState miniPlayer,
        List<_RecordedHttp> requests,
      })>
  createHarness({
    Future<http.Response> Function(http.Request request)? responder,
    User? signedInUser,
  }) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final store = await LocalStore.open();
    final settings = AppSettings(store);
    await settings.load();
    final requests = <_RecordedHttp>[];
    final mockClient = MockClient((request) async {
      requests.add(_RecordedHttp(request.method, request.url, request.body));
      if (responder != null) return responder(request);
      return http.Response(jsonEncode(<String, dynamic>{'ok': true}), 200);
    });
    final api = ApiClient(
      baseUrl: 'https://api.dnkradio.test',
      store: store,
      clock: ClockSync(),
      httpClient: mockClient,
    );
    api.applySession(accessToken: 'test-token', refreshToken: 'test-refresh');
    final socket = _FakeSocketClient();
    final auth = AuthState(
      api: api,
      socket: socket,
      store: store,
      settings: settings,
    );
    if (signedInUser != null) {
      await auth.applyUser(signedInUser);
    }
    final miniPlayer = MiniPlayerState();
    return (
      store: store,
      settings: settings,
      api: api,
      socket: socket,
      auth: auth,
      miniPlayer: miniPlayer,
      requests: requests,
    );
  }

  group('Item 1 — Queue approve/skip REST paths', () {
    test('approveQueue and skipQueue call /api/v1/rooms/queue/:entryId/approve|skip without roomId', () async {
      final h = await createHarness(
        responder: (req) async => http.Response(
          jsonEncode(<String, dynamic>{'ok': true, 'items': const []}),
          200,
        ),
      );
      addTearDown(h.socket.dispose);
      addTearDown(h.auth.dispose);

      final proApi = LiveProApi(h.api, 'room-abc');
      await proApi.approveQueueEntry('entry-77');
      await proApi.skipQueueEntry('entry-88');

      expect(h.requests.length, 2);
      expect(h.requests[0].method, 'POST');
      expect(h.requests[0].uri.path, '/api/v1/rooms/queue/entry-77/approve');
      expect(h.requests[0].uri.path, isNot(contains('room-abc')));

      expect(h.requests[1].method, 'POST');
      expect(h.requests[1].uri.path, '/api/v1/rooms/queue/entry-88/skip');
      expect(h.requests[1].uri.path, isNot(contains('room-abc')));
    });
  });

  group('Item 2 & 3 — room:kicked, seat:removed, and MiniPlayer leave cleanup', () {
    test('room:kicked marks kicked state, clears seat, detaches mini-player, and stops audio cleanly', () async {
      final me = _makeUser(id: 'u-listener', displayName: 'Khách 1');
      final h = await createHarness(signedInUser: me);
      final controller = LiveRoomController(
        args: const LiveRoomArgs(roomId: 'room-1'),
        api: h.api,
        socket: h.socket,
        auth: h.auth,
        settings: h.settings,
        miniPlayer: h.miniPlayer,
      );
      h.miniPlayer.attach(controller);
      addTearDown(() {
        controller.dispose();
        h.socket.dispose();
        h.auth.dispose();
      });

      h.socket.push('room:snapshot', <String, dynamic>{
        'room': _roomJson(
          seats: <Map<String, dynamic>>[
            <String, dynamic>{
              'index': 0,
              'state': 'occupied',
              'user': <String, dynamic>{
                'id': 'u-listener',
                'username': 'u-listener',
                'displayName': 'Khách 1',
              },
            },
          ],
        ),
        'messages': const <Map<String, dynamic>>[],
      });
      await Future<void>.delayed(Duration.zero);
      expect(controller.mySeatIndex, 0);

      h.socket.push('room:kicked', <String, dynamic>{
        'roomId': 'room-1',
        'reason': 'Vi phạm nội quy phòng',
        'by': 'dj-1',
        'banned': true,
      });
      await Future<void>.delayed(Duration.zero);

      expect(controller.wasKicked, isTrue);
      expect(controller.kickedBanned, isTrue);
      expect(controller.kickedReason, 'Vi phạm nội quy phòng');
      expect(controller.isEnded, isTrue);
      expect(controller.endMessage, contains('Bạn đã bị mời ra khỏi phòng'));
      expect(controller.endMessage, contains('Vi phạm nội quy phòng'));
      expect(controller.mySeatIndex, -1);
      expect(h.miniPlayer.hasSession, isFalse);
      expect(h.socket.emitted.any((e) => e.event == 'room:leave'), isTrue);
      expect(controller.isClosed, isTrue);
    });

    test('seat:removed for myId clears mySeatIndex immediately', () async {
      final me = _makeUser(id: 'u-guest', displayName: 'Khách 2');
      final h = await createHarness(signedInUser: me);
      final controller = LiveRoomController(
        args: const LiveRoomArgs(roomId: 'room-1'),
        api: h.api,
        socket: h.socket,
        auth: h.auth,
        settings: h.settings,
        miniPlayer: h.miniPlayer,
      );
      addTearDown(() {
        controller.dispose();
        h.socket.dispose();
        h.auth.dispose();
      });

      h.socket.push('room:snapshot', <String, dynamic>{
        'room': _roomJson(
          seats: <Map<String, dynamic>>[
            <String, dynamic>{
              'index': 1,
              'state': 'occupied',
              'user': <String, dynamic>{
                'id': 'u-guest',
                'username': 'u-guest',
                'displayName': 'Khách 2',
              },
            },
          ],
        ),
        'messages': const <Map<String, dynamic>>[],
      });
      await Future<void>.delayed(Duration.zero);
      expect(controller.mySeatIndex, 1);

      h.socket.push('seat:removed', <String, dynamic>{
        'roomId': 'room-1',
        'userId': 'u-guest',
        'seatIndex': 1,
      });
      await Future<void>.delayed(Duration.zero);

      expect(controller.mySeatIndex, -1);
      expect(controller.seats.firstWhere((s) => s.index == 1).state, 'empty');
    });

    test('MiniPlayerState.leaveRoom calls disposeSession and marks controller closed', () async {
      final me = _makeUser(id: 'u-mini', displayName: 'Mini Listener');
      final h = await createHarness(signedInUser: me);
      final controller = LiveRoomController(
        args: const LiveRoomArgs(roomId: 'room-1'),
        api: h.api,
        socket: h.socket,
        auth: h.auth,
        settings: h.settings,
        miniPlayer: h.miniPlayer,
      );
      h.miniPlayer.attach(controller);
      addTearDown(() {
        h.socket.dispose();
        h.auth.dispose();
      });

      await h.miniPlayer.leaveRoom();

      expect(h.miniPlayer.hasSession, isFalse);
      expect(controller.isClosed, isTrue);
    });
  });

  group('Item 4 — leaveSeat error safety', () {
    test('does not clear mySeatIndex when API throws, clears on success', () async {
      var shouldFail = true;
      final me = _makeUser(id: 'u-seat', displayName: 'Khách Ghế');
      final h = await createHarness(
        signedInUser: me,
        responder: (req) async {
          if (req.url.path.endsWith('/leave') && shouldFail) {
            return http.Response(
              jsonEncode(<String, dynamic>{
                'error': <String, dynamic>{
                  'code': 'INTERNAL_ERROR',
                  'message': 'Lỗi máy chủ',
                },
              }),
              500,
            );
          }
          return http.Response(jsonEncode(<String, dynamic>{'ok': true}), 200);
        },
      );
      final controller = LiveRoomController(
        args: const LiveRoomArgs(roomId: 'room-1'),
        api: h.api,
        socket: h.socket,
        auth: h.auth,
        settings: h.settings,
        miniPlayer: h.miniPlayer,
      );
      addTearDown(() {
        controller.dispose();
        h.socket.dispose();
        h.auth.dispose();
      });

      h.socket.push('room:snapshot', <String, dynamic>{
        'room': _roomJson(
          seats: <Map<String, dynamic>>[
            <String, dynamic>{
              'index': 2,
              'state': 'occupied',
              'user': <String, dynamic>{
                'id': 'u-seat',
                'username': 'u-seat',
                'displayName': 'Khách Ghế',
              },
            },
          ],
        ),
        'messages': const <Map<String, dynamic>>[],
      });
      await Future<void>.delayed(Duration.zero);
      expect(controller.mySeatIndex, 2);

      await controller.leaveSeat();
      expect(
        controller.mySeatIndex,
        2,
        reason: 'Seat index must stay intact when leaveSeat API fails',
      );

      shouldFail = false;
      await controller.leaveSeat();
      expect(controller.mySeatIndex, -1);
    });
  });

  group('Item 5 — Chat 150-line ring buffer and room:resync dedupe', () {
    test('caps chat buffer at 150 lines and merges room:resync without duplicates', () async {
      final me = _makeUser(id: 'u-chat', displayName: 'Thính Giả');
      final h = await createHarness(signedInUser: me);
      final controller = LiveRoomController(
        args: const LiveRoomArgs(roomId: 'room-1'),
        api: h.api,
        socket: h.socket,
        auth: h.auth,
        settings: h.settings,
        miniPlayer: h.miniPlayer,
      );
      addTearDown(() {
        controller.dispose();
        h.socket.dispose();
        h.auth.dispose();
      });

      // Push 180 messages — buffer must strictly cap at 150 (GEMNI.md §3).
      for (var i = 0; i < 180; i++) {
        h.socket.push('chat:message', <String, dynamic>{
          'roomId': 'room-1',
          'message': <String, dynamic>{
            'id': 'msg-$i',
            'roomId': 'room-1',
            'type': 'text',
            'text': 'Tin nhắn #$i',
            'createdAt': DateTime.fromMillisecondsSinceEpoch(1700000000000 + i * 1000)
                .toUtc()
                .toIso8601String(),
            'user': <String, dynamic>{
              'id': 'u-other',
              'username': 'other',
              'displayName': 'Người nghe',
            },
          },
        });
      }
      await Future<void>.delayed(Duration.zero);

      expect(controller.messages.length, 150);
      expect(controller.messages.first.id, 'msg-30');
      expect(controller.messages.last.id, 'msg-179');

      // Reconnect snapshot returns messages: [] — must NOT wipe local messages.
      h.socket.push('room:snapshot', <String, dynamic>{
        'room': _roomJson(),
        'messages': const <Map<String, dynamic>>[],
        'serverTimeMs': 1700000200000,
      });
      await Future<void>.delayed(Duration.zero);
      expect(controller.messages.length, 150);

      // room:resync contains an already-seen ID (msg-179) + 1 unseen ID (msg-180).
      h.socket.push('room:resync', <String, dynamic>{
        'roomId': 'room-1',
        'serverTimeMs': 1700000205000,
        'messages': <Map<String, dynamic>>[
          <String, dynamic>{
            'id': 'msg-179',
            'roomId': 'room-1',
            'type': 'text',
            'text': 'Tin nhắn #179',
            'user': <String, dynamic>{
              'id': 'u-other',
              'username': 'other',
              'displayName': 'Người nghe',
            },
          },
          <String, dynamic>{
            'id': 'msg-180',
            'roomId': 'room-1',
            'type': 'text',
            'text': 'Tin nhắn sau khi kết nối lại',
            'user': <String, dynamic>{
              'id': 'u-other',
              'username': 'other',
              'displayName': 'Người nghe',
            },
          },
        ],
      });
      await Future<void>.delayed(Duration.zero);

      expect(controller.messages.length, 150);
      expect(controller.messages.where((m) => m.id == 'msg-179').length, 1);
      expect(controller.messages.last.id, 'msg-180');
      expect(controller.messages.first.id, 'msg-31');
    });
  });

  group('Item 6 — gift:vap_pag sender parsing, eventId dedupe, and no duplicate image comments', () {
    test('parses flat and nested sender without falling back to myId, and dedupes eventId', () async {
      final me = _makeUser(id: 'u-me', displayName: 'Tôi');
      final h = await createHarness(signedInUser: me);
      final controller = LiveRoomController(
        args: const LiveRoomArgs(roomId: 'room-1'),
        api: h.api,
        socket: h.socket,
        auth: h.auth,
        settings: h.settings,
        miniPlayer: h.miniPlayer,
      );
      addTearDown(() {
        controller.dispose();
        h.socket.dispose();
        h.auth.dispose();
      });

      final playedVap = <VapPagGiftPlayRequest>[];
      final playedPag = <VapPagGiftPlayRequest>[];
      void captureVap() {
        final active = controller.vapPagGiftQueue.activeVapGift.value;
        if (active != null && (playedVap.isEmpty || playedVap.last.eventId != active.eventId)) {
          playedVap.add(active);
        }
      }
      void capturePag() {
        final active = controller.vapPagGiftQueue.activePagSticker.value;
        if (active != null && (playedPag.isEmpty || playedPag.last.eventId != active.eventId)) {
          playedPag.add(active);
        }
      }
      controller.vapPagGiftQueue.activeVapGift.addListener(captureVap);
      controller.vapPagGiftQueue.activePagSticker.addListener(capturePag);

      // 1) Nested sender object + eventId -> should NOT fall back to myId ('u-me').
      controller.enqueueVapPagPayloadForTest(<String, dynamic>{
        'eventId': 'evt-100',
        'giftCode': 'sieu_xe_neon',
        'giftName': 'Siêu xe Neon',
        'renderer': 'vap',
        'sender': <String, dynamic>{
          'id': 'u-vip-9',
          'displayName': 'Đại Gia 9',
          'avatarUrl': 'https://cdn.test/vip9.jpg',
        },
        'count': 1,
      });
      // Same eventId arrives via socket broadcast -> MUST be deduped!
      h.socket.push('gift:vap_pag', <String, dynamic>{
        'roomId': 'room-1',
        'eventId': 'evt-100',
        'giftCode': 'sieu_xe_neon',
        'giftName': 'Siêu xe Neon',
        'renderer': 'vap',
        'sender': <String, dynamic>{
          'id': 'u-vip-9',
          'displayName': 'Đại Gia 9',
        },
      });
      await Future<void>.delayed(Duration.zero);

      expect(playedVap.length, 1);
      expect(playedVap.first.eventId, 'evt-100');
      expect(playedVap.first.senderId, 'u-vip-9');
      expect(playedVap.first.senderDisplayName, 'Đại Gia 9');
      expect(playedVap.first.senderAvatarUrl, 'https://cdn.test/vip9.jpg');
      expect(controller.vapPagGiftQueue.pendingVapCount, 0);

      controller.vapPagGiftQueue.completeCurrentVap();

      // 2) Flat sender fields without sender map (PAG channel).
      h.socket.push('gift:vap_pag', <String, dynamic>{
        'roomId': 'room-1',
        'eventId': 'evt-101',
        'giftCode': 'hoa_hong',
        'giftName': 'Hoa Hồng',
        'renderer': 'pag',
        'senderId': 'u-flat-2',
        'senderName': 'Fan Cứng',
        'senderAvatar': 'https://cdn.test/fan.jpg',
      });
      await Future<void>.delayed(Duration.zero);

      expect(playedPag.length, 1);
      expect(playedPag.last.senderId, 'u-flat-2');
      expect(playedPag.last.senderDisplayName, 'Fan Cứng');

      // 3) Missing sender completely -> must NEVER fall back to myId ('u-me').
      h.socket.push('gift:vap_pag', <String, dynamic>{
        'roomId': 'room-1',
        'eventId': 'evt-102',
        'giftCode': 'hoa_hong',
        'giftName': 'Hoa Hồng',
        'renderer': 'pag',
      });
      await Future<void>.delayed(Duration.zero);

      expect(playedPag.length, 2);
      expect(playedPag.last.senderId, isNot('u-me'));
      expect(playedPag.last.senderDisplayName, 'Thính giả');

      controller.vapPagGiftQueue.activeVapGift.removeListener(captureVap);
      controller.vapPagGiftQueue.activePagSticker.removeListener(capturePag);
    });

    test('chat:image_comment does not append a duplicate bubble when chat:message arrives', () async {
      final me = _makeUser(id: 'u-viewer', displayName: 'Người Xem');
      final h = await createHarness(signedInUser: me);
      final controller = LiveRoomController(
        args: const LiveRoomArgs(roomId: 'room-1'),
        api: h.api,
        socket: h.socket,
        auth: h.auth,
        settings: h.settings,
        miniPlayer: h.miniPlayer,
      );
      addTearDown(() {
        controller.dispose();
        h.socket.dispose();
        h.auth.dispose();
      });

      h.socket.push('chat:message', <String, dynamic>{
        'roomId': 'room-1',
        'message': <String, dynamic>{
          'id': 'img-msg-1',
          'roomId': 'room-1',
          'type': 'image',
          'imageUrl': 'https://r2.test/comment.webp',
          'user': <String, dynamic>{
            'id': 'u-other',
            'username': 'other',
            'displayName': 'Bạn A',
          },
        },
      });
      h.socket.push('chat:image_comment', <String, dynamic>{
        'roomId': 'room-1',
        'userId': 'u-other',
        'displayName': 'Bạn A',
        'imageUrl': 'https://r2.test/comment.webp',
      });
      await Future<void>.delayed(Duration.zero);

      expect(controller.messages.length, 1);
      expect(controller.messages.first.id, 'img-msg-1');
    });
  });

  group('Item 7 — saveCurrentRoomCast never fabricates fake CDN URLs', () {
    test('rejects blank audioUrl and forwards only a real uploaded audioUrl', () async {
      final me = _makeUser(id: 'dj-1', displayName: 'DJ');
      final h = await createHarness(
        signedInUser: me,
        responder: (req) async => http.Response(
          jsonEncode(<String, dynamic>{'id': 'cast-1', 'ok': true}),
          200,
        ),
      );
      final controller = LiveRoomController(
        args: const LiveRoomArgs(roomId: 'room-1', isHost: true),
        api: h.api,
        socket: h.socket,
        auth: h.auth,
        settings: h.settings,
        miniPlayer: h.miniPlayer,
      );
      addTearDown(() {
        controller.dispose();
        h.socket.dispose();
        h.auth.dispose();
      });

      final rejected = await controller.saveCurrentRoomCast(audioUrl: '   ');
      expect(rejected, isFalse);
      expect(h.requests, isEmpty);

      final saved = await controller.saveCurrentRoomCast(
        audioUrl: 'https://r2.dnkradio.app/uploads/real-recording.m4a',
        durationMs: 60000,
      );
      expect(saved, isTrue);
      expect(h.requests.length, 1);
      final body = jsonDecode(h.requests.first.body) as Map<String, dynamic>;
      expect(body['audioUrl'], 'https://r2.dnkradio.app/uploads/real-recording.m4a');
      expect(body['audioUrl'], isNot(contains('cdn.dnkradio.vn/casts')));
    });
  });

  group('Item 8 — Decree 147 precision', () {
    test('isDecree147Error matches only 403 carrying details.decree147', () {
      final decreeErr = ApiException(
        code: 'PHONE_VERIFICATION_REQUIRED',
        message: 'Cần xác thực SĐT',
        statusCode: 403,
        details: const <String, dynamic>{'decree147': true, 'reason': 'PHONE_REQUIRED'},
      );
      final plain403 = ApiException(
        code: 'FORBIDDEN',
        message: 'Không có quyền',
        statusCode: 403,
      );
      final non403WithDetails = ApiException(
        code: 'BAD_REQUEST',
        message: 'Lỗi',
        statusCode: 400,
        details: const <String, dynamic>{'decree147': true},
      );

      expect(isDecree147Error(decreeErr), isTrue);
      expect(isDecree147Error(plain403), isFalse);
      expect(isDecree147Error(non403WithDetails), isFalse);
    });

    test('socket error with details.decree147 emits on controller.decree147Required only', () async {
      final me = _makeUser(id: 'u-unverified', displayName: 'Chưa xác thực');
      final h = await createHarness(signedInUser: me);
      final controller = LiveRoomController(
        args: const LiveRoomArgs(roomId: 'room-1'),
        api: h.api,
        socket: h.socket,
        auth: h.auth,
        settings: h.settings,
        miniPlayer: h.miniPlayer,
      );
      addTearDown(() {
        controller.dispose();
        h.socket.dispose();
        h.auth.dispose();
      });

      final events = <ApiException>[];
      final sub = controller.decree147Required.listen(events.add);
      addTearDown(sub.cancel);

      // Plain socket error -> must NOT emit on decree147Required.
      h.socket.push('error', <String, dynamic>{
        'code': 'RATE_LIMITED',
        'message': 'Gửi quá nhanh',
      });
      // Decree 147 socket error -> MUST emit.
      h.socket.push('error', <String, dynamic>{
        'code': 'PHONE_VERIFICATION_REQUIRED',
        'message': 'Cần xác thực số điện thoại Việt Nam',
        'details': <String, dynamic>{'decree147': true},
      });
      await Future<void>.delayed(Duration.zero);

      expect(events.length, 1);
      expect(events.first.statusCode, 403);
      expect(isDecree147Error(events.first), isTrue);
    });
  });

  group('Item 9 — Room Managers & Zero Admin Footprint', () {
    test('canModerate grants DJ and managers only, never role=admin; managers cannot moderate DJ or peers', () async {
      // User with role='admin' who is neither DJ nor manager must have ZERO moderation power.
      final adminViewer = _makeUser(id: 'u-staff', displayName: 'Staff', role: 'admin');
      final hAdmin = await createHarness(signedInUser: adminViewer);
      final ctrlAdmin = LiveRoomController(
        args: const LiveRoomArgs(roomId: 'room-1'),
        api: hAdmin.api,
        socket: hAdmin.socket,
        auth: hAdmin.auth,
        settings: hAdmin.settings,
        miniPlayer: hAdmin.miniPlayer,
      );
      addTearDown(() {
        ctrlAdmin.dispose();
        hAdmin.socket.dispose();
        hAdmin.auth.dispose();
      });
      hAdmin.socket.push('room:snapshot', <String, dynamic>{
        'room': _roomJson(djId: 'dj-1', managerIds: const <String>['u-mgr-1']),
        'messages': const <Map<String, dynamic>>[],
      });
      await Future<void>.delayed(Duration.zero);

      expect(ctrlAdmin.canModerate, isFalse);
      expect(ctrlAdmin.canModerateTarget('u-regular'), isFalse);

      // Room manager can moderate regular viewers, NOT DJ and NOT another manager.
      final manager = _makeUser(id: 'u-mgr-1', displayName: 'Quản lý 1');
      final hMgr = await createHarness(signedInUser: manager);
      final ctrlMgr = LiveRoomController(
        args: const LiveRoomArgs(roomId: 'room-1'),
        api: hMgr.api,
        socket: hMgr.socket,
        auth: hMgr.auth,
        settings: hMgr.settings,
        miniPlayer: hMgr.miniPlayer,
      );
      addTearDown(() {
        ctrlMgr.dispose();
        hMgr.socket.dispose();
        hMgr.auth.dispose();
      });
      hMgr.socket.push('room:snapshot', <String, dynamic>{
        'room': _roomJson(djId: 'dj-1', managerIds: const <String>['u-mgr-1', 'u-mgr-2']),
        'messages': const <Map<String, dynamic>>[],
      });
      await Future<void>.delayed(Duration.zero);

      expect(ctrlMgr.isManager, isTrue);
      expect(ctrlMgr.canModerate, isTrue);
      expect(ctrlMgr.canModerateTarget('u-regular'), isTrue);
      expect(ctrlMgr.canModerateTarget('dj-1'), isFalse);
      expect(ctrlMgr.canModerateTarget('u-mgr-2'), isFalse);
      expect(ctrlMgr.canModerateTarget('u-mgr-1'), isFalse);
    });

    test('appointRoomManager and removeRoomManager call expected endpoints and tolerate 404', () async {
      final h = await createHarness(
        responder: (req) async {
          if (req.method == 'DELETE') {
            return http.Response(
              jsonEncode(<String, dynamic>{
                'error': <String, dynamic>{'code': 'NOT_FOUND', 'message': 'Not found'},
              }),
              404,
            );
          }
          return http.Response(
            jsonEncode(<String, dynamic>{'managerIds': <String>['u-2']}),
            200,
          );
        },
      );
      addTearDown(h.socket.dispose);
      addTearDown(h.auth.dispose);

      final appointed = await h.api.appointRoomManager('room-1', 'u-2');
      expect(appointed, <String>['u-2']);
      expect(h.requests.first.method, 'POST');
      expect(h.requests.first.uri.path, '/api/v1/rooms/room-1/managers/u-2');

      final removedOn404 = await h.api.removeRoomManager('room-1', 'u-2');
      expect(removedOn404, isNull);
      expect(h.requests.last.method, 'DELETE');
      expect(h.requests.last.uri.path, '/api/v1/rooms/room-1/managers/u-2');
    });
  });

  group('Item 10, 11 & 12 — Home topic/sort, Upcoming Shows, Rankings, Share & Socket Events', () {
    test('ApiClient.rooms sends topic & sort query params and unifies LiveCategories', () async {
      final h = await createHarness(
        responder: (req) async => http.Response(
          jsonEncode(<String, dynamic>{'items': const [], 'nextCursor': null}),
          200,
        ),
      );
      addTearDown(h.socket.dispose);
      addTearDown(h.auth.dispose);

      await h.api.rooms(topic: 'bolero', sort: 'listeners', limit: 20);
      expect(h.requests.length, 1);
      final uri = h.requests.first.uri;
      expect(uri.path, '/api/v1/rooms');
      expect(uri.queryParameters['topic'], 'bolero');
      expect(uri.queryParameters['sort'], 'listeners');
      expect(uri.queryParameters['limit'], '20');

      final codes = LiveCategories.all.map((c) => c.code).toSet();
      expect(codes, containsAll(<String>['bolero', 'nhac_co_phong', 'chua_lanh', 'tam_su', 'acoustic']));
      expect(LiveCategories.byCode('Nhạc cổ phong')?.code, 'nhac_co_phong');
      expect(LiveCategories.byCode('Tâm sự đêm khuya')?.code, 'tam_su');
    });

    test('upcomingSchedules, djRankings, fanRankings, userTopFans call exact paths and tolerate 404', () async {
      final h = await createHarness(
        responder: (req) async => http.Response(
          jsonEncode(<String, dynamic>{
            'error': <String, dynamic>{'code': 'NOT_FOUND', 'message': 'Not found'},
          }),
          404,
        ),
      );
      addTearDown(h.socket.dispose);
      addTearDown(h.auth.dispose);

      expect(await h.api.upcomingSchedules(limit: 8), isEmpty);
      expect(await h.api.djRankings(period: 'week', limit: 20), isEmpty);
      expect(await h.api.fanRankings(period: 'month', limit: 20), isEmpty);
      expect(await h.api.userTopFans('dj-9', limit: 15), isEmpty);

      expect(h.requests[0].uri.path, '/api/v1/rooms/schedule/upcoming');
      expect(h.requests[1].uri.path, '/api/v1/rankings/djs');
      expect(h.requests[1].uri.queryParameters['period'], 'week');
      expect(h.requests[2].uri.path, '/api/v1/rankings/fans');
      expect(h.requests[2].uri.queryParameters['period'], 'month');
      expect(h.requests[3].uri.path, '/api/v1/users/dj-9/top-fans');
    });

    test('roomShareWebUrl / roomShareDeepLink and gift:combo / vip:upgraded socket events', () async {
      expect(
        roomShareWebUrl('https://dnkradio.app/', 'room-42'),
        'https://dnkradio.app/#/live/room-42',
      );
      expect(roomShareDeepLink('room-42'), 'dnkradio://live/room-42');

      final me = _makeUser(id: 'u-fan', displayName: 'Fan');
      final h = await createHarness(signedInUser: me);
      final controller = LiveRoomController(
        args: const LiveRoomArgs(roomId: 'room-42'),
        api: h.api,
        socket: h.socket,
        auth: h.auth,
        settings: h.settings,
        miniPlayer: h.miniPlayer,
      );
      addTearDown(() {
        controller.dispose();
        h.socket.dispose();
        h.auth.dispose();
      });

      h.socket.push('gift:combo', <String, dynamic>{
        'roomId': 'room-42',
        'comboId': 'cb-1',
        'comboSeq': 5,
        'giftCode': 'hoa_hong',
        'count': 5,
        'senderId': 'u-vip',
        'bonusMultiplier': 2,
      });
      h.socket.push('vip:upgraded', <String, dynamic>{
        'roomId': 'room-42',
        'userId': 'u-vip',
        'displayName': 'Đại Gia',
        'tier': 3,
        'points': 15000,
      });
      await Future<void>.delayed(Duration.zero);

      expect(controller.activeGiftCombo.value?.comboSeq, 5);
      expect(controller.activeGiftCombo.value?.bonusMultiplier, 2);
      expect(
        controller.messages.any((m) => (m.text ?? '').contains('thăng hạng VIP')),
        isTrue,
      );
    });
  });

  group('Item 13 — Wallet top-up safety when demoTopupEnabled is false', () {
    testWidgets('hides demo payment method and displays honest notice', (tester) async {
      const jsonHeaders = <String, String>{'content-type': 'application/json; charset=utf-8'};
      final me = _makeUser(id: 'u-wallet', displayName: 'Nguoi nap');
      final h = await createHarness(
        signedInUser: me,
        responder: (req) async {
          if (req.url.path == '/api/v1/wallet/packages') {
            return http.Response(
              jsonEncode(<String, dynamic>{
                'items': <Map<String, dynamic>>[
                  <String, dynamic>{
                    'id': 'pkg-1',
                    'name': 'Gói 100 Kim Cương',
                    'diamonds': 100,
                    'bonus': 10,
                    'priceVnd': 20000,
                    'priceLabel': '20.000đ',
                  },
                ],
              }),
              200,
              headers: jsonHeaders,
            );
          }
          if (req.url.path == '/api/v1/wallet/topup-options') {
            return http.Response(
              jsonEncode(<String, dynamic>{
                'demoTopupEnabled': false,
                'iapEnabled': false,
              }),
              200,
              headers: jsonHeaders,
            );
          }
          return http.Response(
            jsonEncode(<String, dynamic>{'ok': true}),
            200,
            headers: jsonHeaders,
          );
        },
      );
      final connectivity = ConnectivityState();
      final services = AppServices(
        store: h.store,
        settings: h.settings,
        api: h.api,
        socket: h.socket,
        miniPlayer: h.miniPlayer,
        flags: FeatureFlags(),
        connectivity: connectivity,
      );
      addTearDown(() {
        connectivity.dispose();
        h.socket.dispose();
        h.auth.dispose();
      });

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            Provider<AppServices>.value(value: services),
            ChangeNotifierProvider<AuthState>.value(value: h.auth),
          ],
          child: const MaterialApp(home: TopupPage()),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.text('Ví DNK (Thử nghiệm)'), findsNothing);
      expect(find.text('VNPay'), findsOneWidget);
      expect(
        find.textContaining('Thanh toán qua cửa hàng ứng dụng đang được hoàn thiện'),
        findsOneWidget,
      );

      // Opening the method picker must never list the disabled demo option.
      await tester.tap(find.text('VNPay'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Ví DNK (Thử nghiệm)'), findsNothing);
      expect(find.text('MoMo'), findsOneWidget);
    });
  });
}
