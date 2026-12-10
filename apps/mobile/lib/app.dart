import 'dart:async' show DeferredLoadException, unawaited;
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:provider/provider.dart';

import 'core/api/api_client.dart';
import 'core/app_services.dart';
import 'core/audio/ambient_sound.dart';
import 'core/router/app_router.dart';
import 'core/router/deferred_pillars.dart';
import 'core/router/routes.dart';
import 'core/state/app_settings.dart';
import 'core/state/auth_state.dart';
import 'core/state/mini_player.dart';
import 'core/theme/accent_palette.dart';
import 'core/theme/app_theme.dart';
import 'core/theme/day_phase.dart';
import 'core/widgets/ambient_light.dart';
import 'core/widgets/app_feedback.dart';
import 'core/widgets/deferred_loader.dart';
import 'core/widgets/web_studio_shell.dart';

/// Root widget: owns the DI graph, the navigation shell and the ambient
/// sensory layer (time-of-day palette + looping space sound).
class DnkRadioApp extends StatefulWidget {
  const DnkRadioApp({
    super.key,
    required this.services,
    required this.auth,
    required this.settings,
    required this.miniPlayer,
  });

  final AppServices services;
  final AuthState auth;
  final AppSettings settings;
  final MiniPlayerState miniPlayer;

  @override
  State<DnkRadioApp> createState() => _DnkRadioAppState();
}

class _DnkRadioAppState extends State<DnkRadioApp> {
  @override
  void initState() {
    super.initState();
    // The house listens to the real clock and to the user's sound preference.
    DayPhaseState.instance.addListener(_onDayPhaseChanged);
    DayPhaseState.instance.start();
    AmbientSound.instance.attach(widget.settings);
    AmbientSound.instance.setDaylight(DayPhaseState.instance.phase.isDaylight);
  }

  @override
  void dispose() {
    DayPhaseState.instance.removeListener(_onDayPhaseChanged);
    DayPhaseState.instance.stop();
    super.dispose();
  }

  void _onDayPhaseChanged() {
    AmbientSound.instance.setDaylight(DayPhaseState.instance.phase.isDaylight);
  }

  @override
  Widget build(BuildContext context) {
    return DayPhaseScope(
      state: DayPhaseState.instance,
      child: MultiProvider(
        providers: [
          Provider<AppServices>.value(value: widget.services),
          Provider<ApiClient>.value(value: widget.services.api),
          ChangeNotifierProvider<AppSettings>.value(value: widget.settings),
          ChangeNotifierProvider<MiniPlayerState>.value(value: widget.miniPlayer),
          ChangeNotifierProvider<AuthState>.value(value: widget.auth),
        ],
        // The chosen accent from "Tuỳ biến giao diện" is layered on top of the
        // time-of-day palette, so the whole app (theme, gradients, buttons)
        // recolours live and animates via themeAnimationDuration below.
        child: AppearanceScope(
          controller: AppearanceController.instance,
          child: AnimatedBuilder(
          animation: Listenable.merge([
            DayPhaseState.instance,
            AppearanceController.instance,
          ]),
          builder: (context, _) {
            // "Vàng DNK" is the house colour: leave the time-of-day palette
            // untouched for it, and tint toward any other chosen accent.
            final chosen = AppearanceController.instance.accent;
            final palette = chosen.id == AccentPalettes.fallback.id
                ? DayPhaseState.instance.palette
                : DayPhaseState.instance.palette.blendAccent(chosen.accent, 0.55);
            return MaterialApp(
              title: 'DNK Radio',
              debugShowCheckedModeBanner: false,
              theme: AppTheme.dark(palette: palette),
              darkTheme: AppTheme.dark(palette: palette),
              themeMode: ThemeMode.dark,
              themeAnimationDuration: const Duration(milliseconds: 900),
              themeAnimationCurve: Curves.easeInOutSine,
              color: palette.ink,
              navigatorKey: AppNav.navigatorKey,
              scaffoldMessengerKey: AppNav.messengerKey,
              initialRoute: Routes.splash,
              onGenerateRoute: AppRouter.onGenerateRoute,
              locale: const Locale('vi', 'VN'),
              supportedLocales: const [Locale('vi', 'VN'), Locale('en', 'US')],
              localizationsDelegates: const [
                GlobalMaterialLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
              ],
              builder: (context, child) {
                // Clamp accessibility text scaling so the dense live-room UI never breaks.
                final mq = MediaQuery.of(context);
                final clamped = mq.textScaler.clamp(minScaleFactor: 0.9, maxScaleFactor: 1.25);
                // v3.6 UX: `AppFeedback` toasts draw from the root overlay, so a
                // message fired by a controller (not a widget) still appears.
                // The host renders nothing on its own — it only publishes the
                // queue sink — so wrapping here costs no layout.
                final body = _DeferredRealtimeBannerGate(
                  auth: widget.auth,
                  child: AppFeedbackHost(
                    child: _withSensoryLayer(
                      child: ScrollConfiguration(
                        behavior: const _NoGlowScrollBehavior(),
                        child: child ?? const SizedBox.shrink(),
                      ),
                      palette: palette,
                    ),
                  ),
                );

                // On web, wrap the app in our clean single-column web shell:
                //  - Desktop/tablet (>= 760 px): ONE widened, balanced centered
                //    main stage (up to 560 px wide) over a calm dark backdrop
                //    with MediaSession + tab title sync (zero sidebars/toolbars);
                //  - Mobile web (< 760 px): 100% full-bleed mobile viewport.
                if (kIsWeb) {
                  return DnkWebStudioShell(
                    palette: palette,
                    textScaler: clamped,
                    child: body,
                  );
                }

                return MediaQuery(data: mq.copyWith(textScaler: clamped), child: body);
              },
            );
          },
          ),
        ),
      ),
    );
  }

  /// Wraps the whole app in the ambient layer:
  ///  * a first-gesture listener that wakes the space sound (browsers require
  ///    a gesture before audio may start);
  ///  * the time-of-day light wash floating above every screen.
  Widget _withSensoryLayer({required Widget child, required DayPalette palette}) {
    return Listener(
      onPointerDown: (_) => AmbientSound.instance.wake(),
      child: Stack(
        fit: StackFit.expand,
        children: [
          child,
          const AmbientLight(),
        ],
      ),
    );
  }
}

class _NoGlowScrollBehavior extends MaterialScrollBehavior {
  const _NoGlowScrollBehavior();

  // Enable drag scrolling via mouse & trackpad on Flutter Web desktop so
  // horizontal rails (Stories, Moments 24h, Gifts, Stickers, Categories) feel effortless.
  @override
  Set<PointerDeviceKind> get dragDevices => const <PointerDeviceKind>{
        PointerDeviceKind.touch,
        PointerDeviceKind.mouse,
        PointerDeviceKind.trackpad,
        PointerDeviceKind.stylus,
        PointerDeviceKind.unknown,
      };

  @override
  Widget buildOverscrollIndicator(BuildContext context, Widget child, ScrollableDetails details) {
    return child;
  }

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) {
    return const BouncingScrollPhysics(
      decelerationRate: ScrollDecelerationRate.normal,
      parent: AlwaysScrollableScrollPhysics(),
    );
  }
}

/// Defers loading `realtime_notification_service` (and its DM/social graph)
/// until the user actually signs in, keeping the unauthenticated Splash/Login
/// initial Web bundle lean and free of post-login feature chunks.
class _DeferredRealtimeBannerGate extends StatefulWidget {
  const _DeferredRealtimeBannerGate({
    required this.auth,
    required this.child,
  });

  final AuthState auth;
  final Widget child;

  @override
  State<_DeferredRealtimeBannerGate> createState() =>
      _DeferredRealtimeBannerGateState();
}

class _DeferredRealtimeBannerGateState
    extends State<_DeferredRealtimeBannerGate> {
  bool _loaded =
      DeferredPillars.isEager ||
      DeferredModuleRegistry.isLoaded(DeferredPillars.shellId);
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    widget.auth.addListener(_onAuthChanged);
    _maybeLoad();
  }

  @override
  void didUpdateWidget(covariant _DeferredRealtimeBannerGate oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.auth != widget.auth) {
      oldWidget.auth.removeListener(_onAuthChanged);
      widget.auth.addListener(_onAuthChanged);
      _maybeLoad();
    }
  }

  @override
  void dispose() {
    widget.auth.removeListener(_onAuthChanged);
    super.dispose();
  }

  void _onAuthChanged() => _maybeLoad();

  void _maybeLoad() {
    if (_loaded || _loading || !widget.auth.isLoggedIn) return;
    _loading = true;
    unawaited(
      DeferredModuleRegistry.ensureLoaded(
        DeferredPillars.shellId,
        DeferredPillars.loadShell,
      ).then((_) {
        if (!mounted) return;
        setState(() {
          _loaded = true;
          _loading = false;
        });
      }).catchError((Object _) {
        _loading = false;
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.auth.isLoggedIn || !_loaded) return widget.child;
    try {
      return DeferredPillars.buildRealtimeNotificationBannerHost(
        child: widget.child,
      );
    } on DeferredLoadException {
      DeferredModuleRegistry.invalidate(DeferredPillars.shellId);
      if (!_loading) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            setState(() => _loaded = false);
            _maybeLoad();
          }
        });
      }
      return widget.child;
    }
  }
}
