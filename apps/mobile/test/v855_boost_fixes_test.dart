import 'dart:async';
import 'dart:typed_data';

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
import 'package:dnk_radio/core/state/live_presence_state.dart';
import 'package:dnk_radio/core/state/mini_player.dart';
import 'package:dnk_radio/core/storage/local_store.dart';
import 'package:dnk_radio/core/theme/app_theme.dart';
import 'package:dnk_radio/core/widgets/common.dart';
import 'package:dnk_radio/features/chat/dm_models.dart';
import 'package:dnk_radio/features/chat/dm_stickers.dart';
import 'package:dnk_radio/features/gift/gift_audio_engine.dart';
import 'package:dnk_radio/features/gift/gift_config.dart';
import 'package:dnk_radio/features/live/live_room_controller.dart';
import 'package:dnk_radio/features/live/live_room_page.dart';
import 'package:dnk_radio/features/profile/edit_profile_page.dart';
import 'package:dnk_radio/features/social/v6_social_retention_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeSession extends ChangeNotifier implements LiveAudioSession {
  _FakeSession(this._room);

  final Room _room;
  bool left = false;
  bool disposedSession = false;

  @override
  Room? get room => _room;
  @override
  bool get isMicOn => false;
  @override
  bool get isConnected => true;
  @override
  bool get isReconnecting => false;
  @override
  bool get isMuted => false;
  @override
  Duration get elapsed => const Duration(minutes: 2);
  @override
  void expand() {}
  @override
  void collapse() {}
  @override
  Future<void> setMuted(bool muted) async {}
  @override
  Future<void> toggleMic(bool on) async {}
  @override
  Future<void> leaveRoom() async {
    left = true;
  }

  @override
  Future<void> disposeSession() async {
    disposedSession = true;
  }
}

class _StubSocket extends SocketClient {
  _StubSocket() : super(clock: ClockSync()) {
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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => LivePresence.instance.reset());
  tearDown(() => LivePresence.instance.reset());

  group('Track 1 & 3 — MiniPlayerState never silently kicks expanded viewers or reacts to transient stale/reconcile', () {
    test('expanded LiveRoomPage session is NOT auto-left by MiniPlayerState when LivePresence marks ended', () async {
      final mini = MiniPlayerState();
      addTearDown(mini.dispose);

      final room = Room(
        id: 'room-exp-1',
        title: 'Phòng Đang Mở',
        dj: const User(id: 'dj-1', username: 'dj1', displayName: 'DJ Ngọc'),
      );
      final session = _FakeSession(room);
      mini.attach(session); // sets _expanded = true
      expect(mini.isExpanded, isTrue);

      LivePresence.instance.markEnded('room-exp-1', terminal: true);
      await Future<void>.delayed(const Duration(milliseconds: 30));

      expect(session.left, isFalse, reason: 'LiveRoomPage owns the DJ-ended dialog; MiniPlayerState must not silently call leaveRoom()');
      expect(mini.hasSession, isTrue);
    });

    test('collapsed mini-player ignores transient stale & reconcile misses, detaches ONLY on confirmed terminal end', () async {
      final mini = MiniPlayerState();
      addTearDown(mini.dispose);

      final room = Room(
        id: 'room-min-1',
        title: 'Phòng Thu Nhỏ',
        dj: const User(id: 'dj-2', username: 'dj2', displayName: 'DJ Lâm'),
      );
      final session = _FakeSession(room);
      mini.attach(session);
      mini.collapse();
      expect(mini.isExpanded, isFalse);

      // 1. Transient DJ network blip (`stale` => terminal: false) must NOT kick listener
      LivePresence.instance.markEnded('room-min-1', terminal: false);
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(session.left, isFalse, reason: 'transient DJ stale blip must not kick collapsed mini-player');
      expect(mini.hasSession, isTrue);

      // 2. Lobby reconcile missing the room must NOT kick listener
      LivePresence.instance.markLive('dj-2', 'room-min-1', serverTimeMs: DateTime.now().millisecondsSinceEpoch + 100);
      LivePresence.instance.reconcile(const <Room>[]);
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(session.left, isFalse, reason: 'lobby pagination/reconcile must not kick collapsed mini-player');
      expect(mini.hasSession, isTrue);

      // 3. Confirmed terminal end (`dj_ended`) DOES detach the collapsed mini-player cleanly
      LivePresence.instance.markEnded(
        'room-min-1',
        serverTimeMs: DateTime.now().millisecondsSinceEpoch + 500,
        terminal: true,
      );
      await Future<void>.delayed(const Duration(milliseconds: 40));
      expect(session.left, isTrue);
      expect(mini.hasSession, isFalse);
    });

    testWidgets('LiveRoomPage shows clear DJ-closed notification dialog instead of silently popping out', (tester) async {
      tester.view.physicalSize = const Size(420, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      SharedPreferences.setMockInitialValues(<String, Object>{});
      final store = await LocalStore.open();
      final settings = AppSettings(store);
      await settings.load();
      final socket = _StubSocket();
      LivePresence.instance.attach(socket);
      addTearDown(LivePresence.instance.detach);

      final api = ApiClient(
        baseUrl: 'https://api.dnkradio.test',
        store: store,
        clock: ClockSync(),
        httpClient: MockClient((req) async => http.Response('{"ok":true,"items":[]}', 200)),
      );
      api.applySession(accessToken: 'tok-fan', refreshToken: 'ref-fan');
      final auth = AuthState(api: api, socket: socket, store: store, settings: settings);
      await auth.applyUser(const User(id: 'u-fan', username: 'fan1', displayName: 'Khán Giả'));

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
      final controller = LiveRoomController(
        args: const LiveRoomArgs(roomId: 'room-close-1', isHost: false),
        api: api,
        socket: socket,
        auth: auth,
        settings: settings,
        miniPlayer: mini,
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
              args: const LiveRoomArgs(roomId: 'room-close-1', isHost: false),
              controllerOverride: controller,
            ),
          ),
        ),
      );
      socket.push('room:snapshot', <String, dynamic>{
        'room': <String, dynamic>{
          'id': 'room-close-1',
          'title': 'Đêm Nhạc Trịnh',
          'status': 'live',
          'djOnline': true,
          'listenerCount': 3,
          'dj': <String, dynamic>{'id': 'u-dj', 'username': 'dj_trinh', 'displayName': 'DJ Minh Anh'},
          'seats': const <dynamic>[],
        },
        'messages': const <dynamic>[],
      });
      await tester.pump(const Duration(milliseconds: 80));

      // Simulate BOTH `live:state` and `room:ended` arriving when DJ closes the room!
      socket.push('live:state', <String, dynamic>{
        'roomId': 'room-close-1',
        'djId': 'u-dj',
        'isLive': false,
        'reason': 'dj_ended',
        'serverTimeMs': DateTime.now().millisecondsSinceEpoch,
      });
      socket.push('room:ended', <String, dynamic>{
        'roomId': 'room-close-1',
        'djId': 'u-dj',
        'djName': 'DJ Minh Anh',
        'title': 'Đêm Nhạc Trịnh',
        'reason': 'dj_ended',
        'message': 'DJ Minh Anh đã kết thúc phòng Live.',
      });
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));
      await tester.pump(const Duration(milliseconds: 120));

      expect(find.text('Phòng Live đã kết thúc'), findsOneWidget);
      expect(find.textContaining('DJ Minh Anh'), findsWidgets);
      expect(find.text('Về sảnh chính'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      await tester.runAsync(() async {
        await controller.leaveRoom();
        controller.dispose();
      });
      mini.dispose();
      connectivity.dispose();
      socket.dispose();
    });
  });

  group('Track 4 — normalizePickedImageBytes magic-byte sniffing', () {
    test('identifies JPEG, PNG, WebP, and GIF magic bytes even when filename/mime hint are absent', () async {
      final jpg = await normalizePickedImageBytes(Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10]));
      expect(jpg.mimeType, 'image/jpeg');

      final png = await normalizePickedImageBytes(
        Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00]),
      );
      expect(png.mimeType, 'image/png');

      final webp = await normalizePickedImageBytes(
        Uint8List.fromList([0x52, 0x49, 0x46, 0x46, 0x10, 0x00, 0x00, 0x00, 0x57, 0x45, 0x42, 0x50]),
      );
      expect(webp.mimeType, 'image/webp');

      final gif = await normalizePickedImageBytes(
        Uint8List.fromList([0x47, 0x49, 0x46, 0x38, 0x39, 0x61, 0x01, 0x00]),
      );
      expect(gif.mimeType, 'image/gif');
    });
  });

  group('Track 6 — Moments24hMutualRail auto-hides expired 24h items & renders upgraded cards', () {
    testWidgets('hides expired moments immediately and renders active ones with countdown', (tester) async {
      final now = DateTime.now().millisecondsSinceEpoch;
      final items = <Moment24hItem>[
        Moment24hItem(
          id: 'm-expired',
          authorName: 'Đã Hết Hạn',
          caption: 'Khoảnh khắc quá 24h phải biến mất',
          mediaUrl: '',
          mediaType: 'voice',
          expiresAtMs: now - 5000,
        ),
        Moment24hItem(
          id: 'm-active',
          authorName: 'Bạn Thân Đêm',
          caption: 'Chúc ngủ ngon nhé!',
          mediaUrl: '',
          mediaType: 'voice',
          expiresAtMs: now + const Duration(hours: 5, minutes: 30).inMilliseconds,
        ),
      ];

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(),
          home: Scaffold(
            body: Moments24hMutualRail(
              moments: items,
              nowMs: now,
              onCreateTap: () {},
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('Đã Hết Hạn'), findsNothing, reason: 'expired >24h moment must auto-disappear');
      expect(find.text('Khoảnh khắc quá 24h phải biến mất'), findsNothing);
      expect(find.text('Bạn Thân Đêm'), findsOneWidget);
      expect(find.text('Chúc ngủ ngon nhé!'), findsOneWidget);
      expect(find.text('5h 30p'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('Track 7 — Character expression stickers (nhan_vat)', () {
    testWidgets('renders all 12 custom-painted character expressions cleanly with zero exceptions', (tester) async {
      const pack = DmStickerPack(pack: 'nhan_vat', items: <DmSticker>[]);
      expect(pack.label, 'Nhân vật');

      const ids = <String>[
        'nv_meo_vui',
        'nv_meo_yeu',
        'nv_tho_khoc',
        'nv_gau_gian',
        'nv_cao_ngai',
        'nv_cun_chao',
        'nv_meo_ngu',
        'nv_tho_hon',
        'nv_gau_co_len',
        'nv_cao_bat_ngo',
        'nv_meo_dj',
        'nv_cun_cuoi',
      ];

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(),
          home: Scaffold(
            body: Wrap(
              children: [
                for (final id in ids) DmStickerArt(stickerId: id, size: 72),
              ],
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.byType(DmStickerArt), findsNWidgets(12));
      expect(tester.takeException(), isNull);
    });

    test('dmPreview maps nv_* character stickers to friendly Vietnamese fallback label', () {
      const msg = DmMessage(
        id: 'm1',
        conversationId: 'c1',
        senderId: 'u1',
        type: 'sticker',
        text: '',
        stickerId: 'nv_meo_dj',
        stickerEmoji: '',
        createdAt: null,
      );
      expect(dmPreview(msg), 'Biểu cảm nhân vật');
    });

    testWidgets('DmStickerArt grid stays overflow-free at narrow 320px width and 1.3x textScale', (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final items = <DmSticker>[
        const DmSticker(id: 'nv_meo_vui', pack: 'nhan_vat', emoji: '😺', name: 'Mèo vui vẻ'),
        const DmSticker(id: 'nv_meo_dj', pack: 'nhan_vat', emoji: '🎧', name: 'Mèo DJ'),
        const DmSticker(id: 'nv_tho_hon', pack: 'nhan_vat', emoji: '😘', name: 'Thỏ hôn gió'),
        const DmSticker(id: 'nv_gau_co_len', pack: 'nhan_vat', emoji: '💪', name: 'Gấu cố lên'),
      ];
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(
            size: Size(320, 640),
            textScaler: TextScaler.linear(1.3),
          ),
          child: MaterialApp(
            theme: AppTheme.dark(),
            home: Scaffold(
              body: SizedBox(
                height: 260,
                child: GridView.builder(
                  padding: const EdgeInsets.all(12),
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 4,
                    mainAxisSpacing: 10,
                    crossAxisSpacing: 10,
                    childAspectRatio: 0.84,
                  ),
                  itemCount: items.length,
                  itemBuilder: (_, i) => Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Expanded(
                        child: Center(
                          child: FittedBox(
                            fit: BoxFit.contain,
                            child: DmStickerArt(stickerId: items[i].id, size: 58),
                          ),
                        ),
                      ),
                      Text(
                        items[i].name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 9.5),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
    });
  });

  group('Adversarial Review Fixes — Keepalive, Gift Shared Audio, Already-Ended Race, Web Avatar Hit-Test', () {
    test('Track 1: SocketClient.shouldRecycleKeepalive never disconnects throttled idle tabs before probing', () {
      final t0 = DateTime(2026, 12, 11, 2, 0, 0);
      // 65s of silence on a background browser tab with NO probe sent yet -> must NOT disconnect!
      expect(
        SocketClient.shouldRecycleKeepalive(
          now: t0.add(const Duration(seconds: 65)),
          lastInboundAt: t0,
          awaitingPongSince: null,
        ),
        isFalse,
      );
      // Probe sent 10s ago -> still waiting for pong, must NOT disconnect!
      expect(
        SocketClient.shouldRecycleKeepalive(
          now: t0.add(const Duration(seconds: 80)),
          lastInboundAt: t0,
          awaitingPongSince: t0.add(const Duration(seconds: 70)),
        ),
        isFalse,
      );
      // Probe unanswered for 25s AND total silence 80s -> genuine dead NAT socket, recycle!
      expect(
        SocketClient.shouldRecycleKeepalive(
          now: t0.add(const Duration(seconds: 80)),
          lastInboundAt: t0,
          awaitingPongSince: t0.add(const Duration(seconds: 55)),
        ),
        isTrue,
      );
    });

    test('Track 2: Web singleSharedPlayer GiftAudioEngine protects active VFX gift from flower combo interrupts', () async {
      final calls = <String>[];
      final fakePlayer = _RecordingGiftPlayer(calls);
      final engine = GiftAudioEngine(
        playerFactory: () => fakePlayer,
        singleSharedPlayer: true,
      );
      addTearDown(engine.dispose);

      // Start a high-tier VFX gift on the shared Web player
      await engine.play(kGiftBicycle, durationMs: 4000, audioVolume: 0.7, restart: true);
      expect(engine.isPlaying(kGiftBicycle), isTrue);
      final callsAfterVfx = List<String>.from(calls);

      // Spam 5 rapid flower combo taps while the VFX gift is actively playing
      for (var i = 0; i < 5; i++) {
        await engine.play(kGiftFlower, durationMs: 1200, audioVolume: 0.5, restart: false);
      }

      // The shared player must NOT have stopped, re-preloaded, or swapped src for flower!
      expect(calls, equals(callsAfterVfx));
      expect(engine.isPlaying(kGiftBicycle), isTrue);
    });

    testWidgets('Track 3: LiveRoomPage still displays DJ-ended dialog if room already ended before _boot finishes', (tester) async {
      tester.view.physicalSize = const Size(420, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      SharedPreferences.setMockInitialValues(<String, Object>{});
      final store = await LocalStore.open();
      final settings = AppSettings(store);
      await settings.load();
      final socket = _StubSocket();
      LivePresence.instance.attach(socket);
      addTearDown(LivePresence.instance.detach);

      final api = ApiClient(
        baseUrl: 'https://api.dnkradio.test',
        store: store,
        clock: ClockSync(),
        httpClient: MockClient((req) async => http.Response('{"ok":true,"items":[]}', 200)),
      );
      api.applySession(accessToken: 'tok-fan2', refreshToken: 'ref-fan2');
      final auth = AuthState(api: api, socket: socket, store: store, settings: settings);
      await auth.applyUser(const User(id: 'u-fan2', username: 'fan2', displayName: 'Khán Giả 2'));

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
      final controller = LiveRoomController(
        args: const LiveRoomArgs(roomId: 'room-already-ended', isHost: false),
        api: api,
        socket: socket,
        auth: auth,
        settings: settings,
        miniPlayer: mini,
      );
      // Room ends BEFORE LiveRoomPage even mounts!
      socket.push('room:ended', <String, dynamic>{
        'roomId': 'room-already-ended',
        'djId': 'u-dj',
        'djName': 'DJ Đã Đóng',
        'title': 'Phòng Đêm',
        'reason': 'dj_ended',
        'message': 'DJ Đã Đóng đã kết thúc phòng Live.',
      });
      await tester.pump();
      expect(controller.isEnded, isTrue);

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
              args: const LiveRoomArgs(roomId: 'room-already-ended', isHost: false),
              controllerOverride: controller,
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));
      await tester.pump(const Duration(milliseconds: 120));

      expect(find.text('Phòng Live đã kết thúc'), findsOneWidget);
      expect(find.text('Về sảnh chính'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      await tester.runAsync(() async {
        await controller.leaveRoom();
        controller.dispose();
      });
      mini.dispose();
      connectivity.dispose();
      socket.dispose();
    });

    testWidgets('Track 4: EditProfilePage avatar & camera badge sit 100% inside hit-test bounds with explicit button', (tester) async {
      tester.view.physicalSize = const Size(420, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      SharedPreferences.setMockInitialValues(<String, Object>{});
      final store = await LocalStore.open();
      final settings = AppSettings(store);
      await settings.load();
      final socket = _StubSocket();
      final api = ApiClient(
        baseUrl: 'https://api.dnkradio.test',
        store: store,
        clock: ClockSync(),
        httpClient: MockClient((req) async => http.Response('{"ok":true}', 200)),
      );
      final auth = AuthState(api: api, socket: socket, store: store, settings: settings);
      await auth.applyUser(const User(id: 'u-edit', username: 'webuser', displayName: 'Web User'));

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
            home: const EditProfilePage(),
          ),
        ),
      );
      await tester.pump();

      final avatarFinder = find.byKey(const ValueKey('edit-profile-avatar-tap'));
      final btnFinder = find.byKey(const ValueKey('edit-profile-avatar-btn'));
      expect(avatarFinder, findsOneWidget);
      expect(btnFinder, findsOneWidget);
      expect(find.text('Đổi ảnh đại diện'), findsOneWidget);

      // Verify the avatar's bottom-right camera badge corner actually hit-tests to the avatar widget!
      final avatarRect = tester.getRect(avatarFinder);
      final cameraBadgePoint = Offset(avatarRect.right - 6, avatarRect.bottom - 6);
      final hitResult = tester.hitTestOnBinding(cameraBadgePoint);
      final avatarRender = tester.renderObject(avatarFinder);
      expect(
        hitResult.path.any((entry) => entry.target == avatarRender),
        isTrue,
        reason: 'Bottom-right camera badge of avatar must NOT be clipped out of parent Stack hit-test bounds',
      );
      expect(tester.takeException(), isNull);

      mini.dispose();
      connectivity.dispose();
      socket.dispose();
    });

    test('Minor Gap 4b: _onV6BatchFrame handles canonical {kind, payload} priority frames and legacy {type, data}', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final store = await LocalStore.open();
      final settings = AppSettings(store);
      await settings.load();
      final socket = _StubSocket();
      final api = ApiClient(
        baseUrl: 'https://api.dnkradio.test',
        store: store,
        clock: ClockSync(),
        httpClient: MockClient((req) async => http.Response('{"ok":true,"items":[]}', 200)),
      );
      api.applySession(accessToken: 'tok-batch', refreshToken: 'ref-batch');
      final auth = AuthState(api: api, socket: socket, store: store, settings: settings);
      await auth.applyUser(const User(id: 'u-batch', username: 'batcher', displayName: 'Batch Tester'));
      final mini = MiniPlayerState();

      final controller = LiveRoomController(
        args: const LiveRoomArgs(roomId: 'room-batch-1', isHost: false),
        api: api,
        socket: socket,
        auth: auth,
        settings: settings,
        miniPlayer: mini,
      );
      addTearDown(() async {
        await controller.leaveRoom();
        controller.dispose();
        mini.dispose();
        socket.dispose();
      });

      socket.push('room:snapshot', <String, dynamic>{
        'room': <String, dynamic>{
          'id': 'room-batch-1',
          'title': 'Batch Room',
          'status': 'live',
          'djOnline': true,
          'listenerCount': 5,
          'dj': <String, dynamic>{'id': 'u-dj', 'username': 'dj_b', 'displayName': 'DJ Batch'},
          'seats': const <dynamic>[],
        },
        'messages': const <dynamic>[],
      });
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(controller.viewerCount, 5);
      expect(controller.managerIds, isEmpty);

      // Push backend canonical `{ kind, payload }` priority items via `room:batch`
      socket.push('room:batch', <String, dynamic>{
        't': 'room:batch',
        'roomId': 'room-batch-1',
        'ts': DateTime.now().millisecondsSinceEpoch,
        'priority': <Map<String, dynamic>>[
          <String, dynamic>{
            'kind': 'room:count',
            'payload': <String, dynamic>{'roomId': 'room-batch-1', 'count': 42},
          },
          <String, dynamic>{
            'kind': 'dj:managers_update',
            'payload': <String, dynamic>{
              'roomId': 'room-batch-1',
              'managerIds': <String>['mgr-1', 'mgr-2'],
            },
          },
        ],
        'chat': const <dynamic>[],
      });
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(controller.viewerCount, 42);
      expect(controller.managerIds, containsAll(<String>['mgr-1', 'mgr-2']));

      // Also verify legacy `{ type, data }` shape remains backward-compatible
      socket.push('room:batch', <String, dynamic>{
        't': 'room:batch',
        'roomId': 'room-batch-1',
        'ts': DateTime.now().millisecondsSinceEpoch,
        'priority': <Map<String, dynamic>>[
          <String, dynamic>{
            'type': 'room:count',
            'data': <String, dynamic>{'roomId': 'room-batch-1', 'count': 77},
          },
        ],
        'chat': const <dynamic>[],
      });
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(controller.viewerCount, 77);

      // Push canonical `gift:play` (v6 sendVapPagGiftAtomic shape: giftCode + receiverId + diamondCost,
      // even WITHOUT nested `gift`/`receiver` maps) AND `gift:received` via `room:batch`, and verify
      // GiftCoordinator actually parses & accepts both while deduplicating duplicate eventIds.
      final acceptedGifts = <GiftEvent>[];
      final giftSub = controller.giftCoordinator.accepted.listen(acceptedGifts.add);
      addTearDown(giftSub.cancel);

      socket.push('room:batch', <String, dynamic>{
        't': 'room:batch',
        'roomId': 'room-batch-1',
        'ts': DateTime.now().millisecondsSinceEpoch,
        'priority': <Map<String, dynamic>>[
          <String, dynamic>{
            'kind': 'gift:play',
            'payload': <String, dynamic>{
              'eventId': 'evt-vap-1',
              'roomId': 'room-batch-1',
              'giftCode': 'gift_flower',
              'giftName': 'Bông Hoa',
              'sender': <String, dynamic>{'id': 'u-fan', 'displayName': 'Fan V6'},
              'receiverId': 'u-dj',
              'receiverName': 'DJ Batch',
              'count': 3,
              'diamondCost': 3,
            },
          },
          <String, dynamic>{
            'kind': 'gift:received',
            'payload': <String, dynamic>{
              'eventId': 'evt-v73-2',
              'roomId': 'room-batch-1',
              'giftId': 'gift_bicycle',
              'gift': <String, dynamic>{'code': 'gift_bicycle', 'name': 'Xe Đạp', 'diamonds': 10},
              'sender': <String, dynamic>{'id': 'u-fan-2', 'displayName': 'Fan V73'},
              'receiver': <String, dynamic>{'id': 'u-dj', 'displayName': 'DJ Batch'},
              'quantity': 2,
              'startsAtMs': DateTime.now().millisecondsSinceEpoch,
            },
          },
        ],
        'chat': const <dynamic>[],
      });
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(acceptedGifts.length, 2);
      expect(acceptedGifts[0].eventId, 'evt-vap-1');
      expect(acceptedGifts[0].gift.code, 'gift_flower');
      expect(acceptedGifts[0].receiver.id, 'u-dj');
      expect(acceptedGifts[0].receiver.displayName, 'DJ Batch');
      expect(acceptedGifts[0].count, 3);
      expect(acceptedGifts[0].paidDiamonds, 3);
      expect(acceptedGifts[1].eventId, 'evt-v73-2');
      expect(acceptedGifts[1].gift.code, 'gift_bicycle');
      expect(controller.giftCoordinator.slots.value.length, 2);

      // Re-delivering the same eventId directly via `gift:received` must deduplicate cleanly
      socket.push('gift:received', <String, dynamic>{
        'eventId': 'evt-vap-1',
        'roomId': 'room-batch-1',
        'giftId': 'gift_flower',
        'sender': <String, dynamic>{'id': 'u-fan', 'displayName': 'Fan V6'},
        'receiver': <String, dynamic>{'id': 'u-dj', 'displayName': 'DJ Batch'},
        'quantity': 3,
      });
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(acceptedGifts.length, 2);
    });
  });
}

class _RecordingGiftPlayer implements GiftPlayer {
  _RecordingGiftPlayer(this.calls);

  final List<String> calls;

  @override
  Future<void> preload(String assetPath) async {
    calls.add('preload:$assetPath');
  }

  @override
  Future<void> setVolume(double volume) async {
    calls.add('vol:${volume.toStringAsFixed(2)}');
  }

  @override
  Future<void> start() async {
    calls.add('start');
  }

  @override
  Future<void> stop() async {
    calls.add('stop');
  }

  @override
  Future<void> dispose() async {
    calls.add('dispose');
  }
}
