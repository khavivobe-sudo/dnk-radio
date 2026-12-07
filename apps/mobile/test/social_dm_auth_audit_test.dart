import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dnk_radio/core/api/api_client.dart';
import 'package:dnk_radio/core/api/api_exception.dart';
import 'package:dnk_radio/core/api/clock_sync.dart';
import 'package:dnk_radio/core/api/socket_client.dart';
import 'package:dnk_radio/core/app_services.dart';
import 'package:dnk_radio/core/config/feature_flags.dart';
import 'package:dnk_radio/core/models/models.dart';
import 'package:dnk_radio/core/state/app_settings.dart';
import 'package:dnk_radio/core/state/auth_state.dart';
import 'package:dnk_radio/core/state/connectivity_state.dart';
import 'package:dnk_radio/core/state/live_presence_state.dart';
import 'package:dnk_radio/core/state/mini_player.dart';
import 'package:dnk_radio/core/storage/local_store.dart';
import 'package:dnk_radio/core/theme/app_theme.dart';
import 'package:dnk_radio/features/chat/dm_e2ee.dart';
import 'package:dnk_radio/features/chat/dm_inbox_state.dart';
import 'package:dnk_radio/features/chat/dm_recorder.dart';
import 'package:dnk_radio/features/social/create_post_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _TestSocket extends SocketClient {
  _TestSocket() : super(clock: ClockSync());

  final Map<String, StreamController<Map<String, dynamic>>> _streams =
      <String, StreamController<Map<String, dynamic>>>{};

  @override
  Future<void> connect(String token) async {}

  @override
  void disconnect() {}

  @override
  Stream<Map<String, dynamic>> onMap(String event) => _streams
      .putIfAbsent(
        event,
        () => StreamController<Map<String, dynamic>>.broadcast(),
      )
      .stream;

  void push(String event, Map<String, dynamic> payload) {
    _streams[event]?.add(payload);
  }

  @override
  void dispose() {
    for (final c in _streams.values) {
      unawaited(c.close());
    }
    _streams.clear();
    super.dispose();
  }
}

class _ThrowingStopRecorder implements VoiceRecorder {
  int startCalls = 0;
  int stopCalls = 0;
  int cancelCalls = 0;

  @override
  Future<void> start() async {
    startCalls++;
  }

  @override
  Future<VoiceClip?> stop() async {
    stopCalls++;
    throw StateError('hardware encoder reset');
  }

  @override
  Future<void> cancel() async {
    cancelCalls++;
  }
}

void main() {
  group('ApiClient PUT & session-epoch resilience', () {
    test('PUT /api/v1/e2ee/keys executes real HTTP PUT and returns key DTO', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final store = LocalStore(await SharedPreferences.getInstance());
      String? capturedMethod;
      String? capturedPath;
      Map<String, dynamic>? capturedBody;

      final mockHttp = MockClient((req) async {
        capturedMethod = req.method;
        capturedPath = req.url.path;
        capturedBody = jsonDecode(req.body) as Map<String, dynamic>;
        return http.Response(
          jsonEncode({
            'key': {
              'userId': 'u1',
              'publicKey': capturedBody!['publicKey'],
              'keyFingerprint': 'ABCD',
              'algorithm': 'x25519-chacha20poly1305-v1',
              'keyVersion': 1,
            },
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      });

      final api = ApiClient(
        baseUrl: 'https://api.example.test',
        store: store,
        httpClient: mockHttp,
      )..applySession(accessToken: 'tok-1', refreshToken: 'ref-1');

      final pubB64 = base64Encode(Uint8List.fromList(List<int>.generate(32, (i) => i + 1)));
      final res = await api.registerE2eePublicKey(publicKey: pubB64);

      expect(capturedMethod, 'PUT');
      expect(capturedPath, '/api/v1/e2ee/keys');
      expect(capturedBody?['publicKey'], pubB64);
      expect((res['key'] as Map)['keyVersion'], 1);
    });

    test('in-flight token refresh never resurrects session after clearSession()', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final store = LocalStore(await SharedPreferences.getInstance());
      final refreshGate = Completer<void>();

      final mockHttp = MockClient((req) async {
        if (req.url.path == '/api/v1/auth/me') {
          return http.Response(
            jsonEncode({'error': {'code': 'TOKEN_EXPIRED', 'message': 'Expired'}}),
            401,
            headers: {'content-type': 'application/json'},
          );
        }
        if (req.url.path == '/api/v1/auth/refresh') {
          await refreshGate.future;
          return http.Response(
            jsonEncode({
              'accessToken': 'old-user-rotated-access',
              'refreshToken': 'old-user-rotated-refresh',
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response('{}', 200);
      });

      var authLostCount = 0;
      final api = ApiClient(
        baseUrl: 'https://api.example.test',
        store: store,
        httpClient: mockHttp,
      )
        ..onAuthLost = () {
          authLostCount++;
        }
        ..applySession(accessToken: 'old-access', refreshToken: 'old-refresh');

      final pendingCall = api.me();
      // Give the mock handler a tick to enter `/auth/refresh`.
      await Future<void>.delayed(const Duration(milliseconds: 20));
      // User logs out while refresh is still in flight.
      api.clearSession();
      refreshGate.complete();

      await expectLater(pendingCall, throwsA(isA<ApiException>()));
      expect(api.accessToken, isNull);
      expect(api.refreshToken, isNull);
      expect(store.accessToken, isNull);
      expect(authLostCount, 0);
    });

    test('transient 503 during /auth/refresh does not wipe valid session via onAuthLost', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final store = LocalStore(await SharedPreferences.getInstance());

      final mockHttp = MockClient((req) async {
        if (req.url.path == '/api/v1/auth/me') {
          return http.Response(
            jsonEncode({'error': {'code': 'TOKEN_EXPIRED', 'message': 'Expired'}}),
            401,
            headers: {'content-type': 'application/json'},
          );
        }
        if (req.url.path == '/api/v1/auth/refresh') {
          return http.Response(
            jsonEncode({'error': {'code': 'SERVICE_UNAVAILABLE', 'message': 'Restarting'}}),
            503,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response('{}', 200);
      });

      var authLostCount = 0;
      final api = ApiClient(
        baseUrl: 'https://api.example.test',
        store: store,
        httpClient: mockHttp,
      )
        ..onAuthLost = () {
          authLostCount++;
        }
        ..applySession(accessToken: 'tok', refreshToken: 'ref');

      await expectLater(api.me(), throwsA(isA<ApiException>()));
      expect(authLostCount, 0);
      expect(api.refreshToken, 'ref');
    });
  });

  group('AuthState live wallet:update & logout cache isolation', () {
    test('wallet:update updates diamonds live and logout wipes E2EE & DM inbox cache', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final store = LocalStore(await SharedPreferences.getInstance());
      final settings = AppSettings(store);
      await settings.load();
      final mockHttp = MockClient((req) async {
        if (req.url.path == '/api/v1/conversations') {
          return http.Response(
            jsonEncode({
              'items': [
                {
                  'id': 'conv-1',
                  'unreadCount': 3,
                  'peerLastReadMessageId': 'm-42',
                  'otherUser': {
                    'id': 'u2',
                    'username': 'peer',
                    'displayName': 'Peer',
                  },
                },
              ],
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response('{}', 200);
      });
      final api = ApiClient(
        baseUrl: 'https://api.example.test',
        store: store,
        httpClient: mockHttp,
      )..applySession(accessToken: 'tok-u1', refreshToken: 'ref-u1');
      final socket = _TestSocket();
      final auth = AuthState(
        api: api,
        socket: socket,
        store: store,
        settings: settings,
      );
      addTearDown(() {
        DmInboxState.reset();
        DmE2eeVault.instance.clearMemoryCache();
        LivePresence.instance.reset();
        auth.dispose();
        socket.dispose();
      });

      await auth.applyUser(
        const User(
          id: 'u1',
          username: 'alice',
          displayName: 'Alice',
          diamonds: 100,
          vipTier: 10,
          vipRechargedDiamonds: 350000,
          isVfxTestAccount: false,
        ),
      );

      // Hydrate DM inbox and E2EE vault for u1.
      final inbox = DmInboxState.ensure(api: api, socket: socket, myId: 'u1');
      await inbox.refresh(silent: true);
      expect(inbox.unreadTotal, 3);
      expect(inbox.conversations.first.peerLastReadMessageId, 'm-42');

      // Multi-device dm:read clears unread badge live.
      socket.push('dm:read', {'conversationId': 'conv-1', 'userId': 'u1'});
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(inbox.unreadTotal, 0);

      // Live wallet:update updates AuthState diamonds in 0ms.
      socket.push('wallet:update', {'diamonds': 250});
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(auth.user?.diamonds, 250);

      // Seed local E2EE key in memory cache.
      await DmE2eeVault.instance.ensureLocalIdentity(userId: 'u1', store: store);

      // Logout must wipe tokens, user, E2EE memory cache, and DmInboxState singleton.
      await auth.logout();
      expect(auth.user, isNull);
      expect(api.accessToken, isNull);
      expect(store.accessToken, isNull);
      expect(DmInboxState.instance, isNull);
      expect(inbox.conversations, isEmpty);
    });
  });

  group('Model parsing parity', () {
    test('User & WalletInfo parse isVfxTestAccount and vipRechargedDiamonds', () {
      final user = User.fromJson({
        'id': 'u-vfx',
        'username': 'vfx_tester',
        'displayName': 'VFX Tester',
        'diamonds': 0,
        'vipTier': 10,
        'vipRechargedDiamonds': 100000,
        'isVfxTestAccount': true,
      });
      expect(user.isVfxTestAccount, isTrue);
      expect(user.vipTier, 10);
      expect(user.vipRechargedDiamonds, 100000);

      final wallet = WalletInfo.fromJson({
        'diamonds': 0,
        'isUnlimited': false,
        'isVfxTestAccount': true,
        'buybackFeePct': 30,
        'minCashoutDiamonds': 50,
      });
      expect(wallet.isVfxTestAccount, isTrue);
      expect(wallet.buybackFeePct, 30);
      expect(wallet.minCashoutDiamonds, 50);
    });
  });

  group('CreatePostPage voice recorder resilience', () {
    testWidgets('recorder stop() throwing resets button cleanly and never stays stuck', (tester) async {
      tester.view.physicalSize = const Size(412, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      SharedPreferences.setMockInitialValues(<String, Object>{});
      final store = LocalStore(await SharedPreferences.getInstance());
      final fakeRec = _ThrowingStopRecorder();
      voiceRecorderFactoryOverride = () => fakeRec;
      addTearDown(() => voiceRecorderFactoryOverride = null);

      final api = ApiClient(baseUrl: 'http://127.0.0.1:1', store: store);
      final settings = AppSettings(store);
      await settings.load();
      final socket = _TestSocket();
      final services = AppServices(
        api: api,
        socket: socket,
        store: store,
        settings: settings,
        miniPlayer: MiniPlayerState(),
        flags: FeatureFlags(),
        connectivity: ConnectivityState(),
      );
      final auth = AuthState(
        api: api,
        socket: socket,
        store: store,
        settings: settings,
      );
      addTearDown(() {
        auth.dispose();
        socket.dispose();
      });

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            Provider<AppServices>.value(value: services),
            ChangeNotifierProvider<AuthState>.value(value: auth),
            ChangeNotifierProvider<MiniPlayerState>.value(value: services.miniPlayer),
          ],
          child: MaterialApp(
            theme: AppTheme.dark(),
            home: const CreatePostPage(),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));

      final voiceBtn = find.text('Đính kèm Giọng nói');
      expect(voiceBtn, findsOneWidget);

      await tester.ensureVisible(voiceBtn);
      await tester.tap(voiceBtn);
      await tester.pump(const Duration(milliseconds: 200));
      expect(fakeRec.startCalls, 1);
      expect(find.textContaining('Dừng ghi'), findsOneWidget);

      // Tap Stop -> recorder.stop() throws; UI must recover back to 'Đính kèm Giọng nói'.
      await tester.tap(find.textContaining('Dừng ghi'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(fakeRec.stopCalls, 1);
      expect(find.text('Đính kèm Giọng nói'), findsOneWidget);
      expect(find.text('Đang tải âm thanh…'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });
}
