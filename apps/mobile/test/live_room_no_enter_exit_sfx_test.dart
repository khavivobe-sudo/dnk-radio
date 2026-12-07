import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dnk_radio/core/api/api_client.dart';
import 'package:dnk_radio/core/api/clock_sync.dart';
import 'package:dnk_radio/core/api/socket_client.dart';
import 'package:dnk_radio/core/app_services.dart';
import 'package:dnk_radio/core/audio/ambient_sound.dart';
import 'package:dnk_radio/core/models/models.dart';
import 'package:dnk_radio/core/router/routes.dart';
import 'package:dnk_radio/core/state/app_settings.dart';
import 'package:dnk_radio/core/state/auth_state.dart';
import 'package:dnk_radio/core/state/mini_player.dart';
import 'package:dnk_radio/core/storage/local_store.dart';
import 'package:dnk_radio/features/gift/gift_audio_engine.dart';
import 'package:dnk_radio/features/live/live_room_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _SilentTestSocket extends SocketClient {
  _SilentTestSocket() : super(clock: ClockSync());

  final Map<String, StreamController<Map<String, dynamic>>> _streams =
      <String, StreamController<Map<String, dynamic>>>{};
  final StreamController<void> _auth = StreamController<void>.broadcast();
  final StreamController<SocketStatus> _status =
      StreamController<SocketStatus>.broadcast();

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
  void emit(String event, [dynamic data]) {}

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

class _FakeGiftPlayer implements GiftPlayer {
  int preloadCalls = 0;
  int startCalls = 0;
  int stopCalls = 0;
  int disposeCalls = 0;

  @override
  Future<void> preload(String assetPath) async {
    preloadCalls++;
  }

  @override
  Future<void> start() async {
    startCalls++;
  }

  @override
  Future<void> setVolume(double v) async {}

  @override
  Future<void> stop() async {
    stopCalls++;
  }

  @override
  Future<void> dispose() async {
    disposeCalls++;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Room enter/exit & footstep SFX removal (v8.1.2)', () {
    final playedAssets = <String>[];

    setUp(() {
      playedAssets.clear();
      AmbientSound.instance.setMuted(false);
      AmbientSound.instance.debugOnPlaySfxAsset = (asset, _) {
        playedAssets.add(asset);
      };
    });

    tearDown(() {
      AmbientSound.instance.debugOnPlaySfxAsset = null;
    });

    test('dead room-entry/door assets are deleted while gift & core SFX remain intact', () {
      expect(
        File('assets/audio/ui_paper.m4a').existsSync(),
        isFalse,
        reason: 'ui_paper.m4a (room-entry footstep/rustle sound) must be removed',
      );
      expect(
        File('assets/audio/door_open.m4a').existsSync(),
        isFalse,
        reason: 'door_open.m4a (cold-start door scrape sound) must be removed',
      );

      // Gift VFX audio assets must remain completely untouched.
      for (final giftId in const <String>[
        'gift_flower',
        'gift_bicycle',
        'gift_fireworks',
        'gift_countryside_couple',
        'gift_campfire_meteor_vip',
      ]) {
        expect(
          File('assets/${GiftAudioEngine.assetPathFor(giftId)}').existsSync(),
          isTrue,
          reason: 'Gift audio asset for $giftId must remain intact',
        );
      }

      // Source regression guard: no room-entry or splash door SFX triggers left.
      final appServicesSrc = File('lib/core/app_services.dart').readAsStringSync();
      expect(appServicesSrc, isNot(contains('playPaper')));
      expect(appServicesSrc, isNot(contains('ui_paper')));

      final splashSrc = File('lib/features/splash/splash_page.dart').readAsStringSync();
      expect(splashSrc, isNot(contains('door_open')));
      expect(splashSrc, isNot(contains('audioplayers')));
    });

    test('AmbientSound blocks playPaper() and retired room/door asset paths', () async {
      await AmbientSound.instance.playPaper();
      await AmbientSound.instance.playSfxAsset('audio/ui_paper.m4a');
      await AmbientSound.instance.playSfxAsset('audio/door_open.m4a');
      await AmbientSound.instance.playSfxAsset('audio/ui_paper.wav');
      await AmbientSound.instance.playSfxAsset('audio/door_open.wav');

      expect(
        playedAssets,
        isEmpty,
        reason: 'Retired enter/exit/door cues must never emit audio',
      );
    });

    testWidgets('AppNav.openLiveRoom / push(Routes.liveRoom) / pop emits zero SFX', (tester) async {
      final liveRoom = Room.fromJson(<String, dynamic>{
        'id': 'room-silent-nav',
        'title': 'Phòng Đêm Không Tiếng Bước Chân',
        'status': 'live',
        'djOnline': true,
        'listenerCount': 12,
        'seatCount': 4,
        'dj': <String, dynamic>{
          'id': 'dj-1',
          'username': 'dj_silent',
          'displayName': 'DJ Thanh Tịnh',
        },
      });

      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: AppNav.navigatorKey,
          scaffoldMessengerKey: AppNav.messengerKey,
          initialRoute: '/',
          onGenerateRoute: (settings) {
            if (settings.name == Routes.liveRoom) {
              return MaterialPageRoute<void>(
                settings: settings,
                builder: (_) => const Scaffold(
                  key: Key('silent-live-room-screen'),
                  body: Center(child: Text('Live Room')),
                ),
              );
            }
            return MaterialPageRoute<void>(
              settings: settings,
              builder: (_) => const Scaffold(
                key: Key('silent-lobby-screen'),
                body: Center(child: Text('Lobby')),
              ),
            );
          },
        ),
      );
      await tester.pumpAndSettle();

      // Enter live room via openLiveRoom (delegates to AppNav.push(Routes.liveRoom))
      await AppNav.openLiveRoom(liveRoom.id, room: liveRoom);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('silent-live-room-screen')), findsOneWidget);
      expect(playedAssets, isEmpty, reason: 'Entering a live room must emit zero SFX');

      // Exit live room back to lobby
      AppNav.pop();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('silent-lobby-screen')), findsOneWidget);
      expect(playedAssets, isEmpty, reason: 'Leaving a live room must emit zero SFX');

      // Re-enter live room directly via AppNav.push (as MiniPlayerBar expand does)
      unawaited(AppNav.push(Routes.liveRoom, args: LiveRoomArgs(roomId: liveRoom.id)));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('silent-live-room-screen')), findsOneWidget);
      expect(playedAssets, isEmpty, reason: 'Re-expanding a live room must emit zero SFX');
    });

    test('LiveRoomController enter/leave emits zero SFX while GiftAudioEngine & Soundboard stay intact', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final store = await LocalStore.open();
      final settings = AppSettings(store);
      await settings.load();
      final soundboardPosts = <String>[];

      final api = ApiClient(
        baseUrl: 'https://api.dnkradio.test',
        store: store,
        clock: ClockSync(),
        httpClient: MockClient((req) async {
          final path = req.url.path;
          if (path.endsWith('/soundboard')) {
            final body = jsonDecode(req.body) as Map<String, dynamic>;
            soundboardPosts.add('${body['fxCode']}');
            return http.Response(jsonEncode(<String, dynamic>{'ok': true}), 200);
          }
          if (path.endsWith('/leave')) {
            return http.Response(jsonEncode(<String, dynamic>{'ok': true}), 200);
          }
          return http.Response(jsonEncode(<String, dynamic>{'ok': true, 'items': const <dynamic>[]}), 200);
        }),
      );
      api.applySession(accessToken: 'tok-listener', refreshToken: 'ref-listener');
      final socket = _SilentTestSocket();
      final auth = AuthState(
        api: api,
        socket: socket,
        store: store,
        settings: settings,
      );
      await auth.applyUser(const User(
        id: 'listener-1',
        username: 'listener1',
        displayName: 'Thính Giả 1',
      ));
      final mini = MiniPlayerState();

      final createdPlayers = <_FakeGiftPlayer>[];
      final giftAudio = GiftAudioEngine(
        playerFactory: () {
          final p = _FakeGiftPlayer();
          createdPlayers.add(p);
          return p;
        },
        voiceActive: () => true,
      );

      final controller = LiveRoomController(
        args: const LiveRoomArgs(roomId: 'room-lifecycle-silent', isHost: false),
        api: api,
        socket: socket,
        auth: auth,
        settings: settings,
        miniPlayer: mini,
        giftAudio: giftAudio,
      );

      // Hydrate live room snapshot (simulating live room entry)
      socket.push('room:snapshot', <String, dynamic>{
        'room': <String, dynamic>{
          'id': 'room-lifecycle-silent',
          'title': 'Phòng Trực Tiếp',
          'status': 'live',
          'djOnline': true,
          'listenerCount': 5,
          'seatCount': 4,
          'dj': <String, dynamic>{
            'id': 'dj-1',
            'username': 'dj1',
            'displayName': 'DJ Một',
          },
          'seats': const <dynamic>[],
        },
        'messages': const <dynamic>[],
      });
      await Future<void>.delayed(Duration.zero);

      expect(
        playedAssets,
        isEmpty,
        reason: 'Entering a live room controller must emit zero enter SFX',
      );

      // Verify DJ Soundboard API path remains intact.
      await controller.triggerSoundboardFx('applause');
      expect(soundboardPosts, contains('applause'));

      // Verify GiftAudioEngine still plays gift audio cleanly.
      await giftAudio.play('gift_flower', durationMs: 400, audioVolume: 0.7);
      expect(createdPlayers, isNotEmpty);
      expect(createdPlayers.first.startCalls, 1);

      // Leave and dispose room — must emit zero exit SFX.
      await controller.leaveRoom();
      controller.dispose();
      await giftAudio.dispose();
      mini.dispose();
      socket.dispose();

      expect(
        playedAssets,
        isEmpty,
        reason: 'Leaving and disposing a live room must emit zero exit SFX',
      );
    });
  });
}
