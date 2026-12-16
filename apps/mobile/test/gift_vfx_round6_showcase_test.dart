import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:dnk_radio/core/models/models.dart';
import 'package:dnk_radio/features/gift/auto_alpha_icon.dart';
import 'package:dnk_radio/features/gift/gift_coordinator.dart';
import 'package:dnk_radio/features/gift/gift_effect_host.dart';
import 'package:dnk_radio/features/gift/gift_effect_queue.dart';
import 'package:dnk_radio/features/gift/gift_models.dart';
import 'package:dnk_radio/features/gift/luxury_gift_drawer.dart';
import 'package:dnk_radio/features/gift/vfx/gift_vfx.dart';
import 'package:dnk_radio/features/gift/vfx/scenes_forever_together.dart';
import 'package:dnk_radio/features/gift/vfx/vfx_common.dart';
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

/// Renders a 512x512 luxury jewel-style 3D-shaded icon for `gift_forever_together`
/// on pure `#000000` black so `AutoAlphaIcon` keys it seamlessly to match the
/// sibling icons (`gift_flower`, `gift_bicycle`, `gift_countryside_couple`, etc.).
Future<Uint8List> _renderForeverTogetherIconPng() async {
  const s = 512.0;
  final rec = ui.PictureRecorder();
  final c = Canvas(rec, const Rect.fromLTWH(0, 0, s, s));

  // Pure black background (transparent after AutoAlphaIcon keying)
  c.drawRect(const Rect.fromLTWH(0, 0, s, s), Paint()..color = const Color(0xFF000000));

  const cx = s * 0.5;
  const cy = s * 0.52;

  // 1. Warm twilight rose-gold celestial orb glow behind hilltop medallion
  c.drawCircle(
    const Offset(cx, cy - 10),
    196,
    Paint()
      ..shader = ui.Gradient.radial(
        const Offset(cx, cy - 18),
        196,
        const [
          Color(0xFFFFEAB6),
          Color(0xFFFFA8CC),
          Color(0xFF8872CE),
          Color(0x00000000),
        ],
        const [0.0, 0.44, 0.72, 1.0],
      ),
  );

  // 2. Crisp circular golden-sakura medallion frame enclosing sunset clouds & hilltop!
  const orbR = 148.0;
  final orbRect = Rect.fromCircle(center: const Offset(cx, cy - 8), radius: orbR);
  c.save();
  c.clipPath(Path()..addOval(orbRect));

  // Golden-hour sky inside medallion
  c.drawRect(
    orbRect,
    Paint()
      ..shader = ui.Gradient.linear(
        const Offset(cx, cy - orbR),
        const Offset(cx, cy + orbR),
        const [
          Color(0xFF3E6AC4),
          Color(0xFF9AB4EC),
          Color(0xFFF6B4CF),
          Color(0xFFFFDFB0),
          Color(0xFF4F8848),
        ],
        const [0.0, 0.30, 0.56, 0.72, 1.0],
      ),
  );
  // Luminous scalloped cumulus cloud range behind couple (zero circle artifacts!)
  final cloudPath = Path()
    ..moveTo(cx - orbR, cy + 56)
    ..lineTo(cx - orbR, cy + 6)
    ..quadraticBezierTo(cx - 102, cy - 36, cx - 54, cy + 4)
    ..quadraticBezierTo(cx - 12, cy - 20, cx + 32, cy + 6)
    ..quadraticBezierTo(cx + 84, cy - 42, cx + orbR, cy + 2)
    ..lineTo(cx + orbR, cy + 56)
    ..close();
  c.drawPath(
    cloudPath,
    Paint()
      ..shader = ui.Gradient.linear(
        const Offset(cx, cy - 38),
        const Offset(cx, cy + 52),
        const [Color(0xFFFFFCF6), Color(0xFFF6D6E6), Color(0xFFB4A8D6)],
        const [0.0, 0.52, 1.0],
      ),
  );
  // Sunlit emerald hilltop meadow arc
  final meadow = Path()
    ..moveTo(cx - orbR, cy + 52)
    ..quadraticBezierTo(cx, cy + 26, cx + orbR, cy + 56)
    ..lineTo(cx + orbR, cy + orbR)
    ..lineTo(cx - orbR, cy + orbR)
    ..close();
  c.drawPath(
    meadow,
    Paint()
      ..shader = ui.Gradient.linear(
        const Offset(cx, cy + 28),
        const Offset(cx, cy + orbR),
        const [Color(0xFF96CA66), Color(0xFF4A8442), Color(0xFF1F482A)],
        const [0.0, 0.55, 1.0],
      ),
  );
  // Scattered white daisies on hilltop
  for (var i = 0; i < 18; i++) {
    final dx = cx - 108 + (i * 13.0) + math.sin(i * 2.1) * 8;
    final dy = cy + 60 + (i % 4) * 14.0;
    c.drawCircle(Offset(dx, dy), 3.6, Paint()..color = const Color(0xFFFFFAF0));
    c.drawCircle(Offset(dx, dy), 1.4, Paint()..color = const Color(0xFFFFCA44));
  }

  // Warm golden heart aura directly behind the affectionate couple
  c.drawCircle(
    const Offset(cx, cy - 26),
    74,
    Paint()
      ..blendMode = BlendMode.plus
      ..shader = ui.Gradient.radial(
        const Offset(cx, cy - 26),
        74,
        const [Color(0x88FFE6A8), Color(0x38FFA4CC), Color(0x00FFA4CC)],
        const [0.0, 0.52, 1.0],
      ),
  );

  // Tender anime couple resting head-on-shoulder in center of medallion!
  const bX = cx + 18.0;
  const gX = cx - 18.0;
  const feetY = cy + 56.0;
  // Boy slender tapered silhouette (warm caramel jacket + espresso slacks + dark hair)
  c.drawRRect(
    RRect.fromRectAndRadius(const Rect.fromLTRB(bX - 13, feetY - 54, bX - 1, feetY + 8), const Radius.circular(6)),
    Paint()..color = const Color(0xFF483028),
  );
  c.drawRRect(
    RRect.fromRectAndRadius(const Rect.fromLTRB(bX + 1, feetY - 54, bX + 13, feetY + 8), const Radius.circular(6)),
    Paint()..color = const Color(0xFF3A2620),
  );
  final bJacket = Path()
    ..moveTo(bX - 19, feetY - 104)
    ..quadraticBezierTo(bX - 17, feetY - 72, bX - 14, feetY - 46)
    ..lineTo(bX + 14, feetY - 46)
    ..quadraticBezierTo(bX + 18, feetY - 72, bX + 19, feetY - 104)
    ..quadraticBezierTo(bX, feetY - 110, bX - 19, feetY - 104)
    ..close();
  c.drawPath(
    bJacket,
    Paint()
      ..shader = ui.Gradient.linear(
        const Offset(bX - 19, feetY - 106),
        const Offset(bX + 19, feetY - 46),
        const [Color(0xFFFFF4E2), Color(0xFFE0BD98), Color(0xFFBA9472)],
        const [0.0, 0.55, 1.0],
      ),
  );
  c.save();
  c.translate(bX - 3, feetY - 122);
  c.rotate(-0.14);
  c.drawOval(Rect.fromCenter(center: Offset.zero, width: 28, height: 32), Paint()..color = const Color(0xFFFFE2D4));
  final bHair = Path()
    ..moveTo(-15, 2)
    ..cubicTo(-18, -16, -2, -23, 12, -16)
    ..cubicTo(19, -10, 18, 8, 10, 14)
    ..quadraticBezierTo(0, 14, -4, 8)
    ..quadraticBezierTo(-8, 0, -15, 2)
    ..close();
  c.drawPath(bHair, Paint()..color = const Color(0xFF34201E));
  c.restore();

  // Girl slender silhouette (flowing pastel lavender-cream sundress + head resting ON his shoulder!)
  final dress = Path()
    ..moveTo(gX - 9, feetY - 58)
    ..cubicTo(gX - 34, feetY - 26, gX - 50, feetY - 2, gX - 42, feetY + 6)
    ..quadraticBezierTo(gX - 4, feetY + 14, gX + 16, feetY + 2)
    ..lineTo(gX + 11, feetY - 58)
    ..close();
  c.drawPath(
    dress,
    Paint()
      ..shader = ui.Gradient.linear(
        const Offset(gX - 44, feetY - 58),
        const Offset(gX + 16, feetY + 8),
        const [Color(0xFFFFFAFE), Color(0xFFEED4F8), Color(0xFFCBA6E2)],
        const [0.0, 0.55, 1.0],
      ),
  );
  final gBodice = Path()
    ..moveTo(gX - 8, feetY - 94)
    ..lineTo(gX - 9, feetY - 56)
    ..lineTo(gX + 11, feetY - 56)
    ..lineTo(gX + 14, feetY - 94)
    ..close();
  c.drawPath(gBodice, Paint()..color = const Color(0xFFF6E6FA));
  // Head physically resting snugly right on boy's left shoulder!
  c.save();
  c.translate(bX - 18, feetY - 108);
  c.rotate(0.32);
  c.drawOval(Rect.fromCenter(center: Offset.zero, width: 26, height: 29), Paint()..color = const Color(0xFFFFE5D8));
  final gHair = Path()
    ..moveTo(12, -4)
    ..cubicTo(8, -19, -13, -19, -17, -3)
    ..cubicTo(-21, 10, -24, 22, -28, 30)
    ..quadraticBezierTo(-10, 32, 6, 18)
    ..quadraticBezierTo(11, 8, 8, -2)
    ..close();
  c.drawPath(gHair, Paint()..color = const Color(0xFF3E2228));
  c.drawCircle(const Offset(-7, -5), 3.8, Paint()..color = const Color(0xFFFFD8EA));
  c.restore();

  // Overarching painterly multi-blossom sakura canopy at top of orb (zero big pink balls!)
  c.drawPath(
    Path()
      ..moveTo(cx + orbR, cy - 92)
      ..quadraticBezierTo(cx + 30, cy - 134, cx - orbR, cy - 104),
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 8.0
      ..color = const Color(0xFF56343E),
  );
  // Soft radial watercolor sakura canopy base + crisp 5-petal florets (zero dot artifacts!)
  for (var i = 0; i < 28; i++) {
    final u = hash(i * 19 + 7);
    final v = hash(i * 31 + 11);
    final bx = cx + (u - 0.5) * orbR * 2.05;
    final by = cy - orbR + v * 60.0 - math.sin(u * math.pi) * 14.0;
    final r = 20.0 + 18.0 * hash(i * 13 + 3);
    c.drawCircle(
      Offset(bx, by),
      r,
      Paint()
        ..shader = ui.Gradient.radial(
          Offset(bx - r * 0.15, by - r * 0.15),
          r,
          i.isEven
              ? const [Color(0xE8FFD6EA), Color(0x99F096C2), Color(0x00F096C2)]
              : const [Color(0xF0FFF4FA), Color(0x99FFB8DA), Color(0x00FFB8DA)],
          const [0.0, 0.60, 1.0],
        ),
    );
  }
  final miniBlossom = Path()
    ..moveTo(0, 0)
    ..cubicTo(0.54, -0.28, 0.50, -0.92, 0, -1.0)
    ..cubicTo(-0.50, -0.92, -0.54, -0.28, 0, 0)
    ..close();
  for (var i = 0; i < 36; i++) {
    final u = hash(i * 23 + 17);
    final v = hash(i * 37 + 19);
    final bx = cx + (u - 0.5) * orbR * 1.95;
    final by = cy - orbR + 6 + v * 58.0 - math.sin(u * math.pi) * 12.0;
    final r = 6.5 + 5.5 * hash(i * 11 + 5);
    c.save();
    c.translate(bx, by);
    c.rotate(hash(i * 7 + 1) * math.pi * 2);
    c.scale(r, r);
    final pf = Paint()
      ..color = i % 3 == 0
          ? const Color(0xF2FFF9FC)
          : (i.isEven ? const Color(0xE8FFD0E6) : const Color(0xDCFFA0CA));
    for (var k = 0; k < 5; k++) {
      c.rotate(math.pi * 2 / 5);
      c.drawPath(miniBlossom, pf);
    }
    c.drawCircle(Offset.zero, 0.24, Paint()..color = const Color(0xDDFFE082));
    c.restore();
  }
  c.restore();

  // 3. Sculpted 3D Brushed-Gold & Rose-Sakura Filigree Crescent Ring framing the orb!
  c.drawCircle(
    const Offset(cx, cy - 8),
    orbR + 4,
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 9.0
      ..shader = ui.Gradient.linear(
        const Offset(cx - orbR, cy - orbR),
        const Offset(cx + orbR, cy + orbR),
        const [
          Color(0xFFFFF6D0),
          Color(0xFFFFC862),
          Color(0xFFFF98C2),
          Color(0xFFFFE594),
        ],
        const [0.0, 0.35, 0.70, 1.0],
      ),
  );
  c.drawCircle(
    const Offset(cx, cy - 8),
    orbR + 12,
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2
      ..color = const Color(0xAAFFE8AA),
  );

  // 4. Sculpted 3D Sakura Blossoms & Emerald Leaves decorating bottom-left & top-right of frame!
  void draw3dBlossom(Offset pos, double r) {
    final p = Path()
      ..moveTo(0, 0)
      ..cubicTo(r * 0.52, -r * 0.30, r * 0.48, -r * 0.92, 0, -r)
      ..cubicTo(-r * 0.48, -r * 0.92, -r * 0.52, -r * 0.30, 0, 0)
      ..close();
    c.save();
    c.translate(pos.dx, pos.dy);
    for (var k = 0; k < 5; k++) {
      c.save();
      c.rotate(k * math.pi * 2 / 5);
      c.drawPath(
        p,
        Paint()
          ..shader = ui.Gradient.linear(
            Offset.zero,
            Offset(0, -r),
            const [Color(0xFFE85692), Color(0xFFFFB8D6), Color(0xFFFFF8FC)],
            const [0.0, 0.55, 1.0],
          ),
      );
      c.restore();
    }
    c.drawCircle(Offset.zero, r * 0.22, Paint()..color = const Color(0xFFFFDF72));
    c.restore();
  }

  draw3dBlossom(const Offset(cx - 116, cy + 92), 34);
  draw3dBlossom(const Offset(cx - 72, cy + 122), 24);
  draw3dBlossom(const Offset(cx + 114, cy - 102), 32);
  draw3dBlossom(const Offset(cx + 132, cy - 58), 22);

  // Floating luminous heart + golden 4-point diamond stars around the medallion
  for (final st in const [
    (cx - 158.0, cy - 84.0, 14.0),
    (cx + 162.0, cy + 72.0, 16.0),
    (cx - 144.0, cy + 28.0, 10.0),
    (cx + 148.0, cy - 146.0, 12.0),
    (cx, cy - 178.0, 15.0),
  ]) {
    star4(c, Offset(st.$1, st.$2), st.$3, const Color(0xFFFFE59A), 0.96);
  }

  final pic = rec.endRecording();
  final img = await pic.toImage(512, 512);
  pic.dispose();
  final bd = await img.toByteData(format: ui.ImageByteFormat.png);
  img.dispose();
  return bd!.buffer.asUint8List();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Round 6 Showcase: redesigned Anime Bicycle + Mãi Mãi Bên Nhau 3 Beats + Icon', (tester) async {
    tester.view.physicalSize = const Size(780, 1688);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.reset);

    await tester.runAsync(_loadFonts);

    final genIconOut = Platform.environment['DNK_GEN_FOREVER_ICON_PATH']?.trim();
    if (genIconOut != null && genIconOut.isNotEmpty) {
      await tester.runAsync(() async {
        final bytes = await _renderForeverTogetherIconPng();
        final outFile = File(genIconOut);
        outFile.parent.createSync(recursive: true);
        outFile.writeAsBytesSync(bytes);
      });
    }

    final exportDir = Platform.environment['DNK_EXPORT_SHOWCASE_DIR']?.trim();
    final key = GlobalKey();
    final prog = AnimationController(vsync: const TestVSync(), value: 0.5);
    addTearDown(prog.dispose);

    Future<void> capture(String giftId, int durationMs, double t, String fileName) async {
      prog.value = t;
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
                  colors: [Color(0xFF0E0B1F), Color(0xFF1A1230), Color(0xFF0A0716)],
                ),
              ),
              child: buildGiftVfx(
                giftId: giftId,
                progress: prog,
                durationMs: durationMs,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull, reason: 'exception on $giftId at t=$t');

      if (exportDir != null && exportDir.isNotEmpty) {
        await tester.runAsync(() async {
          final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
          final img = await boundary.toImage(pixelRatio: 2.0);
          final bd = await img.toByteData(format: ui.ImageByteFormat.png);
          img.dispose();
          final out = File('$exportDir${Platform.pathSeparator}$fileName');
          out.parent.createSync(recursive: true);
          out.writeAsBytesSync(bd!.buffer.asUint8List());
        });
      }
    }

    // 1. Redesigned 100% original Anime Couple Bicycle (mid-ride)
    await capture('gift_bicycle', 5000, 0.48, 'r6_bicycle_anime_couple.png');

    // 2. Brand-new "Mãi Mãi Bên Nhau" — Beat 1 (talking in breeze), Beat 2 (head on shoulder), Beat 3 (wind petals & leaves)
    await capture('gift_forever_together', 7800, 1.4 / kForeverSeconds, 'r6_forever_beat1_talking.png');
    await capture('gift_forever_together', 7800, 4.4 / kForeverSeconds, 'r6_forever_beat2_shoulder.png');
    await capture('gift_forever_together', 7800, 6.4 / kForeverSeconds, 'r6_forever_beat3_wind_petals.png');

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets('GiftEffectHost plays 4 consecutive queued gifts (including identical gift back-to-back) with zero stall', (tester) async {
    final coord = GiftCoordinator();
    addTearDown(coord.dispose);

    final started = <String>[];
    var endedCount = 0;

    await tester.pumpWidget(
      MaterialApp(
        home: GiftEffectHost(
          coordinator: coord,
          onEffectStart: (item) => started.add('${item.eventId}:${item.giftId}'),
          onEffectEnd: (_) => endedCount++,
          child: const SizedBox.expand(),
        ),
      ),
    );
    await tester.pump();

    const sender = User(id: 'u1', username: 'fan', displayName: 'Fan');
    const receiver = User(id: 'dj1', username: 'dj', displayName: 'DJ');
    GiftVfxItem mk(String id, String giftId, int ms) => GiftVfxItem(
          eventId: id,
          giftId: giftId,
          priority: 3,
          durationMs: ms,
          renderType: 'FULLSCREEN_ALPHA_VFX',
          event: GiftEvent(
            eventId: id,
            roomId: 'r1',
            gift: GiftDef(code: giftId, name: giftId, diamonds: 10, durationMs: ms),
            sender: sender,
            receiver: receiver,
            startsAtMs: 0,
            count: 1,
            durationMs: ms,
          ),
        );

    coord.queue.enqueue(mk('evt-1', 'gift_bicycle', 450));
    coord.queue.enqueue(mk('evt-2', 'gift_forever_together', 450));
    coord.queue.enqueue(mk('evt-3', 'gift_forever_together', 450));
    coord.queue.enqueue(mk('evt-4', 'gift_fireworks', 450));

    // Pump sequentially across all 4 effects
    for (var step = 0; step < 30; step++) {
      await tester.pump(const Duration(milliseconds: 120));
    }

    expect(started, equals(const [
      'evt-1:gift_bicycle',
      'evt-2:gift_forever_together',
      'evt-3:gift_forever_together',
      'evt-4:gift_fireworks',
    ]));
    // onEffectEnd fires cleanly ONCE when the entire consecutive queue drains
    expect(endedCount, 1);
    expect(coord.queue.current.value, isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Round 6 Showcase: 6-Gift Symmetric 3x2 Luxury Drawer with Mãi Mãi Bên Nhau', (tester) async {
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
      GiftTarget(id: 'g-2', name: 'Quốc Bảo', initials: 'QB'),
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
                    onSend: (_, _) async => const GiftSendOutcome(GiftSendStatus.ok),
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

    expect(find.byType(GiftTile), findsWidgets);
    expect(find.text('Bông Hoa'), findsOneWidget);
    expect(find.text('Xe Đạp'), findsOneWidget);
    expect(find.text('Mãi Mãi Bên Nhau'), findsOneWidget);
    expect(find.text('Pháo Bông'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('gift-tier-tab-4')));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Vũ Điệu Sao Băng (VIP)'), findsOneWidget);
    expect(tester.takeException(), isNull);

    final exportDir = Platform.environment['DNK_EXPORT_SHOWCASE_DIR']?.trim();
    if (exportDir != null && exportDir.isNotEmpty) {
      await tester.runAsync(() async {
        final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final img = await boundary.toImage(pixelRatio: 2.0);
        final bd = await img.toByteData(format: ui.ImageByteFormat.png);
        img.dispose();
        final out = File('$exportDir${Platform.pathSeparator}r6_gift_drawer_3x2.png');
        out.parent.createSync(recursive: true);
        out.writeAsBytesSync(bd!.buffer.asUint8List());
      });
    }

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });
}
