import 'package:dnk_radio/core/api/api_client.dart';
import 'package:dnk_radio/core/api/socket_client.dart';
import 'package:dnk_radio/core/app_services.dart';
import 'package:dnk_radio/core/config/feature_flags.dart';
import 'package:dnk_radio/core/models/models.dart';
import 'package:dnk_radio/core/state/app_settings.dart';
import 'package:dnk_radio/core/state/auth_state.dart';
import 'package:dnk_radio/core/state/connectivity_state.dart';
import 'package:dnk_radio/core/state/mini_player.dart';
import 'package:dnk_radio/core/storage/local_store.dart';
import 'package:dnk_radio/core/theme/app_theme.dart';
import 'package:dnk_radio/features/auth/login_page.dart';
import 'package:dnk_radio/features/profile/profile_garden_header.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('LoginPage removes Google sign-in button and renders clean login/register toggle', (t) async {
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.reset);

    SharedPreferences.setMockInitialValues(<String, Object>{});
    final store = LocalStore(await SharedPreferences.getInstance());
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
    final auth = AuthState(
      api: api,
      socket: services.socket,
      store: store,
      settings: settings,
    );

    await t.pumpWidget(
      MultiProvider(
        providers: [
          Provider<AppServices>.value(value: services),
          ChangeNotifierProvider<AuthState>.value(value: auth),
          ChangeNotifierProvider<MiniPlayerState>.value(value: services.miniPlayer),
        ],
        child: MaterialApp(
          navigatorKey: AppNav.navigatorKey,
          theme: AppTheme.dark(),
          home: const LoginPage(),
        ),
      ),
    );
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 120));
    }
    expect(t.takeException(), isNull);
    expect(find.text('Tiếp tục với Google'), findsNothing);
    expect(find.text('hoặc'), findsNothing);
    expect(find.text('Đăng nhập'), findsWidgets);
    expect(find.text('Đăng ký'), findsOneWidget);

    await t.tap(find.text('Đăng ký'));
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(t.takeException(), isNull);
    expect(find.text('Tiếp tục với Google'), findsNothing);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('ProfileGardenHeader hides staff role badges in mobile UI', (t) async {
    t.view.physicalSize = const Size(412, 900);
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.reset);

    await t.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(),
        home: Scaffold(
          body: ProfileGardenHeader(
            user: const User(
              id: 'u1',
              username: 'demo',
              displayName: 'Demo Host',
              role: 'superadmin',
              level: 10,
            ),
            followers: 2,
            posts: 1,
            diamonds: 50,
            unlimitedDiamonds: false,
            streak: 1,
            onCompose: () {},
            onEdit: () {},
            debugSeconds: 1.0,
            editPill: const SizedBox.shrink(),
          ),
        ),
      ),
    );
    await t.pump(const Duration(milliseconds: 100));
    expect(t.takeException(), isNull);
    expect(find.text('SUPER ADMIN'), findsNothing);
    expect(find.text('ADMIN'), findsNothing);
    await t.pumpWidget(const SizedBox());
  });
}
