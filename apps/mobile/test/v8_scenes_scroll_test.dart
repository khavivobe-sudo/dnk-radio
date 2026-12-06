import 'dart:io';
import 'dart:ui' as ui;

import 'package:dnk_radio/core/models/models.dart';
import 'package:dnk_radio/core/theme/app_colors.dart';
import 'package:dnk_radio/core/theme/app_theme.dart';
import 'package:dnk_radio/core/widgets/common.dart';
import 'package:dnk_radio/features/common/welcome_treasure_scroll.dart';
import 'package:dnk_radio/features/home/lobby_facade.dart';
import 'package:dnk_radio/features/live/widgets/live_campfire_beach_scene.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _loadAppFonts() async {
  Future<void> loadBundle(String family, List<String> assets) async {
    final loader = FontLoader(family);
    for (final a in assets) {
      loader.addFont(rootBundle.load(a));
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

  // Load MaterialIcons from local Flutter SDK when available so icons render
  // crisply in visual verification PNG captures (graceful no-op on CI).
  final candidates = <String>[
    r'C:\Users\dunuk\DNK\sdk\flutter\bin\cache\artifacts\material_fonts\MaterialIcons-Regular.otf',
    if (Platform.environment['FLUTTER_ROOT'] != null)
      '${Platform.environment['FLUTTER_ROOT']}${Platform.pathSeparator}bin${Platform.pathSeparator}cache${Platform.pathSeparator}artifacts${Platform.pathSeparator}material_fonts${Platform.pathSeparator}MaterialIcons-Regular.otf',
  ];
  for (final path in candidates) {
    final f = File(path);
    if (f.existsSync()) {
      final bytes = f.readAsBytesSync();
      final loader = FontLoader('MaterialIcons')
        ..addFont(Future.value(ByteData.sublistView(bytes)));
      await loader.load();
      break;
    }
  }
}

Future<void> _capturePng(
  WidgetTester tester,
  GlobalKey key,
  String outPath, {
  double pixelRatio = 2.0,
}) async {
  final boundary =
      key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final img = await boundary.toImage(pixelRatio: pixelRatio);
  final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
  img.dispose();
  await File(outPath).parent.create(recursive: true);
  await File(outPath).writeAsBytes(bytes!.buffer.asUint8List());
}

Room _sampleRoom({
  required String id,
  required String title,
  required String topic,
  required String djName,
  required int listeners,
  required int likes,
  required int gifts,
}) {
  final dj = User(id: 'dj-$id', username: 'dj_$id', displayName: djName);
  return Room(
    id: id,
    title: title,
    topic: topic,
    dj: dj,
    listenerCount: listeners,
    likeTotal: likes,
    giftDiamondTotal: gifts,
    seats: [
      Seat(
        index: 0,
        state: 'occupied',
        user: const User(id: 'g1', username: 'g1', displayName: 'Khánh Vy'),
      ),
      Seat(
        index: 1,
        state: 'occupied',
        user: const User(id: 'g2', username: 'g2', displayName: 'Tuấn Anh'),
      ),
      const Seat(index: 2, state: 'empty'),
      const Seat(index: 3, state: 'empty'),
      const Seat(index: 4, state: 'empty'),
      const Seat(index: 5, state: 'empty'),
    ],
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await _loadAppFonts();
  });

  testWidgets(
    'LiveCampfireBeachScene renders 780x1440 portrait backdrop & respects reduce-motion',
    (tester) async {
      tester.view.physicalSize = const Size(390, 720);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final sceneKey = GlobalKey();
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(),
          home: Scaffold(
            body: RepaintBoundary(
              key: sceneKey,
              child: const SizedBox(
                width: 390,
                height: 720,
                child: LiveCampfireBeachScene(fixedSeconds: 4.8),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);

      await tester.runAsync(
        () => _capturePng(
          tester,
          sceneKey,
          r'C:\dnk\scratch\v8_live_beach_campfire.png',
          pixelRatio: 2.0,
        ),
      );

      // Verify reduce-motion mode renders cleanly with zero exceptions.
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(),
          home: const MediaQuery(
            data: MediaQueryData(
              size: Size(390, 720),
              disableAnimations: true,
            ),
            child: Scaffold(
              body: LiveCampfireBeachScene(),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'WelcomeTreasureScrollDialog renders 780x1440 unfurled scroll & enforces first-time persistence',
    (tester) async {
      tester.view.physicalSize = const Size(390, 720);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      // 1. Visual capture of fully unfurled treasure scroll on midnight backdrop
      final scrollKey = GlobalKey();
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(),
          home: Scaffold(
            body: RepaintBoundary(
              key: scrollKey,
              child: SizedBox(
                width: 390,
                height: 720,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    const LiveCampfireBeachScene(fixedSeconds: 4.8),
                    ColoredBox(
                      color: const Color(0xFF06040D).withValues(alpha: 0.72),
                    ),
                    const WelcomeTreasureScrollDialog(fixedUnfurl: 1.0),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);

      expect(
        find.text('Xin chào! Chào mừng bạn đã đến với DNK Radio của chúng tôi'),
        findsOneWidget,
      );
      expect(find.text('Phòng Live Radio 24/7'), findsOneWidget);
      expect(find.text('Mạng Xã Hội Thu Nhỏ'), findsOneWidget);
      expect(
        find.text('Tin Nhắn Riêng Tư & Tôn Trọng Quyền Riêng Tư'),
        findsOneWidget,
      );
      expect(find.text('Tuyên Bố Minh Bạch'), findsOneWidget);
      expect(find.text('Bắt đầu khám phá DNK Radio'), findsOneWidget);

      await tester.runAsync(
        () => _capturePng(
          tester,
          scrollKey,
          r'C:\dnk\scratch\v8_welcome_scroll.png',
          pixelRatio: 2.0,
        ),
      );

      // 2. First-time SharedPreferences trigger + smooth roll-up dismissal
      SharedPreferences.setMockInitialValues(<String, Object>{});
      late BuildContext hostContext;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(),
          home: Scaffold(
            body: Builder(
              builder: (ctx) {
                hostContext = ctx;
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      );
      await tester.pump();

      final firstFuture = showWelcomeTreasureScrollIfFirstTime(
        hostContext,
        userId: 'user-new-01',
      );
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump(const Duration(milliseconds: 950));
      expect(find.byType(WelcomeTreasureScrollDialog), findsOneWidget);

      await tester.tap(find.text('Bắt đầu khám phá DNK Radio'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();
      expect(await firstFuture, isTrue);
      expect(find.byType(WelcomeTreasureScrollDialog), findsNothing);

      // Second call for the same userId is skipped automatically
      final secondShown = await showWelcomeTreasureScrollIfFirstTime(
        hostContext,
        userId: 'user-new-01',
      );
      expect(secondShown, isFalse);

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool(welcomeTreasureScrollKey('user-new-01')), isTrue);
    },
  );

  testWidgets(
    'LobbyRoomCard renders 780x420 Top 1 bouquet+heart & Top 2 cards with zero overflow at 360dp',
    (tester) async {
      final top1 = _sampleRoom(
        id: 'room-top1',
        title: 'Đêm Bolero cho người xa quê',
        topic: 'bolero',
        djName: 'Minh Anh',
        listeners: 348,
        likes: 2400,
        gifts: 860,
      );
      final top2 = _sampleRoom(
        id: 'room-top2',
        title: 'Tâm sự đêm khuya bên biển vắng',
        topic: 'tam_su',
        djName: 'Hoàng Long',
        listeners: 215,
        likes: 1520,
        gifts: 420,
      );
      final top3 = _sampleRoom(
        id: 'room-top3',
        title: 'Acoustic mộc mạc mưa đêm Sài Gòn',
        topic: 'acoustic',
        djName: 'Thu Hà',
        listeners: 164,
        likes: 980,
        gifts: 240,
      );
      final rank4 = _sampleRoom(
        id: 'room-4',
        title: 'Chill & Lofi học bài khuya cùng nhau',
        topic: 'chill',
        djName: 'Bảo Ngọc',
        listeners: 92,
        likes: 430,
        gifts: 110,
      );

      // 1. Capture 780x420 PNG (390x210 @2x) showing Top 1 + Top 2 cards
      tester.view.physicalSize = const Size(390, 210);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final cardKey = GlobalKey();
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(),
          home: MediaQuery(
            data: const MediaQueryData(
              size: Size(390, 210),
              disableAnimations: true,
            ),
            child: Scaffold(
              backgroundColor: DnkColors.ink,
              body: RepaintBoundary(
                key: cardKey,
                child: Container(
                  width: 390,
                  height: 210,
                  color: DnkColors.ink,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 6,
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      LobbyRoomCard(room: top1, rank: 1, onTap: () {}),
                      const SizedBox(height: 8),
                      LobbyRoomCard(room: top2, rank: 2, onTap: () {}),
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

      expect(find.byType(DnkAvatar), findsWidgets);
      expect(find.byType(LobbyCover), findsNothing);
      expect(find.byType(LobbyLivePill), findsNothing);
      expect(find.byKey(const ValueKey<String>('lobby-rank-badge-1')), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('lobby-rank-badge-2')), findsOneWidget);
      expect(find.text('TOP 1'), findsOneWidget);
      expect(find.text('TOP 2'), findsOneWidget);

      await tester.runAsync(
        () => _capturePng(
          tester,
          cardKey,
          r'C:\dnk\scratch\v8_lobby_top1_card.png',
          pixelRatio: 2.0,
        ),
      );

      // 2. Narrow 360dp phone stress-check across ranks 1, 2, 3, 4 (zero RenderFlex overflow!)
      tester.view.physicalSize = const Size(360, 640);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(),
          home: MediaQuery(
            data: const MediaQueryData(
              size: Size(360, 640),
              disableAnimations: true,
            ),
            child: Scaffold(
              backgroundColor: DnkColors.ink,
              body: ListView(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                children: [
                  LobbyRoomCard(room: top1, rank: 1, onTap: () {}),
                  const SizedBox(height: 8),
                  LobbyRoomCard(room: top2, rank: 2, onTap: () {}),
                  const SizedBox(height: 8),
                  LobbyRoomCard(room: top3, rank: 3, onTap: () {}),
                  const SizedBox(height: 8),
                  LobbyRoomCard(room: rank4, rank: 4, onTap: () {}),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.text('TOP 1'), findsOneWidget);
      expect(find.text('TOP 2'), findsOneWidget);
      expect(find.text('TOP 3'), findsOneWidget);
      expect(find.text('#4'), findsOneWidget);
    },
  );
}
