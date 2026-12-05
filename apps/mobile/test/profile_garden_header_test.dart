import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:dnk_radio/core/models/models.dart';
import 'package:dnk_radio/features/profile/profile_garden_header.dart';

const _user = User(
  id: 'u1',
  username: 'demo_user',
  displayName: 'Linh Demo',
  bio: 'Quản trị viên DNK Radio',
  level: 99,
);

Widget _host({double? seconds, bool reduce = false, int posts = 3}) {
  return MaterialApp(
    home: MediaQuery(
      data: MediaQueryData(
        size: const Size(412, 900),
        disableAnimations: reduce,
      ),
      child: Scaffold(
        backgroundColor: const Color(0xFF070712),
        body: ListView(
          children: [
            RepaintBoundary(
              key: const Key('hdr'),
              child: ProfileGardenHeader(
                user: _user,
                followers: 4,
                posts: posts,
                diamonds: 20,
                unlimitedDiamonds: false,
                streak: 3,
                onCompose: () {},
                onEdit: () {},
                debugSeconds: seconds,
                editPill: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: const Color(0xFFD4AF37)),
                  ),
                  child: const Text(
                    'Sửa ảnh đại diện · ảnh bìa · tiểu sử',
                    style: TextStyle(color: Colors.white, fontSize: 12),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

void main() {
  testWidgets('garden header pumps frames at 412 width, no overflow', (t) async {
    t.view.physicalSize = const Size(412, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(_host());
    for (var i = 0; i < 20; i++) {
      await t.pump(const Duration(milliseconds: 250));
    }
    expect(t.takeException(), isNull);
    expect(find.text('Linh Demo'), findsOneWidget);
  });

  testWidgets('edit pill sits below the scene midpoint', (t) async {
    t.view.physicalSize = const Size(412, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(_host());
    await t.pump(const Duration(milliseconds: 100));
    final hdr = t.getRect(find.byKey(const Key('hdr')));
    final pill = t.getRect(find.byKey(const Key('profile_garden_edit_pill')));
    expect(hdr.height, kProfileGardenHeight);
    expect(pill.top, greaterThan(hdr.top + hdr.height / 2));
  });

  testWidgets('reduce-motion path renders statically', (t) async {
    t.view.physicalSize = const Size(412, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(_host(reduce: true));
    await t.pump(const Duration(seconds: 2));
    expect(t.takeException(), isNull);
  });

  testWidgets('render review PNGs', (t) async {
    t.view.physicalSize = const Size(824, 1800);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    final out = Directory(r'D:\dnk-review\profile');
    if (!out.existsSync()) return; // review-only artefact, skip on CI
    final shots = {'t0': 0.0, 't1_2': 1.2, 't2_4': 2.4, 'shoot': 1.75, 'shoot2': 6.3};
    for (final e in shots.entries) {
      await t.pumpWidget(_host(seconds: e.value));
      await t.pump(const Duration(milliseconds: 50));
      final ro = t.renderObject<RenderRepaintBoundary>(find.byKey(const Key('hdr')));
      await t.runAsync(() async {
        final img = await ro.toImage(pixelRatio: 2);
        final bd = await img.toByteData(format: ui.ImageByteFormat.png);
        File('${out.path}\\${e.key}.png').writeAsBytesSync(bd!.buffer.asUint8List());
      });
    }
  });
}


