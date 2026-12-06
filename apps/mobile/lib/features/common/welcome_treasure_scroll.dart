import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// SharedPreferences key prefix marking whether a user has already seen the
/// welcome treasure-map scroll dialog.
String welcomeTreasureScrollKey(String userId) =>
    'dnk_welcome_scroll_seen_${userId.trim()}';

/// HarmonyOS-inspired velvety scroll unfurl easing curve.
const Curve _kScrollUnfurlCurve = Cubic(0.20, 0.90, 0.15, 1.0);

/// Displays the welcome treasure-map scroll dialog automatically the first time
/// a newly registered account ([userId]) enters the app.
///
/// Persists completion in [SharedPreferences] under
/// `dnk_welcome_scroll_seen_<userId>`. Returns `true` if the scroll was shown,
/// or `false` if this account has already seen it (or [userId] is empty).
Future<bool> showWelcomeTreasureScrollIfFirstTime(
  BuildContext context, {
  required String userId,
}) async {
  final trimmed = userId.trim();
  if (trimmed.isEmpty) return false;

  final prefs = await SharedPreferences.getInstance();
  final key = welcomeTreasureScrollKey(trimmed);
  if (prefs.getBool(key) ?? false) return false;

  await prefs.setBool(key, true);
  if (!context.mounted) return false;

  await showWelcomeTreasureScroll(context);
  return true;
}

/// Opens the DNK Radio welcome treasure-map scroll dialog immediately
/// (also suitable for a "Xem lại thư chào mừng" preview entry in Settings).
Future<void> showWelcomeTreasureScroll(
  BuildContext context, {
  double? fixedUnfurl,
}) {
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Đóng thư chào mừng DNK Radio',
    barrierColor: const Color(0xCC06040D),
    transitionDuration: const Duration(milliseconds: 220),
    pageBuilder: (dialogContext, _, _) {
      return WelcomeTreasureScrollDialog(fixedUnfurl: fixedUnfurl);
    },
    transitionBuilder: (_, anim, _, child) {
      return FadeTransition(
        opacity: CurvedAnimation(parent: anim, curve: Curves.easeOut),
        child: child,
      );
    },
  );
}

/// Antique unfurling treasure-map parchment scroll welcoming listeners to
/// DNK Radio with carved wooden rollers, golden finials, deckled parchment,
/// compass-rose watermark, crimson-gold wax seal, and heartfelt brand values.
class WelcomeTreasureScrollDialog extends StatefulWidget {
  const WelcomeTreasureScrollDialog({
    super.key,
    this.fixedUnfurl,
    this.onExplore,
  });

  /// Deterministic unfurl progress in `[0.0, 1.0]` for tests & visual capture.
  final double? fixedUnfurl;

  /// Optional callback invoked when the user taps the explore CTA.
  final VoidCallback? onExplore;

  @override
  State<WelcomeTreasureScrollDialog> createState() =>
      _WelcomeTreasureScrollDialogState();
}

class _WelcomeTreasureScrollDialogState
    extends State<WelcomeTreasureScrollDialog>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
    reverseDuration: const Duration(milliseconds: 420),
  );

  late final Animation<double> _unfurlAnim = CurvedAnimation(
    parent: _controller,
    curve: _kScrollUnfurlCurve,
    reverseCurve: Curves.easeInCubic,
  );

  bool _closing = false;

  @override
  void initState() {
    super.initState();
    if (widget.fixedUnfurl != null) {
      _controller.value = widget.fixedUnfurl!.clamp(0.0, 1.0);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (widget.fixedUnfurl != null) return;
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (reduceMotion) {
      _controller.value = 1.0;
    } else if (_controller.status == AnimationStatus.dismissed) {
      _controller.forward();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _handleDismiss() async {
    if (_closing) return;
    _closing = true;

    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (!reduceMotion && widget.fixedUnfurl == null && _controller.value > 0.05) {
      await _controller.reverse();
    }
    if (!mounted) return;
    widget.onExplore?.call();
    if (Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final screen = MediaQuery.sizeOf(context);
    final dialogWidth = math.min(screen.width - 18.0, 396.0);
    final maxScrollBodyHeight = math.min(screen.height * 0.85, 628.0);

    return SafeArea(
      child: Center(
        child: Material(
          color: Colors.transparent,
          child: SizedBox(
            width: dialogWidth,
            child: AnimatedBuilder(
              animation: _unfurlAnim,
              builder: (context, child) {
                final t = widget.fixedUnfurl?.clamp(0.0, 1.0) ??
                    _unfurlAnim.value.clamp(0.0, 1.0);
                final contentOpacity = ((t - 0.18) / 0.68).clamp(0.0, 1.0);
                final slideOffset = (1.0 - contentOpacity) * 8.0;

                return Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Top carved wooden scroll roller with golden brass finials
                    _ScrollRollerBar(isTop: true, rollPhase: t),

                    // Progressive vertically unfurling golden parchment sheet
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      child: ClipRect(
                        child: Align(
                          alignment: Alignment.center,
                          heightFactor: math.max(0.02, t),
                          child: ConstrainedBox(
                            constraints: BoxConstraints(
                              maxHeight: maxScrollBodyHeight,
                            ),
                            child: RepaintBoundary(
                              child: CustomPaint(
                                painter: _TreasureParchmentPainter(unfurl: t),
                                child: Opacity(
                                  opacity: contentOpacity,
                                  child: Transform.translate(
                                    offset: Offset(0, slideOffset),
                                    child: child,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),

                    // Bottom carved wooden scroll roller with golden brass finials
                    _ScrollRollerBar(isTop: false, rollPhase: t),
                  ],
                );
              },
              child: _ParchmentBody(onExplore: _handleDismiss),
            ),
          ),
        ),
      ),
    );
  }
}

// =============================================================================
// Scroll Content Body
// =============================================================================

class _ParchmentBody extends StatelessWidget {
  const _ParchmentBody({required this.onExplore});

  final VoidCallback onExplore;

  static const _inkDark = Color(0xFF2B180B);
  static const _inkBody = Color(0xFF472C18);
  static const _inkMuted = Color(0xFF6B4728);
  static const _bronze = Color(0xFF8C5B23);

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 22),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Ornamental eyebrow
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 20,
                height: 1,
                color: _bronze.withValues(alpha: 0.55),
              ),
              const SizedBox(width: 7),
              Text(
                'THƯ NGỎ CHÀO MỪNG',
                style: TextStyle(
                  fontFamily: 'BeVietnamPro',
                  fontSize: 9.0,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.7,
                  color: _bronze.withValues(alpha: 0.92),
                ),
              ),
              const SizedBox(width: 7),
              Container(
                width: 20,
                height: 1,
                color: _bronze.withValues(alpha: 0.55),
              ),
            ],
          ),
          const SizedBox(height: 6),

          // Heartfelt ceremonial heading (balanced 2-line wrap, zero widow word)
          const Text(
            'Xin chào! Chào mừng bạn đã đến với DNK Radio của chúng tôi',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: 'Playfair',
              fontSize: 17.0,
              fontWeight: FontWeight.w700,
              height: 1.24,
              color: _inkDark,
              fontVariations: [FontVariation('wght', 700)],
            ),
          ),
          const SizedBox(height: 7),

          // Antique filigree divider with tiny compass diamond
          const _CompassDivider(),
          const SizedBox(height: 8),

          // 4 Heartfelt Platform Pillars
          const _ScrollFeatureTile(
            kind: _ScrollIconKind.radio,
            title: 'Phòng Live Radio 24/7',
            body:
                'Trò chuyện, hát acoustic, tâm sự đêm khuya với chất âm trong trẻo mượt mà.',
          ),
          const SizedBox(height: 6),
          const _ScrollFeatureTile(
            kind: _ScrollIconKind.community,
            title: 'Mạng Xã Hội Thu Nhỏ',
            body:
                'Đăng ảnh, chia sẻ khoảnh khắc, kết nối bạn bè và cộng đồng yêu giọng nói.',
          ),
          const SizedBox(height: 6),
          const _ScrollFeatureTile(
            kind: _ScrollIconKind.privacy,
            title: 'Tin Nhắn Riêng Tư & Tôn Trọng Quyền Riêng Tư',
            body:
                'Không gian nhắn tin tự nhiên, tôn trọng tuyệt đối sự riêng tư — không bị đọc trộm hay theo dõi trái phép.',
          ),
          const SizedBox(height: 6),
          const _ScrollFeatureTile(
            kind: _ScrollIconKind.transparency,
            title: 'Tuyên Bố Minh Bạch',
            body:
                'Nền tảng giải trí âm thanh thuần túy, không cá cược/cờ bạc; mọi quà tặng là tình cảm tri ân giữa thính giả và DJ.',
          ),
          const SizedBox(height: 9),

          // Warm sign-off line paired with embossed crimson-gold wax seal
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Thân mến từ đội ngũ sáng lập,',
                      style: TextStyle(
                        fontFamily: 'BeVietnamPro',
                        fontSize: 10.0,
                        fontStyle: FontStyle.italic,
                        color: _inkMuted.withValues(alpha: 0.92),
                      ),
                    ),
                    const SizedBox(height: 1.5),
                    const Text(
                      'DNK Radio — Ngôi nhà âm nhạc',
                      style: TextStyle(
                        fontFamily: 'Playfair',
                        fontSize: 13.0,
                        fontWeight: FontWeight.w700,
                        color: _inkBody,
                        fontVariations: [FontVariation('wght', 700)],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              const _WaxSealEmblem(size: 38),
            ],
          ),
          const SizedBox(height: 10),

          // Luxury carved burnished-gold CTA button
          Semantics(
            button: true,
            label: 'Bắt đầu khám phá DNK Radio',
            child: GestureDetector(
              onTap: onExplore,
              child: Container(
                height: 42,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(21),
                  gradient: const LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Color(0xFFAA6524),
                      Color(0xFF723A14),
                      Color(0xFF4A220A),
                    ],
                  ),
                  border: Border.all(
                    color: const Color(0xFFF6D584),
                    width: 1.35,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFF4B2409).withValues(alpha: 0.34),
                      blurRadius: 8,
                      offset: const Offset(0, 3),
                    ),
                  ],
                ),
                alignment: Alignment.center,
                child: const Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Bắt đầu khám phá DNK Radio',
                      style: TextStyle(
                        fontFamily: 'BeVietnamPro',
                        fontSize: 13.0,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.2,
                        color: Color(0xFFFFF4D6),
                      ),
                    ),
                    SizedBox(width: 8),
                    _MiniCompassArrow(),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

enum _ScrollIconKind { radio, community, privacy, transparency }

class _ScrollFeatureTile extends StatelessWidget {
  const _ScrollFeatureTile({
    required this.kind,
    required this.title,
    required this.body,
  });

  final _ScrollIconKind kind;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(9, 7, 10, 7),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF7E3).withValues(alpha: 0.56),
        borderRadius: BorderRadius.circular(11),
        border: Border.all(
          color: const Color(0xFF9A6A30).withValues(alpha: 0.30),
          width: 0.9,
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: _AntiqueMedallionIcon(kind: kind),
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontFamily: 'BeVietnamPro',
                    fontSize: 11.6,
                    fontWeight: FontWeight.w800,
                    height: 1.22,
                    color: Color(0xFF2D190A),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  body,
                  style: const TextStyle(
                    fontFamily: 'BeVietnamPro',
                    fontSize: 10.6,
                    fontWeight: FontWeight.w500,
                    height: 1.32,
                    color: Color(0xFF4D311C),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// =============================================================================
// Custom-Painted Carved Wooden Scroll Rollers + Golden Brass Finials
// =============================================================================

class _ScrollRollerBar extends StatelessWidget {
  const _ScrollRollerBar({required this.isTop, required this.rollPhase});

  final bool isTop;
  final double rollPhase;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 26,
      width: double.infinity,
      child: RepaintBoundary(
        child: CustomPaint(
          painter: _ScrollRollerPainter(isTop: isTop, rollPhase: rollPhase),
        ),
      ),
    );
  }
}

class _ScrollRollerPainter extends CustomPainter {
  const _ScrollRollerPainter({required this.isTop, required this.rollPhase});

  final bool isTop;
  final double rollPhase;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final cy = h * 0.5;
    final finialW = 24.0;
    final rodTop = cy - 8.2;
    final rodBot = cy + 8.2;
    final rodRect = Rect.fromLTRB(finialW - 2, rodTop, w - finialW + 2, rodBot);

    // Soft drop shadow cast by wooden roller
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        rodRect.shift(Offset(0, isTop ? 3.0 : 2.0)),
        const Radius.circular(8),
      ),
      Paint()..color = const Color(0xFF130904).withValues(alpha: 0.42),
    );

    // Turned carved walnut/mahogany wooden cylinder shaft
    final sheenShift = math.sin(rollPhase * math.pi * 2.0) * 0.08;
    canvas.drawRRect(
      RRect.fromRectAndRadius(rodRect, const Radius.circular(6)),
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: const [
            Color(0xFF331B0E),
            Color(0xFF7B4A27),
            Color(0xFFB37949),
            Color(0xFF66391C),
            Color(0xFF281308),
          ],
          stops: [
            0.0,
            (0.24 + sheenShift).clamp(0.12, 0.36),
            (0.42 + sheenShift).clamp(0.30, 0.54),
            0.74,
            1.0,
          ],
        ).createShader(rodRect),
    );

    // Subtle carved wood grain lines along the wooden roller
    final grain = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.7
      ..color = const Color(0xFF2A1409).withValues(alpha: 0.34);
    for (final dy in const [-3.5, 0.5, 4.0]) {
      canvas.drawLine(
        Offset(finialW + 4, cy + dy),
        Offset(w - finialW - 4, cy + dy),
        grain,
      );
    }

    // Antique brass collar rings framing where the parchment wraps onto the dowel
    for (final cx in [finialW + 2.0, w - finialW - 2.0]) {
      final collar = Rect.fromCenter(center: Offset(cx, cy), width: 6.5, height: 19.5);
      canvas.drawRRect(
        RRect.fromRectAndRadius(collar, const Radius.circular(3)),
        Paint()
          ..shader = const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Color(0xFF7A4B16),
              Color(0xFFF6D98C),
              Color(0xFFFFF1C4),
              Color(0xFFC28632),
              Color(0xFF5D340C),
            ],
            stops: [0.0, 0.25, 0.44, 0.75, 1.0],
          ).createShader(collar),
      );
    }

    // Ornate sculpted antique-gold finials on left and right ends
    void paintFinial(bool isLeft) {
      final dir = isLeft ? -1.0 : 1.0;
      final baseX = isLeft ? finialW : w - finialW;

      // Turned gold bell collar
      final bell = Rect.fromCenter(
        center: Offset(baseX + dir * 7.5, cy),
        width: 11.5,
        height: 15.0,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(bell, const Radius.circular(4)),
        Paint()
          ..shader = const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Color(0xFF83521A),
              Color(0xFFF4D484),
              Color(0xFFFFF4CC),
              Color(0xFFC48832),
              Color(0xFF5C340B),
            ],
            stops: [0.0, 0.26, 0.44, 0.74, 1.0],
          ).createShader(bell),
      );

      // Decorative spherical end-knob
      final knobCenter = Offset(baseX + dir * 16.0, cy);
      canvas.drawCircle(
        knobCenter,
        6.2,
        Paint()
          ..shader = ui.Gradient.radial(
            knobCenter.translate(-1.8, -2.0),
            8.2,
            const [
              Color(0xFFFFF9DF),
              Color(0xFFEEC468),
              Color(0xFF9F651F),
              Color(0xFF542E0B),
            ],
            const [0.0, 0.38, 0.78, 1.0],
          ),
      );

      // Tiny finial tip bead
      final tipCenter = Offset(baseX + dir * 21.8, cy);
      canvas.drawCircle(
        tipCenter,
        2.3,
        Paint()..color = const Color(0xFFECC164),
      );
    }

    paintFinial(true);
    paintFinial(false);
  }

  @override
  bool shouldRepaint(covariant _ScrollRollerPainter old) =>
      old.isTop != isTop || (old.rollPhase - rollPhase).abs() > 0.005;
}

// =============================================================================
// Custom-Painted Aged Golden Parchment + Deckled Edges + Compass Rose Watermark
// =============================================================================

class _TreasureParchmentPainter extends CustomPainter {
  const _TreasureParchmentPainter({required this.unfurl});

  final double unfurl;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    if (w <= 0 || h <= 0) return;

    // 1. Hand-cut organic deckled parchment silhouette along left & right edges
    final paperPath = Path()..moveTo(2.0, 0);
    paperPath.lineTo(w - 2.0, 0);

    const sideSteps = 18;
    for (var i = 1; i <= sideSteps; i++) {
      final t = i / sideSteps;
      final notch = math.sin(t * math.pi * 7.0 + 0.6) * 2.2 +
          math.cos(t * math.pi * 13.0) * 1.1;
      paperPath.lineTo(w - 2.0 - notch.abs() * 0.9, h * t);
    }
    paperPath.lineTo(2.0, h);
    for (var i = sideSteps - 1; i >= 0; i--) {
      final t = i / sideSteps;
      final notch = math.sin(t * math.pi * 6.0 + 2.1) * 2.2 +
          math.cos(t * math.pi * 11.0 + 1.0) * 1.1;
      paperPath.lineTo(2.0 + notch.abs() * 0.9, h * t);
    }
    paperPath.close();

    // Base warm golden-parchment vellum gradient
    final rect = Offset.zero & size;
    canvas.drawPath(
      paperPath,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color(0xFFE0BA79),
            Color(0xFFF6E3B7),
            Color(0xFFFAF0D1),
            Color(0xFFF3DCAC),
            Color(0xFFDCBA7B),
          ],
          stops: [0.0, 0.14, 0.48, 0.85, 1.0],
        ).createShader(rect),
    );

    canvas.save();
    canvas.clipPath(paperPath);

    // Subtle warm aged edge vignette on left & right sides
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: [
            const Color(0xFF8C5A24).withValues(alpha: 0.24),
            Colors.transparent,
            Colors.transparent,
            const Color(0xFF8C5A24).withValues(alpha: 0.24),
          ],
          stops: const [0.0, 0.08, 0.92, 1.0],
        ).createShader(rect),
    );

    // Soft antique tea-stain parchment aging patches
    for (final patch in [
      (Offset(w * 0.16, h * 0.20), w * 0.34, 0.08),
      (Offset(w * 0.85, h * 0.72), w * 0.38, 0.09),
      (Offset(w * 0.76, h * 0.15), w * 0.26, 0.06),
    ]) {
      canvas.drawCircle(
        patch.$1,
        patch.$2,
        Paint()
          ..shader = ui.Gradient.radial(
            patch.$1,
            patch.$2,
            [
              const Color(0xFF9C6629).withValues(alpha: patch.$3),
              Colors.transparent,
            ],
          ),
      );
    }

    // 2. Subtle Antique Treasure-Map Compass Rose Watermark & Map Arcs
    _paintCompassRoseWatermark(canvas, Offset(w * 0.50, h * 0.52), math.min(w, h) * 0.38);

    // 3. Antique Burnished-Gold Double Filigree Frame & Corner Flourishes
    const pad = 10.0;
    final outerFrame = RRect.fromRectAndRadius(
      Rect.fromLTRB(pad, pad, w - pad, h - pad),
      const Radius.circular(4),
    );
    final innerFrame = RRect.fromRectAndRadius(
      Rect.fromLTRB(pad + 3.5, pad + 3.5, w - pad - 3.5, h - pad - 3.5),
      const Radius.circular(2.5),
    );
    canvas.drawRRect(
      outerFrame,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..color = const Color(0xFF8B5B23).withValues(alpha: 0.48),
    );
    canvas.drawRRect(
      innerFrame,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.65
        ..color = const Color(0xFF8B5B23).withValues(alpha: 0.34),
    );

    // Corner filigree flourishes
    _paintCornerFiligree(canvas, const Offset(pad + 4, pad + 4), 1, 1);
    _paintCornerFiligree(canvas, Offset(w - pad - 4, pad + 4), -1, 1);
    _paintCornerFiligree(canvas, Offset(pad + 4, h - pad - 4), 1, -1);
    _paintCornerFiligree(canvas, Offset(w - pad - 4, h - pad - 4), -1, -1);

    // 4. Curved shadow bands at top & bottom where parchment wraps around rollers
    canvas.drawRect(
      Rect.fromLTWH(0, 0, w, 16),
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            const Color(0xFF43240C).withValues(alpha: 0.34),
            Colors.transparent,
          ],
        ).createShader(Rect.fromLTWH(0, 0, w, 16)),
    );
    canvas.drawRect(
      Rect.fromLTWH(0, h - 16, w, 16),
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.bottomCenter,
          end: Alignment.topCenter,
          colors: [
            const Color(0xFF43240C).withValues(alpha: 0.32),
            Colors.transparent,
          ],
        ).createShader(Rect.fromLTWH(0, h - 16, w, 16)),
    );

    canvas.restore();

    // Crisp sepia deckled perimeter stroke
    canvas.drawPath(
      paperPath,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0
        ..color = const Color(0xFF7B4C1D).withValues(alpha: 0.45),
    );
  }

  void _paintCompassRoseWatermark(Canvas canvas, Offset center, double radius) {
    final ringPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.85
      ..color = const Color(0xFF7D5222).withValues(alpha: 0.11);
    canvas.drawCircle(center, radius, ringPaint);
    canvas.drawCircle(center, radius * 0.88, ringPaint..strokeWidth = 0.55);
    canvas.drawCircle(center, radius * 0.24, ringPaint);

    // Subtle vintage nautical compass ticks around ring
    for (var i = 0; i < 24; i++) {
      final a = i * math.pi * 2.0 / 24.0;
      final r0 = radius * (i % 6 == 0 ? 0.80 : 0.88);
      canvas.drawLine(
        center + Offset(math.cos(a) * r0, math.sin(a) * r0),
        center + Offset(math.cos(a) * radius, math.sin(a) * radius),
        ringPaint,
      );
    }

    // 8-point nautical compass star
    final starDark = Paint()..color = const Color(0xFF7D5222).withValues(alpha: 0.09);
    final starLight = Paint()..color = const Color(0xFFA87638).withValues(alpha: 0.055);
    for (var i = 0; i < 8; i++) {
      final isCardinal = i.isEven;
      final a = i * math.pi / 4.0;
      final tipLen = radius * (isCardinal ? 0.94 : 0.64);
      final shoulderLen = radius * 0.18;
      final tip = center + Offset(math.cos(a) * tipLen, math.sin(a) * tipLen);
      final left = center + Offset(math.cos(a - 0.36) * shoulderLen, math.sin(a - 0.36) * shoulderLen);
      final right = center + Offset(math.cos(a + 0.36) * shoulderLen, math.sin(a + 0.36) * shoulderLen);

      canvas.drawPath(
        Path()
          ..moveTo(center.dx, center.dy)
          ..lineTo(left.dx, left.dy)
          ..lineTo(tip.dx, tip.dy)
          ..close(),
        starDark,
      );
      canvas.drawPath(
        Path()
          ..moveTo(center.dx, center.dy)
          ..lineTo(tip.dx, tip.dy)
          ..lineTo(right.dx, right.dy)
          ..close(),
        starLight,
      );
    }

    // Faint dotted antique treasure-map path sweeping softly across canvas
    final dotPaint = Paint()..color = const Color(0xFF7D5222).withValues(alpha: 0.12);
    for (var i = 0; i < 16; i++) {
      final t = i / 15.0;
      final px = center.dx - radius * 1.15 + t * radius * 2.3;
      final py = center.dy + math.sin(t * math.pi * 2.0 + 0.6) * radius * 0.42;
      canvas.drawCircle(Offset(px, py), 1.3, dotPaint);
    }
  }

  void _paintCornerFiligree(Canvas canvas, Offset corner, double sx, double sy) {
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.1
      ..strokeCap = StrokeCap.round
      ..color = const Color(0xFF8B5B23).withValues(alpha: 0.56);

    canvas.save();
    canvas.translate(corner.dx, corner.dy);
    canvas.scale(sx, sy);

    canvas.drawPath(
      Path()
        ..moveTo(0, 14)
        ..quadraticBezierTo(2, 2, 14, 0),
      p,
    );
    canvas.drawCircle(const Offset(5.5, 5.5), 1.6, Paint()..color = const Color(0xFF8B5B23).withValues(alpha: 0.52));
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _TreasureParchmentPainter old) =>
      (old.unfurl - unfurl).abs() > 0.01;
}

// =============================================================================
// Custom-Painted Antique Medallion Icons, Compass Divider & Crimson Wax Seal
// =============================================================================

class _CompassDivider extends StatelessWidget {
  const _CompassDivider();

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 12,
      child: CustomPaint(
        painter: _CompassDividerPainter(),
        child: const SizedBox.expand(),
      ),
    );
  }
}

class _CompassDividerPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final cy = size.height * 0.5;
    final cx = size.width * 0.5;
    final linePaint = Paint()
      ..strokeWidth = 1.0
      ..shader = LinearGradient(
        colors: [
          Colors.transparent,
          const Color(0xFF9C692A).withValues(alpha: 0.65),
          Colors.transparent,
        ],
      ).createShader(Offset.zero & size);
    canvas.drawLine(Offset(14, cy), Offset(cx - 10, cy), linePaint);
    canvas.drawLine(Offset(cx + 10, cy), Offset(size.width - 14, cy), linePaint);

    final diamond = Path()
      ..moveTo(cx, cy - 4.2)
      ..lineTo(cx + 5.2, cy)
      ..lineTo(cx, cy + 4.2)
      ..lineTo(cx - 5.2, cy)
      ..close();
    canvas.drawPath(diamond, Paint()..color = const Color(0xFF9C692A));
    canvas.drawCircle(Offset(cx, cy), 1.4, Paint()..color = const Color(0xFFFFF0C4));
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _AntiqueMedallionIcon extends StatelessWidget {
  const _AntiqueMedallionIcon({required this.kind});

  final _ScrollIconKind kind;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 28,
      height: 28,
      child: CustomPaint(
        painter: _AntiqueMedallionPainter(kind: kind),
      ),
    );
  }
}

class _AntiqueMedallionPainter extends CustomPainter {
  const _AntiqueMedallionPainter({required this.kind});

  final _ScrollIconKind kind;

  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width * 0.5, size.height * 0.5);
    final r = size.width * 0.48;

    // Warm burnished-gold medallion circle
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF9D5E22), Color(0xFF6B3912)],
        ).createShader(Rect.fromCircle(center: c, radius: r)),
    );
    canvas.drawCircle(
      c,
      r - 1.2,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.9
        ..color = const Color(0xFFF7D78C).withValues(alpha: 0.72),
    );

    final glyph = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.65
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = const Color(0xFFFFF3D4);
    final glyphFill = Paint()..color = const Color(0xFFFFF3D4);

    switch (kind) {
      case _ScrollIconKind.radio:
        // Microphone capsule + broadcast sound waves
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(center: c.translate(0, -1.5), width: 5.2, height: 8.6),
            const Radius.circular(2.6),
          ),
          glyphFill,
        );
        canvas.drawArc(
          Rect.fromCenter(center: c.translate(0, -1.0), width: 10.6, height: 10.2),
          0.15,
          math.pi - 0.30,
          false,
          glyph..strokeWidth = 1.45,
        );
        canvas.drawLine(c.translate(0, 4.4), c.translate(0, 7.2), glyph);
        canvas.drawLine(c.translate(-2.8, 7.2), c.translate(2.8, 7.2), glyph);

      case _ScrollIconKind.community:
        // Connected social sparkle & twin circles
        canvas.drawCircle(c.translate(-3.4, -2.6), 2.5, glyphFill);
        canvas.drawCircle(c.translate(3.6, -1.6), 2.0, glyphFill);
        canvas.drawArc(
          Rect.fromCenter(center: c.translate(-3.4, 5.4), width: 9.4, height: 7.4),
          math.pi,
          math.pi,
          false,
          glyph..strokeWidth = 1.55,
        );
        canvas.drawArc(
          Rect.fromCenter(center: c.translate(3.8, 5.4), width: 7.8, height: 6.4),
          math.pi + 0.25,
          math.pi - 0.35,
          false,
          glyph..strokeWidth = 1.4,
        );

      case _ScrollIconKind.privacy:
        // Shield with keyhole / lock crest
        final shield = Path()
          ..moveTo(c.dx, c.dy - 7.4)
          ..lineTo(c.dx + 6.4, c.dy - 4.8)
          ..quadraticBezierTo(c.dx + 6.2, c.dy + 3.2, c.dx, c.dy + 7.4)
          ..quadraticBezierTo(c.dx - 6.2, c.dy + 3.2, c.dx - 6.4, c.dy - 4.8)
          ..close();
        canvas.drawPath(shield, glyph..strokeWidth = 1.5);
        canvas.drawCircle(c.translate(0, -1.0), 1.8, glyphFill);
        canvas.drawLine(c.translate(0, 0.4), c.translate(0, 3.2), glyph..strokeWidth = 1.6);

      case _ScrollIconKind.transparency:
        // Radiant heart nestled in open laurel sparkles
        final heart = Path()
          ..moveTo(c.dx, c.dy + 5.8)
          ..cubicTo(c.dx - 7.6, c.dy + 1.2, c.dx - 7.4, c.dy - 5.4, c.dx - 3.2, c.dy - 5.4)
          ..cubicTo(c.dx - 1.2, c.dy - 5.4, c.dx, c.dy - 3.8, c.dx, c.dy - 2.6)
          ..cubicTo(c.dx, c.dy - 3.8, c.dx + 1.2, c.dy - 5.4, c.dx + 3.2, c.dy - 5.4)
          ..cubicTo(c.dx + 7.4, c.dy - 5.4, c.dx + 7.6, c.dy + 1.2, c.dx, c.dy + 5.8)
          ..close();
        canvas.drawPath(heart, glyphFill);
    }
  }

  @override
  bool shouldRepaint(covariant _AntiqueMedallionPainter old) => old.kind != kind;
}

class _WaxSealEmblem extends StatelessWidget {
  const _WaxSealEmblem({required this.size});

  final double size;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(painter: _WaxSealPainter()),
    );
  }
}

class _WaxSealPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width * 0.5, size.height * 0.5);
    final r = size.width * 0.46;

    // Organic melted wax wavy silhouette
    final wax = Path();
    const pts = 24;
    for (var i = 0; i <= pts; i++) {
      final a = i * math.pi * 2.0 / pts;
      final wobble = 1.0 + 0.075 * math.sin(a * 5.0 + 0.5) + 0.04 * math.cos(a * 9.0);
      final p = c + Offset(math.cos(a) * r * wobble, math.sin(a) * r * wobble);
      if (i == 0) {
        wax.moveTo(p.dx, p.dy);
      } else {
        wax.lineTo(p.dx, p.dy);
      }
    }
    wax.close();

    // Soft cast shadow under wax seal
    canvas.drawPath(
      wax.shift(const Offset(1.2, 2.0)),
      Paint()..color = const Color(0xFF3A1A09).withValues(alpha: 0.34),
    );

    // Rich crimson-amber antique sealing wax gradient
    canvas.drawPath(
      wax,
      Paint()
        ..shader = ui.Gradient.radial(
          c.translate(-r * 0.25, -r * 0.28),
          r * 1.45,
          const [
            Color(0xFFD6453C),
            Color(0xFFA62226),
            Color(0xFF6B1218),
          ],
          const [0.0, 0.55, 1.0],
        ),
    );

    // Embossed inner wax rim + golden stamped compass star
    canvas.drawCircle(
      c,
      r * 0.72,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.3
        ..color = const Color(0xFFF3C66F).withValues(alpha: 0.85),
    );
    canvas.drawCircle(
      c,
      r * 0.62,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.65
        ..color = const Color(0xFF560E14).withValues(alpha: 0.65),
    );

    // Stamped 4-point golden star emblem in center of wax seal
    final star = Path();
    for (var i = 0; i < 8; i++) {
      final a = i * math.pi / 4.0 - math.pi / 2.0;
      final rad = i.isEven ? r * 0.44 : r * 0.16;
      final pt = c + Offset(math.cos(a) * rad, math.sin(a) * rad);
      if (i == 0) {
        star.moveTo(pt.dx, pt.dy);
      } else {
        star.lineTo(pt.dx, pt.dy);
      }
    }
    star.close();
    canvas.drawPath(
      star,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFFFFF2BC), Color(0xFFE3A844)],
        ).createShader(Rect.fromCircle(center: c, radius: r * 0.5)),
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _MiniCompassArrow extends StatelessWidget {
  const _MiniCompassArrow();

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 14,
      height: 14,
      child: CustomPaint(painter: _MiniCompassArrowPainter()),
    );
  }
}

class _MiniCompassArrowPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = const Color(0xFFFFE59E);
    final cy = size.height * 0.5;
    canvas.drawLine(Offset(1.5, cy), Offset(size.width - 2.0, cy), p);
    canvas.drawPath(
      Path()
        ..moveTo(size.width - 6.0, cy - 3.8)
        ..lineTo(size.width - 1.8, cy)
        ..lineTo(size.width - 6.0, cy + 3.8),
      p,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
