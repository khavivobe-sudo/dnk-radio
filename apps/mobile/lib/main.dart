import 'dart:async';
import 'dart:ui' show PlatformDispatcher;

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
import 'core/api/socket_client.dart';
import 'core/app_services.dart';
import 'core/state/app_settings.dart';
import 'core/state/auth_state.dart';
import 'core/state/live_presence_state.dart';
import 'core/state/mini_player.dart';
import 'core/storage/local_store.dart';
import 'core/theme/app_colors.dart';
import 'features/live/live_room_controller.dart';
import 'app.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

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
  await SystemChrome.setPreferredOrientations(const [
    DeviceOrientation.portraitUp,
    DeviceOrientation.portraitDown,
  ]);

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

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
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
    );
  }
}
