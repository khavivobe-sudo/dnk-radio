import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/app_services.dart';
import '../../core/config/remote_config.dart';
import '../../core/router/routes.dart';
import '../../core/state/auth_state.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/brand.dart';
import 'portal_scene.dart';

/// **3D Portal Entry** — the signature cold-start moment.
///
/// A perspective camera dollies toward an antique arched doorway; its two leaves
/// swing open revealing the warm light of the DNK Radio house; the light blooms
/// and we hand over to the login screen or the lobby. One `AnimationController`
/// drives the whole sequence so it stays a steady 60 fps.
class SplashPage extends StatefulWidget {
  const SplashPage({super.key});

  @override
  State<SplashPage> createState() => _SplashPageState();
}

class _SplashPageState extends State<SplashPage> with SingleTickerProviderStateMixin {
  static const Duration _total = Duration(milliseconds: 3000);

  late final AnimationController _c = AnimationController(vsync: this, duration: _total);
  final AudioPlayer _player = AudioPlayer();
  bool _navigated = false;

  /// `_goNext` stops the sting and `dispose` also runs on the same state; a
  /// second `dispose()` on audioplayers throws "AudioPlayer has been disposed"
  /// as an unhandled async error, which surfaced in logcat on every launch.
  bool _playerDisposed = false;

  Future<void> _disposePlayerOnce() async {
    if (_playerDisposed) return;
    _playerDisposed = true;
    try {
      await _player.stop();
    } catch (_) {
      // Player may already be detached from the platform channel.
    }
    try {
      await _player.dispose();
    } catch (_) {
      // Already disposed — nothing left to release.
    }
  }

  late final Animation<double> _doors = CurvedAnimation(
    parent: _c,
    curve: const Interval(0.06, 0.60, curve: Curves.easeInOutCubic),
  );
  late final Animation<double> _dolly = CurvedAnimation(
    parent: _c,
    curve: const Interval(0.10, 0.95, curve: Curves.easeInOutCubic),
  );
  late final Animation<double> _bloom = CurvedAnimation(
    parent: _c,
    curve: const Interval(0.20, 0.86, curve: Curves.easeOutQuad),
  );
  late final Animation<double> _brandIn = CurvedAnimation(
    parent: _c,
    curve: const Interval(0.02, 0.26, curve: Curves.easeOutCubic),
  );
  late final Animation<double> _brandOut = CurvedAnimation(
    parent: _c,
    curve: const Interval(0.74, 0.96, curve: Curves.easeInQuad),
  );

  @override
  void initState() {
    super.initState();
    _playDoorSound();
    // Defer until the first frame so `context` can resolve providers.
    WidgetsBinding.instance.addPostFrameCallback((_) => _start());
  }

  Future<void> _playDoorSound() async {
    try {
      await _player.setReleaseMode(ReleaseMode.stop);
      await _player.setVolume(0.85);
      await _player.play(AssetSource('audio/door_open.m4a'));
    } catch (_) {
      // Browsers without a user gesture, or silent mode: ignore.
    }
  }

  Future<void> _start() async {
    if (!mounted) return;
    final started = DateTime.now();
    _c.forward();

    final auth = context.read<AuthState>();

    // Bootstrap *in parallel* with the animation: the door never waits on the net.
    // `/config` rides along with it — it is the only source of remote rollout
    // switches and of a Google client id for APKs that were not built with one,
    // and both must be in place by the time the login screen appears.
    try {
      await Future.wait<void>([
        auth.bootstrap(),
        _loadRemoteConfig(),
      ]).timeout(const Duration(seconds: 6));
    } catch (_) {
      // Offline is fine — the login screen shows its own retry state, and every
      // flag/Google id keeps whatever the build already has.
    }

    final elapsed = DateTime.now().difference(started).inMilliseconds;
    final remaining = _total.inMilliseconds - elapsed;
    if (remaining > 0) await Future<void>.delayed(Duration(milliseconds: remaining));
    if (!mounted) return;
    await _c.animateTo(1.0, duration: const Duration(milliseconds: 220));
    _goNext(auth);
  }

  /// Fetches `GET /config` and applies the two things it owns on the client:
  /// remote rollout switches and, when the backend publishes one, the Google
  /// server client id.
  ///
  /// Deliberately never throws: the splash is the last place that may fail
  /// before the user sees a screen. An unreachable backend here means the app
  /// boots on its compiled defaults, which is exactly the pre-existing
  /// behaviour.
  Future<void> _loadRemoteConfig() async {
    if (!mounted) return;
    final api = context.api;
    final flags = context.flags;
    try {
      final cfg = await api.appConfig();
      applyRemoteConfig(cfg, flags);
    } catch (_) {
      // Offline, 404 from an older backend, malformed payload — all mean
      // "keep the compiled defaults".
    }
  }

  void _goNext(AuthState auth) {
    if (_navigated || !mounted) return;
    _navigated = true;
    unawaited(_disposePlayerOnce());
    AppNav.root(auth.isLoggedIn ? Routes.shell : Routes.login);
  }

  @override
  void dispose() {
    unawaited(_disposePlayerOnce());
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);

    return Scaffold(
      backgroundColor: DnkColors.ink,
      body: Stack(
        fit: StackFit.expand,
        children: [
          const NightBackdrop(archGlow: false),

          // ---- the doorway under a perspective camera
          AnimatedBuilder(
            animation: _c,
            builder: (context, _) {
              final t = _dolly.value;
              final scale = 1.0 + Curves.easeInOut.transform(t) * 1.05;
              return Transform(
                alignment: Alignment.center,
                transform: Matrix4.identity()
                  ..setEntry(3, 2, 0.0012)
                  ..scaleByDouble(scale, scale, 1.0, 1.0),
                child: Opacity(
                  opacity: t > 0.94 ? (1.0 - (t - 0.94) / 0.06).clamp(0.0, 1.0) : 1.0,
                  child: FullBleedPortal(open: _doors.value, bloom: _bloom.value),
                ),
              );
            },
          ),

          // ---- warm light flooding the room
          IgnorePointer(
            child: AnimatedBuilder(
              animation: _c,
              builder: (context, _) {
                final b = _bloom.value.clamp(0.0, 1.0);
                return DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: RadialGradient(
                      center: const Alignment(0, -0.02),
                      radius: 0.95,
                      colors: [
                        const Color(0xFFFFF4D8).withValues(alpha: 0.26 * b),
                        DnkColors.gold.withValues(alpha: 0.13 * b),
                        Colors.transparent,
                      ],
                      stops: const [0.0, 0.45, 1.0],
                    ),
                  ),
                );
              },
            ),
          ),

          // ---- brand lockup
          Positioned(
            left: 0,
            right: 0,
            bottom: size.height * 0.13,
            child: AnimatedBuilder(
              animation: _c,
              builder: (context, _) {
                final appear = _brandIn.value;
                final fade = 1.0 - _brandOut.value;
                final opacity = (appear * fade).clamp(0.0, 1.0);
                return Opacity(
                  opacity: opacity,
                  child: Transform.translate(
                    offset: Offset(0, (1 - appear) * 20),
                    child: Column(
                      children: [
                        ShaderMask(
                          blendMode: BlendMode.srcIn,
                          shaderCallback: (r) => DnkColors.goldGradient
                              .createShader(Rect.fromLTWH(0, 0, r.width, r.height)),
                          child: Text(
                            'DNK RADIO',
                            textAlign: TextAlign.center,
                            style: AppTheme.brandDisplay(27, color: Colors.white)
                                .copyWith(letterSpacing: 6 + appear * 3),
                          ),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          'NGÔI NHÀ ÂM NHẠC  ·  LIVE AUDIO',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontFamily: 'BeVietnamPro',
                            fontSize: 9.5,
                            letterSpacing: 2.6,
                            fontWeight: FontWeight.w500,
                            color: DnkColors.gold.withValues(alpha: 0.7),
                          ),
                        ),
                        const SizedBox(height: 24),
                        const OrnamentDivider(width: 128, opacity: 0.55),
                        const SizedBox(height: 18),
                        SizedBox(
                          width: 118,
                          height: 2,
                          child: CustomPaint(painter: _GoldProgressPainter(_c.value)),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _GoldProgressPainter extends CustomPainter {
  _GoldProgressPainter(this.value);

  final double value;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(0, 0, size.width, size.height),
        Radius.circular(size.height),
      ),
      Paint()..color = DnkColors.gold.withValues(alpha: 0.16),
    );
    final w = size.width * value.clamp(0.0, 1.0);
    if (w <= 0) return;
    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTWH(0, 0, w, size.height), Radius.circular(size.height)),
      Paint()
        ..shader = DnkColors.goldGradient.createShader(Rect.fromLTWH(0, 0, size.width, size.height)),
    );
  }

  @override
  bool shouldRepaint(covariant _GoldProgressPainter old) => old.value != value;
}
