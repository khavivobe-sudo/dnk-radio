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
import 'package:dnk_radio/core/theme/accent_palette.dart';
import 'package:dnk_radio/core/theme/app_colors.dart';
import 'package:dnk_radio/core/theme/app_theme.dart';
import 'package:dnk_radio/core/theme/day_phase.dart';
import 'package:dnk_radio/core/widgets/web_studio_shell.dart';
import 'package:dnk_radio/features/home/lobby_facade.dart';
import 'package:dnk_radio/features/shell/app_nav_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

const String _kExportEnvVar = 'DNK_EXPORT_SHOWCASE_DIR';

Future<void> _loadShowcaseFonts() async {
  Future<void> loadBundle(String family, List<String> assets) async {
    final loader = FontLoader(family);
    for (final a in assets) {
      final f = File(a);
      if (f.existsSync()) {
        final bytes = f.readAsBytesSync();
        loader.addFont(Future<ByteData>.value(ByteData.sublistView(bytes)));
      }
    }
    await loader.load();
  }

  await loadBundle('BeVietnamPro', const [
    'assets/fonts/BeVietnamPro-Regular.ttf',
    'assets/fonts/BeVietnamPro-Medium.ttf',
    'assets/fonts/BeVietnamPro-SemiBold.ttf',
    'assets/fonts/BeVietnamPro-Bold.ttf',
    'assets/fonts/BeVietnamPro-ExtraBold.ttf',
  ]);
  await loadBundle('Playfair', const [
    'assets/fonts/PlayfairDisplay-Variable.ttf',
  ]);
  final sep = Platform.pathSeparator;
  final cacheDir = File(Platform.resolvedExecutable).parent.parent.parent;
  final candidates = <String>[
    '${cacheDir.path}${sep}artifacts${sep}material_fonts${sep}MaterialIcons-Regular.otf',
    if (Platform.environment['FLUTTER_ROOT'] != null)
      '${Platform.environment['FLUTTER_ROOT']}${sep}bin${sep}cache${sep}artifacts${sep}material_fonts${sep}MaterialIcons-Regular.otf',
  ];
  for (final p in candidates) {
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

Future<void> _captureOptionalPng(GlobalKey key, String filename) async {
  final boundary =
      key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final img = await boundary.toImage(pixelRatio: 1.0);
  final bd = await img.toByteData(format: ui.ImageByteFormat.png);
  img.dispose();
  expect(bd, isNotNull);
  final bytes = bd!.buffer.asUint8List();
  expect(bytes.length, greaterThan(1024));

  final exportDir = Platform.environment[_kExportEnvVar]?.trim();
  if (exportDir != null && exportDir.isNotEmpty) {
    final dir = Directory(exportDir);
    await dir.create(recursive: true);
    await File('${dir.path}${Platform.pathSeparator}$filename')
        .writeAsBytes(bytes);
  }
}

Room _sampleRoom(String id, String title, String topic, String dj, int listeners) {
  return Room(
    id: id,
    title: title,
    topic: topic,
    dj: User(id: 'dj-$id', username: 'dj_$id', displayName: dj, vipTier: 6),
    listenerCount: listeners,
    likeTotal: listeners * 7,
    giftDiamondTotal: listeners * 3,
    seats: const [
      Seat(index: 0, state: 'occupied', user: User(id: 's1', username: 's1', displayName: 'Minh Thư')),
      Seat(index: 1, state: 'occupied', user: User(id: 's2', username: 's2', displayName: 'Hoàng Nam')),
      Seat(index: 2, state: 'empty'),
    ],
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await _loadShowcaseFonts();
  });

  test('DnkWebStudioShell.computeStageSize widens desktop cleanly and stays full-bleed on mobile', () {
    final desktop = DnkWebStudioShell.computeStageSize(const Size(1440, 900));
    expect(desktop.width, 560.0);
    expect(desktop.height, 868.0);

    final laptop = DnkWebStudioShell.computeStageSize(const Size(1366, 768));
    expect(laptop.width, 560.0);
    expect(laptop.height, 736.0);

    final tablet = DnkWebStudioShell.computeStageSize(const Size(820, 900));
    expect(tablet.width, 560.0);
    expect(tablet.height, 868.0);

    final mobile = DnkWebStudioShell.computeStageSize(const Size(390, 844));
    expect(mobile, const Size(390, 844));
  });

  testWidgets('Clean single-column Desktop Web (1440x900) and Mobile Web (390x844) render full Lobby with zero sidebars and zero overflow', (tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    DayPhaseState.instance.setOverride(DayPhase.midnight);
    await AppearanceController.instance.reset();
    await AppearanceController.instance.setMotionEnabled(false);

    final store = await LocalStore.open();
    final settings = AppSettings(store);
    await settings.load();
    final clock = ClockSync();
    final api = ApiClient(store: store, clock: clock);
    final socket = SocketClient(clock: clock);
    final miniPlayer = MiniPlayerState();
    final auth = AuthState(api: api, socket: socket, store: store, settings: settings);
    final services = AppServices(
      api: api,
      socket: socket,
      store: store,
      settings: settings,
      miniPlayer: miniPlayer,
      flags: FeatureFlags(store: store),
      connectivity: ConnectivityState(probe: null),
    );
    addTearDown(() {
      miniPlayer.dispose();
      DayPhaseState.instance.setOverride(null);
    });

    final rooms = [
      _sampleRoom('r1', 'Đêm Bolero cho người xa quê', 'bolero', 'Minh Anh', 348),
      _sampleRoom('r2', 'Acoustic mộc giữa lòng Sài Gòn', 'acoustic', 'Hoàng Long', 214),
      _sampleRoom('r3', 'Tâm sự đêm khuya bên tách trà', 'tam_su', 'Lan Chi', 162),
    ];

    final shotKey = GlobalKey();

    Widget buildScreen(DayPalette palette) {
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
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: AppTheme.dark(palette: palette),
              home: RepaintBoundary(
                key: shotKey,
                child: DnkWebStudioShell(
                palette: palette,
                textScaler: TextScaler.noScaling,
                forceDesktopChrome: true,
                child: Scaffold(
                  backgroundColor: DnkColors.ink,
                  body: Stack(
                    children: [
                      ListView(
                        padding: const EdgeInsets.fromLTRB(0, 14, 0, 96),
                        children: [
                          LobbyFeaturedLiveStrip(rooms: rooms, onOpenRoom: (_) {}),
                          const SizedBox(height: 12),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 14),
                            child: Column(
                              children: [
                                for (var i = 0; i < rooms.length; i++) ...[
                                  LobbyRoomCard(room: rooms[i], rank: i + 1, onTap: () {}),
                                  const SizedBox(height: 10),
                                ],
                              ],
                            ),
                          ),
                        ],
                      ),
                      Positioned(
                        left: 0,
                        right: 0,
                        bottom: 0,
                        child: AppNavBar(
                          index: Routes.tabHome,
                          onTap: (_) {},
                          bottomInset: 0,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              ),
            ),
          ),
        ),
      );
    }

    final palette = DayPhaseState.instance.palette;

    // 1. Desktop 1440x900: centered widened 560px stage, ZERO left/right sidebars
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(buildScreen(palette));
    await tester.pump(const Duration(milliseconds: 120));
    expect(tester.takeException(), isNull);
    final frame = find.byKey(const Key('web-clean-stage-frame'));
    expect(frame, findsOneWidget);
    final rect = tester.getRect(frame);
    expect(rect.width, closeTo(560.0, 0.5));
    expect(rect.center.dx, closeTo(720.0, 0.5));
    expect(find.text('RADAR PHÒNG TRỰC TUYẾN'), findsNothing);
    expect(find.text('5 THỜI KHẮC ÁNH SÁNG'), findsNothing);
    expect(find.text('8 BẢNG MÀU NHẤN STUDIO'), findsNothing);
    expect(find.text('ÂM THANH & HIỆU ỨNG'), findsNothing);
    await tester.runAsync(() => _captureOptionalPng(shotKey, 'r3_web_lobby_desktop_1440x900.png'));

    // 2. Mobile 390x844: full-bleed viewport, zero outer bezel, zero overflow
    tester.view.physicalSize = const Size(390, 844);
    await tester.pumpWidget(buildScreen(palette));
    await tester.pump(const Duration(milliseconds: 120));
    expect(tester.takeException(), isNull);
    expect(find.byKey(const Key('web-clean-stage-frame')), findsNothing);
    await tester.runAsync(() => _captureOptionalPng(shotKey, 'r3_web_lobby_mobile_390x844.png'));
  });
}
