import 'dart:async';

import 'package:dnk_radio/core/api/api_client.dart';
import 'package:dnk_radio/core/api/api_exception.dart';
import 'package:dnk_radio/core/api/clock_sync.dart';
import 'package:dnk_radio/core/api/socket_client.dart';
import 'package:dnk_radio/core/models/models.dart';
import 'package:dnk_radio/core/state/app_settings.dart';
import 'package:dnk_radio/core/state/auth_state.dart';
import 'package:dnk_radio/core/state/live_presence_state.dart';
import 'package:dnk_radio/core/state/notifications_state.dart';
import 'package:dnk_radio/core/storage/local_store.dart';
import 'package:dnk_radio/features/chat/dm_api.dart';
import 'package:dnk_radio/features/chat/dm_inbox_state.dart';
import 'package:dnk_radio/features/notifications/notifications_page.dart';
import 'package:dnk_radio/features/settings/account_api.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _RecordedCall {
  _RecordedCall(this.method, this.path, this.body, this.query, this.auth);

  final String method;
  final String path;
  final Json? body;
  final Map<String, dynamic>? query;
  final bool auth;
}

class _FakeApiClient extends ApiClient {
  _FakeApiClient(LocalStore store) : super(store: store, clock: ClockSync());

  final List<_RecordedCall> rawCalls = <_RecordedCall>[];
  Future<AuthResult> Function(String identifier, String password)? onLogin;
  Future<Json> Function(
    String method,
    String path,
    Json? body,
    Map<String, dynamic>? query,
    bool auth,
  )?
  onRaw;
  Future<void> Function(List<String>? ids, bool all)? onMarkNotificationsRead;
  Future<Paged<AppNotification>> Function()? onNotifications;

  @override
  Future<int> syncTime() async => 0;

  @override
  Future<AuthResult> loginWithPassword({
    required String identifier,
    required String password,
  }) async {
    if (onLogin != null) return onLogin!(identifier, password);
    throw UnimplementedError('onLogin not configured');
  }

  @override
  Future<Json> raw(
    String method,
    String path, {
    Json? body,
    Map<String, dynamic>? query,
    bool auth = true,
  }) async {
    rawCalls.add(_RecordedCall(method, path, body, query, auth));
    if (onRaw != null) return onRaw!(method, path, body, query, auth);
    return <String, dynamic>{};
  }

  @override
  Future<Paged<AppNotification>> notifications({
    String? cursor,
    int limit = 30,
  }) async {
    if (onNotifications != null) return onNotifications!();
    return Paged.empty<AppNotification>();
  }

  @override
  Future<void> markNotificationsRead({List<String>? ids, bool all = false}) async {
    if (onMarkNotificationsRead != null) {
      return onMarkNotificationsRead!(ids, all);
    }
  }
}

class _FakeSocketClient extends SocketClient {
  _FakeSocketClient() : super(clock: ClockSync());

  final List<({String event, dynamic data})> emitted =
      <({String event, dynamic data})>[];
  final Map<String, StreamController<Map<String, dynamic>>> _mapStreams =
      <String, StreamController<Map<String, dynamic>>>{};
  final StreamController<void> _authStream = StreamController<void>.broadcast();
  final StreamController<SocketStatus> _statusStream =
      StreamController<SocketStatus>.broadcast();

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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<({LocalStore store, AppSettings settings, _FakeApiClient api, _FakeSocketClient socket})>
  createDeps() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final store = await LocalStore.open();
    final settings = AppSettings(store);
    await settings.load();
    final api = _FakeApiClient(store);
    final socket = _FakeSocketClient();
    return (store: store, settings: settings, api: api, socket: socket);
  }

  group('AuthResult requires2fa parsing', () {
    test('parses 2FA challenge response cleanly without tokens', () {
      final result = AuthResult.fromJson(<String, dynamic>{
        'requires2fa': true,
        'challengeId': 'ch-12345678',
        'method': 'email',
        'expiresInSec': 300,
        'maskedEmail': 'd***@dnkradio.app',
        'devCode': '482910',
      });
      expect(result.requires2fa, isTrue);
      expect(result.accessToken, isEmpty);
      expect(result.refreshToken, isEmpty);
      expect(result.challengeId, 'ch-12345678');
      expect(result.maskedEmail, 'd***@dnkradio.app');
      expect(result.expiresInSec, 300);
      expect(result.devCode, '482910');
    });

    test('parses standard login response with requires2fa=false', () {
      final result = AuthResult.fromJson(<String, dynamic>{
        'accessToken': 'atk_live',
        'refreshToken': 'rtk_live',
        'expiresIn': 900,
        'user': <String, dynamic>{
          'id': 'u-1',
          'username': 'minh',
          'displayName': 'Minh',
          'vipTier': 2,
          'vipPoints': 25000,
        },
      });
      expect(result.requires2fa, isFalse);
      expect(result.accessToken, 'atk_live');
      expect(result.refreshToken, 'rtk_live');
      expect(result.user.id, 'u-1');
      expect(result.user.vipTier, 2);
      expect(result.user.vipPoints, 25000);
    });
  });

  group('AuthState 2FA login transition & VIP live refresh', () {
    test('does not apply empty session when 2FA is required, then completes on verifyTwoFactor', () async {
      final deps = await createDeps();
      deps.api.onLogin = (_, _) async => AuthResult.fromJson(<String, dynamic>{
        'requires2fa': true,
        'challengeId': 'challenge-abc-123',
        'maskedEmail': 'm***@dnkradio.app',
        'expiresInSec': 300,
        'devCode': '112233',
      });
      deps.api.onRaw = (method, path, body, query, auth) async {
        expect(method, 'POST');
        expect(path, '/api/v1/auth/2fa/verify');
        expect(auth, isFalse);
        expect(body, <String, dynamic>{
          'challengeId': 'challenge-abc-123',
          'code': '112233',
        });
        return <String, dynamic>{
          'accessToken': 'atk_verified',
          'refreshToken': 'rtk_verified',
          'expiresIn': 900,
          'user': <String, dynamic>{
            'id': 'user-42',
            'username': 'minh_dnk',
            'displayName': 'Minh DNK',
            'vipTier': 1,
            'vipPoints': 5000,
          },
        };
      };

      final auth = AuthState(
        api: deps.api,
        socket: deps.socket,
        store: deps.store,
        settings: deps.settings,
      );
      addTearDown(() {
        auth.dispose();
        deps.socket.dispose();
      });

      await expectLater(
        auth.loginWithPassword(identifier: 'minh@dnkradio.app', password: 'Password123'),
        throwsA(isA<TwoFactorRequiredException>()),
      );

      expect(auth.isLoggedIn, isFalse);
      expect(auth.user, isNull);
      expect(deps.api.accessToken, isNull);
      expect(deps.store.accessToken, isNull);
      expect(auth.pending2fa, isNotNull);
      expect(auth.pending2fa!.challengeId, 'challenge-abc-123');
      expect(auth.pending2fa!.maskedEmail, 'm***@dnkradio.app');

      await auth.verifyTwoFactor(code: '112233');

      expect(auth.pending2fa, isNull);
      expect(auth.isLoggedIn, isTrue);
      expect(auth.user?.id, 'user-42');
      expect(deps.api.accessToken, 'atk_verified');
      expect(deps.store.accessToken, 'atk_verified');
    });

    test('refuses empty accessToken even when requires2fa is false', () async {
      final deps = await createDeps();
      deps.api.onLogin = (_, _) async => AuthResult.fromJson(<String, dynamic>{
        'accessToken': '',
        'refreshToken': '',
      });
      final auth = AuthState(
        api: deps.api,
        socket: deps.socket,
        store: deps.store,
        settings: deps.settings,
      );
      addTearDown(() {
        auth.dispose();
        deps.socket.dispose();
      });

      await expectLater(
        auth.loginWithPassword(identifier: 'a@b.com', password: 'Password123'),
        throwsA(isA<ApiException>()),
      );
      expect(auth.isLoggedIn, isFalse);
      expect(deps.api.accessToken, isNull);
    });

    test('refreshes user VIP tier & points live on vip:update and vip:upgraded', () async {
      final deps = await createDeps();
      final auth = AuthState(
        api: deps.api,
        socket: deps.socket,
        store: deps.store,
        settings: deps.settings,
      );
      addTearDown(() {
        auth.dispose();
        deps.socket.dispose();
      });

      await auth.applyUser(
        const User(
          id: 'user-7',
          username: 'lan',
          displayName: 'Lan',
          vipTier: 1,
          vipPoints: 5000,
        ),
      );
      var notifications = 0;
      auth.addListener(() => notifications++);

      deps.socket.push('vip:update', <String, dynamic>{
        'userId': 'user-7',
        'tier': 2,
        'points': 22000,
        'upgraded': true,
      });
      await Future<void>.delayed(Duration.zero);

      expect(auth.user?.vipTier, 2);
      expect(auth.user?.vipPoints, 22000);
      expect(notifications, greaterThanOrEqualTo(1));

      // Another user's room-wide vip:upgraded must NOT overwrite my tier.
      deps.socket.push('vip:upgraded', <String, dynamic>{
        'roomId': 'room-1',
        'userId': 'other-user',
        'tier': 6,
        'points': 1000000,
      });
      await Future<void>.delayed(Duration.zero);
      expect(auth.user?.vipTier, 2);
      expect(auth.user?.vipPoints, 22000);

      // My own vip:upgraded updates immediately.
      deps.socket.push('vip:upgraded', <String, dynamic>{
        'roomId': 'room-1',
        'userId': 'user-7',
        'tier': 3,
        'points': 65000,
      });
      await Future<void>.delayed(Duration.zero);
      expect(auth.user?.vipTier, 3);
      expect(auth.user?.vipPoints, 65000);
    });
  });

  group('LivePresence presence:watch and presence:unwatch', () {
    late _FakeSocketClient socket;

    setUp(() {
      socket = _FakeSocketClient();
      LivePresence.instance.reset();
      LivePresence.instance.attach(socket);
    });

    tearDown(() {
      LivePresence.instance.reset();
      LivePresence.instance.detach();
      socket.dispose();
    });

    test('ref-counts watched peers and emits presence:unwatch with exact payload', () {
      LivePresence.instance.watchUsers(const ['u1', 'u2']);
      expect(socket.emitted.length, 1);
      expect(socket.emitted.last.event, 'presence:watch');
      expect(socket.emitted.last.data, <String, dynamic>{
        'userIds': ['u1', 'u2'],
      });

      // Watching u2 again only emits for the new peer u3.
      LivePresence.instance.watchUsers(const ['u2', 'u3']);
      expect(socket.emitted.length, 2);
      expect(socket.emitted.last.event, 'presence:watch');
      expect(socket.emitted.last.data, <String, dynamic>{
        'userIds': ['u3'],
      });

      // First unwatch of u2 leaves refcount at 1 -> no presence:unwatch yet.
      LivePresence.instance.unwatchUsers(const ['u2']);
      expect(socket.emitted.length, 2);
      expect(LivePresence.instance.watchedUserIds, containsAll(['u1', 'u2', 'u3']));

      // Second unwatch of u2 drops refcount to 0 -> emits presence:unwatch.
      LivePresence.instance.unwatchUsers(const ['u2']);
      expect(socket.emitted.length, 3);
      expect(socket.emitted.last.event, 'presence:unwatch');
      expect(socket.emitted.last.data, <String, dynamic>{
        'userIds': ['u2'],
      });
      expect(LivePresence.instance.watchedUserIds, containsAll(['u1', 'u3']));
      expect(LivePresence.instance.watchedUserIds, isNot(contains('u2')));
    });

    test('watchUser returns idempotent unsubscribe callback and updates online state', () async {
      final unwatch = LivePresence.instance.watchUser('peer-9');
      expect(socket.emitted.last.event, 'presence:watch');
      expect(socket.emitted.last.data, <String, dynamic>{
        'userIds': ['peer-9'],
      });

      socket.push('user:presence', <String, dynamic>{
        'userId': 'peer-9',
        'online': true,
        'lastSeenAt': 1700000000000,
      });
      await Future<void>.delayed(Duration.zero);
      expect(LivePresence.instance.isUserOnline('peer-9'), isTrue);

      unwatch();
      unwatch(); // idempotent — must only emit once
      final unwatchEvents = socket.emitted
          .where((e) => e.event == 'presence:unwatch')
          .toList();
      expect(unwatchEvents.length, 1);
      expect(unwatchEvents.first.data, <String, dynamic>{
        'userIds': ['peer-9'],
      });
    });

    test('detach emits presence:unwatch for all remaining watched users', () {
      LivePresence.instance.watchUsers(const ['a', 'b']);
      LivePresence.instance.detach();
      expect(socket.emitted.last.event, 'presence:unwatch');
      expect(
        (socket.emitted.last.data as Map)['userIds'],
        containsAll(['a', 'b']),
      );
    });
  });

  group('Null-key serialization & REST contracts', () {
    test('AccountApiPayloads never emits explicit null keys', () {
      final privacy = AccountApiPayloads.privacyPatch(hideOnlineStatus: true);
      expect(privacy, <String, dynamic>{'hideOnlineStatus': true});
      expect(privacy.containsKey('whoCanSeeProfile'), isFalse);
      expect(privacy.containsKey('whoCanMessage'), isFalse);
      expect(privacy.containsKey('whoCanInviteToMic'), isFalse);

      final delNoPwd = AccountApiPayloads.deleteAccount(
        confirmPhrase: kDeleteAccountConfirmPhrase,
        password: null,
      );
      expect(delNoPwd, <String, dynamic>{
        'confirmPhrase': kDeleteAccountConfirmPhrase,
      });
      expect(delNoPwd.containsKey('password'), isFalse);

      final delEmptyPwd = AccountApiPayloads.deleteAccount(
        confirmPhrase: kDeleteAccountConfirmPhrase,
        password: '',
      );
      expect(delEmptyPwd.containsKey('password'), isFalse);

      final disableNoPwd = AccountApiPayloads.disableTwoFactor(
        code: '123456',
        password: null,
      );
      expect(disableNoPwd, <String, dynamic>{'code': '123456'});
      expect(disableNoPwd.containsKey('password'), isFalse);

      final groupRename = AccountApiPayloads.updateGroup(
        title: 'Sóng Đêm',
        avatarUrl: null,
      );
      expect(groupRename, <String, dynamic>{'title': 'Sóng Đêm'});
      expect(groupRename.containsKey('avatarUrl'), isFalse);
    });

    test('AccountApiX calls DELETE /api/v1/me/delete and parses compliance', () async {
      final deps = await createDeps();
      addTearDown(deps.socket.dispose);
      deps.api.onRaw = (method, path, body, query, auth) async {
        if (path == '/api/v1/me/delete') {
          return <String, dynamic>{
            'ok': true,
            'deletedAt': '2026-12-04T00:00:00.000Z',
            'anonymisedUsername': 'deleted_12345678',
          };
        }
        if (path == '/api/v1/v6/me/compliance') {
          return <String, dynamic>{
            'phoneE164': '+84912345678',
            'phoneVerified': true,
            'isMinorUnder16': false,
            'guardianVerified': false,
            'expPoints': 120,
            'stars': 40,
          };
        }
        return <String, dynamic>{};
      };

      final deleted = await deps.api.deleteMyAccount(
        confirmPhrase: kDeleteAccountConfirmPhrase,
      );
      expect(deleted.ok, isTrue);
      expect(deps.api.rawCalls.first.method, 'DELETE');
      expect(deps.api.rawCalls.first.path, '/api/v1/me/delete');
      expect(deps.api.rawCalls.first.body?.containsKey('password'), isFalse);

      final compliance = await deps.api.getComplianceStatus();
      expect(compliance.phoneVerified, isTrue);
      expect(compliance.isFullyVerified, isTrue);
      expect(compliance.maskedPhone, '+849***678');
    });

    test('DmApi group methods match backend paths and omit null fields', () async {
      final deps = await createDeps();
      addTearDown(deps.socket.dispose);
      deps.api.onRaw = (method, path, body, query, auth) async =>
          <String, dynamic>{
            'conversation': <String, dynamic>{
              'id': 'grp-1',
              'kind': 'group',
              'title': 'Hội Đêm',
              'memberCount': 3,
              'myRole': 'owner',
              'participants': const <dynamic>[],
            },
          };

      final dmApi = DmApi(deps.api);
      await dmApi.updateGroup('grp-1', title: 'Hội Đêm');
      expect(deps.api.rawCalls.last.method, 'PATCH');
      expect(deps.api.rawCalls.last.path, '/api/v1/conversations/grp-1');
      expect(deps.api.rawCalls.last.body, <String, dynamic>{'title': 'Hội Đêm'});

      await dmApi.addGroupMembers('grp-1', const ['u-2', 'u-3']);
      expect(deps.api.rawCalls.last.method, 'POST');
      expect(deps.api.rawCalls.last.path, '/api/v1/conversations/grp-1/members');
      expect(deps.api.rawCalls.last.body, <String, dynamic>{
        'userIds': ['u-2', 'u-3'],
      });

      await dmApi.removeGroupMember('grp-1', 'u-3');
      expect(deps.api.rawCalls.last.method, 'DELETE');
      expect(
        deps.api.rawCalls.last.path,
        '/api/v1/conversations/grp-1/members/u-3',
      );
    });

    test('DmInboxState merges conversation:update live without dropping unread or lastMessage', () async {
      final deps = await createDeps();
      deps.api.onRaw = (method, path, body, query, auth) async =>
          <String, dynamic>{
            'items': [
              <String, dynamic>{
                'id': 'grp-9',
                'kind': 'group',
                'title': 'Tên Cũ',
                'memberCount': 2,
                'myRole': 'owner',
                'unreadCount': 4,
                'lastMessage': <String, dynamic>{
                  'id': 'm-1',
                  'conversationId': 'grp-9',
                  'senderId': 'u-2',
                  'type': 'text',
                  'text': 'Xin chào nhóm!',
                },
                'participants': [
                  <String, dynamic>{'id': 'me', 'username': 'me', 'displayName': 'Me'},
                  <String, dynamic>{'id': 'u-2', 'username': 'u2', 'displayName': 'User 2'},
                ],
              },
            ],
          };

      final inbox = DmInboxState.ensure(
        api: deps.api,
        socket: deps.socket,
        myId: 'me',
      );
      addTearDown(() {
        inbox.dispose();
        deps.socket.dispose();
      });

      await inbox.refresh(silent: true);
      expect(inbox.conversations.length, 1);
      expect(inbox.conversations.first.title, 'Tên Cũ');
      expect(inbox.conversations.first.unreadCount, 4);

      deps.socket.push('conversation:update', <String, dynamic>{
        'conversation': <String, dynamic>{
          'id': 'grp-9',
          'kind': 'group',
          'title': 'Tên Mới Live',
          'memberCount': 3,
          'myRole': 'owner',
          'participants': [
            <String, dynamic>{'id': 'me', 'username': 'me', 'displayName': 'Me'},
            <String, dynamic>{'id': 'u-2', 'username': 'u2', 'displayName': 'User 2'},
            <String, dynamic>{'id': 'u-3', 'username': 'u3', 'displayName': 'User 3'},
          ],
        },
      });
      await Future<void>.delayed(Duration.zero);

      expect(inbox.conversations.first.title, 'Tên Mới Live');
      expect(inbox.conversations.first.memberCount, 3);
      expect(inbox.conversations.first.unreadCount, 4);
      expect(inbox.conversations.first.lastMessage?.text, 'Xin chào nhóm!');
    });

    test('NotificationsState.markAllRead calls all=true without ids and rolls back on failure', () async {
      final deps = await createDeps();
      List<String>? receivedIds;
      bool? receivedAll;
      var shouldFail = false;

      deps.api.onNotifications = () async => Paged<AppNotification>(
        items: [
          AppNotification(
            id: 'n-1',
            type: 'like',
            title: 'Thích bài viết',
            body: 'Hay quá',
            data: const <String, dynamic>{'postId': 'p-1'},
            read: false,
          ),
        ],
      );
      deps.api.onMarkNotificationsRead = (ids, all) async {
        receivedIds = ids;
        receivedAll = all;
        if (shouldFail) throw ApiException(code: 'INTERNAL', message: 'Boom');
      };

      final state = NotificationsState.ensure(
        api: deps.api,
        socket: deps.socket,
      );
      addTearDown(() {
        state.dispose();
        deps.socket.dispose();
      });

      await state.refresh(silent: true);
      expect(state.unread, 1);

      shouldFail = true;
      await expectLater(state.markAllRead(), throwsA(isA<ApiException>()));
      expect(state.unread, 1);

      shouldFail = false;
      await state.markAllRead();
      expect(receivedIds, isNull);
      expect(receivedAll, isTrue);
      expect(state.unread, 0);
    });
  });

  group('Notifications routing resolver', () {
    AppNotification notif(String type, Map<String, dynamic> data) =>
        AppNotification(
          id: 'id-$type',
          type: type,
          title: 'Title',
          body: 'Body',
          data: data,
        );

    test('routes every notification kind to the expected destination cleanly', () {
      expect(
        resolveNotificationDestination(
          notif('like', {'postId': 'post-1', 'actorId': 'u-2'}),
        ),
        isA<NotificationDestination>()
            .having((d) => d.kind, 'kind', NotificationDestinationKind.post)
            .having((d) => d.id, 'id', 'post-1'),
      );
      expect(
        resolveNotificationDestination(
          notif('comment', {'postId': 'post-2', 'commentId': 'c-1', 'actor': {'id': 'u-3'}}),
        ),
        isA<NotificationDestination>()
            .having((d) => d.kind, 'kind', NotificationDestinationKind.post)
            .having((d) => d.id, 'id', 'post-2'),
      );
      expect(
        resolveNotificationDestination(
          notif('reply', {'postId': 'post-3', 'parentId': 'c-1'}),
        ),
        isA<NotificationDestination>()
            .having((d) => d.kind, 'kind', NotificationDestinationKind.post)
            .having((d) => d.id, 'id', 'post-3'),
      );
      expect(
        resolveNotificationDestination(
          notif('mention', {'postId': 'post-4', 'actorId': 'u-4'}),
        ),
        isA<NotificationDestination>()
            .having((d) => d.kind, 'kind', NotificationDestinationKind.post)
            .having((d) => d.id, 'id', 'post-4'),
      );
      expect(
        resolveNotificationDestination(
          notif('follow', {'userId': 'u-5'}),
        ),
        isA<NotificationDestination>()
            .having((d) => d.kind, 'kind', NotificationDestinationKind.userProfile)
            .having((d) => d.id, 'id', 'u-5'),
      );
      expect(
        resolveNotificationDestination(
          notif('room_live', {'roomId': 'room-7', 'djId': 'dj-7'}),
        ),
        isA<NotificationDestination>()
            .having((d) => d.kind, 'kind', NotificationDestinationKind.liveRoom)
            .having((d) => d.id, 'id', 'room-7'),
      );
      expect(
        resolveNotificationDestination(
          notif('schedule_reminder', {'scheduleId': 'sch-1', 'title': 'Show tối nay'}),
        ),
        isA<NotificationDestination>()
            .having((d) => d.kind, 'kind', NotificationDestinationKind.scheduleReminder)
            .having((d) => d.id, 'id', 'sch-1'),
      );
      expect(
        resolveNotificationDestination(
          notif('dm', {'conversationId': 'conv-8', 'senderId': 'u-8'}),
        ),
        isA<NotificationDestination>()
            .having((d) => d.kind, 'kind', NotificationDestinationKind.dm)
            .having((d) => d.id, 'id', 'conv-8'),
      );
      expect(
        resolveNotificationDestination(notif('login', {'ip': '1.2.3.4'})),
        isA<NotificationDestination>().having(
          (d) => d.kind,
          'kind',
          NotificationDestinationKind.securitySessions,
        ),
      );
      expect(
        resolveNotificationDestination(notif('system', const {})),
        isA<NotificationDestination>().having(
          (d) => d.kind,
          'kind',
          NotificationDestinationKind.details,
        ),
      );
    });
  });
}
