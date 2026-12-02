import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';

/// DJ-selectable room backdrops, drawn entirely in code (no assets).
///
/// A live room is a dark, mostly empty stage, and the same night-sky gradient
/// every session is what makes rooms feel interchangeable. These themes give the
/// DJ a cheap way to set a mood: each is a colour pair plus a procedural pattern
/// (lanterns, waves, petals, rain, stars) painted behind the existing scrim.
///
/// They are *backgrounds*, not decoration: peak alpha stays low so the gold UI,
/// avatars and chat remain the brightest things on screen.
enum RoomTheme {
  moonPalace(
    id: 'moon_palace',
    label: 'Cung trăng',
    blurb: 'Xanh đêm · trăng bạc',
    colors: [Color(0xFF0A1026), Color(0xFF131B3A), Color(0xFF05070F)],
  ),
  lanternNight(
    id: 'lantern_night',
    label: 'Đêm hoa đăng',
    blurb: 'Đỏ son · đèn lồng',
    colors: [Color(0xFF1A0710), Color(0xFF3A0E18), Color(0xFF0A0408)],
  ),
  peachGarden(
    id: 'peach_garden',
    label: 'Vườn đào',
    blurb: 'Hồng đào · cánh hoa',
    colors: [Color(0xFF1D0A16), Color(0xFF341226), Color(0xFF0A0409)],
  ),
  jadeRiver(
    id: 'jade_river',
    label: 'Sông ngọc',
    blurb: 'Xanh ngọc · sóng nước',
    colors: [Color(0xFF04161A), Color(0xFF0A2830), Color(0xFF020A0C)],
  ),
  goldenDawn(
    id: 'golden_dawn',
    label: 'Bình minh vàng',
    blurb: 'Hổ phách · tia nắng',
    colors: [Color(0xFF1A1206), Color(0xFF33240A), Color(0xFF0A0702)],
  ),
  starfall(
    id: 'starfall',
    label: 'Sao băng',
    blurb: 'Tím mực · sao rơi',
    colors: [Color(0xFF0D0820), Color(0xFF1D1240), Color(0xFF05030C)],
  );

  const RoomTheme({
    required this.id,
    required this.label,
    required this.blurb,
    required this.colors,
  });

  /// Stable wire id. Sent to the backend as the room `theme` when that lands;
  /// today it only selects the local backdrop.
  final String id;
  final String label;
  final String blurb;

  /// Three stops: top, middle, bottom of the vertical background gradient.
  final List<Color> colors;

  /// Resolves a wire id, falling back to [moonPalace] for unknown/absent values
  /// (an old client or a theme added by a newer server must never crash).
  static RoomTheme fromId(String? id) {
    if (id == null || id.isEmpty) return RoomTheme.moonPalace;
    for (final theme in RoomTheme.values) {
      if (theme.id == id) return theme;
    }
    return RoomTheme.moonPalace;
  }
}

/// Paints [theme]'s procedural backdrop: gradient plus a moving pattern.
///
/// The pattern is driven by [progress] (0..1, cyclic) so the room keeps breathing
/// even when nothing else happens — a still image behind a live show feels dead.
class RoomThemeBackdrop extends StatefulWidget {
  const RoomThemeBackdrop({
    super.key,
    required this.theme,
    this.animate = true,
  });

  final RoomTheme theme;
  final bool animate;

  @override
  State<RoomThemeBackdrop> createState() => _RoomThemeBackdropState();
}

class _RoomThemeBackdropState extends State<RoomThemeBackdrop>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 24),
  );

  @override
  void initState() {
    super.initState();
    if (widget.animate) _c.repeat();
  }

  @override
  void didUpdateWidget(covariant RoomThemeBackdrop oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.animate && !_c.isAnimating) {
      _c.repeat();
    } else if (!widget.animate && _c.isAnimating) {
      _c.stop();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _c,
        builder: (context, _) => CustomPaint(
          painter: _ThemePainter(theme: widget.theme, progress: _c.value),
          size: Size.infinite,
          isComplex: true,
          willChange: true,
        ),
      ),
    );
  }
}

class _ThemePainter extends CustomPainter {
  _ThemePainter({required this.theme, required this.progress});

  final RoomTheme theme;
  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty || size.width < 1 || size.height < 1) return;
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: theme.colors,
          stops: const [0.0, 0.52, 1.0],
        ).createShader(rect),
    );

    switch (theme) {
      case RoomTheme.moonPalace:
        _paintMoonPalace(canvas, size);
        break;
      case RoomTheme.lanternNight:
        _paintLanterns(canvas, size);
        break;
      case RoomTheme.peachGarden:
        _paintPetals(canvas, size);
        break;
      case RoomTheme.jadeRiver:
        _paintWaves(canvas, size);
        break;
      case RoomTheme.goldenDawn:
        _paintShafts(canvas, size);
        break;
      case RoomTheme.starfall:
        _paintStars(canvas, size);
        break;
    }
  }

  /// A pale moon disc with a soft halo, drifting almost imperceptibly.
  void _paintMoonPalace(Canvas canvas, Size size) {
    final center = Offset(
      size.width * (0.22 + 0.012 * math.sin(progress * math.pi * 2)),
      size.height * 0.20,
    );
    final r = size.shortestSide * 0.17;
    canvas.drawCircle(
      center,
      r * 2.4,
      Paint()
        ..shader = RadialGradient(
          colors: [
            const Color(0xFFBFD4F0).withValues(alpha: 0.16),
            const Color(0xFFBFD4F0).withValues(alpha: 0),
          ],
        ).createShader(Rect.fromCircle(center: center, radius: r * 2.4)),
    );
    canvas.drawCircle(
      center,
      r,
      Paint()
        ..shader = RadialGradient(
          colors: [
            const Color(0xFFF4F8FF).withValues(alpha: 0.72),
            const Color(0xFFC8D8EE).withValues(alpha: 0.36),
          ],
        ).createShader(Rect.fromCircle(center: center, radius: r)),
    );
    // A few drifting cloud bands in front of the moon.
    for (var i = 0; i < 3; i++) {
      final y = size.height * (0.16 + i * 0.055);
      final dx = math.sin(progress * math.pi * 2 + i) * size.width * 0.02;
      canvas.drawOval(
        Rect.fromCenter(
          center: Offset(size.width * 0.5 + dx, y),
          width: size.width * (0.75 + i * 0.12),
          height: size.height * 0.030,
        ),
        Paint()..color = const Color(0xFF9FB4D4).withValues(alpha: 0.055),
      );
    }
  }

  /// Warm lantern bokeh rising slowly, each on its own phase.
  void _paintLanterns(Canvas canvas, Size size) {
    for (var i = 0; i < 9; i++) {
      final seed = i * 0.137;
      final drift = ((progress + seed) % 1.0);
      final x = size.width * (0.08 + ((i * 0.37) % 0.84));
      final y = size.height * (1.05 - drift * 1.15);
      final r = size.shortestSide * (0.010 + (i % 3) * 0.004);
      final flicker = 0.6 + 0.4 * math.sin(progress * math.pi * 6 + i);
      canvas.drawCircle(
        Offset(x + math.sin(progress * math.pi * 2 + i) * size.width * 0.012, y),
        r * 3.0,
        Paint()
          ..shader = RadialGradient(
            colors: [
              const Color(0xFFFFC46B).withValues(alpha: 0.16 * flicker),
              const Color(0xFFFF8A3D).withValues(alpha: 0),
            ],
          ).createShader(Rect.fromCircle(center: Offset(x, y), radius: r * 3.0)),
      );
      canvas.drawCircle(
        Offset(x, y),
        r,
        Paint()..color = const Color(0xFFFFD89A).withValues(alpha: 0.38 * flicker),
      );
    }
  }

  /// Falling peach petals, three depths.
  void _paintPetals(Canvas canvas, Size size) {
    for (var layer = 0; layer < 3; layer++) {
      final scale = 0.5 + layer * 0.34;
      final speed = 0.22 + layer * 0.16;
      for (var i = 0; i < 5 + layer * 2; i++) {
        final seed = i * 0.21 + layer * 0.37;
        final fall = ((progress * speed + seed) % 1.2) - 0.1;
        final x = size.width * (0.05 + ((i * 0.29 + layer * 0.13) % 0.92)) +
            math.sin(progress * math.pi * 2 + seed * 6) * size.width * 0.03;
        final y = size.height * fall;
        final len = size.shortestSide * 0.016 * scale;
        canvas.save();
        canvas.translate(x, y);
        canvas.rotate(progress * math.pi * 2 * (0.4 + layer * 0.25) + seed * 4);
        final path = Path()
          ..moveTo(0, len * 0.5)
          ..cubicTo(-len * 0.55, len * 0.1, -len * 0.42, -len * 0.5, 0, -len * 0.42)
          ..cubicTo(len * 0.42, -len * 0.5, len * 0.55, len * 0.1, 0, len * 0.5)
          ..close();
        canvas.drawPath(
          path,
          Paint()..color = const Color(0xFFFFB7CC).withValues(alpha: 0.10 + layer * 0.07),
        );
        canvas.restore();
      }
    }
  }

  /// Layered sine waves — two crests moving at different speeds.
  void _paintWaves(Canvas canvas, Size size) {
    for (var layer = 0; layer < 3; layer++) {
      final baseY = size.height * (0.62 + layer * 0.13);
      final amp = size.height * (0.018 + layer * 0.008);
      final speed = 1.0 + layer * 0.6;
      final path = Path()..moveTo(0, size.height);
      for (var x = 0.0; x <= size.width; x += size.width / 26) {
        final u = x / size.width;
        final y =
            baseY +
            math.sin(u * math.pi * 3.2 + progress * math.pi * 2 * speed) * amp +
            math.sin(u * math.pi * 7.1 - progress * math.pi * 2 * speed * 0.7) * amp * 0.4;
        path.lineTo(x, y);
      }
      path
        ..lineTo(size.width, size.height)
        ..close();
      canvas.drawPath(
        path,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              const Color(0xFF7FD8C4).withValues(alpha: 0.05 + layer * 0.025),
              const Color(0xFF0A2830).withValues(alpha: 0.0),
            ],
          ).createShader(Rect.fromLTWH(0, baseY - amp * 2, size.width, size.height - baseY)),
      );
    }
  }

  /// Diagonal warm light shafts fanning from the top.
  void _paintShafts(Canvas canvas, Size size) {
    for (var i = 0; i < 5; i++) {
      final angle = -0.30 + i * 0.15 + math.sin(progress * math.pi * 2 + i) * 0.02;
      canvas.save();
      canvas.translate(size.width * (0.15 + i * 0.18), -size.height * 0.05);
      canvas.rotate(angle);
      final w = size.width * 0.10;
      final h = size.height * 1.25;
      canvas.drawRect(
        Rect.fromLTWH(-w / 2, 0, w, h),
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              const Color(0xFFFFD98A).withValues(alpha: 0.085),
              const Color(0xFFFFD98A).withValues(alpha: 0),
            ],
          ).createShader(Rect.fromLTWH(-w / 2, 0, w, h)),
      );
      canvas.restore();
    }
  }

  /// Slow twinkling star field plus one shooting star per cycle.
  void _paintStars(Canvas canvas, Size size) {
    // Deterministic field: a hash keeps the same stars on every frame/device.
    for (var i = 0; i < 46; i++) {
      final hx = ((i * 7919) % 1000) / 1000.0;
      final hy = ((i * 6271) % 1000) / 1000.0;
      final twinkle = 0.35 + 0.65 * math.sin(progress * math.pi * 2 * 1.6 + i * 1.7).abs();
      canvas.drawCircle(
        Offset(hx * size.width, hy * size.height * 0.78),
        size.shortestSide * (0.0012 + (i % 4) * 0.0009),
        Paint()..color = Colors.white.withValues(alpha: 0.20 * twinkle),
      );
    }
    // Shooting star: sweeps once per cycle.
    final sweep = (progress * 1.7) % 1.0;
    final startX = size.width * (-0.15 + sweep * 1.3);
    final startY = size.height * (0.06 + sweep * 0.30);
    final tail = Offset(size.width * 0.10, size.height * 0.045);
    canvas.drawLine(
      Offset(startX, startY),
      Offset(startX - tail.dx, startY - tail.dy),
      Paint()
        ..shader = LinearGradient(
          colors: [
            Colors.white.withValues(alpha: 0.0),
            Colors.white.withValues(alpha: 0.55),
          ],
        ).createShader(Rect.fromPoints(Offset(startX - tail.dx, startY - tail.dy), Offset(startX, startY)))
        ..strokeWidth = 1.6
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(covariant _ThemePainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.theme != theme;
}

/// The DJ's theme picker: a horizontal strip of live previews.
Future<RoomTheme?> showRoomThemePicker(
  BuildContext context, {
  required RoomTheme current,
}) {
  return showModalBottomSheet<RoomTheme>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (_) => _ThemePickerSheet(current: current),
  );
}

class _ThemePickerSheet extends StatelessWidget {
  const _ThemePickerSheet({required this.current});

  final RoomTheme current;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 20),
      decoration: const BoxDecoration(
        color: DnkColors.surface,
        borderRadius: BorderRadius.vertical(top: Radius.circular(DnkRadius.xl)),
        border: Border(top: BorderSide(color: DnkColors.border)),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.palette_outlined, size: 18, color: DnkColors.goldBright),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'Nền phòng live',
                    style: TextStyle(
                      fontFamily: 'BeVietnamPro',
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: DnkColors.textPrimary,
                    ),
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close_rounded, size: 19, color: DnkColors.textTertiary),
                ),
              ],
            ),
            const SizedBox(height: 10),
            SizedBox(
              height: 128,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: RoomTheme.values.length,
                separatorBuilder: (_, _) => const SizedBox(width: 10),
                itemBuilder: (context, index) {
                  final theme = RoomTheme.values[index];
                  final selected = theme.id == current.id;
                  return GestureDetector(
                    onTap: () => Navigator.of(context).pop(theme),
                    child: SizedBox(
                      width: 96,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            width: 96,
                            height: 86,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(DnkRadius.md),
                              border: Border.all(
                                color: selected ? DnkColors.goldBright : DnkColors.borderSoft,
                                width: selected ? 1.8 : 1,
                              ),
                            ),
                            clipBehavior: Clip.antiAlias,
                            child: RoomThemeBackdrop(theme: theme, animate: false),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            theme.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontFamily: 'BeVietnamPro',
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: selected ? DnkColors.goldBright : DnkColors.textPrimary,
                            ),
                          ),
                          Text(
                            theme.blurb,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 9.5, color: DnkColors.textTertiary),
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
      ),
    );
  }
}
