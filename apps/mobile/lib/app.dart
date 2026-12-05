import 'dart:math' as math;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:provider/provider.dart';

import 'core/api/api_client.dart';
import 'core/app_services.dart';
import 'core/audio/ambient_sound.dart';
import 'core/router/app_router.dart';
import 'core/router/routes.dart';
import 'core/services/realtime_notification_service.dart';
import 'core/state/app_settings.dart';
import 'core/state/auth_state.dart';
import 'core/state/mini_player.dart';
import 'core/theme/accent_palette.dart';
import 'core/theme/app_theme.dart';
import 'core/theme/day_phase.dart';
import 'core/widgets/ambient_light.dart';
import 'core/widgets/app_feedback.dart';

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
                final body = RealtimeNotificationBannerHost(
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

                // On a desktop browser a mobile-first app stretched to 1700 px looks
                // broken. Present it inside a gilded "device stage" instead, and give
                // the app a phone-sized viewport so every layout keeps its proportions.
                if (kIsWeb && mq.size.width >= 700) {
                  final w = math.min(468.0, mq.size.width * 0.34);
                  final h = math.min(mq.size.height - 48, w * 2.02);
                  final inner = mq.copyWith(
                    size: Size(w, h),
                    padding: EdgeInsets.zero,
                    viewPadding: EdgeInsets.zero,
                    viewInsets: EdgeInsets.zero,
                    devicePixelRatio: mq.devicePixelRatio,
                    textScaler: clamped,
                  );
                  return ColoredBox(
                    color: palette.ink,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        // ambient glow behind the "device"
                        DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: RadialGradient(
                              radius: 0.85,
                              colors: [
                                palette.haze.withValues(alpha: 0.14),
                                palette.haze.withValues(alpha: 0.04),
                                const Color(0x00000000),
                              ],
                              stops: const [0.0, 0.45, 1.0],
                            ),
                          ),
                        ),
                        Center(
                          child: Container(
                            width: w,
                            height: h,
                            decoration: BoxDecoration(
                              color: palette.ink2,
                              borderRadius: BorderRadius.circular(30),
                              border: Border.all(
                                color: palette.accent.withValues(alpha: 0.28),
                                width: 1.2,
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withValues(alpha: 0.65),
                                  blurRadius: 48,
                                  spreadRadius: 6,
                                ),
                                BoxShadow(
                                  color: palette.haze.withValues(alpha: 0.10),
                                  blurRadius: 60,
                                ),
                              ],
                            ),
                            clipBehavior: Clip.antiAlias,
                            child: MediaQuery(data: inner, child: body),
                          ),
                        ),
                      ],
                    ),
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
