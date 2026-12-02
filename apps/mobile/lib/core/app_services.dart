import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import 'api/api_client.dart';
import 'api/api_exception.dart';
import 'models/models.dart';
import 'api/socket_client.dart';
import 'audio/ambient_sound.dart';
import 'config/app_config.dart';
import 'state/live_presence_state.dart';
import 'config/feature_flags.dart';
import 'state/connectivity_state.dart';
import 'router/routes.dart';
import 'storage/local_store.dart';
import 'state/app_settings.dart';
import 'state/mini_player.dart';

/// Dependency container exposed to the whole widget tree.
class AppServices {
  AppServices({
    required this.api,
    required this.socket,
    required this.store,
    required this.settings,
    required this.miniPlayer,
    required this.flags,
    required this.connectivity,
  });

  final ApiClient api;
  final SocketClient socket;
  final LocalStore store;
  final AppSettings settings;
  final MiniPlayerState miniPlayer;

  /// Runtime feature flags (remote → local → compile-time default).
  final FeatureFlags flags;

  /// Whether the backend is reachable right now.
  final ConnectivityState connectivity;
}

/// `context.dnk` → quick access to services.
extension AppServicesX on BuildContext {
  AppServices get dnk => Provider.of<AppServices>(this, listen: false);
  ApiClient get api => dnk.api;
  SocketClient get sock => dnk.socket;
  LocalStore get store => dnk.store;
  AppSettings get settings => dnk.settings;
  MiniPlayerState get mini => dnk.miniPlayer;
  FeatureFlags get flags => dnk.flags;
  ConnectivityState get online => dnk.connectivity;

  /// True when [flag] is enabled. Shorthand for the common call site.
  bool flag(FeatureFlag f) => dnk.flags.isOn(f);
}

/// Global navigator/messenger handles so non-widget code (auth expiry, socket
/// events) can drive UI without a BuildContext.
class AppNav {
  static final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();
  static final GlobalKey<ScaffoldMessengerState> messengerKey = GlobalKey<ScaffoldMessengerState>();

  static NavigatorState? get nav => navigatorKey.currentState;
  static ScaffoldMessengerState? get messenger => messengerKey.currentState;

  static Future<T?>? push<T>(String route, {Object? args}) {
    // Walking through an arch into a live room: a paper / silk rustle.
    if (route == Routes.liveRoom) {
      AmbientSound.instance.wake();
      unawaited(AmbientSound.instance.playPaper());
    }
    return nav?.pushNamed<T>(route, arguments: args);
  }

  /// Opens a live room — but only if it still exists.
  ///
  /// ## Why this is a separate call instead of "just push the route"
  ///
  /// The room screen fetches the room *after* it is already on screen, which
  /// means a stale card (the DJ ended the stream a second ago, or the phone was
  /// backgrounded while the lobby sat there) used to take the user into a dead
  /// route and only then show "phòng đã kết thúc". The user reads that as the app
  /// being disconnected from itself: they tapped a door that was painted on.
  ///
  /// Two cheap checks run first, in order of cost:
  ///
  ///  1. the shared [LivePresence] registry — a purely local lookup that already
  ///     knows about every `live:state: false` the socket delivered;
  ///  2. only when the registry has no opinion, a single `GET /rooms/:id` to ask
  ///     the server, which also catches rooms the client never heard about.
  ///
  /// If either says the room is over, the user stays exactly where they are and
  /// gets a short explanation instead of a dead screen. A room that *is* live
  /// proceeds unchanged, so the happy path costs nothing but an in-memory check.
  static Future<void> openLiveRoom(String roomId, {bool isHost = false, Room? room}) async {
    if (roomId.isEmpty) {
      snack('Phòng Live không còn tồn tại.', isError: true);
      return;
    }
    final presence = LivePresence.instance;

    // 1. Local registry — catches every `live:state: false` the socket delivered,
    //    including for rooms the caller only has an id for (deep link, alert).
    if (presence.isRoomEnded(roomId)) {
      snack('Phòng Live này vừa kết thúc. Hãy chọn phòng khác nhé!', isError: true);
      return;
    }

    // 2. The DTO that came with the tap. When a caller already holds a `Room`, its
    //    `status`/`djOnline` are a server opinion — no request needed, so the
    //    common path (tapping a lobby card) costs zero network round-trips.
    if (room != null) {
      if (!presence.isRoomLive(room)) {
        snack('Phòng Live này vừa kết thúc. Hãy chọn phòng khác nhé!', isError: true);
        return;
      }
      push(Routes.liveRoom, args: LiveRoomArgs(roomId: roomId, isHost: isHost));
      return;
    }

    // 3. Id-only entry points (deep link, push alert, notification): ask the
    //    server before committing the navigation, because a dead route is exactly
    //    the "I tapped a door that was painted on" experience we are fixing.
    final api = _apiOrNull;
    if (api != null) {
      try {
        final fresh = await api.room(roomId);
        if (!fresh.isLive) {
          presence.markEnded(roomId);
          snack('Phòng Live này vừa kết thúc. Hãy chọn phòng khác nhé!', isError: true);
          return;
        }
      } on ApiException catch (e) {
        if (e.isRoomGone) {
          presence.markEnded(roomId);
          snack('Phòng Live này đã kết thúc.', isError: true);
          return;
        }
        // A network hiccup must NOT block entering a room that is probably live:
        // the room screen has its own retry path.
      } catch (_) {
        // Same reasoning as above.
      }
    }
    push(
      Routes.liveRoom,
      args: LiveRoomArgs(roomId: roomId, isHost: isHost),
    );
  }

  /// Set once by [main] so [openLiveRoom] can validate without a BuildContext.
  static ApiClient? _apiRef;
  static ApiClient? get _apiOrNull => _apiRef;
  static void bindApi(ApiClient api) => _apiRef = api;

  static void pop<T>([T? result]) => nav?.pop<T>(result);

  static void replace(String route, {Object? args}) =>
      nav?.pushReplacementNamed(route, arguments: args);

  static Future<T?>? root<T>(String route, {Object? args}) =>
      nav?.pushNamedAndRemoveUntil<T>(route, (_) => false, arguments: args);

  static void snack(String message, {bool isError = false, VoidCallback? onRetry}) {
    final messenger = messengerKey.currentState;
    if (messenger == null) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Row(
            children: [
              Icon(
                isError ? Icons.error_outline_rounded : Icons.check_circle_outline_rounded,
                color: isError ? DnkSnackColors.error : DnkSnackColors.ok,
                size: 20,
              ),
              const SizedBox(width: 10),
              Expanded(child: Text(message)),
            ],
          ),
          duration: Duration(seconds: isError ? 4 : 2),
          action: onRetry == null ? null : SnackBarAction(label: 'Thử lại', onPressed: onRetry),
        ),
      );
  }
}

/// Colours duplicated here to avoid a theme import cycle in snack rendering.
abstract final class DnkSnackColors {
  static const Color error = Color(0xFFFF5A5F);
  static const Color ok = Color(0xFF4ADE80);
}

/// Convenience for `debugPrint` gates.
const bool kAppDebug = !bool.fromEnvironment('dart.vm.product', defaultValue: false);

/// Haptics helper (respects the user setting; no-ops where unsupported).
class Haptics {
  static AppSettings? _settings;

  static void bind(AppSettings s) => _settings = s;

  static bool get _enabled => _settings?.hapticsEnabled ?? true;

  static void tap() {
    if (!_enabled) return;
    unawaited(HapticFeedback.selectionClick());
  }

  static void impact() {
    if (!_enabled) return;
    unawaited(HapticFeedback.lightImpact());
  }

  static void heavy() {
    if (!_enabled) return;
    unawaited(HapticFeedback.mediumImpact());
  }
}

/// Small shared helpers used across features.
extension WidgetX on Widget {
  Widget paddedAll(double v) => Padding(padding: EdgeInsets.all(v), child: this);
  Widget paddedSymmetric({double h = 0, double v = 0}) =>
      Padding(padding: EdgeInsets.symmetric(horizontal: h, vertical: v), child: this);
}

/// The app version string shown in settings/legal screens.
String get appVersionLabel => 'v${AppConfig.version} (${AppConfig.buildNumber})';
