// CommunityTabPage — build + segment switching.
//
// ## Why this test exists
//
// The Community tab was rebuilt as an Instagram-style surface (story rail, three
// segments, staggered grid). In the browser it rendered its header and then left
// the content area blank, with only a minified
// `TypeError: type 'minified:tX' is not a subtype of type 'minified:aD'` in the
// console — the release web build strips type names, so the message is useless.
//
// A widget test runs the same tree against readable Dart and reports the real
// error with a stack trace, so it is the correct instrument here. It also pins
// the layout contract (one scrollable, no nested `CustomScrollView`) so the
// regression cannot come back silently.
import 'package:dnk_radio/core/api/api_client.dart';
import 'package:dnk_radio/core/api/socket_client.dart';
import 'package:dnk_radio/core/app_services.dart';
import 'package:dnk_radio/core/config/feature_flags.dart';
import 'package:dnk_radio/core/state/app_settings.dart';
import 'package:dnk_radio/core/state/auth_state.dart';
import 'package:dnk_radio/core/state/connectivity_state.dart';
import 'package:dnk_radio/core/state/live_presence_state.dart';
import 'package:dnk_radio/core/state/mini_player.dart';
import 'package:dnk_radio/core/storage/local_store.dart';
import 'package:dnk_radio/core/theme/app_theme.dart';
import 'package:dnk_radio/features/social/community_tab_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Hosts the page with every provider it and its children read.
///
/// `StoriesRail` reads `AuthState`, the grid reads `AppServices.api`, and the
/// shell-level widgets read `MiniPlayerState`. Missing any one of them throws a
/// `ProviderNotFoundException` that looks nothing like the real bug, so they are
/// all wired here once.
Widget host(AppServices services, AuthState auth) {
  return MaterialApp(
    theme: AppTheme.dark(),
    home: MultiProvider(
      providers: [
        Provider<AppServices>.value(value: services),
        ChangeNotifierProvider<AuthState>.value(value: auth),
        ChangeNotifierProvider<MiniPlayerState>.value(value: services.miniPlayer),
      ],
      child: const Scaffold(
        body: SizedBox(height: 900, child: CommunityTabPage()),
      ),
    ),
  );
}

AppServices? _services;
AuthState? _auth;

Future<void> _buildServices() async {
  SharedPreferences.setMockInitialValues(<String, Object>{});
  final store = LocalStore(await SharedPreferences.getInstance());
  // An unroutable base URL: these tests render only and must never hit network.
  final api = ApiClient(baseUrl: 'http://127.0.0.1:1', store: store);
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
  _services = services;
  _auth = AuthState(
    api: api,
    socket: services.socket,
    store: store,
    settings: settings,
  );
}

/// Pumps a few frames so post-frame callbacks (grid load, story rail load) run.
///
/// The network is unreachable, so those loads fail fast and the widgets settle
/// into their empty/error state — which is exactly what we want to assert on.
Future<void> settle(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 50));
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pump(const Duration(milliseconds: 400));
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    LivePresence.instance.reset();
    await _buildServices();
  });

  testWidgets('builds without throwing and shows the three segments',
      (tester) async {
    await tester.pumpWidget(host(_services!, _auth!));
    await settle(tester);

    expect(tester.takeException(), isNull,
        reason: 'the Community tab must build cleanly — this is the bug the '
            'browser could only report as minified:tX');

    expect(find.text('Cộng đồng'), findsOneWidget);
    expect(find.text('Khám phá'), findsOneWidget);
    expect(find.text('Đang theo dõi'), findsOneWidget);
    expect(find.text('Nhóm'), findsOneWidget);
  });

  testWidgets('the tree contains exactly one Scrollable (no nested scroll view)',
      (tester) async {
    await tester.pumpWidget(host(_services!, _auth!));
    await settle(tester);

    // The previous implementation nested IgPostGrid's own vertical
    // `CustomScrollView` inside another vertical one. That is both an
    // unbounded-height error and a scroll-controller conflict, and it left the
    // content area blank.
    //
    // What must be true is not "one Scrollable" — `StoriesRail` legitimately owns
    // a horizontal `ListView` for its story bubbles. The invariant is that there
    // is exactly ONE vertical scroll view, so nothing is nesting one inside
    // another on the same axis.
    final vertical = find
        .byType(Scrollable)
        .evaluate()
        .where((e) {
          final s = e.widget as Scrollable;
          return s.axisDirection == AxisDirection.down ||
              s.axisDirection == AxisDirection.up;
        })
        .toList();
    expect(
      vertical.length,
      1,
      reason: 'CommunityTabPage must own exactly one VERTICAL scrollable; found '
          '${vertical.length}. A second one means a scroll view is nested inside '
          'another, which leaves the grid blank.',
    );
  });

  testWidgets('switching to Nhóm renders the community directory',
      (tester) async {
    await tester.pumpWidget(host(_services!, _auth!));
    await settle(tester);

    await tester.tap(find.text('Nhóm'));
    await settle(tester);

    expect(tester.takeException(), isNull);
  });

  testWidgets('switching to Đang theo dõi renders', (tester) async {
    await tester.pumpWidget(host(_services!, _auth!));
    await settle(tester);

    await tester.tap(find.text('Đang theo dõi'));
    await settle(tester);

    expect(tester.takeException(), isNull);
  });

  testWidgets('re-tapping the active segment refreshes instead of throwing',
      (tester) async {
    await tester.pumpWidget(host(_services!, _auth!));
    await settle(tester);

    await tester.tap(find.text('Khám phá'));
    await settle(tester);

    expect(tester.takeException(), isNull);
  });
}