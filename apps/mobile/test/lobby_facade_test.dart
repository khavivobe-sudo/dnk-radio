import 'dart:io';
import 'dart:ui' as ui;

import 'package:dnk_radio/core/api/api_client.dart';
import 'package:dnk_radio/core/api/api_exception.dart';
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
import 'package:dnk_radio/core/widgets/common.dart';
import 'package:dnk_radio/features/home/home_page.dart';
import 'package:dnk_radio/features/home/lobby_facade.dart';
import 'package:dnk_radio/features/shell/app_nav_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeApi extends ApiClient {
  _FakeApi({required super.store, this.roomItems = const [], this.upcoming = const [], this.djs = const [], this.fail = false})
      : super(baseUrl: 'http://127.0.0.1:1');

  final List<Room> roomItems;
  final List<Map<String, dynamic>> upcoming;
  final List<RankingUserEntry> djs;
  final bool fail;
  final List<String?> topicCalls = [];
  final List<String?> sortCalls = [];

  @override
  Future<List<LiveFollow>> followingLive() async => const [];

  @override
  Future<Paged<Room>> rooms({String? cursor, int limit = 20, String? q, String? topic, String? sort}) async {
    topicCalls.add(topic);
    sortCalls.add(sort);
    if (fail) throw ApiException(statusCode: 500, code: 'X', message: 'boom');
    return Paged<Room>(items: roomItems, nextCursor: null);
  }

  @override
  Future<List<Map<String, dynamic>>> upcomingSchedules({int limit = 12}) async => upcoming;

  @override
  Future<List<RankingUserEntry>> djRankings({String period = 'week', int limit = 30}) async => djs;

  @override
  Future<Json> raw(String method, String path,
      {Map<String, dynamic>? query, Map<String, dynamic>? body, bool auth = true}) async {
    return const <String, dynamic>{'items': <dynamic>[]};
  }
}

class _StubAuth extends AuthState {
  _StubAuth({required super.api, required super.socket, required super.store, required super.settings});
  @override
  User? get user => const User(id: 'me', username: 'me', displayName: 'Tôi');
}

User _dj(int i) => User(id: 'dj-$i', username: 'dj$i', displayName: ['Minh Anh', 'Hoàng Long', 'Thu Hà', 'Bảo Ngọc'][i % 4]);

List<Room> _rooms() => [
      for (var i = 0; i < 5; i++)
        Room(
          id: 'r$i',
          title: ['Đêm Bolero cho người xa quê', 'Tâm sự đêm khuya cùng Minh Anh', 'Acoustic mộc mạc', 'Chill & Lofi học bài', 'Nhạc cổ phong'][i],
          topic: ['bolero', 'tam_su', 'acoustic', 'chill', 'nhac_co_phong'][i],
          dj: _dj(i),
          listenerCount: 240 - i * 41,
          likeTotal: 1800 - i * 300,
          giftDiamondTotal: 420 - i * 90,
          seats: [
            for (var s = 0; s < 6; s++)
              Seat(index: s, state: s < 3 - (i % 3) ? 'occupied' : 'empty', user: s < 3 - (i % 3) ? _dj(s + i) : null),
          ],
        ),
    ];

Future<({AppServices services, _StubAuth auth, _FakeApi api})> _env({
  List<Room> rooms = const [],
  bool schedule = false,
  bool djs = false,
  bool fail = false,
}) async {
  SharedPreferences.setMockInitialValues(<String, Object>{});
  final store = LocalStore(await SharedPreferences.getInstance());
  final api = _FakeApi(
    store: store,
    roomItems: rooms,
    fail: fail,
    upcoming: schedule
        ? [
            {
              'id': 's1',
              'title': 'Đêm nhạc Trịnh cùng Hoàng Long',
              'scheduledAt': DateTime.now().add(const Duration(hours: 3)).toIso8601String(),
              'category': 'acoustic',
              'dj': {'id': 'dj-1', 'username': 'dj1', 'displayName': 'Hoàng Long'},
              'status': 'scheduled',
              'subscriberCount': 18,
            }
          ]
        : const [],
    djs: djs
        ? [
            for (var i = 0; i < 6; i++) RankingUserEntry(rank: i + 1, user: _dj(i), diamonds: 9800 - i * 1300),
          ]
        : const [],
  );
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
  final auth = _StubAuth(api: api, socket: services.socket, store: store, settings: settings);
  return (services: services, auth: auth, api: api);
}

final GlobalKey _shot = GlobalKey();

Widget _app(AppServices s, AuthState a, {bool reduceMotion = false}) => MultiProvider(
      providers: [
        Provider<AppServices>.value(value: s),
        ChangeNotifierProvider<AuthState>.value(value: a),
        ChangeNotifierProvider<MiniPlayerState>.value(value: s.miniPlayer),
      ],
      child: MaterialApp(
        navigatorKey: AppNav.navigatorKey,
        theme: AppTheme.dark(),
        home: MediaQuery(
          data: MediaQueryData(size: const Size(412, 915), padding: const EdgeInsets.only(top: 28), disableAnimations: reduceMotion),
          child: RepaintBoundary(key: _shot, child: const HomePage()),
        ),
      ),
    );

void _pin(WidgetTester t) {
  t.view.physicalSize = const Size(412, 915);
  t.view.devicePixelRatio = 1.0;
  addTearDown(t.view.reset);
}

Future<void> _settle(WidgetTester t) async {
  for (var i = 0; i < 12; i++) {
    await t.pump(const Duration(milliseconds: 120));
  }
}

Future<void> _snap(WidgetTester t, String name) async {
  final outDir = Platform.environment['DNK_EXPORT_SHOWCASE_DIR'];
  if (outDir == null || outDir.trim().isEmpty) return;
  await t.runAsync(() async {
    final boundary = _shot.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 1.6);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    final dir = Directory(outDir)..createSync(recursive: true);
    File('${dir.path}${Platform.pathSeparator}$name.png').writeAsBytesSync(data!.buffer.asUint8List());
  });
}

void main() {
  setUpAll(() {
    TestWidgetsFlutterBinding.ensureInitialized();
  });
  setUp(() => LivePresence.instance.reset());

  testWidgets('populated lobby renders flagship featured live strip and room cards cleanly', (t) async {
    _pin(t);
    final e = await _env(rooms: _rooms(), schedule: true, djs: true);
    await t.pumpWidget(_app(e.services, e.auth));
    await _settle(t);
    expect(t.takeException(), isNull);
    expect(find.byKey(const ValueKey<String>('lobby-featured-live-strip')), findsOneWidget);
    expect(find.text('Sân khấu nổi bật'), findsOneWidget);
    expect(find.text('Phòng Live đang mở'), findsOneWidget);
    expect(find.text('NỔI BẬT HÔM NAY'), findsNothing);
    expect(find.text('Đang sôi động'), findsNothing);
    expect(find.text('Khám phá theo chủ đề'), findsNothing);
    expect(find.text('Đêm Bolero cho người xa quê'), findsWidgets);
    await _snap(t, 'populated_top');
    await t.drag(find.byType(CustomScrollView), const Offset(0, -500));
    await _settle(t);
    expect(t.takeException(), isNull);
    await _snap(t, 'populated_list');
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('empty lobby shows illustration and CTAs', (t) async {
    _pin(t);
    final e = await _env();
    await t.pumpWidget(_app(e.services, e.auth));
    await _settle(t);
    expect(t.takeException(), isNull);
    expect(find.text('Tạo phòng Live'), findsOneWidget);
    expect(find.text('Xem lịch sắp lên sóng'), findsOneWidget);
    expect(find.byType(LobbyEmptyState), findsOneWidget);
    await _snap(t, 'empty_top');
    await t.drag(find.byType(CustomScrollView), const Offset(0, -600));
    await _settle(t);
    expect(t.takeException(), isNull);
    await _snap(t, 'empty_bottom');
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('error state renders', (t) async {
    _pin(t);
    final e = await _env(fail: true);
    await t.pumpWidget(_app(e.services, e.auth));
    await _settle(t);
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('reduce motion renders populated lobby', (t) async {
    _pin(t);
    final e = await _env(rooms: _rooms(), schedule: true, djs: true);
    await t.pumpWidget(_app(e.services, e.auth, reduceMotion: true));
    await _settle(t);
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('topic pill filters through the API topic param', (t) async {
    _pin(t);
    final e = await _env(rooms: _rooms(), djs: true);
    await t.pumpWidget(_app(e.services, e.auth));
    await _settle(t);
    final pill = find.byKey(const ValueKey<String>('lobby-topic-pill-tam_su'));
    expect(pill, findsOneWidget);
    await t.tap(pill);
    await _settle(t);
    expect(e.api.topicCalls.contains('tam_su'), isTrue);
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('sort pill switches API sort param cleanly', (t) async {
    _pin(t);
    final e = await _env(rooms: _rooms(), djs: true);
    await t.pumpWidget(_app(e.services, e.auth));
    await _settle(t);
    final sortPill = find.text('Mới lên sóng');
    expect(sortPill, findsOneWidget);
    await t.tap(sortPill);
    await _settle(t);
    expect(e.api.sortCalls.contains('new'), isTrue);
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('AppNavBar renders 6 symmetrical slots with zero gap drift at 342px and 412px', (t) async {
    const labels = ['Trang chủ', 'Dòng trôi', 'Mở sóng', 'Cộng đồng', 'Xếp hạng', 'Cá nhân'];
    for (final width in [342.0, 412.0]) {
      t.view.physicalSize = Size(width, 800);
      t.view.devicePixelRatio = 1.0;
      addTearDown(t.view.reset);

      await t.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(),
          home: Scaffold(
            bottomNavigationBar: AppNavBar(
              index: 0,
              bottomInset: 0,
              onTap: (_) {},
            ),
          ),
        ),
      );
      await t.pump(const Duration(milliseconds: 100));
      expect(t.takeException(), isNull);

      final centers = <double>[];
      for (final label in labels) {
        final f = find.text(label);
        expect(f, findsOneWidget, reason: 'Missing $label at width $width');
        centers.add(t.getCenter(f).dx);
      }
      final step = (width - 8.0) / 6.0;
      for (var i = 0; i < centers.length - 1; i++) {
        final delta = centers[i + 1] - centers[i];
        expect((delta - step).abs(), lessThan(2.0),
            reason: 'Uneven nav gap between ${labels[i]} and ${labels[i + 1]} at width $width: $delta vs $step');
      }
    }
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('LobbyRoomCard displays DJ avatar, Top 1 bouquet+heart badge and rank pills cleanly at 360dp', (t) async {
    t.view.physicalSize = const Size(360, 800);
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.reset);

    final rooms = _rooms();
    await t.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(),
        home: MediaQuery(
          data: const MediaQueryData(size: Size(360, 800), disableAnimations: true),
          child: Scaffold(
            body: ListView.separated(
              padding: const EdgeInsets.all(14),
              itemCount: rooms.length,
              separatorBuilder: (_, _) => const SizedBox(height: 8),
              itemBuilder: (_, i) => LobbyRoomCard(
                room: rooms[i],
                rank: i + 1,
                onTap: () {},
              ),
            ),
          ),
        ),
      ),
    );
    await t.pump();
    expect(t.takeException(), isNull);
    expect(find.byType(DnkAvatar), findsWidgets);
    expect(find.byType(LobbyCover), findsNothing);
    expect(find.byType(LobbyLivePill), findsNothing);
    expect(find.byKey(const ValueKey<String>('lobby-rank-badge-1')), findsOneWidget);
    expect(find.text('TOP 1'), findsOneWidget);
    expect(find.text('TOP 2'), findsOneWidget);
    expect(find.text('TOP 3'), findsOneWidget);
    expect(find.text('#4'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });
}
