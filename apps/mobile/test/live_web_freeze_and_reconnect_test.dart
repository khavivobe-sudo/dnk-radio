import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dnk_radio/core/api/api_client.dart';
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
import 'package:dnk_radio/core/theme/app_theme.dart';
import 'package:dnk_radio/features/gift/gift_audio_engine.dart';
import 'package:dnk_radio/features/gift/gift_config.dart';
import 'package:dnk_radio/features/gift/gift_models.dart';
import 'package:dnk_radio/features/gift/luxury_gift_drawer.dart';
import 'package:dnk_radio/features/live/live_room_controller.dart';
import 'package:dnk_radio/features/live/live_room_page.dart';
import 'package:dnk_radio/features/live/widgets/connection_banner.dart';
import 'package:dnk_radio/services/audio/live_audio_engine.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _ControllableSocket extends SocketClient {
  _ControllableSocket() : super(clock: ClockSync()) {
    debugSetStatusForTest(SocketStatus.connected);
  }

  final Map<String, StreamController<Map<String, dynamic>>> _streams =
      <String, StreamController<Map<String, dynamic>>>{};
  final StreamController<void> _auth = StreamController<void>.broadcast();

  @override
  Future<void> connect(String token) async {
    debugSetStatusForTest(SocketStatus.connected);
  }

  @override
  void disconnect() {
    debugSetStatusForTest(SocketStatus.disconnected);
  }

  @override
  Stream<void> get authenticated => _auth.stream;

  @override
  Stream<Map<String, dynamic>> onMap(String event) => _streams
      .putIfAbsent(event, () => StreamController<Map<String, dynamic>>.broadcast())
      .stream;

  @override
  void emit(String event, [dynamic data]) {}

  @override
  void emitReliable(String event, [dynamic data]) {}

  void push(String event, Map<String, dynamic> payload) {
    _streams[event]?.add(payload);
  }

  int ensureConnectedCalls = 0;

  @override
  void ensureConnected() {
    ensureConnectedCalls++;
    super.ensureConnected();
  }

  void pushStatus(SocketStatus next) => debugSetStatusForTest(next);

  @override
  void dispose() {
    for (final c in _streams.values) {
      unawaited(c.close());
    }
    _streams.clear();
    unawaited(_auth.close());
    super.dispose();
  }
}

class _CountingGiftPlayer implements GiftPlayer {
  final List<String> preloaded = <String>[];
  int startCalls = 0;
  int stopCalls = 0;
  int disposeCalls = 0;
  int volumeCalls = 0;

  @override
  Future<void> preload(String assetPath) async {
    preloaded.add(assetPath);
  }

  @override
  Future<void> start() async {
    startCalls++;
  }

  @override
  Future<void> setVolume(double v) async {
    volumeCalls++;
  }

  @override
  Future<void> stop() async {
    stopCalls++;
  }

  @override
  Future<void> dispose() async {
    disposeCalls++;
  }
}

class _ControllableAudioEngine extends LiveAudioEngine {
  _ControllableAudioEngine(super.socket) : super(previewOnly: true);

  int repairCalls = 0;
  int startMicCalls = 0;
  int stopMicCalls = 0;

  @override
  bool get connected => true;

  @override
  AudioEngineState get state => AudioEngineState.live;

  @override
  Future<void> connect({
    required String roomId,
    required String selfUserId,
    required List<String> publisherIds,
    bool isSelfSpeaker = false,
    bool preferInitiator = false,
  }) async {}

  @override
  Future<void> repairAudioMesh() async {
    repairCalls++;
  }

  @override
  Future<void> startMic() async {
    startMicCalls++;
  }

  @override
  Future<void> stopMic() async {
    stopMicCalls++;
  }

  @override
  Future<void> dispose() async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Round 4 — Web Gift Freeze & Reconnect Pill / Viewer Sync', () {
    test('SocketClient ignores non-fatal domain errors on a connected transport', () {
      final socket = SocketClient(clock: ClockSync());
      final statuses = <SocketStatus>[];
      final domainErrors = <dynamic>[];
      final statusSub = socket.statusStream.listen(statuses.add);
      final errSub = socket.on('error').listen(domainErrors.add);

      socket.debugSetStatusForTest(SocketStatus.connected);
      expect(socket.isConnected, isTrue);

      // Late rtc:ice / rtc:bye hitting a departed peer emits `{code: NOT_FOUND}`
      // on a healthy `/rt` socket — must NOT flip status to `SocketStatus.error`.
      socket.debugHandleServerErrorForTest(
        const <String, dynamic>{'code': 'NOT_FOUND', 'message': 'Peer gone'},
        transportConnected: true,
      );
      socket.debugHandleServerErrorForTest(
        const <String, dynamic>{'code': 'RATE_LIMITED'},
        transportConnected: true,
      );
      expect(socket.status, SocketStatus.connected);
      expect(socket.isConnected, isTrue);

      // Auth failure MUST still mark SocketStatus.error.
      socket.debugHandleServerErrorForTest(
        const <String, dynamic>{'code': 'UNAUTHORIZED'},
        transportConnected: true,
      );
      expect(socket.status, SocketStatus.error);
      expect(socket.isConnected, isFalse);

      // Transport-down error MUST mark SocketStatus.error.
      socket.debugSetStatusForTest(SocketStatus.connected);
      socket.debugHandleServerErrorForTest(
        const <String, dynamic>{'code': 'TRANSPORT_CLOSED'},
        transportConnected: false,
      );
      expect(socket.status, SocketStatus.error);

      unawaited(statusSub.cancel());
      unawaited(errSub.cancel());
      socket.dispose();
    });

    test('GiftAudioEngine singleSharedPlayer (Web mode) skips eager preload and caps at 1 player across all 6 gifts', () async {
      final created = <_CountingGiftPlayer>[];
      final engine = GiftAudioEngine(
        singleSharedPlayer: true,
        playerFactory: () {
          final p = _CountingGiftPlayer();
          created.add(p);
          return p;
        },
        voiceActive: () => true,
      );

      // Web preload must NOT allocate multiple AudioContexts or download WAVs.
      await engine.preload();
      expect(engine.allocatedPlayerCount, 0);
      expect(created, isEmpty);

      // Sequentially play all 6 gifts (including Forever Together, Countryside & VIP Meteor).
      for (final gift in kGiftCatalog) {
        await engine.play(gift.code, durationMs: 300, audioVolume: gift.audioVolume, restart: true);
      }

      expect(engine.allocatedPlayerCount, 1);
      expect(created.length, 1);
      expect(created.first.preloaded.length, kGiftCatalog.length);
      expect(created.first.startCalls, kGiftCatalog.length);

      await engine.dispose();
      expect(engine.activeRampCount, 0);
      expect(created.first.disposeCalls, 1);
    });

    test('GiftSendResponse.fromJson safely handles non-finite numbers and unlimited balance', () {
      final parsed = GiftSendResponse.fromJson(<String, dynamic>{
        'balance': double.infinity,
        'unlimited': true,
        'comboKey': 'ck-1',
        'comboCount': double.nan,
      });
      expect(parsed.unlimited, isTrue);
      expect(parsed.balance, 0);
      expect(parsed.comboCount, isNull);

      final negativeUnlimited = GiftSendResponse.fromJson(<String, dynamic>{
        'balance': -1,
        'unlimited': true,
        'comboCount': 3,
      });
      expect(negativeUnlimited.unlimited, isTrue);
      expect(negativeUnlimited.balance, -1);
      expect(negativeUnlimited.comboCount, 3);
    });

    testWidgets(
      'LiveRoomPage never gets stuck on Đang kết nối lại…, tracks viewerCount accurately, and sends ∞ xu cinematic gifts without freeze',
      (tester) async {
        tester.view.physicalSize = const Size(420, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);
        SharedPreferences.setMockInitialValues(<String, Object>{});
        final store = await LocalStore.open();
        final settings = AppSettings(store);
        await settings.load();

        final socket = _ControllableSocket();
        final giftRequests = <Map<String, dynamic>>[];

        final api = ApiClient(
          baseUrl: 'https://api.dnkradio.test',
          store: store,
          clock: ClockSync(),
          httpClient: MockClient((req) async {
            if (req.url.path.endsWith('/gifts/send')) {
              final body = jsonDecode(req.body) as Map<String, dynamic>;
              giftRequests.add(body);
              final giftId = '${body['giftId']}';
              return http.Response(
                jsonEncode(<String, dynamic>{
                  'balance': -1,
                  'unlimited': true,
                  'comboKey': 'ck-$giftId',
                  'comboCount': 1,
                  'transactionId': 'tx-$giftId',
                  'event': <String, dynamic>{
                    'eventId': 'evt-$giftId-1',
                    'roomId': 'room-r4',
                    'giftId': giftId,
                    'count': 1,
                  },
                }),
                200,
              );
            }
            if (req.url.path.endsWith('/leave')) {
              return http.Response(jsonEncode(<String, dynamic>{'ok': true}), 200);
            }
            return http.Response(
              jsonEncode(<String, dynamic>{'ok': true, 'items': const <dynamic>[]}),
              200,
            );
          }),
        );
        api.applySession(accessToken: 'tok-vip', refreshToken: 'ref-vip');

        final auth = AuthState(
          api: api,
          socket: socket,
          store: store,
          settings: settings,
        );
        // Unlimited-coin user (`∞ xu`, mirroring Screenshot 1).
        await auth.applyUser(const User(
          id: 'u-unlimited',
          username: 'vip_listener',
          displayName: 'Thính Giả VIP',
          diamonds: -1,
          isUnlimitedDiamonds: true,
          vipTier: 10,
        ));

        final mini = MiniPlayerState();
        final connectivity = ConnectivityState();
        final services = AppServices(
          store: store,
          settings: settings,
          api: api,
          socket: socket,
          miniPlayer: mini,
          flags: FeatureFlags(),
          connectivity: connectivity,
        );

        final webPlayers = <_CountingGiftPlayer>[];
        final giftAudio = GiftAudioEngine(
          singleSharedPlayer: true,
          playerFactory: () {
            final p = _CountingGiftPlayer();
            webPlayers.add(p);
            return p;
          },
          voiceActive: () => true,
        );

        final controller = LiveRoomController(
          args: const LiveRoomArgs(roomId: 'room-r4', isHost: false),
          api: api,
          socket: socket,
          auth: auth,
          settings: settings,
          miniPlayer: mini,
          giftAudio: giftAudio,
        );

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              Provider<AppServices>.value(value: services),
              ChangeNotifierProvider<AuthState>.value(value: auth),
              ChangeNotifierProvider<AppSettings>.value(value: settings),
              ChangeNotifierProvider<MiniPlayerState>.value(value: mini),
              Provider<ConnectivityState>.value(value: connectivity),
            ],
            child: MaterialApp(
              theme: AppTheme.dark(),
              home: LiveRoomPage(
                args: const LiveRoomArgs(roomId: 'room-r4', isHost: false),
                controllerOverride: controller,
              ),
            ),
          ),
        );
        // Hydrate snapshot as a joined non-ghost listener (listenerCount == 1).
        socket.push('room:snapshot', <String, dynamic>{
          'room': <String, dynamic>{
            'id': 'room-r4',
            'title': 'hello',
            'topic': 'tam_su',
            'status': 'live',
            'djOnline': true,
            'listenerCount': 1,
            'seatCount': 8,
            'dj': <String, dynamic>{
              'id': 'u-dj',
              'username': 'dj_host',
              'displayName': 'Thùy Duy',
            },
            'seats': const <dynamic>[],
          },
          'messages': const <dynamic>[],
        });
        await tester.pump();
        // Advance past ConnectionBanner's 1.5s grace period.
        await tester.pump(const Duration(milliseconds: 2000));

        // 1. Socket is connected & no drop happened -> NO false "Đang kết nối lại…" banner!
        expect(find.textContaining('Đang kết nối lại'), findsNothing);
        expect(controller.viewerCount, 1);
        expect(controller.viewerCountNotifier.value, 1);

        // 2. Unrelated room:update must NEVER overwrite our viewerCount.
        socket.push('room:update', <String, dynamic>{
          'room': <String, dynamic>{
            'id': 'other-room',
            'title': 'Other',
            'status': 'live',
            'listenerCount': 0,
          },
        });
        await tester.pump();
        expect(controller.viewerCount, 1);

        // 3. Domain `NOT_FOUND` error on live socket must NOT trigger reconnect banner.
        socket.debugHandleServerErrorForTest(
          const <String, dynamic>{'code': 'NOT_FOUND'},
          transportConnected: true,
        );
        await tester.pump(const Duration(milliseconds: 1800));
        expect(find.textContaining('Đang kết nối lại'), findsNothing);

        // 4. Real socket drop -> shows banner after 1.5s; recovery clears it immediately!
        socket.pushStatus(SocketStatus.reconnecting);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 1700));
        expect(controller.connectionStateNotifier.value.bannerConnected, isFalse);

        socket.pushStatus(SocketStatus.connected);
        socket.push('room:snapshot', <String, dynamic>{
          'room': <String, dynamic>{
            'id': 'room-r4',
            'title': 'hello',
            'status': 'live',
            'djOnline': true,
            'listenerCount': 2,
            'seatCount': 8,
            'dj': <String, dynamic>{
              'id': 'u-dj',
              'username': 'dj_host',
              'displayName': 'Thùy Duy',
            },
            'seats': const <dynamic>[],
          },
          'messages': const <dynamic>[],
        });
        await tester.pump(const Duration(milliseconds: 50));
        expect(controller.isReconnecting, isFalse);
        expect(controller.connectionStateNotifier.value.bannerConnected, isTrue);
        expect(find.textContaining('Đang kết nối lại'), findsNothing);
        expect(controller.viewerCount, 2);

        // 5. Send Gift #1 (Bình Yên Đồng Quê 200 xu) via ∞ xu LuxuryGiftDrawer ->
        //    succeeds, closes cleanly without freeze, single Web audio player used.
        var drawerClosed = false;
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.dark(),
            home: Scaffold(
              body: LuxuryGiftDrawer(
                gifts: kGiftCatalog,
                targets: const <GiftTarget>[
                  GiftTarget(id: 'u-dj', name: 'Thùy Duy', initials: 'TD', isHost: true),
                ],
                balance: controller.giftSender.balance,
                unlimited: true,
                onClose: () => drawerClosed = true,
                onSend: (gift, target) => controller.sendGiftTo(gift, target.id),
              ),
            ),
          ),
        );
        await tester.pump();
        expect(find.text('∞'), findsOneWidget);

        await tester.tap(find.byKey(const ValueKey('gift-tier-tab-3')));
        await tester.pump();
        await tester.tap(find.byKey(const ValueKey('gift-tile-gift_countryside_couple')));
        await tester.pump();
        await tester.tap(find.text('Tặng'));
        await tester.pump(const Duration(milliseconds: 100));

        expect(giftRequests.length, 1);
        expect(giftRequests.first['giftId'], kGiftCountryside);
        expect(drawerClosed, isTrue);
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        await tester.runAsync(() async {
          await controller.leaveRoom();
          controller.dispose();
          await giftAudio.dispose();
        });
        mini.dispose();
        connectivity.dispose();
        socket.dispose();
      },
    );

    test('PerfectNegotiationLogic.shouldPrunePeer preserves active inbound ghost listeners for speakers', () {
      expect(
        PerfectNegotiationLogic.shouldPrunePeer(
          inWanted: true,
          isInboundListener: false,
          selfIsSpeaker: true,
          isTerminalFailure: false,
        ),
        isFalse,
      );
      expect(
        PerfectNegotiationLogic.shouldPrunePeer(
          inWanted: false,
          isInboundListener: true,
          selfIsSpeaker: true,
          isTerminalFailure: false,
        ),
        isFalse,
      );
      expect(
        PerfectNegotiationLogic.shouldPrunePeer(
          inWanted: false,
          isInboundListener: false,
          selfIsSpeaker: true,
          isTerminalFailure: false,
        ),
        isTrue,
      );
      expect(
        PerfectNegotiationLogic.shouldPrunePeer(
          inWanted: false,
          isInboundListener: true,
          selfIsSpeaker: false,
          isTerminalFailure: false,
        ),
        isTrue,
      );
      expect(
        PerfectNegotiationLogic.shouldPrunePeer(
          inWanted: false,
          isInboundListener: true,
          selfIsSpeaker: true,
          isTerminalFailure: true,
        ),
        isTrue,
      );
    });

    testWidgets('ConnectionBanner syncs immediately when failed flag changes while disconnected', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: ConnectionBanner(
              connected: false,
              failed: false,
              showAfter: Duration(seconds: 10),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('Mất kết nối'), findsNothing);

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: ConnectionBanner(
              connected: false,
              failed: true,
              showAfter: Duration(seconds: 10),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('Mất kết nối'), findsOneWidget);

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: ConnectionBanner(
              connected: true,
              failed: false,
              showAfter: Duration(seconds: 10),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('Mất kết nối'), findsNothing);
      expect(find.textContaining('Đang kết nối lại'), findsNothing);
    });

    testWidgets(
      'Sending all 5 gifts sequentially plus rapid combo on LiveRoomPage runs smoothly with zero exceptions',
      (tester) async {
        tester.view.physicalSize = const Size(420, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);
        SharedPreferences.setMockInitialValues(<String, Object>{});
        final store = await LocalStore.open();
        final settings = AppSettings(store);
        await settings.load();

        final socket = _ControllableSocket();
        final sentIds = <String>[];
        var seq = 0;

        final api = ApiClient(
          baseUrl: 'https://api.dnkradio.test',
          store: store,
          clock: ClockSync(),
          httpClient: MockClient((req) async {
            if (req.url.path.endsWith('/gifts/send')) {
              final body = jsonDecode(req.body) as Map<String, dynamic>;
              final giftId = '${body['giftId']}';
              sentIds.add(giftId);
              seq++;
              return http.Response(
                jsonEncode(<String, dynamic>{
                  'balance': -1,
                  'unlimited': true,
                  'comboKey': 'ck-all5-$giftId',
                  'comboCount': seq,
                  'transactionId': 'tx-all5-$seq',
                  'event': <String, dynamic>{
                    'eventId': 'evt-all5-$seq',
                    'roomId': 'room-all5',
                    'giftId': giftId,
                    'count': 1,
                  },
                }),
                200,
              );
            }
            return http.Response(
              jsonEncode(<String, dynamic>{'ok': true, 'items': const <dynamic>[]}),
              200,
            );
          }),
        );
        api.applySession(accessToken: 'tok-all5', refreshToken: 'ref-all5');

        final auth = AuthState(
          api: api,
          socket: socket,
          store: store,
          settings: settings,
        );
        await auth.applyUser(const User(
          id: 'u-vip-all5',
          username: 'vip_guest_all5',
          displayName: 'Khách VIP 10',
          diamonds: -1,
          isUnlimitedDiamonds: true,
          ghostMode: true,
          vipTier: 10,
        ));

        final mini = MiniPlayerState();
        final connectivity = ConnectivityState();
        final services = AppServices(
          store: store,
          settings: settings,
          api: api,
          socket: socket,
          miniPlayer: mini,
          flags: FeatureFlags(),
          connectivity: connectivity,
        );

        final webPlayers = <_CountingGiftPlayer>[];
        final giftAudio = GiftAudioEngine(
          singleSharedPlayer: true,
          playerFactory: () {
            final p = _CountingGiftPlayer();
            webPlayers.add(p);
            return p;
          },
          voiceActive: () => false,
        );

        final controller = LiveRoomController(
          args: const LiveRoomArgs(roomId: 'room-all5', isHost: false),
          api: api,
          socket: socket,
          auth: auth,
          settings: settings,
          miniPlayer: mini,
          giftAudio: giftAudio,
        );

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              Provider<AppServices>.value(value: services),
              ChangeNotifierProvider<AuthState>.value(value: auth),
              ChangeNotifierProvider<AppSettings>.value(value: settings),
              ChangeNotifierProvider<MiniPlayerState>.value(value: mini),
              Provider<ConnectivityState>.value(value: connectivity),
            ],
            child: MaterialApp(
              theme: AppTheme.dark(),
              home: LiveRoomPage(
                args: const LiveRoomArgs(roomId: 'room-all5', isHost: false),
                controllerOverride: controller,
              ),
            ),
          ),
        );
        socket.push('room:snapshot', <String, dynamic>{
          'room': <String, dynamic>{
            'id': 'room-all5',
            'title': 'hello',
            'topic': 'tam_su',
            'status': 'live',
            'djOnline': true,
            'listenerCount': 1,
            'seatCount': 8,
            'dj': <String, dynamic>{
              'id': 'u-dj-all5',
              'username': 'dj_host_all5',
              'displayName': 'DJ Chủ Phòng',
            },
            'seats': const <dynamic>[],
          },
          'messages': const <dynamic>[],
        });
        await tester.pump(const Duration(milliseconds: 100));

        // Rapid 3x flower combo + all 5 cinematic gifts (Bicycle, Forever Together, Fireworks, Countryside, VIP Meteor)
        for (var i = 0; i < 3; i++) {
          final res = await controller.sendGiftTo(kGiftCatalog[0], 'u-dj-all5');
          expect(res.ok, isTrue);
          await tester.pump(const Duration(milliseconds: 80));
        }
        for (final gift in kGiftCatalog.skip(1)) {
          final res = await controller.sendGiftTo(gift, 'u-dj-all5');
          expect(res.ok, isTrue, reason: 'send ${gift.code} failed');
          for (var f = 0; f < 4; f++) {
            await tester.pump(const Duration(milliseconds: 250));
          }
          expect(tester.takeException(), isNull, reason: 'exception during ${gift.code}');
        }

        expect(sentIds.length, 3 + kGiftCatalog.length - 1);
        expect(sentIds.toSet(), containsAll(kGiftIds));
        expect(giftAudio.allocatedPlayerCount, lessThanOrEqualTo(1));

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        await tester.runAsync(() async {
          await controller.leaveRoom();
          controller.dispose();
          await giftAudio.dispose();
        });
        mini.dispose();
        connectivity.dispose();
        socket.dispose();
      },
    );

    test('LiveRoomController.retry repairs audio when joined and blocks/stops mic while seat is hostMuted', () async {
      const pathChannel = MethodChannel('plugins.flutter.io/path_provider');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        pathChannel,
        (call) async => Directory.systemTemp.path,
      );
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(pathChannel, null),
      );
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await SharedPreferences.getInstance();
      final store = LocalStore(prefs);
      final settings = AppSettings(store);
      final socket = _ControllableSocket();
      var joinCalls = 0;

      final api = ApiClient(
        baseUrl: 'https://api.dnkradio.test',
        store: store,
        clock: ClockSync(),
        httpClient: MockClient((req) async {
          if (req.url.path.endsWith('/join')) {
            joinCalls++;
            return http.Response(
              jsonEncode(<String, dynamic>{
                'room': <String, dynamic>{
                  'id': 'room-hm',
                  'title': 'Host Mute Room',
                  'topic': 'tam_su',
                  'status': 'live',
                  'djOnline': true,
                  'listenerCount': 2,
                  'seatCount': 4,
                  'dj': <String, dynamic>{
                    'id': 'dj-hm',
                    'username': 'dj_hm',
                    'displayName': 'DJ HM',
                  },
                  'seats': <dynamic>[
                    <String, dynamic>{
                      'index': 0,
                      'state': 'occupied',
                      'micMuted': false,
                      'hostMuted': true,
                      'user': <String, dynamic>{
                        'id': 'u-seat-hm',
                        'username': 'guest_hm',
                        'displayName': 'Guest HM',
                      },
                    },
                  ],
                },
                'messages': const <dynamic>[],
                'iceServers': const <dynamic>[],
              }),
              200,
            );
          }
          if (req.url.path.endsWith('/leave')) {
            return http.Response(jsonEncode(<String, dynamic>{'ok': true}), 200);
          }
          return http.Response(jsonEncode(<String, dynamic>{'ok': true, 'items': const <dynamic>[]}), 200);
        }),
      );
      api.applySession(accessToken: 'tok-hm', refreshToken: 'ref-hm');

      final auth = AuthState(
        api: api,
        socket: socket,
        store: store,
        settings: settings,
      );
      await auth.applyUser(const User(
        id: 'u-seat-hm',
        username: 'guest_hm',
        displayName: 'Guest HM',
      ));

      final mini = MiniPlayerState();
      final fakeEngine = _ControllableAudioEngine(socket);
      final controller = LiveRoomController(
        args: const LiveRoomArgs(roomId: 'room-hm', isHost: false),
        api: api,
        socket: socket,
        auth: auth,
        settings: settings,
        miniPlayer: mini,
        engine: fakeEngine,
      );

      await controller.start();
      expect(joinCalls, 1);
      expect(controller.joined, isTrue);
      expect(controller.canPublish, isTrue);

      // While seated with hostMuted=true, toggling mic ON must be blocked cleanly.
      await controller.toggleMic(true);
      expect(controller.isMicOn, isFalse);
      expect(fakeEngine.startMicCalls, 0);

      // Calling retry() while already joined must repair audio mesh instead of re-joining REST.
      await controller.retry();
      expect(joinCalls, 1);
      expect(socket.ensureConnectedCalls, 1);
      expect(fakeEngine.repairCalls, 1);

      // Simulate seat unmuted by host -> mic can start; subsequent seat:update with hostMuted=true stops it.
      socket.push('seat:update', <String, dynamic>{
        'roomId': 'room-hm',
        'seatVersion': 2,
        'seats': <dynamic>[
          <String, dynamic>{
            'index': 0,
            'state': 'occupied',
            'micMuted': false,
            'hostMuted': false,
            'user': <String, dynamic>{
              'id': 'u-seat-hm',
              'username': 'guest_hm',
              'displayName': 'Guest HM',
            },
          },
        ],
      });
      await Future<void>.delayed(Duration.zero);
      await controller.toggleMic(true);
      expect(controller.isMicOn, isTrue);
      expect(fakeEngine.startMicCalls, 1);

      socket.push('seat:update', <String, dynamic>{
        'roomId': 'room-hm',
        'seatVersion': 3,
        'seats': <dynamic>[
          <String, dynamic>{
            'index': 0,
            'state': 'occupied',
            'micMuted': true,
            'hostMuted': true,
            'user': <String, dynamic>{
              'id': 'u-seat-hm',
              'username': 'guest_hm',
              'displayName': 'Guest HM',
            },
          },
        ],
      });
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(controller.isMicOn, isFalse);
      expect(fakeEngine.stopMicCalls, greaterThanOrEqualTo(1));

      await controller.leaveRoom();
      controller.dispose();
      mini.dispose();
      socket.dispose();
    });
  });
}
