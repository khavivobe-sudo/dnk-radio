import 'dart:io';
import 'dart:ui' as ui;

import 'package:dnk_radio/core/models/models.dart';
import 'package:dnk_radio/core/theme/app_colors.dart';
import 'package:dnk_radio/core/theme/app_theme.dart';
import 'package:dnk_radio/features/profile/garden_scene.dart';
import 'package:dnk_radio/features/profile/profile_garden_header.dart';
import 'package:dnk_radio/features/social/stream_scene.dart' show StreamPalette;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> _capture(WidgetTester tester, GlobalKey key, String outPath) async {
  final boundary =
      key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final img = await boundary.toImage(pixelRatio: 2.0);
  final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
  img.dispose();
  await File(outPath).parent.create(recursive: true);
  await File(outPath).writeAsBytes(bytes!.buffer.asUint8List());
}

void main() {
  testWidgets(
    'GardenScene v8 renders calm scene, frolicking spirit rabbits & unified profile hero cleanly',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      // 1. Calm square hero (780x700 @ 2x) — rabbits tucked / serene moonlight
      final calmKey = GlobalKey();
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(),
          home: Scaffold(
            backgroundColor: StreamPalette.night0,
            body: Center(
              child: RepaintBoundary(
                key: calmKey,
                child: const SizedBox(
                  width: 390,
                  height: 350,
                  child: GardenScene(
                    followers: 24,
                    posts: 8,
                    diamonds: 450,
                    streak: 5,
                    height: 350,
                    fixedSeconds: 1.2,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.runAsync(
        () => _capture(tester, calmKey, r'C:\dnk\scratch\v8_garden_calm.png'),
      );
      expect(tester.takeException(), isNull);

      // 2. Peak spirit-rabbit frolicking square hero (780x700 @ 2x)
      final rabbitsKey = GlobalKey();
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(),
          home: Scaffold(
            backgroundColor: StreamPalette.night0,
            body: Center(
              child: RepaintBoundary(
                key: rabbitsKey,
                child: const SizedBox(
                  width: 390,
                  height: 350,
                  child: GardenScene(
                    followers: 24,
                    posts: 8,
                    diamonds: 450,
                    streak: 5,
                    height: 350,
                    fixedSeconds: 15.8,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.runAsync(
        () => _capture(
          tester,
          rabbitsKey,
          r'C:\dnk\scratch\v8_garden_rabbits.png',
        ),
      );
      expect(tester.takeException(), isNull);

      // 3. Unified seamless ProfileGardenHeader hero (780x740 @ 2x)
      final unifiedKey = GlobalKey();
      const sampleUser = User(
        id: 'u-demo',
        username: 'minh_nguyet',
        displayName: 'Minh Nguyệt',
        bio: 'Đêm trăng nghe nhạc & thả hoa đăng',
        level: 28,
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(),
          home: Scaffold(
            backgroundColor: StreamPalette.night0,
            body: Align(
              alignment: Alignment.topCenter,
              child: RepaintBoundary(
                key: unifiedKey,
                child: SizedBox(
                  width: 390,
                  height: 370,
                  child: ProfileGardenHeader(
                    user: sampleUser,
                    height: 370,
                    disableParallax: true,
                    debugSeconds: 15.8,
                    followers: 128,
                    posts: 18,
                    diamonds: 680,
                    unlimitedDiamonds: false,
                    streak: 7,
                    onCompose: () {},
                    onEdit: () {},
                    topBar: SizedBox(
                      height: 46,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        child: Row(
                          children: const [
                            Icon(Icons.menu_rounded, size: 22, color: StreamPalette.paper),
                            SizedBox(width: 10),
                            Flexible(
                              child: Text(
                                'Vườn của tôi',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: StreamPalette.paper,
                                  fontSize: 17,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            Spacer(),
                            Icon(Icons.chat_bubble_outline_rounded, size: 19, color: StreamPalette.paper),
                            SizedBox(width: 12),
                            Icon(Icons.manage_accounts_rounded, size: 20, color: DnkColors.goldBright),
                            SizedBox(width: 12),
                            Icon(Icons.ios_share_rounded, size: 19, color: StreamPalette.paper),
                            SizedBox(width: 12),
                            Icon(Icons.tune_rounded, size: 20, color: StreamPalette.paper),
                          ],
                        ),
                      ),
                    ),
                    editPill: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(999),
                        color: StreamPalette.night0.withValues(alpha: 0.48),
                        border: Border.all(
                          color: DnkColors.gold.withValues(alpha: 0.52),
                        ),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.edit_rounded, size: 11, color: DnkColors.goldBright),
                          SizedBox(width: 5),
                          Flexible(
                            child: Text(
                              'Sửa ảnh đại diện · ảnh bìa · tiểu sử',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: StreamPalette.paper,
                                fontSize: 10,
                                fontWeight: FontWeight.w600,
                              ),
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
        ),
      );
      await tester.pump();
      await tester.runAsync(
        () => _capture(
          tester,
          unifiedKey,
          r'C:\dnk\scratch\v8_profile_unified.png',
        ),
      );
      expect(tester.takeException(), isNull);
    },
  );
}
