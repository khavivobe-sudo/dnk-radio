import 'package:dnk_radio/core/api/api_client.dart';
import 'package:dnk_radio/core/api/clock_sync.dart';
import 'package:dnk_radio/core/api/socket_client.dart';
import 'package:dnk_radio/core/app_services.dart';
import 'package:dnk_radio/core/config/feature_flags.dart';
import 'package:dnk_radio/core/models/models.dart';
import 'package:dnk_radio/core/platform/app_links.dart';
import 'package:dnk_radio/core/state/app_settings.dart';
import 'package:dnk_radio/core/state/auth_state.dart';
import 'package:dnk_radio/core/state/connectivity_state.dart';
import 'package:dnk_radio/core/state/mini_player.dart';
import 'package:dnk_radio/core/storage/local_store.dart';
import 'package:dnk_radio/core/theme/accent_palette.dart';
import 'package:dnk_radio/core/theme/app_theme.dart';
import 'package:dnk_radio/core/theme/day_phase.dart';
import 'package:dnk_radio/core/widgets/web_studio_shell.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeLiveAudioSession extends ChangeNotifier implements LiveAudioSession {
  _FakeLiveAudioSession(this._room);

  final Room _room;
  bool _muted = false;
  bool _micOn = false;
  bool left = false;

  @override
  Room? get room => _room;

  @override
  bool get isMicOn => _micOn;

  @override
  bool get isConnected => true;

  @override
  bool get isReconnecting => false;

  @override
  bool get isMuted => _muted;

  @override
  Duration get elapsed => const Duration(minutes: 4, seconds: 25);

  @override
  void expand() {}

  @override
  void collapse() {}

  @override
  Future<void> setMuted(bool muted) async {
    _muted = muted;
    notifyListeners();
  }

  @override
  Future<void> toggleMic(bool on) async {
    _micOn = on;
    notifyListeners();
  }

  @override
  Future<void> leaveRoom() async {
    left = true;
  }

  @override
  Future<void> disposeSession() async {}
}

Widget _buildTestHarness({
  required MiniPlayerState miniPlayer,
  required AppSettings settings,
  required AuthState auth,
  required AppServices services,
  TextScaler textScaler = TextScaler.noScaling,
  Widget child = const Center(child: Text('APP_STAGE_CONTENT')),
}) {
  return DayPhaseScope(
    state: DayPhaseState.instance,
    child: MultiProvider(
      providers: [
        Provider<AppServices>.value(value: services),
        Provider<ApiClient>.value(value: services.api),
        ChangeNotifierProvider<AppSettings>.value(value: settings),
        ChangeNotifierProvider<MiniPlayerState>.value(value: miniPlayer),
        ChangeNotifierProvider<AuthState>.value(value: auth),
      ],
      child: AppearanceScope(
        controller: AppearanceController.instance,
        child: AnimatedBuilder(
          animation: Listenable.merge([
            DayPhaseState.instance,
            AppearanceController.instance,
          ]),
          builder: (context, _) {
            final palette = DayPhaseState.instance.palette;
            return MaterialApp(
              debugShowCheckedModeBanner: false,
              scaffoldMessengerKey: AppNav.messengerKey,
              theme: AppTheme.dark(palette: palette),
              home: Scaffold(
                body: DnkWebStudioShell(
                  palette: palette,
                  textScaler: textScaler,
                  forceDesktopChrome: true,
                  child: child,
                ),
              ),
            );
          },
        ),
      ),
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late LocalStore store;
  late AppSettings settings;
  late MiniPlayerState miniPlayer;
  late AuthState auth;
  late AppServices services;

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    DayPhaseState.instance.setOverride(DayPhase.midnight);
    await AppearanceController.instance.reset();
    await AppearanceController.instance.setMotionEnabled(false);

    store = await LocalStore.open();
    settings = AppSettings(store);
    await settings.load();
    final clock = ClockSync();
    final api = ApiClient(store: store, clock: clock);
    final socket = SocketClient(clock: clock);
    final flags = FeatureFlags(store: store);
    final connectivity = ConnectivityState(probe: null);
    miniPlayer = MiniPlayerState();
    auth = AuthState(api: api, socket: socket, store: store, settings: settings);
    services = AppServices(
      api: api,
      socket: socket,
      store: store,
      settings: settings,
      miniPlayer: miniPlayer,
      flags: flags,
      connectivity: connectivity,
    );
  });

  tearDown(() {
    miniPlayer.dispose();
    DayPhaseState.instance.setOverride(null);
  });

  test('AppLinks.roomIdFromWebUri parses valid ?room=, /rooms/, and #/rooms/ deep links and rejects malicious inputs', () {
    expect(
      AppLinks.roomIdFromWebUri(Uri.parse('https://dnk-api-production.up.railway.app/?room=e5d66bc9-985d-492b')),
      'e5d66bc9-985d-492b',
    );
    expect(
      AppLinks.roomIdFromWebUri(Uri.parse('https://dnk-api-production.up.railway.app/rooms/room_12345')),
      'room_12345',
    );
    expect(
      AppLinks.roomIdFromWebUri(Uri.parse('https://dnk-api-production.up.railway.app/#/live/show-8899')),
      'show-8899',
    );
    expect(
      AppLinks.roomIdFromWebUri(Uri.parse('https://dnk-api-production.up.railway.app/?room=../../admin')),
      isNull,
    );
    expect(
      AppLinks.roomIdFromWebUri(Uri.parse('https://dnk-api-production.up.railway.app/?room=<script>alert(1)</script>')),
      isNull,
    );
    expect(
      AppLinks.roomIdFromWebUri(Uri.parse('https://dnk-api-production.up.railway.app/rooms/create')),
      isNull,
    );
  });

  testWidgets('DnkWebStudioShell renders ONLY one widened centered frame on desktop 1440x900 with ZERO sidebars or studio toolbar', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      _buildTestHarness(
        miniPlayer: miniPlayer,
        settings: settings,
        auth: auth,
        services: services,
      ),
    );
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('APP_STAGE_CONTENT'), findsOneWidget);
    final frameFinder = find.byKey(const Key('web-clean-stage-frame'));
    expect(frameFinder, findsOneWidget);

    // Verify balanced widened centered geometry (560px wide, dead-center at x=720)
    final rect = tester.getRect(frameFinder);
    expect(rect.width, closeTo(560.0, 0.5));
    expect(rect.center.dx, closeTo(720.0, 0.5));
    expect(rect.height, closeTo(868.0, 1.0));

    // Verify BOTH sidebars and the old top studio toolbar are 100% gone
    for (final removed in const [
      'RADAR PHÒNG TRỰC TUYẾN',
      'NHỊP SÂN KHẤU VỪA QUA',
      'ĐIỀU HƯỚNG & KHÁM PHÁ',
      '5 THỜI KHẮC ÁNH SÁNG',
      '8 BẢNG MÀU NHẤN STUDIO',
      'ÂM THANH & HIỆU ỨNG',
      'BÀN ĐIỀU KHIỂN PHÒNG LIVE',
      'SFX: Bật',
      'SFX: Tắt',
      'Tập trung',
      'Cài Web App',
    ]) {
      expect(find.text(removed), findsNothing, reason: 'Removed clutter should not render: $removed');
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('Desktop M shortcut toggles mute safely without hijacking focused TextField', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final room = Room(
      id: 'room-keys-1',
      title: 'Phòng Phím Tắt',
      dj: const User(id: 'dj-2', username: 'dj_keys', displayName: 'DJ Keys'),
    );
    final session = _FakeLiveAudioSession(room);
    miniPlayer.attach(session);

    final textCtrl = TextEditingController();
    addTearDown(textCtrl.dispose);

    await tester.pumpWidget(
      _buildTestHarness(
        miniPlayer: miniPlayer,
        settings: settings,
        auth: auth,
        services: services,
        child: Scaffold(
          body: Center(
            child: TextField(
              key: const Key('chat-input-guard'),
              controller: textCtrl,
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 50));

    // Pressing M toggles mute and reports accurate Vietnamese snackbar
    await tester.sendKeyEvent(LogicalKeyboardKey.keyM);
    await tester.pump();
    expect(session.isMuted, isTrue);
    expect(find.text('Đã tạm tắt âm thanh (phím M).'), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.keyM);
    await tester.pump();
    expect(session.isMuted, isFalse);
    expect(find.text('Đã bật lại âm thanh phòng Live.'), findsOneWidget);

    // Focus TextField -> pressing M must NOT toggle mute!
    await tester.tap(find.byKey(const Key('chat-input-guard')));
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.keyM);
    await tester.pump();
    expect(session.isMuted, isFalse);
  });

  testWidgets('DnkWebStudioShell adapts seamlessly across desktop, tablet, short windows, and mobile full-bleed with zero overflow', (tester) async {
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    for (final size in const <Size>[
      Size(1440, 900),
      Size(1366, 768),
      Size(820, 900),
      Size(760, 500),
      Size(390, 844),
    ]) {
      tester.view.physicalSize = size;
      await tester.pumpWidget(
        _buildTestHarness(
          miniPlayer: miniPlayer,
          settings: settings,
          auth: auth,
          services: services,
          textScaler: const TextScaler.linear(1.25),
        ),
      );
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.text('APP_STAGE_CONTENT'), findsOneWidget);
      if (size.width >= DnkWebStudioShell.desktopBreakpoint) {
        expect(find.byKey(const Key('web-clean-stage-frame')), findsOneWidget);
      } else {
        expect(find.byKey(const Key('web-clean-stage-frame')), findsNothing);
      }
      expect(tester.takeException(), isNull, reason: 'Zero overflow at $size');
    }
  });
}
