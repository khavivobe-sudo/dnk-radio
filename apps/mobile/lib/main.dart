import 'dart:async';
import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';

import 'core/api/api_client.dart';
import 'core/config/feature_flags.dart';
import 'core/diagnostics/error_reporter.dart';
import 'core/state/connectivity_state.dart';
import 'core/api/clock_sync.dart';
import 'core/config/app_config.dart';
import 'core/config/server_config.dart';
import 'core/platform/app_links.dart';
import 'core/platform/device_profile.dart';
import 'core/platform/web_platform_bridge.dart';
import 'core/router/routes.dart';
import 'core/security/app_integrity.dart';
import 'core/api/socket_client.dart';
import 'core/app_services.dart';
import 'core/state/app_settings.dart';
import 'core/state/auth_state.dart';
import 'core/state/live_presence_state.dart';
import 'core/state/mini_player.dart';
import 'core/storage/local_store.dart';
import 'core/theme/app_colors.dart';
import 'core/widgets/deferred_loader.dart';
import 'features/live/live_room_controller.dart';
import 'app.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Bootstrap watchdog.
  //
  // Every await in `main()` happens BEFORE `runApp`, so any one of them hanging
  // means no frame is ever scheduled: the splash spins, no exception is thrown, and
  // the server sees a healthy app that nobody can open. That is exactly what a
  // platform-channel call did on web (`setPreferredOrientations` never completes
  // there), and it cost an afternoon to find because nothing logged anything.
  //
  // This timer converts "hang forever" into "slow start": after 12 s the splash is
  // replaced by a readable failure screen instead of an endless spinner.
  bool bootstrapDone = false;
  Timer(const Duration(seconds: 12), () {
    if (bootstrapDone) return;
    debugPrint('DNK/BOOT-TIMEOUT bootstrap exceeded 12s without reaching runApp');
    runApp(const _BootstrapTimeoutPane());
  });

  // Error reporting is installed FIRST: a failure during bootstrap is exactly the
  // kind of bug that otherwise leaves no trace.
  //
  // The reporter keeps a bounded breadcrumb trail and groups repeats, so 500 copies
  // of one crash are one issue with a count. It never uploads by itself — `flush()`
  // is called by the app when connectivity allows.
  ErrorReporter.instance.install();

  // Never let an unhandled UI/async fault take the whole process down. On
  // Android a render or plugin exception used to surface as "app tự văng"; from
  // now on the frame that failed is replaced by a branded fallback and the rest
  // of the app (audio session included) keeps running.
  //
  // The reporter's own handlers run inside `install()` above; these stay because
  // they also drive the on-screen fallback and the QA console line.
  FlutterError.onError = (details) {
    FlutterError.presentError(details);
    debugPrint('DNK/SOFT-ERROR ${details.exceptionAsString()}');
    ErrorReporter.instance.record(
      details.exception,
      stack: details.stack?.toString(),
      context: <String, Object?>{'library': details.library},
    );
  };
  PlatformDispatcher.instance.onError = (error, stack) {
    debugPrint('DNK/UNCAUGHT $error');
    ErrorReporter.instance.record(error, stack: stack.toString(), fatal: true);
    return true;
  };
  ErrorWidget.builder = (details) => const _SafeErrorPane();

  // QA builds expose the semantics tree so an external driver can read labels
  // and tap real controls (adb/uiautomator, integration_test). Never in prod.
  if (AppConfig.qaSemantics) {
    SemanticsBinding.instance.ensureSemantics();
  }

  // Portrait-only: the live room and lobby are designed for a phone in hand.
  //
  // MUST NOT be awaited on web. `SystemChrome.setPreferredOrientations` is a
  // platform-channel call; on the web engine there is no orientation module and the
  // returned future never completes. Because every call here runs BEFORE `runApp`,
  // awaiting it left the app stuck on the splash screen forever — the Dart isolate
  // was alive (it had already fetched /api/v1/config) but `runApp` was never
  // reached, so no frame was ever scheduled and no exception was ever thrown.
  //
  // That is the worst possible failure shape: nothing in the console, nothing in
  // the server logs, just a spinner. Fire-and-forget on web, await on native.
  final orientation = SystemChrome.setPreferredOrientations(const [
    DeviceOrientation.portraitUp,
    DeviceOrientation.portraitDown,
  ]);
  if (!kIsWeb) {
    await orientation;
  }

  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.light,
      statusBarBrightness: Brightness.dark,
      systemNavigationBarColor: DnkColors.ink,
      systemNavigationBarIconBrightness: Brightness.light,
      systemNavigationBarDividerColor: Colors.transparent,
    ),
  );
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);

  // Fast local bootstrap (SharedPreferences only) — the network bootstrap is
  // driven by the splash screen so the first frame appears immediately.
  final store = await LocalStore.open();
  final settings = AppSettings(store);
  await settings.load();
  Haptics.bind(settings);

  // Persisted server endpoints (lets a shipped APK be pointed at any backend).
  await ServerConfig.load(store);

  // Non-blocking runtime integrity telemetry check (caches anti-tamper status
  // for sensitive financial flows; zero false positives on clean/web builds).
  unawaited(
    AppIntegrity.check().then((report) {
      if (report.compromised) {
        ErrorReporter.instance.breadcrumb(
          'integrity: tampered runtime detected',
          category: 'security',
          data: <String, Object?>{'reasons': report.reasons.join(',')},
        );
      }
    }),
  );

  // A link that launched the app is read once, here, and parked until the shell
  // is on screen — the splash animation would otherwise swallow it.
  unawaited(AppLinks.instance.start());

  // Feature flags: local overrides from disk now, remote values once /config lands.
  final flags = FeatureFlags(store: store);
  await flags.load();
  ErrorReporter.instance.breadcrumb(
    'boot: flags loaded',
    category: 'boot',
    data: <String, Object?>{'count': FeatureFlag.values.length},
  );

  final clock = ClockSync();
  final api = ApiClient(store: store, clock: clock);

  // Offline detection. The probe uses the real health endpoint, so "online" means
  // "the backend answered", not "the radio is on".
  final connectivity = ConnectivityState(
    probe: () async {
      try {
        await api.health();
        return true;
      } catch (_) {
        return false;
      }
    },
  );
  api.connectivity = connectivity;
  final socket = SocketClient(clock: clock);
  // Wire the live-room registry to the socket bus before anything can render a
  // room card. Every surface (lobby, follow rail, profile badge, Discover,
  // ranking, the mini-player) reads liveness from this one place, which is what
  // makes "the DJ ended the stream" clear the whole app at once instead of
  // leaving a ghost room on whichever screen did not happen to refetch.
  LivePresence.instance.attach(socket);
  // Let navigation validate a live room before pushing its route (see
  // AppNav.openLiveRoom): the check needs the API client and there is no
  // BuildContext at that layer.
  AppNav.bindApi(api);
  // Seed the gift-effect quality tier from the device's real capabilities: an
  // Android 6 phone with 1.5 GB RAM must not try to decode full-screen 1080p
  // gift video. A user who changes the setting overrides this.
  unawaited(DeviceProfile.load().then((_) => DeviceProfile.applyDefaultGiftQuality()));
  final auth = AuthState(api: api, socket: socket, store: store, settings: settings);
  final miniPlayer = MiniPlayerState();

  // Tear down any live audio session before the identity/socket goes away.
  auth.onBeforeLogout = () async => LiveRoomController.current?.disposeSession();

  final services = AppServices(
    api: api,
    socket: socket,
    store: store,
    settings: settings,
    miniPlayer: miniPlayer,
    flags: flags,
    connectivity: connectivity,
  );

  // Flush any crash reports left from a previous session, now that there is a
  // client to send them with. Failures are non-fatal and keep the reports.
  if (connectivity.isOnline.value) {
    unawaited(ErrorReporter.instance.flush());
  }

  bootstrapDone = true;
  runApp(
    DnkRadioApp(
      services: services,
      auth: auth,
      settings: settings,
      miniPlayer: miniPlayer,
    ),
  );
}

/// Replaces a subtree that threw during build/layout. Deliberately primitive:
/// no theme, media query or inherited state is touched, so it can render even
/// when the rest of the widget tree is broken.
class _SafeErrorPane extends StatelessWidget {
  const _SafeErrorPane();

  void _handleRecover() {
    if (kIsWeb) {
      WebPlatformBridge.reloadPage();
      return;
    }
    final nav = AppNav.navigatorKey.currentState;
    if (nav == null) return;
    if (nav.canPop()) {
      nav.pop();
      return;
    }
    DeferredModuleRegistry.invalidateAll();
    nav.pushNamedAndRemoveUntil(Routes.splash, (_) => false);
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Center(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _handleRecover,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: const BoxDecoration(
              color: Color(0xFF14101C),
              borderRadius: BorderRadius.all(Radius.circular(14)),
            ),
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.wifi_tethering_error_rounded,
                    size: 18, color: Color(0xFFE8C069)),
                SizedBox(width: 8),
                Flexible(
                  child: Text(
                    'Phần này chưa tải được — chạm để thử lại.',
                    style: TextStyle(
                      fontSize: 12,
                      height: 1.3,
                      color: Color(0xFFEFE7DA),
                      decoration: TextDecoration.none,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Shown when bootstrap exceeds its deadline.
///
/// Deliberately dependency-free: it must render even when the thing that hung was
/// the storage layer, the network stack or a platform channel.
class _BootstrapTimeoutPane extends StatelessWidget {
  const _BootstrapTimeoutPane();

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        backgroundColor: const Color(0xFF08060A),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: const [
                Text(
                  'Không khởi động được',
                  style: TextStyle(
                    color: Color(0xFFF0CE8E),
                    fontSize: 20,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                SizedBox(height: 12),
                Text(
                  'Ứng dụng mất quá lâu để khởi động. '
                  'Hãy kiểm tra kết nối mạng rồi tải lại trang.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Color(0xFF8B7E99), fontSize: 13, height: 1.5),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
