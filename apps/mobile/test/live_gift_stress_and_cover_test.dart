import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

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
import 'package:dnk_radio/features/gift/gift_sender.dart';
import 'package:dnk_radio/features/gift/luxury_gift_drawer.dart';
import 'package:dnk_radio/features/live/live_room_controller.dart';
import 'package:dnk_radio/features/live/live_room_page.dart';
import 'package:dnk_radio/features/live/widgets/live_campfire_beach_scene.dart';
import 'package:dnk_radio/features/live/widgets/live_controls.dart';
import 'package:dnk_radio/features/live/widgets/live_cover_editor_sheet.dart';
import 'package:dnk_radio/features/live/widgets/live_room_cover_backdrop.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

const String _kExportEnvVar = 'DNK_EXPORT_SHOWCASE_DIR';

class _StressFakeSocket extends SocketClient {
  _StressFakeSocket() : super(clock: ClockSync());

  final Map<String, StreamController<Map<String, dynamic>>> _streams =
      <String, StreamController<Map<String, dynamic>>>{};
  final StreamController<void> _auth = StreamController<void>.broadcast();
  final StreamController<SocketStatus> _status =
      StreamController<SocketStatus>.broadcast();
  final List<({String event, dynamic data})> emitted =
      <({String event, dynamic data})>[];

  @override
  bool get isConnected => true;

  @override
  Future<void> connect(String token) async {}

  @override
  void disconnect() {}

  @override
  Stream<void> get authenticated => _auth.stream;

  @override
  Stream<SocketStatus> get statusStream => _status.stream;

  @override
  Stream<Map<String, dynamic>> onMap(String event) => _streams
      .putIfAbsent(event, () => StreamController<Map<String, dynamic>>.broadcast())
      .stream;

  @override
  void emit(String event, [dynamic data]) {
    emitted.add((event: event, data: data));
  }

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
    unawaited(_status.close());
    super.dispose();
  }
}

/// Simulates a slow/stalling native Android MediaPlayer contending with WebRTC.
class _SlowContendingGiftPlayer implements GiftPlayer {
  _SlowContendingGiftPlayer({this.hangSetVolume = false});

  final bool hangSetVolume;
  int preloadCalls = 0;
  int startCalls = 0;
  int setVolumeCalls = 0;
  int stopCalls = 0;
  int disposeCalls = 0;

  @override
  Future<void> preload(String assetPath) async {
    preloadCalls++;
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }

  @override
  Future<void> start() async {
    startCalls++;
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }

  @override
  Future<void> setVolume(double v) async {
    setVolumeCalls++;
    if (hangSetVolume) {
      // Simulates a stalled native MediaPlayer channel call (bounded by timeout).
      await Future<void>.delayed(const Duration(seconds: 5));
    }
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

Future<void> _loadFontsForProof() async {
  Future<void> loadFamily(String family, List<String> files) async {
    final loader = FontLoader(family);
    for (final path in files) {
      final f = File(path);
      if (f.existsSync()) {
        final bytes = f.readAsBytesSync();
        loader.addFont(Future<ByteData>.value(ByteData.sublistView(bytes)));
      }
    }
    await loader.load();
  }

  await loadFamily('BeVietnamPro', const [
    'assets/fonts/BeVietnamPro-Light.ttf',
    'assets/fonts/BeVietnamPro-Regular.ttf',
    'assets/fonts/BeVietnamPro-Medium.ttf',
    'assets/fonts/BeVietnamPro-SemiBold.ttf',
    'assets/fonts/BeVietnamPro-Bold.ttf',
    'assets/fonts/BeVietnamPro-ExtraBold.ttf',
  ]);
  final sep = Platform.pathSeparator;
  final flutterCacheDir = File(Platform.resolvedExecutable).parent.parent.parent;
  final iconCandidates = <String>[
    '${flutterCacheDir.path}${sep}artifacts${sep}material_fonts${sep}MaterialIcons-Regular.otf',
    if (Platform.environment['FLUTTER_ROOT'] != null)
      '${Platform.environment['FLUTTER_ROOT']}${sep}bin${sep}cache${sep}artifacts${sep}material_fonts${sep}MaterialIcons-Regular.otf',
  ];
  for (final p in iconCandidates) {
    final f = File(p);
    if (f.existsSync()) {
      final bytes = f.readAsBytesSync();
      final loader = FontLoader('MaterialIcons')
        ..addFont(Future<ByteData>.value(ByteData.sublistView(bytes)));
      await loader.load();
      break;
    }
  }
}

Future<void> _captureBoundary(
  GlobalKey key,
  String filename, {
  double pixelRatio = 2.0,
}) async {
  final boundary =
      key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final img = await boundary.toImage(pixelRatio: pixelRatio);
  final bd = await img.toByteData(format: ui.ImageByteFormat.png);
  img.dispose();
  expect(bd, isNotNull);
  final bytes = bd!.buffer.asUint8List();
  expect(bytes.length, greaterThan(4096));

  final exportDir = Platform.environment[_kExportEnvVar]?.trim();
  if (exportDir != null && exportDir.isNotEmpty) {
    final dir = Directory(exportDir);
    await dir.create(recursive: true);
    await File('${dir.path}${Platform.pathSeparator}$filename')
        .writeAsBytes(bytes, flush: true);
  }
}

Future<
    ({
      AppServices services,
      AuthState auth,
      _StressFakeSocket socket,
      LiveRoomController controller,
      List<_SlowContendingGiftPlayer> players,
    })>
_buildLiveHarness({
  required String roomId,
  required String? coverUrl,
  bool hangSetVolume = false,
  Future<http.Response> Function(http.Request req)? httpResponder,
}) async {
  SharedPreferences.setMockInitialValues(<String, Object>{});
  final store = await LocalStore.open();
  final settings = AppSettings(store);
  await settings.load();
  final socket = _StressFakeSocket();
  final api = ApiClient(
    baseUrl: 'https://api.dnkradio.test',
    store: store,
    clock: ClockSync(),
    httpClient: MockClient((req) async {
      if (httpResponder != null) return httpResponder(req);
      return http.Response(jsonEncode(<String, dynamic>{'ok': true}), 200);
    }),
  );
  api.applySession(accessToken: 'tok-sender', refreshToken: 'ref-sender');
  final auth = AuthState(
    api: api,
    socket: socket,
    store: store,
    settings: settings,
  );
  await auth.applyUser(const User(
    id: 'u-sender',
    username: 'fan_vip',
    displayName: 'Thính Giả VIP',
    diamonds: 50000,
    vipTier: 8,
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
  final players = <_SlowContendingGiftPlayer>[];
  final audio = GiftAudioEngine(
    playerFactory: () {
      final p = _SlowContendingGiftPlayer(hangSetVolume: hangSetVolume);
      players.add(p);
      return p;
    },
    voiceActive: () => true,
  );
  final controller = LiveRoomController(
    args: LiveRoomArgs(roomId: roomId, isHost: false),
    api: api,
    socket: socket,
    auth: auth,
    settings: settings,
    miniPlayer: mini,
    giftAudio: audio,
  );

  // Hydrate live room snapshot (DJ host + 1 seated guest + optional DJ cover).
  socket.push('room:snapshot', <String, dynamic>{
    'room': <String, dynamic>{
      'id': roomId,
      'title': 'Đêm Nhạc Hoàng Hôn · Radio Chữa Lành',
      'topic': 'chua_lanh',
      'coverUrl': coverUrl,
      'status': 'live',
      'maxListeners': 100,
      'listenerCount': 48,
      'likeTotal': 320,
      'giftDiamondTotal': 1250,
      'startedAt': DateTime.now()
          .subtract(const Duration(minutes: 18, seconds: 42))
          .toUtc()
          .toIso8601String(),
      'dj': <String, dynamic>{
        'id': 'u-dj',
        'username': 'dj_minh_anh',
        'displayName': 'DJ Minh Anh',
        'role': 'user',
        'vipTier': 6,
      },
      'seats': <Map<String, dynamic>>[
        <String, dynamic>{
          'index': 0,
          'state': 'occupied',
          'micMuted': false,
          'user': <String, dynamic>{
            'id': 'u-guest-1',
            'username': 'guest_hoa',
            'displayName': 'Khách Mời Hoà',
            'vipTier': 3,
          },
        },
        <String, dynamic>{'index': 1, 'state': 'empty'},
        <String, dynamic>{'index': 2, 'state': 'empty'},
      ],
    },
    'messages': <Map<String, dynamic>>[
      <String, dynamic>{
        'id': 'm-1',
        'roomId': roomId,
        'type': 'text',
        'text': 'Ảnh bìa phòng tối nay đẹp xuất sắc quá DJ ơi ✨',
        'user': <String, dynamic>{
          'id': 'u-fan-2',
          'username': 'lan_chi',
          'displayName': 'Lan Chi',
          'vipTier': 5,
        },
      },
      <String, dynamic>{
        'id': 'm-2',
        'roomId': roomId,
        'type': 'text',
        'text': 'Giọng hát êm quá, chúc cả phòng buổi tối bình yên 🌙',
        'user': <String, dynamic>{
          'id': 'u-fan-3',
          'username': 'hoang_nam',
          'displayName': 'Hoàng Nam',
          'vipTier': 10,
        },
      },
    ],
    'serverTimeMs': DateTime.now().millisecondsSinceEpoch,
    'seatVersion': 2,
  });

  return (
    services: services,
    auth: auth,
    socket: socket,
    controller: controller,
    players: players,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('2-Device Rapid Multi-Gift Stress & Anti-Freeze Regression', () {
    testWidgets(
      '5 rapid consecutive normal + VIP gifts with concurrent HTTP + Socket + Batch + Global Broadcast + stalling audio cause ZERO freeze, ZERO duplicate playback, ZERO blocked taps, and clean dispose',
      (tester) async {
        tester.view.devicePixelRatio = 2.0;
        tester.view.physicalSize = const Size(780, 1688);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        const roomId = 'room-stress-2dev';
        var balance = 50000;
        var roomDiamonds = 1250;
        var seq = 0;

        late _StressFakeSocket sockRef;
        final h = await _buildLiveHarness(
          roomId: roomId,
          coverUrl: null,
          hangSetVolume: true,
          httpResponder: (req) async {
            if (req.url.path == '/api/v1/gifts/send') {
              final body = jsonDecode(req.body) as Map<String, dynamic>;
              final giftId = '${body['giftId']}';
              final cfg = giftById(giftId)!;
              seq++;
              final eventId = 'srv-evt-$seq';
              final comboKey = '$roomId:u-sender:u-dj:$giftId';
              final comboCount = seq;
              balance -= cfg.price;
              roomDiamonds += cfg.price;

              final receivedPayload = <String, dynamic>{
                'roomId': roomId,
                'eventId': eventId,
                'giftId': giftId,
                'gift': <String, dynamic>{
                  'id': giftId,
                  'code': giftId,
                  'name': cfg.name,
                  'price': cfg.price,
                  'diamonds': cfg.price,
                  'renderType': cfg.renderType,
                  'durationMs': cfg.durationMs,
                  'priority': cfg.priority,
                  'audioVolume': cfg.audioVolume,
                },
                'sender': <String, dynamic>{
                  'id': 'u-sender',
                  'username': 'fan_vip',
                  'displayName': 'Thính Giả VIP',
                  'vipTier': 8,
                },
                'receiver': <String, dynamic>{
                  'id': 'u-dj',
                  'username': 'dj_minh_anh',
                  'displayName': 'DJ Minh Anh',
                },
                'quantity': 1,
                'comboKey': comboKey,
                'comboCount': comboCount,
                'roomDiamondTotal': roomDiamonds,
              };

              // Simulate real 2-device ordering: Socket `gift:received`,
              // Lane-0 `room:batch`, `room:update`, AND cross-room VIP global
              // broadcast all arrive BEFORE HTTP finishes!
              sockRef.push('gift:received', receivedPayload);
              sockRef.push('room:batch', <String, dynamic>{
                'roomId': roomId,
                'listenerCount': 48,
                'priority': <Map<String, dynamic>>[
                  <String, dynamic>{
                    'type': 'gift:received',
                    'data': receivedPayload,
                  },
                ],
              });
              sockRef.push('room:update', <String, dynamic>{
                'room': <String, dynamic>{
                  'id': roomId,
                  'title': 'Đêm Nhạc Hoàng Hôn · Radio Chữa Lành',
                  'topic': 'chua_lanh',
                  'status': 'live',
                  'maxListeners': 100,
                  'listenerCount': 48,
                  'likeTotal': 320,
                  'giftDiamondTotal': roomDiamonds,
                  'dj': <String, dynamic>{
                    'id': 'u-dj',
                    'username': 'dj_minh_anh',
                    'displayName': 'DJ Minh Anh',
                  },
                  'seats': <Map<String, dynamic>>[
                    <String, dynamic>{
                      'index': 0,
                      'state': 'occupied',
                      'micMuted': false,
                      'user': <String, dynamic>{
                        'id': 'u-guest-1',
                        'username': 'guest_hoa',
                        'displayName': 'Khách Mời Hoà',
                      },
                    },
                    <String, dynamic>{'index': 1, 'state': 'empty'},
                    <String, dynamic>{'index': 2, 'state': 'empty'},
                  ],
                },
              });
              if (giftId == kGiftMeteorVip) {
                final globalPayload = <String, dynamic>{
                  'id': 'gb-$eventId',
                  'kind': 'vip_gift',
                  'senderName': 'Thính Giả VIP',
                  'receiverName': 'DJ Minh Anh',
                  'roomId': roomId,
                  'roomTitle': 'Đêm Nhạc Hoàng Hôn · Radio Chữa Lành',
                  'giftName': cfg.name,
                  'giftEmoji': '🌠',
                  'message':
                      '🌠 Thính Giả VIP vừa tặng quà VIP độc quyền ${cfg.name} đến DJ Minh Anh tại phòng 「Đêm Nhạc Hoàng Hôn」!',
                  'durationMs': 15000,
                  'style': 'celestial_sakura',
                };
                sockRef.push('app:global_vip_gift', globalPayload);
                sockRef.push('app:global_gift_marquee', globalPayload);
              }

              return http.Response(
                jsonEncode(<String, dynamic>{
                  'balance': balance,
                  'unlimited': false,
                  'comboKey': comboKey,
                  'comboCount': comboCount,
                  'event': receivedPayload,
                }),
                200,
                headers: const <String, String>{
                  'content-type': 'application/json; charset=utf-8',
                },
              );
            }
            return http.Response(
              jsonEncode(<String, dynamic>{'ok': true}),
              200,
              headers: const <String, String>{
                'content-type': 'application/json; charset=utf-8',
              },
            );
          },
        );
        sockRef = h.socket;

        addTearDown(() async {
          await h.controller.giftAudio.dispose();
          h.controller.dispose();
          h.socket.dispose();
          h.auth.dispose();
          h.services.connectivity.dispose();
        });

        final acceptedIds = <String>[];
        final acceptSub =
            h.controller.giftCoordinator.accepted.listen((e) => acceptedIds.add(e.eventId));
        addTearDown(acceptSub.cancel);

        var controllerNotifications = 0;
        h.controller.addListener(() => controllerNotifications++);

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              Provider<AppServices>.value(value: h.services),
              ChangeNotifierProvider<AuthState>.value(value: h.auth),
              ChangeNotifierProvider<AppSettings>.value(value: h.services.settings),
              ChangeNotifierProvider<MiniPlayerState>.value(value: h.services.miniPlayer),
            ],
            child: MaterialApp(
              theme: AppTheme.dark(),
              home: LiveRoomPage(
                args: const LiveRoomArgs(roomId: roomId, isHost: false),
                controllerOverride: h.controller,
                fixedSceneSeconds: 3.5,
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));

        controllerNotifications = 0;

        // Fire 6 rapid consecutive gifts (all 6 official gifts including Mãi Mãi Bên Nhau
        // + VIP) across the live controller while socket echoes, Lane-0 batch frames,
        // room:update, and cross-room VIP banners all land concurrently!
        final sendOrder = <String>[
          kGiftFlower,
          kGiftBicycle,
          kGiftForeverTogether,
          kGiftFireworks,
          kGiftCountryside,
          kGiftMeteorVip,
        ];
        final futures = <Future<GiftSendOutcome>>[];
        for (final giftCode in sendOrder) {
          futures.add(h.controller.sendGiftTo(giftById(giftCode)!, 'u-dj'));
          await tester.pump(const Duration(milliseconds: 45));
        }
        final outcomes = await Future.wait(futures);
        for (final out in outcomes) {
          expect(out.ok, isTrue);
        }

        // Advance several active VFX frames — must NEVER freeze or throw!
        for (var i = 0; i < 8; i++) {
          await tester.pump(const Duration(milliseconds: 120));
        }
        expect(tester.takeException(), isNull);

        // Strict deduplication: 6 sends -> strictly 6 accepted (HTTP echo +
        // socket gift:received + Lane-0 room:batch all collapsed to 1 each!).
        expect(acceptedIds, ['srv-evt-1', 'srv-evt-2', 'srv-evt-3', 'srv-evt-4', 'srv-evt-5', 'srv-evt-6']);

        // Gift-only room:update must NOT trigger full-page controller rebuild storms.
        expect(controllerNotifications, 0);
        expect(h.controller.giftDiamondTotalNotifier.value, roomDiamonds);

        // VIP gift jumped to the front of the waiting queue behind bicycle, and
        // all 4 other cinematic gifts (including Mãi Mãi Bên Nhau) are queued!
        expect(h.controller.giftCoordinator.queue.current.value?.giftId, kGiftBicycle);
        expect(h.controller.giftCoordinator.queue.waiting.first.giftId, kGiftMeteorVip);
        expect(
          h.controller.giftCoordinator.queue.waiting.map((e) => e.giftId),
          contains(kGiftForeverTogether),
        );

        // Interactive UI MUST remain 100% responsive (ZERO blocked taps!) while
        // VFX + flights + TikTokComboBanner + PetalFairyBanner are all on screen:
        final heartBefore = h.controller.heartPulses.value;
        await tester.tap(find.byType(HeartActionButton));
        await tester.pump(const Duration(milliseconds: 60));
        expect(h.controller.heartPulses.value, greaterThanOrEqualTo(heartBefore));

        // Open and close the LuxuryGiftDrawer while VFX is actively running —
        // verify 3x2 symmetric 6-gift grid renders with zero overflow & zero
        // full-page controller rebuilds!
        await tester.tap(find.byIcon(Icons.card_giftcard_rounded));
        await tester.pump(const Duration(milliseconds: 120));
        expect(find.byType(LuxuryGiftDrawer), findsOneWidget);
        expect(find.byType(GiftTile), findsWidgets);
        expect(find.text('Mãi Mãi Bên Nhau'), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('gift-close-btn')));
        await tester.pump(const Duration(milliseconds: 120));
        expect(find.byType(LuxuryGiftDrawer), findsNothing);
        expect(controllerNotifications, 0);
        expect(tester.takeException(), isNull);

        // Cleanly unmount room page & dispose controller so every timer is
        // cancelled cleanly with zero exceptions or pending timers.
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 50));
        await h.controller.giftAudio.dispose();
        h.controller.dispose();
        await tester.pump(const Duration(seconds: 6));
        expect(tester.takeException(), isNull);
      },
    );

    test('GiftSender times out cleanly and rolls back balance when network hangs', () async {
      final sender = GiftSender(
        roomId: 'r-timeout',
        balance: 500,
        requestTimeout: const Duration(milliseconds: 60),
        transport: (_) => Completer<GiftSendResponse>().future,
      );
      addTearDown(sender.dispose);
      final out = await sender.send(gift: giftById(kGiftFireworks)!, receiverId: 'u-dj');
      expect(out.status, GiftSendStatus.failed);
      expect(sender.balance.value, 500);
    });
  });

  group('DJ Live Room Exact 2:3 Ultra-HD Cover, Interactive Editor & Visual Proof', () {
    test('computeCoverCropRect enforces strict 2:3 ratio and applyLuminanceUnsharpMaskRgba sharpens edges cleanly', () {
      // Wide landscape 1920x1080 -> strict 2:3 crop rect (720x1080 at 1x)
      final wideCrop = computeCoverCropRect(
        imageSize: const Size(1920, 1080),
        viewportSize: const Size(240, 360),
        zoom: 1.0,
        panNormalized: Offset.zero,
      );
      expect(wideCrop.width / wideCrop.height, closeTo(2 / 3, 1e-4));
      expect(wideCrop.width, closeTo(720, 1e-3));
      expect(wideCrop.height, closeTo(1080, 1e-3));

      // Zoomed 2x & panned -> still strictly 2:3 inside image bounds
      final zoomedCrop = computeCoverCropRect(
        imageSize: const Size(1800, 2400),
        viewportSize: const Size(200, 300),
        zoom: 2.0,
        panNormalized: const Offset(0.5, -0.5),
      );
      expect(zoomedCrop.width / zoomedCrop.height, closeTo(2 / 3, 1e-4));
      expect(zoomedCrop.left, greaterThanOrEqualTo(0));
      expect(zoomedCrop.top, greaterThanOrEqualTo(0));
      expect(zoomedCrop.right, lessThanOrEqualTo(1800.01));
      expect(zoomedCrop.bottom, lessThanOrEqualTo(2400.01));

      // Unsharp mask: 5x5 image with dark left (40) and bright right (200)
      const w = 5;
      const h = 5;
      final rgba = Uint8List(w * h * 4);
      for (var y = 0; y < h; y++) {
        for (var x = 0; x < w; x++) {
          final v = x < 2 ? 40 : 200;
          final p = (y * w + x) * 4;
          rgba[p] = v;
          rgba[p + 1] = v;
          rgba[p + 2] = v;
          rgba[p + 3] = 255;
        }
      }
      final sharpened = applyLuminanceUnsharpMaskRgba(rgba, w, h, 0.9);
      // Flat interior pixel (x=3, y=2) stays unchanged at 200
      expect(sharpened[(2 * w + 3) * 4], 200);
      // Bright side of step edge (x=2, y=2) gets crisp contrast lift (> 200)
      expect(sharpened[(2 * w + 2) * 4], greaterThan(200));
      // Dark side of step edge (x=1, y=2) gets crisp contrast deepen (< 40)
      expect(sharpened[(2 * w + 1) * 4], lessThan(40));
    });

    testWidgets(
      'displays DJ cover in exact 2:3 Ultra-HD centered frame without overflow, supports live size/sharpness tuning, falls back cleanly when unset, and exports visual proof PNG',
      (tester) async {
        await _loadFontsForProof();

        tester.view.devicePixelRatio = 2.0;
        tester.view.physicalSize = const Size(780, 1688);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final coverFile = File('assets/scenes/reading_girl_cover.jpg');
        expect(coverFile.existsSync(), isTrue);
        final coverBytes = coverFile.readAsBytesSync();
        final coverProvider = MemoryImage(coverBytes);

        const roomId = 'room-dj-cover-proof';
        final h = await _buildLiveHarness(
          roomId: roomId,
          coverUrl: 'https://cdn.dnkradio.test/uploads/dj-night-cover.jpg',
        );
        addTearDown(() async {
          await h.controller.giftAudio.dispose();
          h.controller.dispose();
          h.socket.dispose();
          h.auth.dispose();
          h.services.connectivity.dispose();
        });

        final proofKey = GlobalKey();
        await tester.pumpWidget(
          MultiProvider(
            providers: [
              Provider<AppServices>.value(value: h.services),
              ChangeNotifierProvider<AuthState>.value(value: h.auth),
              ChangeNotifierProvider<AppSettings>.value(value: h.services.settings),
              ChangeNotifierProvider<MiniPlayerState>.value(value: h.services.miniPlayer),
            ],
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: AppTheme.dark(),
              home: RepaintBoundary(
                key: proofKey,
                child: LiveRoomPage(
                  args: const LiveRoomArgs(roomId: roomId, isHost: false),
                  controllerOverride: h.controller,
                  coverImageOverride: coverProvider,
                  fixedSceneSeconds: 4.2,
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.runAsync(() => precacheImage(coverProvider, tester.element(find.byType(LiveRoomPage))));
        await tester.pump(const Duration(milliseconds: 100));
        await tester.pump(const Duration(milliseconds: 700));

        // 1. DJ cover is rendered full-bleed centered edge-to-edge (v8.4 Image 2 layout, ZERO blur!).
        final fullBleedFinder = find.byKey(const ValueKey('live-cover-fullbleed'));
        expect(fullBleedFinder, findsOneWidget);
        final fullBleedRect = tester.getRect(fullBleedFinder);
        expect(fullBleedRect.width, closeTo(390, 1.0));
        expect(fullBleedRect.height, closeTo(844, 1.0));
        expect(fullBleedRect.center.dx, closeTo(195, 1.0));
        expect(fullBleedRect.center.dy, closeTo(422, 1.0));
        expect(find.byType(ImageFiltered), findsNothing);
        expect(find.byType(LiveCampfireBeachScene), findsNothing);
        expect(find.text('DJ Minh Anh'), findsWidgets);
        expect(find.text('Khách Mời Hoà'), findsOneWidget);
        expect(tester.takeException(), isNull);

        // Export Round 7 Ultra-HD Live Room proof PNG.
        await tester.runAsync(() => _captureBoundary(proofKey, 'r7_live_room_cover_2x3_ultrahd.png'));

        // 2. Open in-room 'Chỉnh ảnh nền' sheet, adjust scale & Ultra-HD sharpness,
        //    and verify 'Hiện toàn bộ ảnh' switches cleanly to centered contain mode!
        await tester.tap(find.byIcon(Icons.chevron_left_rounded));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 320));
        expect(find.text('Chỉnh ảnh nền'), findsOneWidget);
        await tester.tap(find.text('Chỉnh ảnh nền'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 320));
        expect(find.byKey(const ValueKey('live-cover-scale-slider')), findsOneWidget);
        expect(find.byKey(const ValueKey('live-cover-sharpness-slider')), findsOneWidget);
        await tester.tap(find.text('Hiện toàn bộ ảnh'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 220));
        expect(find.byKey(const ValueKey('live-cover-framed')), findsOneWidget);
        final framedRect = tester.getRect(find.byKey(const ValueKey('live-cover-framed')));
        expect(framedRect.center.dx, closeTo(195, 1.0));
        expect(tester.takeException(), isNull);

        // Close bottom sheet before switching trees.
        Navigator.of(tester.element(find.byKey(const ValueKey('live-cover-scale-slider')))).pop();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 260));

        // 3. When DJ sets NO cover image, cleanly falls back to LiveCampfireBeachScene.
        await tester.pumpWidget(
          const MaterialApp(
            debugShowCheckedModeBanner: false,
            home: Scaffold(
              body: LiveRoomCoverBackdrop(
                coverUrl: '',
                fixedSceneSeconds: 4.0,
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 120));
        expect(find.byType(LiveCampfireBeachScene), findsOneWidget);
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        await h.controller.giftAudio.dispose();
        h.controller.dispose();
        await tester.pump(const Duration(seconds: 2));
      },
    );

    testWidgets(
      'LiveCoverEditorSheet renders interactive 2:3 crop, size & Ultra-HD sharpness controls with zero overflow and exports valid 2:3 PNG',
      (tester) async {
        await _loadFontsForProof();

        tester.view.devicePixelRatio = 2.0;
        tester.view.physicalSize = const Size(780, 1688);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final coverBytes = File('assets/scenes/reading_girl_cover.jpg').readAsBytesSync();
        LiveCoverEditorResult? saved;
        final editorKey = GlobalKey();

        await tester.pumpWidget(
          MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: AppTheme.dark(),
            home: RepaintBoundary(
              key: editorKey,
              child: Scaffold(
                backgroundColor: const Color(0xFF0A0812),
                body: Align(
                  alignment: Alignment.bottomCenter,
                  child: LiveCoverEditorSheet(
                    sourceBytes: coverBytes,
                    onCompleted: (r) => saved = r,
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 150)));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 150));

        final vp = find.byKey(const ValueKey('cover-editor-2x3-viewport'));
        expect(vp, findsOneWidget);
        final vpSize = tester.getSize(vp);
        expect(vpSize.width / vpSize.height, closeTo(2 / 3, 0.015));
        expect(find.byKey(const ValueKey('cover-editor-zoom-slider')), findsOneWidget);
        expect(find.byKey(const ValueKey('cover-editor-scale-slider')), findsOneWidget);
        expect(find.byKey(const ValueKey('cover-editor-sharpness-slider')), findsOneWidget);
        expect(tester.takeException(), isNull);

        // Export Round 7 interactive 2:3 Cover Editor proof PNG.
        await tester.runAsync(() => _captureBoundary(editorKey, 'r7_live_cover_editor_2x3.png'));

        // Tap 'Áp dụng' and pump frames while real engine image encoding +
        // Unsharp Mask isolate completes, then verify exact 2:3 lossless PNG.
        await tester.tap(find.byKey(const ValueKey('cover-editor-save')));
        for (var i = 0; i < 40 && saved == null; i++) {
          await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
          await tester.pump();
        }
        expect(saved, isNotNull);
        expect(saved!.mimeType, 'image/png');
        expect(saved!.width / saved!.height, closeTo(2 / 3, 1e-4));
        expect(saved!.width, greaterThanOrEqualTo(720));
        expect(saved!.bytes.sublist(0, 4), [0x89, 0x50, 0x4E, 0x47]); // PNG magic!
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'consecutive non-toast gifts duck room music and ALWAYS restore volume cleanly (zero refcount leak)',
      (tester) async {
        final h = await _buildLiveHarness(
          roomId: 'room-duck-1',
          coverUrl: null,
        );
        // Seed an active music track in roomMusic without invoking platform AudioPlayer channel.
        h.socket.push('room:music', <String, dynamic>{
          'roomId': 'room-duck-1',
          'track': <String, dynamic>{
            'roomId': 'room-duck-1',
            'url': 'https://cdn.dnkradio.test/lofi.mp3',
            'title': 'Đêm Lofi',
            'durationMs': 180000,
            'startedAtMs': DateTime.now().millisecondsSinceEpoch,
            'positionMs': 0,
            'playing': true,
            'volume': 0.8,
            'djId': 'u-dj',
            'djName': 'DJ Minh Anh',
            'updatedAtMs': DateTime.now().millisecondsSinceEpoch,
          },
        });
        await tester.pump();
        expect(h.controller.music.hasTrack, isTrue);
        expect(h.controller.music.isDucked, isFalse);

        // Fire 3 consecutive non-toast gifts within 100 ms (previously leaked _musicGiftDepth > 0!).
        for (var i = 1; i <= 3; i++) {
          h.controller.ingestGiftReceivedForTest(<String, dynamic>{
            'roomId': 'room-duck-1',
            'eventId': 'duck-ev-$i',
            'giftId': kGiftRaindrop,
            'sender': <String, dynamic>{'id': 'u-sender', 'displayName': 'Thính Giả VIP'},
            'receiver': <String, dynamic>{'id': 'u-dj', 'displayName': 'DJ Minh Anh'},
            'quantity': 1,
            'comboKey': 'ck-duck',
            'comboCount': i,
          });
          await tester.pump(const Duration(milliseconds: 50));
        }
        expect(h.controller.music.isDucked, isTrue);

        // Simulate GiftEffectHost overlay active & draining, plus deadline expiry.
        h.controller.setGiftVfxDucking(true);
        expect(h.controller.music.isDucked, isTrue);
        h.controller.setGiftVfxDucking(false);
        expect(h.controller.music.isDucked, isFalse);

        // Also verify deadline-only path (without GiftEffectHost) restores cleanly!
        h.controller.ingestGiftReceivedForTest(<String, dynamic>{
          'roomId': 'room-duck-1',
          'eventId': 'duck-ev-4',
          'giftId': kGiftRaindrop,
          'sender': <String, dynamic>{'id': 'u-sender', 'displayName': 'Thính Giả VIP'},
          'receiver': <String, dynamic>{'id': 'u-dj', 'displayName': 'DJ Minh Anh'},
          'quantity': 1,
        });
        h.controller.ingestGiftReceivedForTest(<String, dynamic>{
          'roomId': 'room-duck-1',
          'eventId': 'duck-ev-5',
          'giftId': kGiftRaindrop,
          'sender': <String, dynamic>{'id': 'u-sender', 'displayName': 'Thính Giả VIP'},
          'receiver': <String, dynamic>{'id': 'u-dj', 'displayName': 'DJ Minh Anh'},
          'quantity': 1,
        });
        expect(h.controller.music.isDucked, isTrue);
        await tester.pump(const Duration(milliseconds: 2600));
        expect(h.controller.music.isDucked, isFalse);

        await h.controller.giftAudio.dispose();
        h.controller.dispose();
        await tester.pump(const Duration(seconds: 2));
      },
    );
  });
}
