// Reproduce the Community tab crash as a widget test.
//
// The browser only ever reported `TypeError: type 'minified:tX' is not a subtype
// of type 'minified:aD'` because the web release build is minified. A widget test
// runs the same widget tree against readable Dart and reports the real type error
// with a stack trace, which is the only sane way to find what is actually wrong.
import 'package:dnk_radio/core/models/models.dart';
import 'package:dnk_radio/features/social/community_tab_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/test_harness.dart';

void main() {
  testWidgets('CommunityTabPage builds without throwing', (tester) async {
    final harness = await TestHarness.create();
    addTearDown(harness.dispose);

    await harness.pumpApp(
      tester,
      const Scaffold(body: CommunityTabPage()),
    );

    // Let the post-paint callbacks (grid load, story rail load) run.
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));

    expect(tester.takeException(), isNull, reason: 'the screen must build cleanly');
    expect(find.text('Cộng đồng'), findsOneWidget);
    expect(find.text('Khám phá'), findsOneWidget);
    expect(find.text('Đang theo dõi'), findsOneWidget);
    expect(find.text('Nhóm'), findsOneWidget);
  });

  testWidgets('switching to the Nhóm segment renders the community directory',
      (tester) async {
    final harness = await TestHarness.create();
    addTearDown(harness.dispose);

    await harness.pumpApp(tester, const Scaffold(body: CommunityTabPage()));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(seconds: 1));

    await tester.tap(find.text('Nhóm'));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(seconds: 1));

    expect(tester.takeException(), isNull);
  });

  testWidgets('switching to the Đang theo dõi segment renders', (tester) async {
    final harness = await TestHarness.create();
    addTearDown(harness.dispose);

    await harness.pumpApp(tester, const Scaffold(body: CommunityTabPage()));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(seconds: 1));

    await tester.tap(find.text('Đang theo dõi'));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(seconds: 1));

    expect(tester.takeException(), isNull);
  });
}

/// Kept so the file compiles even when the harness signature changes: the models
/// import is used by the harness's fake data builders.
// ignore: unused_element
Post _unused() => Post.fromJson(const <String, dynamic>{});
