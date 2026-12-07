import 'dart:io';
import 'dart:ui' as ui;

import 'package:dnk_radio/core/api/api_client.dart';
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
import 'package:dnk_radio/core/theme/app_colors.dart';
import 'package:dnk_radio/core/theme/app_theme.dart';
import 'package:dnk_radio/features/home/home_page.dart';
import 'package:dnk_radio/features/shell/app_nav_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _ShowcaseApi extends ApiClient {
  _ShowcaseApi({required super.store, required this.roomItems})
      : super(baseUrl: 'http://127.0.0.1:1');

  final List<Room> roomItems;

  @override
  Future<List<LiveFollow>> followingLive() async => const [];

  @override
  Future<Paged<Room>> rooms({
    String? cursor,
    int limit = 20,
    String? q,
    String? topic,
    String? sort,
  }) async =>
      Paged<Room>(items: roomItems, nextCursor: null);

  @override
  Future<List<Map<String, dynamic>>> upcomingSchedules({int limit = 12}) async =>
      const [];

  @override
  Future<List<RankingUserEntry>> djRankings({
    String period = 'week',
    int limit = 30,
  }) async =>
      const [];

  @override
  Future<Json> raw(
    String method,
    String path, {
    Map<String, dynamic>? query,
    Map<String, dynamic>? body,
    bool auth = true,
  }) async {
    if (path.contains('presence')) {
      return const <String, dynamic>{
        'presence': {
          'totalOnline': 1842,
          'inRooms': 945,
          'listeners': 912,
          'djs': 33,
        },
      };
    }
    return const <String, dynamic>{'items': <dynamic>[]};
  }
}

class _ShowcaseAuth extends AuthState {
  _ShowcaseAuth({
    required super.api,
    required super.socket,
    required super.store,
    required super.settings,
  });

  @override
  User? get user => const User(
        id: 'listener-01',
        username: 'minh_quan',
        displayName: 'Minh Quân',
        diamonds: 12800,
        vipTier: 6,
      );
}

Future<void> _loadShowcaseFonts() async {
  Future<void> loadFamily(String family, List<String> assets) async {
    final loader = FontLoader(family);
    for (final path in assets) {
      loader.addFont(rootBundle.load(path));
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
  await loadFamily('Playfair', const [
    'assets/fonts/PlayfairDisplay-Variable.ttf',
  ]);

  final iconCandidates = <String>[
    r'C:\Users\dunuk\DNK\sdk\flutter\bin\cache\artifacts\material_fonts\MaterialIcons-Regular.otf',
    if (Platform.environment['FLUTTER_ROOT'] != null)
      '${Platform.environment['FLUTTER_ROOT']}${Platform.pathSeparator}bin${Platform.pathSeparator}cache${Platform.pathSeparator}artifacts${Platform.pathSeparator}material_fonts${Platform.pathSeparator}MaterialIcons-Regular.otf',
  ];
  for (final path in iconCandidates) {
    final file = File(path);
    if (file.existsSync()) {
      final bytes = file.readAsBytesSync();
      final loader = FontLoader('MaterialIcons')
        ..addFont(Future.value(ByteData.sublistView(bytes)));
      await loader.load();
      break;
    }
  }
}

Future<void> _maybeExportPng(
  WidgetTester tester,
  GlobalKey key,
  String filename, {
  double pixelRatio = 2.0,
}) async {
  final dir = Platform.environment['DNK_EXPORT_SHOWCASE_DIR'];
  if (dir == null || dir.trim().isEmpty) return;

  await tester.runAsync(() async {
    final boundary =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final img = await boundary.toImage(pixelRatio: pixelRatio);
    final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
    img.dispose();
    final outFile = File('$dir${Platform.pathSeparator}$filename');
    await outFile.parent.create(recursive: true);
    await outFile.writeAsBytes(bytes!.buffer.asUint8List());
  });
}

List<Room> _showcaseRooms({bool longTextStress = false}) {
  const g1 = User(id: 'g1', username: 'khanhvy', displayName: 'Khánh Vy');
  const g2 = User(id: 'g2', username: 'tuananh', displayName: 'Tuấn Anh');
  const g3 = User(id: 'g3', username: 'linhchi', displayName: 'Linh Chi');
  final now = DateTime.now();

  return [
    Room(
      id: 'room-bolero-top1',
      title: longTextStress
          ? 'Đêm Bolero Trữ Tình Sâu Lắng Cho Những Người Con Xa Quê Hương Đêm Khuya'
          : 'Đêm Bolero cho người xa quê',
      topic: 'bolero',
      coverUrl: 'asset://assets/scenes/reading_girl_cover.jpg',
      dj: User(
        id: 'dj-1',
        username: 'minh_anh_dj',
        displayName:
            longTextStress ? 'Nguyễn Hoàng Minh Anh Official' : 'Minh Anh',
        avatarUrl: 'asset://assets/brand/chang_e_art.png',
        vipTier: 10,
      ),
      maxListeners: 100,
      listenerCount: longTextStress ? 12840 : 348,
      likeTotal: longTextStress ? 98500 : 2460,
      giftDiamondTotal: longTextStress ? 45200 : 860,
      startedAt: now.subtract(const Duration(minutes: 42)),
      seats: const [
        Seat(index: 0, state: 'occupied', user: g1),
        Seat(index: 1, state: 'occupied', user: g2),
        Seat(index: 2, state: 'occupied', user: g3),
        Seat(index: 3, state: 'empty'),
        Seat(index: 4, state: 'empty'),
        Seat(index: 5, state: 'empty'),
      ],
    ),
    Room(
      id: 'room-couple-top2',
      title: longTextStress
          ? 'Tâm Sự Đêm Khuya Bên Biển Vắng — Kể Nhau Nghe Những Điều Chưa Từng Nói'
          : 'Vài sự vô tri đêm khuya',
      topic: 'tam_su',
      coverUrl: 'asset://assets/gifts/plates/couple_plate.png',
      dj: User(
        id: 'dj-2',
        username: 'hoang_long',
        displayName: longTextStress ? 'Trần Hoàng Long Radio' : 'Zanie · Hoàng Long',
        avatarUrl: 'asset://assets/brand/chang_e_art_plain.png',
        vipTier: 7,
      ),
      maxListeners: 10,
      listenerCount: 7,
      likeTotal: longTextStress ? 54100 : 13,
      giftDiamondTotal: longTextStress ? 19400 : 5,
      startedAt: now.subtract(const Duration(minutes: 4)),
      seats: const [
        Seat(index: 0, state: 'occupied', user: g2),
        Seat(index: 1, state: 'occupied', user: g3),
        Seat(index: 2, state: 'empty'),
        Seat(index: 3, state: 'empty'),
        Seat(index: 4, state: 'empty'),
        Seat(index: 5, state: 'empty'),
      ],
    ),
    Room(
      id: 'room-acoustic-top3',
      title: 'Acoustic lửa trại đêm Sài Gòn',
      topic: 'acoustic',
      coverUrl: 'asset://assets/gifts/plates/campfire_plate.png',
      dj: const User(
        id: 'dj-3',
        username: 'thu_ha_guitar',
        displayName: 'Thu Hà',
        avatarUrl: 'asset://assets/scenes/reading_girl_cover.jpg',
        vipTier: 5,
      ),
      maxListeners: 20,
      listenerCount: 14,
      likeTotal: 980,
      giftDiamondTotal: 290,
      startedAt: now.subtract(const Duration(minutes: 28)),
      seats: const [
        Seat(index: 0, state: 'occupied', user: g1),
        Seat(index: 1, state: 'empty'),
        Seat(index: 2, state: 'empty'),
        Seat(index: 3, state: 'empty'),
        Seat(index: 4, state: 'empty'),
        Seat(index: 5, state: 'empty'),
      ],
    ),
    Room(
      id: 'room-tamsu-default-4',
      title: 'Tâm sự khuya dưới ánh trăng',
      topic: 'tam_su',
      dj: const User(
        id: 'dj-4',
        username: 'bao_ngoc',
        displayName: 'Bảo Ngọc',
        vipTier: 3,
      ),
      maxListeners: 10,
      listenerCount: 6,
      likeTotal: 640,
      giftDiamondTotal: 150,
      startedAt: now.subtract(const Duration(minutes: 6)),
      seats: const [
        Seat(index: 0, state: 'occupied', user: g3),
        Seat(index: 1, state: 'occupied', user: g1),
        Seat(index: 2, state: 'empty'),
        Seat(index: 3, state: 'empty'),
        Seat(index: 4, state: 'empty'),
        Seat(index: 5, state: 'empty'),
      ],
    ),
    Room(
      id: 'room-chualanh-default-5',
      title: 'Chữa lành tâm hồn · Piano & tiếng mưa',
      topic: 'chua_lanh',
      dj: const User(
        id: 'dj-5',
        username: 'an_nhien',
        displayName: 'An Nhiên',
      ),
      maxListeners: 100,
      listenerCount: 84,
      likeTotal: 420,
      giftDiamondTotal: 95,
      startedAt: now.subtract(const Duration(minutes: 55)),
      seats: const [
        Seat(index: 0, state: 'occupied', user: g2),
        Seat(index: 1, state: 'empty'),
        Seat(index: 2, state: 'empty'),
        Seat(index: 3, state: 'empty'),
        Seat(index: 4, state: 'empty'),
        Seat(index: 5, state: 'empty'),
      ],
    ),
  ];
}

Future<({AppServices services, _ShowcaseAuth auth})> _buildEnv(
  List<Room> rooms,
) async {
  SharedPreferences.setMockInitialValues(<String, Object>{});
  final store = LocalStore(await SharedPreferences.getInstance());
  final api = _ShowcaseApi(store: store, roomItems: rooms);
  final settings = AppSettings(store);
  await settings.load();
  final services = AppServices(
    api: api,
    socket: SocketClient(clock: api.clock),
    store: store,
    settings: settings,
    miniPlayer: MiniPlayerState(),
    flags: FeatureFlags(),
    connectivity: ConnectivityState(),
  );
  final auth = _ShowcaseAuth(
    api: api,
    socket: services.socket,
    store: store,
    settings: settings,
  );
  return (services: services, auth: auth);
}

Widget _buildLobbyShell({
  required GlobalKey key,
  required AppServices services,
  required AuthState auth,
  required Size size,
}) {
  return MultiProvider(
    providers: [
      Provider<AppServices>.value(value: services),
      ChangeNotifierProvider<AuthState>.value(value: auth),
      ChangeNotifierProvider<MiniPlayerState>.value(value: services.miniPlayer),
    ],
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      navigatorKey: AppNav.navigatorKey,
      theme: AppTheme.dark(),
      home: MediaQuery(
        data: MediaQueryData(
          size: size,
          padding: const EdgeInsets.only(top: 28),
          disableAnimations: true,
        ),
        child: RepaintBoundary(
          key: key,
          child: Scaffold(
            backgroundColor: DnkColors.ink,
            body: Stack(
              fit: StackFit.expand,
              children: [
                const HomePage(),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: AppNavBar(
                    index: Routes.tabHome,
                    bottomInset: 0,
                    onTap: (_) {},
                    badges: const {Routes.tabCommunity: 3},
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

Future<void> _pumpSettleFrames(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 60));
  }
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 140)),
  );
  for (var i = 0; i < 4; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await _loadShowcaseFonts();
  });

  setUp(() => LivePresence.instance.reset());

  testWidgets(
    'Photo-first Lobby renders hero posters + DJ cover photos + circular DJ LIVE frame + Mới badge at 390dp',
    (tester) async {
      const size = Size(390, 844);
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final env = await _buildEnv(_showcaseRooms());
      final captureKey = GlobalKey();
      await tester.pumpWidget(
        _buildLobbyShell(
          key: captureKey,
          services: env.services,
          auth: env.auth,
          size: size,
        ),
      );
      await _pumpSettleFrames(tester);
      expect(tester.takeException(), isNull);

      expect(
        find.byKey(const ValueKey<String>('lobby-featured-live-strip')),
        findsOneWidget,
      );
      expect(find.text('Sân khấu nổi bật'), findsOneWidget);
      expect(find.text('Phòng Live đang mở'), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('lobby-rank-badge-1')),
        findsOneWidget,
      );
      expect(find.text('TOP 1'), findsOneWidget);
      expect(find.text('Mới'), findsWidgets);
      expect(find.text('7/10'), findsOneWidget);

      await _maybeExportPng(
        tester,
        captureKey,
        'r6_lobby_photo_first_390x844.png',
      );

      // Scroll down to showcase photo-first cards + default decorative topic art cards
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -280));
      await _pumpSettleFrames(tester);
      expect(tester.takeException(), isNull);
      await _maybeExportPng(
        tester,
        captureKey,
        'r6_lobby_cards_mix_390x844.png',
      );

      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'Single-room default-art Lobby renders full-width spotlight with zero blank void at 390dp',
    (tester) async {
      const size = Size(390, 844);
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final singleRoom = Room(
        id: 'room-single-default',
        title: 'Tâm sự đêm khuya cùng Minh Khánh',
        topic: 'tam_su',
        dj: const User(
          id: 'dj-single',
          username: 'minh_khanh_dj',
          displayName: 'Minh Khánh',
        ),
        maxListeners: 10,
        listenerCount: 4,
        likeTotal: 18,
        giftDiamondTotal: 2,
        startedAt: DateTime.now().subtract(const Duration(minutes: 3)),
      );

      final env = await _buildEnv([singleRoom]);
      final captureKey = GlobalKey();
      await tester.pumpWidget(
        _buildLobbyShell(
          key: captureKey,
          services: env.services,
          auth: env.auth,
          size: size,
        ),
      );
      await _pumpSettleFrames(tester);
      expect(tester.takeException(), isNull);
      expect(find.text('Nghe ngay'), findsOneWidget);
      expect(find.text('Mới'), findsOneWidget);

      await _maybeExportPng(
        tester,
        captureKey,
        'r6_lobby_single_default_390x844.png',
      );

      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'Photo-first Lobby has zero RenderFlex overflow across 360dp, 390dp, 430dp, and 560dp with long Vietnamese text',
    (tester) async {
      addTearDown(tester.view.reset);

      for (final width in const [360.0, 390.0, 430.0, 560.0]) {
        LivePresence.instance.reset();
        final size = Size(width, 800);
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;

        final env = await _buildEnv(_showcaseRooms(longTextStress: true));
        final captureKey = GlobalKey();
        await tester.pumpWidget(
          _buildLobbyShell(
            key: captureKey,
            services: env.services,
            auth: env.auth,
            size: size,
          ),
        );
        await _pumpSettleFrames(tester);
        expect(
          tester.takeException(),
          isNull,
          reason: 'Zero overflow expected at ${width}dp',
        );
        expect(find.text('TOP 1'), findsOneWidget);
        expect(find.text('Phổ biến'), findsOneWidget);
        expect(find.text('Mới lên sóng'), findsOneWidget);
        expect(find.text('Đông người nghe'), findsOneWidget);

        if (width == 360.0) {
          await _maybeExportPng(
            tester,
            captureKey,
            'r6_lobby_360dp_stress.png',
          );
        }

        await tester.pumpWidget(const SizedBox());
      }
    },
  );
}
