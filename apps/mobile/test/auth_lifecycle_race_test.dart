import 'dart:async';
import 'dart:convert';

import 'package:dnk_radio/core/api/api_client.dart';
import 'package:dnk_radio/core/api/api_exception.dart';
import 'package:dnk_radio/core/api/socket_client.dart';
import 'package:dnk_radio/core/app_services.dart';
import 'package:dnk_radio/core/config/feature_flags.dart';
import 'package:dnk_radio/core/router/routes.dart';
import 'package:dnk_radio/core/state/app_settings.dart';
import 'package:dnk_radio/core/state/auth_state.dart';
import 'package:dnk_radio/core/state/connectivity_state.dart';
import 'package:dnk_radio/core/state/mini_player.dart';
import 'package:dnk_radio/core/state/notifications_state.dart';
import 'package:dnk_radio/core/storage/local_store.dart';
import 'package:dnk_radio/core/theme/app_theme.dart';
import 'package:dnk_radio/features/auth/login_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

Map<String, dynamic> _authPayload(String id, String username, String email) =>
    <String, dynamic>{
      'accessToken': 'acc-$id',
      'refreshToken': 'ref-$id',
      'expiresIn': 900,
      'user': <String, dynamic>{
        'id': id,
        'username': username,
        'email': email,
        'displayName': 'Test $username',
        'role': 'user',
        'provider': 'email',
      },
    };

void main() {
  testWidgets(
    'Logout tears down NotificationsState so AppLifecycleState.resumed (Turnstile close) never fires 401 or blocks login navigation',
    (tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      SharedPreferences.setMockInitialValues(<String, Object>{});
      final store = LocalStore(await SharedPreferences.getInstance());
      var notificationsCallsAfterLogout = 0;
      var loggedOut = false;
      final loginGate = Completer<void>();

      final mockHttp = MockClient((req) async {
        final path = req.url.path;
        if (path == '/api/v1/auth/security-config') {
          return http.Response(
            jsonEncode({'turnstileEnabled': false, 'turnstileSiteKey': ''}),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        if (path == '/api/v1/auth/logout') {
          return http.Response(
            jsonEncode({'ok': true}),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        if (path == '/api/v1/notifications') {
          if (loggedOut) {
            notificationsCallsAfterLogout++;
            return http.Response(
              jsonEncode({
                'error': {'code': 'UNAUTHORIZED', 'message': 'Unauthorized'},
              }),
              401,
              headers: {'content-type': 'application/json'},
            );
          }
          return http.Response(
            jsonEncode({'items': const [], 'hasMore': false}),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        if (path == '/api/v1/auth/login') {
          // Simulate scrypt + Turnstile verify delay while app resumes.
          await loginGate.future;
          return http.Response(
            jsonEncode(_authPayload('u-new', 'newbie', 'newbie@dnkradio.app')),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        if (path == '/api/v1/time') {
          return http.Response(
            jsonEncode({'serverTimeMs': DateTime.now().millisecondsSinceEpoch}),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response(
          jsonEncode({'ok': true}),
          200,
          headers: {'content-type': 'application/json'},
        );
      });

      final api = ApiClient(
        baseUrl: 'https://app.dunukha.store',
        store: store,
        httpClient: mockHttp,
      )..applySession(accessToken: 'old-acc', refreshToken: 'old-ref');
      final settings = AppSettings(store);
      await settings.load();
      final socket = SocketClient(clock: api.clock);
      final services = AppServices(
        api: api,
        socket: socket,
        store: store,
        settings: settings,
        miniPlayer: MiniPlayerState(),
        flags: FeatureFlags(),
        connectivity: ConnectivityState(),
      );
      final auth = AuthState(
        api: api,
        socket: socket,
        store: store,
        settings: settings,
      );

      // 1. User was previously logged in with an active NotificationsState observer.
      final notifs = NotificationsState.ensure(api: api, socket: socket);
      expect(NotificationsState.instance, same(notifs));
      await tester.pump(const Duration(milliseconds: 50));

      // 2. User logs out. NotificationsState MUST be reset & unbound immediately.
      loggedOut = true;
      await auth.logout();
      expect(NotificationsState.instance, isNull);
      expect(api.hasSession, isFalse);

      // 3. Mount LoginPage and start submitting credentials.
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            Provider<AppServices>.value(value: services),
            ChangeNotifierProvider<AuthState>.value(value: auth),
            ChangeNotifierProvider<MiniPlayerState>.value(
              value: services.miniPlayer,
            ),
          ],
          child: MaterialApp(
            navigatorKey: AppNav.navigatorKey,
            theme: AppTheme.dark(),
            initialRoute: Routes.login,
            routes: <String, WidgetBuilder>{
              Routes.login: (_) => const LoginPage(),
              Routes.shell: (_) =>
                  const Scaffold(body: Text('MAIN_SHELL_REACHED')),
            },
          ),
        ),
      );
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 80));
      }

      // Fill credentials and tap Đăng nhập.
      final fields = find.byType(TextField);
      await tester.enterText(fields.at(0), 'newbie@dnkradio.app');
      await tester.enterText(fields.at(1), 'Secret1234');
      await tester.tap(find.text('Đăng nhập').last);
      await tester.pump(const Duration(milliseconds: 20));

      // 4. Simulate Android native Turnstile dialog closing -> AppLifecycleState.resumed
      //    firing mid-login! Previously this fired GET /notifications -> 401 -> AppNav.root('/login')
      //    destroying LoginPage so navigation to Routes.shell never happened.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump(const Duration(milliseconds: 50));

      expect(
        notificationsCallsAfterLogout,
        0,
        reason: 'Logged-out NotificationsState must NEVER call /notifications on resume',
      );

      // 5. Complete login HTTP response -> must navigate directly into MainShell.
      loginGate.complete();
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      expect(auth.isLoggedIn, isTrue);
      expect(find.text('MAIN_SHELL_REACHED'), findsOneWidget);

      // Drain SuccessBurst overlay timer cleanly before teardown.
      await tester.pump(const Duration(milliseconds: 1300));
      await tester.pumpWidget(const SizedBox());
      socket.dispose();
    },
  );

  testWidgets(
    'Register flow navigates directly into MainShell even when app resumes mid-request',
    (tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      SharedPreferences.setMockInitialValues(<String, Object>{});
      final store = LocalStore(await SharedPreferences.getInstance());
      final regGate = Completer<void>();

      final mockHttp = MockClient((req) async {
        final path = req.url.path;
        if (path == '/api/v1/auth/security-config') {
          return http.Response(
            jsonEncode({'turnstileEnabled': false, 'turnstileSiteKey': ''}),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        if (path == '/api/v1/auth/register') {
          await regGate.future;
          return http.Response(
            jsonEncode(_authPayload('u-reg', 'freshuser', 'fresh@dnkradio.app')),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        if (path == '/api/v1/time') {
          return http.Response(
            jsonEncode({'serverTimeMs': DateTime.now().millisecondsSinceEpoch}),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response(
          jsonEncode({'ok': true}),
          200,
          headers: {'content-type': 'application/json'},
        );
      });

      final api = ApiClient(
        baseUrl: 'https://app.dunukha.store',
        store: store,
        httpClient: mockHttp,
      );
      final settings = AppSettings(store);
      await settings.load();
      final socket = SocketClient(clock: api.clock);
      final services = AppServices(
        api: api,
        socket: socket,
        store: store,
        settings: settings,
        miniPlayer: MiniPlayerState(),
        flags: FeatureFlags(),
        connectivity: ConnectivityState(),
      );
      final auth = AuthState(
        api: api,
        socket: socket,
        store: store,
        settings: settings,
      );

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            Provider<AppServices>.value(value: services),
            ChangeNotifierProvider<AuthState>.value(value: auth),
            ChangeNotifierProvider<MiniPlayerState>.value(
              value: services.miniPlayer,
            ),
          ],
          child: MaterialApp(
            navigatorKey: AppNav.navigatorKey,
            theme: AppTheme.dark(),
            initialRoute: Routes.login,
            routes: <String, WidgetBuilder>{
              Routes.login: (_) => const LoginPage(),
              Routes.shell: (_) =>
                  const Scaffold(body: Text('MAIN_SHELL_REACHED')),
            },
          ),
        ),
      );
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 80));
      }

      // Switch to Đăng ký mode cleanly (verifies distinct FocusNodes during AnimatedSwitcher).
      await tester.tap(find.text('Đăng ký'));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 80));
      }

      final fields = find.byType(TextField);
      await tester.enterText(fields.at(0), 'Người Mới');
      await tester.enterText(fields.at(1), 'fresh@dnkradio.app');
      await tester.enterText(fields.at(2), 'Secret1234');
      await tester.enterText(fields.at(3), 'Secret1234');
      await tester.tap(find.text('Tạo tài khoản'));
      await tester.pump(const Duration(milliseconds: 20));

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump(const Duration(milliseconds: 40));

      regGate.complete();
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      expect(auth.isLoggedIn, isTrue);
      expect(find.text('MAIN_SHELL_REACHED'), findsOneWidget);

      await tester.pump(const Duration(milliseconds: 1300));
      await tester.pumpWidget(const SizedBox());
      socket.dispose();
    },
  );

  test(
    'ApiClient 401 on an unauthenticated request never triggers onAuthLost',
    () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final store = LocalStore(await SharedPreferences.getInstance());
      final mockHttp = MockClient((req) async {
        return http.Response(
          jsonEncode({
            'error': {'code': 'UNAUTHORIZED', 'message': 'Unauthorized'},
          }),
          401,
          headers: {'content-type': 'application/json'},
        );
      });

      var authLostCalls = 0;
      final api = ApiClient(
        baseUrl: 'https://app.dunukha.store',
        store: store,
        httpClient: mockHttp,
      )..onAuthLost = () => authLostCalls++;

      expect(api.hasSession, isFalse);
      await expectLater(api.notifications(limit: 10), throwsA(isA<ApiException>()));
      expect(authLostCalls, 0);
    },
  );

  test('ApiException RATE_LIMITED preserves specific backend Vietnamese message', () {
    final err = ApiException(
      code: 'RATE_LIMITED',
      statusCode: 429,
      message: 'Thiết bị này đã đăng ký quá nhiều tài khoản trong 24 giờ',
    );
    expect(err.friendly, 'Thiết bị này đã đăng ký quá nhiều tài khoản trong 24 giờ');
  });
}
