import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/app_services.dart';
import '../../core/config/remote_config.dart';
import '../../core/router/routes.dart';
import '../../core/state/auth_state.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/brand.dart';
import '../common/motion.dart';
import 'portal_scene.dart';

/// **Cinematic Palace Portal Entry** — the signature cold-start moment.
///
/// Beneath a starry nebula sky, a perspective camera dollies toward an
/// intricately carved Vietnamese-inspired golden palace gateway with crystal
/// lanterns. Its ornate double doors swing smoothly open, spilling volumetric
/// warm-gold and cyan god-rays and multi-depth stardust bokeh outward over the
/// shimmering metallic DNK Radio emblem in a silky ~2.7s transition while
/// `auth.bootstrap()` and `_loadRemoteConfig()` run in parallel.
class SplashPage extends StatefulWidget {
  const SplashPage({super.key});

  @override
  State<SplashPage> createState() => _SplashPageState();
}

class _SplashPageState extends State<SplashPage> with SingleTickerProviderStateMixin {
  static const Duration _total = Duration(milliseconds: 2700);

  late final AnimationController _c = AnimationController(vsync: this, duration: _total);
  bool _navigated = false;

  late final Animation<double> _doors = CurvedAnimation(
    parent: _c,
    curve: const Interval(0.08, 0.64, curve: Curves.easeInOutCubic),
  );
  late final Animation<double> _dolly = CurvedAnimation(
    parent: _c,
    curve: const Interval(0.12, 0.96, curve: Curves.easeInOutCubic),
  );
  late final Animation<double> _bloom = CurvedAnimation(
    parent: _c,
    curve: const Interval(0.18, 0.88, curve: Curves.easeOutQuad),
  );
  late final Animation<double> _brandIn = CurvedAnimation(
    parent: _c,
    curve: const Interval(0.02, 0.28, curve: Curves.easeOutCubic),
  );
  late final Animation<double> _brandOut = CurvedAnimation(
    parent: _c,
    curve: const Interval(0.76, 0.98, curve: Curves.easeInQuad),
  );

  @override
  void initState() {
    super.initState();
    // Defer until the first frame so `context` can resolve providers.
    // Cold-start portal stays completely silent (v8.1.2).
    WidgetsBinding.instance.addPostFrameCallback((_) => _start());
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
    await _c.animateTo(1.0, duration: const Duration(milliseconds: 180));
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
    AppNav.root(auth.isLoggedIn ? Routes.shell : Routes.login);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final reduced = reduceMotion(context);

    return Scaffold(
      backgroundColor: DnkColors.ink,
      body: Stack(
        fit: StackFit.expand,
        children: [
          // ---- Layer 1: Starry Nebula Sky
          RepaintBoundary(
            child: AnimatedBuilder(
              animation: _c,
              builder: (context, _) => CustomPaint(
                painter: _NebulaStarfieldPainter(
                  progress: reduced ? 0.35 : _c.value,
                ),
                child: const SizedBox.expand(),
              ),
            ),
          ),

          // ---- Layer 2: Palace Portal under perspective dolly camera
          AnimatedBuilder(
            animation: _c,
            builder: (context, _) {
              final t = reduced ? 0.65 : _dolly.value;
              final open = reduced ? 0.85 : _doors.value;
              final bloom = reduced ? 0.75 : _bloom.value;
              final scale = 1.0 + Curves.easeInOut.transform(t) * 0.96;
              return Transform(
                alignment: Alignment.center,
                transform: Matrix4.identity()
                  ..setEntry(3, 2, 0.0012)
                  ..translateByDouble(0.0, -size.height * 0.03 * (1 - t), 0.0, 1.0)
                  ..scaleByDouble(scale, scale, 1.0, 1.0),
                child: Opacity(
                  opacity: t > 0.93 ? (1.0 - (t - 0.93) / 0.07).clamp(0.0, 1.0) : 1.0,
                  child: FullBleedPortal(
                    open: open,
                    bloom: bloom,
                    phase: reduced ? 0.25 : _c.value,
                  ),
                ),
              );
            },
          ),

          // ---- Layer 3: Volumetric warm-gold & cyan god-rays spilling outward
          IgnorePointer(
            child: RepaintBoundary(
              child: AnimatedBuilder(
                animation: _c,
                builder: (context, _) {
                  final b = (reduced ? 0.7 : _bloom.value).clamp(0.0, 1.0);
                  final open = (reduced ? 0.8 : _doors.value).clamp(0.0, 1.0);
                  return CustomPaint(
                    painter: _OutwardGodRaysPainter(
                      open: open,
                      bloom: b,
                      phase: reduced ? 0.3 : _c.value,
                    ),
                    child: const SizedBox.expand(),
                  );
                },
              ),
            ),
          ),

          // ---- Layer 4: Multi-depth floating stardust bokeh
          IgnorePointer(
            child: RepaintBoundary(
              child: AnimatedBuilder(
                animation: _c,
                builder: (context, _) => CustomPaint(
                  painter: _StardustBokehPainter(
                    progress: reduced ? 0.45 : _c.value,
                    bloom: reduced ? 0.7 : _bloom.value,
                  ),
                  child: const SizedBox.expand(),
                ),
              ),
            ),
          ),

          // ---- Layer 5: Shimmering Metallic DNK Radio Emblem & Brand Lockup
          Positioned(
            left: 16,
            right: 16,
            bottom: size.height * 0.085,
            child: AnimatedBuilder(
              animation: _c,
              builder: (context, _) {
                final appear = reduced ? 1.0 : _brandIn.value;
                final fade = reduced ? 1.0 : (1.0 - _brandOut.value);
                final opacity = (appear * fade).clamp(0.0, 1.0);
                final shimmerSlide = -1.4 + (_c.value * 2.8);

                return Opacity(
                  opacity: opacity,
                  child: Transform.translate(
                    offset: Offset(0, (1 - appear) * 18),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        // Mini metallic crest emblem above wordmark
                        Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: const Color(0xFF140E20).withValues(alpha: 0.78),
                            border: Border.all(
                              color: DnkColors.goldBright.withValues(alpha: 0.55),
                              width: 1.0,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: DnkColors.gold.withValues(alpha: 0.25 * appear),
                                blurRadius: 16,
                              ),
                              BoxShadow(
                                color: const Color(0xFF7BE8FF).withValues(alpha: 0.14 * _bloom.value),
                                blurRadius: 20,
                              ),
                            ],
                          ),
                          child: const Center(
                            child: ArchLogo(size: 19, glow: false),
                          ),
                        ),
                        const SizedBox(height: 12),
                        ShaderMask(
                          blendMode: BlendMode.srcIn,
                          shaderCallback: (r) => LinearGradient(
                            begin: Alignment(shimmerSlide - 0.7, -0.4),
                            end: Alignment(shimmerSlide + 0.7, 0.4),
                            colors: const [
                              Color(0xFFC8923C),
                              Color(0xFFFFF8DF),
                              Color(0xFFF3CE82),
                              Color(0xFF9C6B28),
                              Color(0xFFFFF3C6),
                            ],
                            stops: const [0.0, 0.35, 0.52, 0.75, 1.0],
                          ).createShader(Rect.fromLTWH(0, 0, r.width, r.height)),
                          child: Text(
                            'DNK RADIO',
                            textAlign: TextAlign.center,
                            style: AppTheme.brandDisplay(27, color: Colors.white)
                                .copyWith(letterSpacing: 6 + appear * 3),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'NGÔI NHÀ ÂM NHẠC  ·  LIVE AUDIO',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontFamily: 'BeVietnamPro',
                            fontSize: 9.5,
                            letterSpacing: 2.6,
                            fontWeight: FontWeight.w600,
                            color: DnkColors.goldBright.withValues(alpha: 0.80),
                          ),
                        ),
                        const SizedBox(height: 18),
                        const OrnamentDivider(width: 136, opacity: 0.62),
                        const SizedBox(height: 16),
                        SizedBox(
                          width: 132,
                          height: 2.4,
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

/// Deep starry nebula sky with royal plum, midnight indigo, cyan nebula wisps,
/// and twinkling starlight.
class _NebulaStarfieldPainter extends CustomPainter {
  const _NebulaStarfieldPainter({required this.progress});

  final double progress;

  static final List<({double x, double y, double r, double phase, bool cyan})> _stars = () {
    final rnd = math.Random(20261217);
    return List.generate(72, (i) {
      return (
        x: rnd.nextDouble(),
        y: rnd.nextDouble(),
        r: 0.55 + rnd.nextDouble() * 1.45,
        phase: rnd.nextDouble() * math.pi * 2,
        cyan: i % 5 == 0,
      );
    }, growable: false);
  }();

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final w = size.width;
    final h = size.height;

    // 1. Deep nocturnal obsidian-indigo sky
    canvas.drawRect(
      rect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color(0xFF05040A),
            Color(0xFF0D0A1A),
            Color(0xFF171026),
            Color(0xFF09060E),
          ],
          stops: [0.0, 0.34, 0.68, 1.0],
        ).createShader(rect),
    );

    // 2. Cosmic nebula clouds (warm-gold crown + cyan-indigo wing wisps)
    final drift = math.sin(progress * math.pi * 2) * 14;
    canvas.drawCircle(
      Offset(w * 0.25 + drift, h * 0.24),
      w * 0.65,
      Paint()
        ..blendMode = BlendMode.plus
        ..shader = ui.Gradient.radial(
          Offset(w * 0.25 + drift, h * 0.24),
          w * 0.65,
          [
            const Color(0xFF3FD5F5).withValues(alpha: 0.11),
            const Color(0xFF4C2B78).withValues(alpha: 0.08),
            Colors.transparent,
          ],
          const [0.0, 0.50, 1.0],
        ),
    );
    canvas.drawCircle(
      Offset(w * 0.78 - drift, h * 0.32),
      w * 0.58,
      Paint()
        ..blendMode = BlendMode.plus
        ..shader = ui.Gradient.radial(
          Offset(w * 0.78 - drift, h * 0.32),
          w * 0.58,
          [
            DnkColors.gold.withValues(alpha: 0.12),
            const Color(0xFF7B2F5A).withValues(alpha: 0.07),
            Colors.transparent,
          ],
          const [0.0, 0.48, 1.0],
        ),
    );

    // 3. Twinkling starfield + occasional 4-point diamond glints
    final p = Paint()..blendMode = BlendMode.plus;
    for (var i = 0; i < _stars.length; i++) {
      final s = _stars[i];
      final tw = 0.35 + 0.65 * (0.5 + 0.5 * math.sin(progress * math.pi * 4 + s.phase));
      final center = Offset(s.x * w, s.y * h);
      final col = s.cyan ? const Color(0xFFB4F4FF) : const Color(0xFFFFF4DC);
      p.color = col.withValues(alpha: 0.78 * tw);
      canvas.drawCircle(center, s.r, p);
      if (i % 9 == 0) {
        final arm = s.r * 3.4 * tw;
        final glint = Path()
          ..moveTo(center.dx, center.dy - arm)
          ..quadraticBezierTo(center.dx, center.dy, center.dx + arm, center.dy)
          ..quadraticBezierTo(center.dx, center.dy, center.dx, center.dy + arm)
          ..quadraticBezierTo(center.dx, center.dy, center.dx - arm, center.dy)
          ..quadraticBezierTo(center.dx, center.dy, center.dx, center.dy - arm)
          ..close();
        canvas.drawPath(glint, p);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _NebulaStarfieldPainter old) => old.progress != progress;
}

/// Full-viewport warm-gold & cyan volumetric light wash spilling out from the
/// opened palace gateway.
class _OutwardGodRaysPainter extends CustomPainter {
  const _OutwardGodRaysPainter({
    required this.open,
    required this.bloom,
    required this.phase,
  });

  final double open;
  final double bloom;
  final double phase;

  @override
  void paint(Canvas canvas, Size size) {
    if (bloom <= 0.01 && open <= 0.01) return;
    final rect = Offset.zero & size;
    final center = Offset(size.width * 0.5, size.height * 0.48);
    final b = bloom.clamp(0.0, 1.0);

    // Central warm-gold + cyan halo bloom
    canvas.drawRect(
      rect,
      Paint()
        ..blendMode = BlendMode.plus
        ..shader = ui.Gradient.radial(
          center,
          size.longestSide * 0.65,
          [
            const Color(0xFFFFF7DF).withValues(alpha: 0.24 * b),
            const Color(0xFF7CEEFF).withValues(alpha: 0.09 * b * open),
            DnkColors.gold.withValues(alpha: 0.12 * b),
            Colors.transparent,
          ],
          const [0.0, 0.25, 0.52, 1.0],
        ),
    );
  }

  @override
  bool shouldRepaint(covariant _OutwardGodRaysPainter old) =>
      old.open != open || old.bloom != bloom || old.phase != phase;
}

/// Three-depth stardust & bokeh particle field rising gently around the gateway.
class _StardustBokehPainter extends CustomPainter {
  const _StardustBokehPainter({required this.progress, required this.bloom});

  final double progress;
  final double bloom;

  static final List<({double x, double y, double r, double speed, int depth, bool cyan, double phase})>
      _particles = () {
    final rnd = math.Random(90817);
    return List.generate(42, (i) {
      final depth = i % 3; // 0: far micro dust, 1: mid stardust, 2: near soft bokeh
      final r = switch (depth) {
        0 => 0.8 + rnd.nextDouble() * 1.1,
        1 => 1.8 + rnd.nextDouble() * 2.2,
        _ => 4.0 + rnd.nextDouble() * 6.5,
      };
      return (
        x: rnd.nextDouble(),
        y: rnd.nextDouble(),
        r: r,
        speed: 0.08 + depth * 0.09 + rnd.nextDouble() * 0.08,
        depth: depth,
        cyan: i % 4 == 0,
        phase: rnd.nextDouble() * math.pi * 2,
      );
    }, growable: false);
  }();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final p = Paint()..blendMode = BlendMode.plus;

    for (final pt in _particles) {
      final ny = ((pt.y - progress * pt.speed) % 1.0 + 1.0) % 1.0;
      final sway = math.sin(progress * math.pi * 3 + pt.phase) * (8.0 + pt.depth * 8.0);
      final pos = Offset(pt.x * w + sway, ny * h);
      final tw = 0.45 + 0.55 * math.sin(progress * math.pi * 4 + pt.phase);
      final col = pt.cyan ? const Color(0xFF88F0FF) : DnkColors.goldGlow;
      final boost = 0.45 + 0.55 * bloom;

      if (pt.depth == 2) {
        // Near soft bokeh orb using zero-blur radial gradient
        p.shader = ui.Gradient.radial(
          pos,
          pt.r * 2.2,
          [
            col.withValues(alpha: 0.18 * tw * boost),
            col.withValues(alpha: 0.06 * tw * boost),
            Colors.transparent,
          ],
          const [0.0, 0.52, 1.0],
        );
        canvas.drawCircle(pos, pt.r * 2.2, p);
      } else {
        p.shader = null;
        p.color = col.withValues(alpha: (pt.depth == 1 ? 0.55 : 0.38) * tw * boost);
        canvas.drawCircle(pos, pt.r, p);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _StardustBokehPainter old) =>
      old.progress != progress || old.bloom != bloom;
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
      Paint()..color = DnkColors.gold.withValues(alpha: 0.18),
    );
    final w = size.width * value.clamp(0.0, 1.0);
    if (w <= 0) return;
    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTWH(0, 0, w, size.height), Radius.circular(size.height)),
      Paint()
        ..shader = const LinearGradient(
          colors: [Color(0xFF8CF2FF), DnkColors.goldBright, DnkColors.gold],
        ).createShader(Rect.fromLTWH(0, 0, size.width, size.height)),
    );
  }

  @override
  bool shouldRepaint(covariant _GoldProgressPainter old) => old.value != value;
}
