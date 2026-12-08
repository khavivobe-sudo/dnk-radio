import 'dart:io';
import 'dart:ui' as ui;

import 'package:dnk_radio/features/gift/auto_alpha_icon.dart';
import 'package:dnk_radio/features/gift/gift_models.dart';
import 'package:dnk_radio/features/gift/luxury_gift_drawer.dart';
import 'package:dnk_radio/features/gift/vfx/gift_vfx.dart';
import 'package:dnk_radio/features/gift/vfx/scenes_saigon_fireworks.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> _loadFonts() async {
  final beVietnam = FontLoader('BeVietnamPro');
  for (final p in const [
    'assets/fonts/BeVietnamPro-Regular.ttf',
    'assets/fonts/BeVietnamPro-SemiBold.ttf',
    'assets/fonts/BeVietnamPro-Bold.ttf',
    'assets/fonts/BeVietnamPro-ExtraBold.ttf',
  ]) {
    final f = File(p);
    if (f.existsSync()) {
      final bytes = f.readAsBytesSync();
      beVietnam.addFont(Future<ByteData>.value(ByteData.sublistView(bytes)));
    }
  }
  await beVietnam.load();

  final playfair = File('assets/fonts/PlayfairDisplay-Variable.ttf');
  if (playfair.existsSync()) {
    final pf = FontLoader('Playfair');
    final bytes = playfair.readAsBytesSync();
    pf.addFont(Future<ByteData>.value(ByteData.sublistView(bytes)));
    await pf.load();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
      'Round 7 Showcase: Saigon Countdown 3 -> 1 Launch -> Peak Fireworks -> Finale Barrage',
      (tester) async {
    tester.view.physicalSize = const Size(780, 1688);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.reset);

    await tester.runAsync(_loadFonts);

    final exportDir = Platform.environment['DNK_EXPORT_SHOWCASE_DIR']?.trim();
    final key = GlobalKey();
    final prog = AnimationController(vsync: const TestVSync(), value: 0.5);
    addTearDown(prog.dispose);

    Future<void> capture(double sec, String fileName) async {
      prog.value = (sec / kSaigonFireworksSeconds).clamp(0.0, 1.0);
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
                  colors: [
                    Color(0xFF0B122C),
                    Color(0xFF141B3A),
                    Color(0xFF090C1C),
                  ],
                ),
              ),
              child: buildGiftVfx(
                giftId: 'gift_fireworks',
                progress: prog,
                durationMs: 8500,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull, reason: 'exception at sec=$sec');

      if (exportDir != null && exportDir.isNotEmpty) {
        await tester.runAsync(() async {
          final boundary =
              key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
          final img = await boundary.toImage(pixelRatio: 2.0);
          final bd = await img.toByteData(format: ui.ImageByteFormat.png);
          img.dispose();
          final out = File('$exportDir${Platform.pathSeparator}$fileName');
          out.parent.createSync(recursive: true);
          out.writeAsBytesSync(bd!.buffer.asUint8List());
        });
      }
    }

    // 1. Countdown "3" over bright twilight Saigon skyline
    await capture(0.45, 'r7_saigon_countdown_3.png');
    // 2. Countdown "1" + 3 blazing barge rocket launches ascending simultaneously into sky
    await capture(2.52, 'r7_saigon_countdown_1_launch.png');
    // 3. Peak Grand Fireworks: Weeping Willow over Landmark 81 + Celebration Heart + Peony + River reflections
    await capture(4.78, 'r7_saigon_peak_fireworks.png');
    // 4. Grand Finale Multi-Wave Panorama + Rising Sky Lanterns + Golden Saigon Caption
    await capture(6.95, 'r7_saigon_finale_barrage.png');

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets('SaigonFireworksScene survives degenerate sizes, NaN, and 60-frame budget',
      (tester) async {
    final scene = vfxSceneFor('gift_fireworks');
    expect(scene, isA<SaigonFireworksScene>());

    final sw = Stopwatch()..start();
    for (var i = 0; i <= 60; i++) {
      final rec = ui.PictureRecorder();
      scene!.paint(Canvas(rec), const Size(390, 844), i / 60.0);
      rec.endRecording().dispose();
    }
    sw.stop();
    expect(sw.elapsedMilliseconds, lessThan(3500));

    for (final sz in const [
      Size.zero,
      Size(0, 800),
      Size(560, 0),
      Size.infinite,
      Size(double.nan, 400),
    ]) {
      for (final t in const [0.0, 0.5, 1.0, double.nan, double.infinity]) {
        final rec = ui.PictureRecorder();
        scene!.paint(Canvas(rec), sz, t);
        rec.endRecording().dispose();
      }
    }
  });

  testWidgets('Round 7 Showcase: 6-Gift Drawer renders Pháo Bông cleanly',
      (tester) async {
    tester.view.physicalSize = const Size(780, 1688);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.reset);

    await tester.runAsync(_loadFonts);
    await tester.runAsync(() async {
      for (final id in const [
        'gift_flower',
        'gift_bicycle',
        'gift_forever_together',
        'gift_fireworks',
        'gift_countryside_couple',
        'gift_campfire_meteor_vip',
      ]) {
        await GiftIconCache.load(id);
      }
    });

    final balance = ValueNotifier<int>(2880);
    addTearDown(balance.dispose);
    final key = GlobalKey();
    const targets = [
      GiftTarget(id: 'dj-1', name: 'DJ Thiên Kim', isHost: true, initials: 'TK'),
      GiftTarget(id: 'g-1', name: 'Minh Anh', initials: 'MA'),
    ];

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(useMaterial3: true).copyWith(
          textTheme: ThemeData.dark(useMaterial3: true).textTheme.apply(
                fontFamily: 'BeVietnamPro',
              ),
        ),
        home: Scaffold(
          backgroundColor: const Color(0xFF0A0714),
          body: RepaintBoundary(
            key: key,
            child: Stack(
              fit: StackFit.expand,
              children: [
                const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Color(0xFF140D28), Color(0xFF0A0714)],
                    ),
                  ),
                ),
                Align(
                  alignment: Alignment.bottomCenter,
                  child: LuxuryGiftDrawer(
                    gifts: const [],
                    targets: targets,
                    balance: balance,
                    onSend: (_, _) async =>
                        const GiftSendOutcome(GiftSendStatus.ok),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 180));
    await tester.pump(const Duration(milliseconds: 120));

    expect(find.byType(GiftTile), findsNWidgets(6));
    expect(find.text('Pháo Bông'), findsOneWidget);
    // Xe Đạp (10), Mãi Mãi Bên Nhau (10), and Pháo Bông (10 — lowered from 100!)
    expect(find.text('10'), findsNWidgets(3));
    expect(find.text('100'), findsNothing);
    expect(tester.takeException(), isNull);

    final exportDir = Platform.environment['DNK_EXPORT_SHOWCASE_DIR']?.trim();
    if (exportDir != null && exportDir.isNotEmpty) {
      await tester.runAsync(() async {
        final boundary =
            key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final img = await boundary.toImage(pixelRatio: 2.0);
        final bd = await img.toByteData(format: ui.ImageByteFormat.png);
        img.dispose();
        final out = File(
            '$exportDir${Platform.pathSeparator}r7_gift_drawer_fireworks_10xu.png');
        out.parent.createSync(recursive: true);
        out.writeAsBytesSync(bd!.buffer.asUint8List());
      });
    }

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });
}
