import 'dart:io';
import 'dart:ui' as ui;

import 'package:dnk_radio/core/models/models.dart';
import 'package:dnk_radio/core/router/routes.dart';
import 'package:dnk_radio/core/theme/app_colors.dart';
import 'package:dnk_radio/core/theme/app_theme.dart';
import 'package:dnk_radio/features/common/motion.dart';
import 'package:dnk_radio/features/gift/gift_config.dart';
import 'package:dnk_radio/features/gift/gift_coordinator.dart';
import 'package:dnk_radio/features/gift/vfx/plates.dart';
import 'package:dnk_radio/features/gift/vfx/scenes_campfire.dart';
import 'package:dnk_radio/features/gift/vfx/vfx_common.dart';
import 'package:dnk_radio/features/gift/vfx/vip_timeline.dart';
import 'package:dnk_radio/features/gift/vip_meteor_ribbon.dart';
import 'package:dnk_radio/features/home/lobby_facade.dart';
import 'package:dnk_radio/features/live/widgets/petal_fairy_banner.dart';
import 'package:dnk_radio/features/profile/profile_garden_header.dart';
import 'package:dnk_radio/features/profile/reading_girl_scene.dart';
import 'package:dnk_radio/features/shell/app_nav_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const String _kExportEnvVar = 'DNK_EXPORT_SHOWCASE_DIR';

Future<void> _loadAllFonts() async {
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
    'assets/fonts/BeVietnamPro-Light.ttf',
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

Future<void> _savePng(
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
  expect(bytes.length, greaterThan(1024));

  final exportDir = Platform.environment[_kExportEnvVar]?.trim();
  if (exportDir != null && exportDir.isNotEmpty) {
    final dir = Directory(exportDir);
    await dir.create(recursive: true);
    await File('${dir.path}${Platform.pathSeparator}$filename')
        .writeAsBytes(bytes);
  }
}

Room _demoRoom({
  required String id,
  required String title,
  required String topic,
  required String djName,
  required int listeners,
  required int likes,
  required int gifts,
}) {
  return Room(
    id: id,
    title: title,
    topic: topic,
    dj: User(id: 'dj-$id', username: 'dj_$id', displayName: djName),
    listenerCount: listeners,
    likeTotal: likes,
    giftDiamondTotal: gifts,
    seats: const [
      Seat(
        index: 0,
        state: 'occupied',
        user: User(id: 'g1', username: 'g1', displayName: 'Khánh Vy'),
      ),
      Seat(
        index: 1,
        state: 'occupied',
        user: User(id: 'g2', username: 'g2', displayName: 'Tuấn Anh'),
      ),
      Seat(index: 2, state: 'empty'),
      Seat(index: 3, state: 'empty'),
      Seat(index: 4, state: 'empty'),
      Seat(index: 5, state: 'empty'),
    ],
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await _loadAllFonts();
  });

  testWidgets('Visual showcase: Reading Girl banner & close-up PNGs', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.runAsync(() => ReadingGirlArtworkCache.ensureLoaded());

    // 1. Wide header banner at peak wind gust (6.5 s)
    final bannerKey = GlobalKey();
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(),
        home: Scaffold(
          backgroundColor: DnkColors.ink,
          body: Center(
            child: RepaintBoundary(
              key: bannerKey,
              child: const SizedBox(
                width: 390,
                height: 220,
                child: ReadingGirlScene(height: 220, fixedSeconds: 6.5),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(tester.takeException(), isNull);
    await tester.runAsync(() => _savePng(bannerKey, 'reading_girl_wind_banner.png'));

    // 2. Square close-up (390x390 @2x)
    final squareKey = GlobalKey();
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(),
        home: Scaffold(
          backgroundColor: DnkColors.ink,
          body: Center(
            child: RepaintBoundary(
              key: squareKey,
              child: const SizedBox(
                width: 390,
                height: 390,
                child: ReadingGirlScene(height: 390, fixedSeconds: 6.5),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(tester.takeException(), isNull);
    await tester.runAsync(() => _savePng(squareKey, 'reading_girl_closeup.png'));
  });

  testWidgets('Visual showcase: 12s Vietnam VIP Highland Dance & Dong Son Finale PNGs', (tester) async {
    tester.view.physicalSize = const Size(540, 960);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.runAsync(() async {
      for (final n in ['couple_plate', 'campfire_plate', 'meteor_plate']) {
        final f = File('assets/gifts/plates/$n.png');
        if (f.existsSync()) await PlateCache.putBytes(n, f.readAsBytesSync());
      }
    });

    final scene = CampfireMeteorScene();
    final key = GlobalKey();
    final prog = AnimationController(vsync: const TestVSync());
    addTearDown(prog.dispose);

    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: RepaintBoundary(
          key: key,
          child: Container(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0xFF0A071A), Color(0xFF130B28), Color(0xFF090516)],
              ),
            ),
            child: CustomPaint(
              size: Size.infinite,
              painter: VfxPainter(
                scene: scene,
                progress: prog,
                durationMs: kVipDurationMs,
              ),
            ),
          ),
        ),
      ),
    );

    // Act II (4.5s): Highland villagers holding hands dancing around stilt house & campfire
    prog.value = 4.5 / kVipSeconds;
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(scene.lastFrameBlurCount, 0);
    await tester.runAsync(
      () => _savePng(key, 'vip12_highland_dance.png', pixelRatio: 1.5),
    );

    // Act IV (10.0s): Dong Son Bronze Drum & S-shaped Vietnam map finale
    prog.value = 10.0 / kVipSeconds;
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(scene.finale.lastFrameBlurCount, 0);
    await tester.runAsync(
      () => _savePng(key, 'vip12_vietnam_finale.png', pixelRatio: 1.5),
    );
  });

  testWidgets('Visual showcase: Global Announcement Banner (Admin 15s + Exclusive VIP Gift)', (tester) async {
    tester.view.physicalSize = const Size(390, 320);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final coord = GiftCoordinator();
    coord.ingest(
      GiftEvent(
        eventId: 'vip-showcase-1',
        roomId: 'room-tay-nguyen',
        gift: giftById(kGiftMeteorVip)!,
        sender: const User(
          id: 'u-sender',
          username: 'minhkhoi',
          displayName: 'Minh Khôi',
          vipTier: 10,
        ),
        receiver: const User(
          id: 'u-dj',
          username: 'djlananh',
          displayName: 'DJ Lan Anh',
        ),
        startsAtMs: 0,
      ),
    );

    final key = GlobalKey();
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(),
        home: Scaffold(
          backgroundColor: const Color(0xFF0E091A),
          body: RepaintBoundary(
            key: key,
            child: Container(
              width: 390,
              height: 320,
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0xFF140D24), Color(0xFF0C0716)],
                ),
              ),
              padding: const EdgeInsets.fromLTRB(12, 22, 12, 12),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const PetalFairyBanner(
                    item: GlobalBannerItem(
                      id: 'admin-15s-showcase',
                      kind: 'admin_broadcast',
                      badgeLabel: 'THÔNG BÁO TOÀN HỆ THỐNG · 15S',
                      message:
                          'Chào mừng đêm nhạc Acoustic cuối tuần tại DNK Radio! Chúc cả nhà nghe nhạc thật thư giãn ✨',
                      durationMs: 15000,
                      theme: PetalBannerTheme.imperialGold,
                    ),
                  ),
                  const SizedBox(height: 16),
                  const PetalFairyBanner(
                    item: GlobalBannerItem(
                      id: 'vip-global-showcase',
                      kind: 'vip_gift',
                      badgeLabel: 'QUÀ VIP ĐỘC QUYỀN',
                      giftEmoji: '🌠',
                      roomId: 'room-tay-nguyen',
                      roomTitle: 'Đêm Nhạc Tây Nguyên',
                      message:
                          'Minh Khôi vừa tặng Vũ Điệu Sao Băng VIP đến DJ Lan Anh!',
                      durationMs: 12000,
                      theme: PetalBannerTheme.celestialSakura,
                    ),
                    onTapRoom: _noopJump,
                  ),
                  const SizedBox(height: 10),
                  VIPMeteorRibbon(
                    coordinator: coord,
                    roomTitle: 'Đêm Nhạc Tây Nguyên',
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    // Pump 1.4s in so banners are fully slid in with falling petals & fairy dust mid-cascade!
    await tester.pump(const Duration(milliseconds: 1400));
    expect(tester.takeException(), isNull);
    expect(find.text('THÔNG BÁO TOÀN HỆ THỐNG · 15S'), findsOneWidget);
    expect(find.text('QUÀ VIP ĐỘC QUYỀN'), findsOneWidget);
    expect(find.text('Vào phòng'), findsOneWidget);

    await tester.runAsync(() => _savePng(key, 'global_banner_showcase.png'));
    await tester.pumpWidget(const SizedBox());
    coord.dispose();
  });

  testWidgets('Visual showcase & 360dp-430dp overflow guard: VIP 10 Aura + Lobby + AppNavBar', (tester) async {
    final top1 = _demoRoom(
      id: 'room-top1',
      title: 'Đêm Bolero cho người xa quê',
      topic: 'bolero',
      djName: 'Minh Anh',
      listeners: 348,
      likes: 2400,
      gifts: 860,
    );
    final top2 = _demoRoom(
      id: 'room-top2',
      title: 'Tâm sự đêm khuya bên biển vắng',
      topic: 'tam_su',
      djName: 'Hoàng Long',
      listeners: 215,
      likes: 1520,
      gifts: 420,
    );
    const vip10User = User(
      id: 'u-vip10',
      username: 'hoang_gia_vip',
      displayName: 'Hoàng Gia Huyền Thoại',
      bio: 'Lắng nghe thanh âm đêm khuya cùng DNK Radio ✨',
      level: 88,
      vipTier: 10,
    );

    // Stress-test across 360dp, 390dp, and 430dp for ZERO RenderFlex overflow!
    for (final width in const [360.0, 390.0, 430.0]) {
      tester.view.physicalSize = Size(width, 780);
      tester.view.devicePixelRatio = 1.0;

      final key = GlobalKey();
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(),
          home: Scaffold(
            backgroundColor: DnkColors.ink,
            body: RepaintBoundary(
              key: key,
              child: Container(
                width: width,
                height: 780,
                color: DnkColors.ink,
                child: Column(
                  children: [
                    ProfileGardenHeader(
                      user: vip10User,
                      height: 332,
                      disableParallax: true,
                      followers: 1280,
                      posts: 46,
                      diamonds: 99999,
                      unlimitedDiamonds: false,
                      streak: 14,
                      debugSeconds: 4.2,
                      onCompose: () {},
                      onEdit: () {},
                      editPill: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 11,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(999),
                          color: const Color(0x94070812),
                          border: Border.all(
                            color: DnkColors.gold.withValues(alpha: 0.55),
                          ),
                        ),
                        child: const Text(
                          'Sửa ảnh đại diện · ảnh bìa · tiểu sử',
                          style: TextStyle(
                            fontFamily: 'BeVietnamPro',
                            fontSize: 10,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFFF5EFE2),
                          ),
                        ),
                      ),
                    ),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            LobbyRoomCard(room: top1, rank: 1, onTap: () {}),
                            const SizedBox(height: 10),
                            LobbyRoomCard(room: top2, rank: 2, onTap: () {}),
                          ],
                        ),
                      ),
                    ),
                    AppNavBar(
                      index: Routes.tabHome,
                      onTap: (_) {},
                      bottomInset: 0,
                      badges: const {Routes.tabCommunity: 3},
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 220));
      expect(tester.takeException(), isNull, reason: 'Zero overflow at ${width}dp');
      expect(find.byType(VipSupremeAura), findsOneWidget);
      expect(find.text('VIP 10'), findsOneWidget);
      expect(find.text('TOP 1'), findsOneWidget);

      if (width == 360.0) {
        await tester.runAsync(
          () => _savePng(key, 'vip10_aura_and_lobby_360dp.png'),
        );
      }
      await tester.pumpWidget(const SizedBox());
    }
    addTearDown(tester.view.reset);
  });
}

void _noopJump(String roomId, String? title) {}
