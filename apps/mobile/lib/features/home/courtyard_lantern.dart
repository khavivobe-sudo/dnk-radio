import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/models/models.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/common.dart';
import '../common/motion.dart';

/// Length of the hanging cord above a lantern body, in logical pixels.
const double kLanternCord = 34;

/// A paper lantern that carries one live room.
///
/// The paper is lit when the room is live and its inner glow grows with the
/// number of real listeners ([warmth] 0…1). Painted with one `CustomPainter`
/// whose gradients are pre-built at construction time, so a swaying lantern
/// never allocates during `paint`.
class MoonLantern extends StatelessWidget {
  const MoonLantern({
    super.key,
    required this.bodySize,
    required this.lit,
    this.warmth = 0.5,
    this.seed = 0,
  });

  final double bodySize;
  final bool lit;
  final double warmth;
  final int seed;

  @override
  Widget build(BuildContext context) {
    final height = kLanternCord + bodySize * 1.18;
    return SizedBox(
      width: bodySize,
      height: height,
      child: CustomPaint(
        painter: _LanternPainter(
          bodySize: bodySize,
          lit: lit,
          warmth: warmth.clamp(0.0, 1.0),
          seed: seed,
        ),
        child: const SizedBox.expand(),
      ),
    );
  }
}

class _LanternPainter extends CustomPainter {
  _LanternPainter({
    required this.bodySize,
    required this.lit,
    required this.warmth,
    required this.seed,
  }) {
    final w = bodySize;
    final bodyTop = kLanternCord;
    final bodyHeight = w * 1.12;
    _bodyTop = bodyTop;
    _bodyBottom = bodyTop + bodyHeight;
    _cx = w / 2;
    _bodyRect = Rect.fromLTWH(0, bodyTop, w, bodyHeight);

    _paperShader = LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: lit
          ? const [Color(0xFFFFECB8), Color(0xFFF0C076), Color(0xFFC98A46)]
          : const [Color(0xFF4E4256), Color(0xFF3A3143), Color(0xFF2A2333)],
      stops: const [0.0, 0.5, 1.0],
    ).createShader(_bodyRect);

    _glowShader =
        RadialGradient(
          colors: [
            DnkColors.goldGlow.withValues(
              alpha: (lit ? 0.34 : 0.05) * (0.5 + warmth),
            ),
            DnkColors.copper.withValues(
              alpha: (lit ? 0.12 : 0.02) * (0.4 + warmth),
            ),
            const Color(0x00000000),
          ],
          stops: const [0.0, 0.45, 1.0],
        ).createShader(
          Rect.fromCircle(
            center: Offset(_cx, bodyTop + bodyHeight * 0.55),
            radius: w * (1.05 + 0.5 * warmth),
          ),
        );

    _ribPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(0.7, w * 0.012)
      ..color = lit ? const Color(0x335A2E12) : const Color(0x22000000);
    _capPaint = Paint()..color = const Color(0xFF2A2019);
    _capLight = Paint()..color = const Color(0xFF4B3726);
    _cordPaint = Paint()
      ..strokeWidth = math.max(1.0, w * 0.022)
      ..color = const Color(0xFF241B14);
    _tasselPaint = Paint()
      ..color = lit ? const Color(0xFFD9A652) : const Color(0xFF6B5B66);
    _glowCenter = Offset(_cx, bodyTop + bodyHeight * 0.55);
    _glowRadius = w * (1.05 + 0.5 * warmth);
    _glowPaint = Paint()
      ..blendMode = BlendMode.plus
      ..shader = _glowShader;
    _coreCenter = Offset(_cx, _bodyTop + bodyHeight * 0.62);
    _coreRadius = w * 0.34;
    _corePaint = Paint()
      ..blendMode = BlendMode.plus
      ..shader = RadialGradient(
        colors: [
          const Color(0xFFFFF6DA).withValues(alpha: 0.55 + 0.35 * warmth),
          DnkColors.goldGlow.withValues(alpha: 0.18 + 0.16 * warmth),
          const Color(0x00000000),
        ],
      ).createShader(Rect.fromCircle(center: _coreCenter, radius: _coreRadius));
  }

  final double bodySize;
  final bool lit;
  final double warmth;
  final int seed;

  late final double _bodyTop;
  late final double _bodyBottom;
  late final double _cx;
  late final Rect _bodyRect;
  late final Shader _paperShader;
  late final Shader _glowShader;
  late final Paint _ribPaint;
  late final Paint _capPaint;
  late final Paint _capLight;
  late final Paint _cordPaint;
  late final Paint _tasselPaint;
  late final Paint _corePaint;
  late final Paint _glowPaint;
  late final Offset _glowCenter;
  late final double _glowRadius;
  late final Offset _coreCenter;
  late final double _coreRadius;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final bodyHeight = _bodyBottom - _bodyTop;
    final rTop = w * 0.27;
    final rMax = w * 0.47;
    final rBot = w * 0.23;

    // cord
    canvas.drawLine(Offset(_cx, 0), Offset(_cx, _bodyTop + 1), _cordPaint);

    // outer bloom — one soft circle of warm light on the wall behind
    canvas.save();
    canvas.translate(_glowCenter.dx, _glowCenter.dy);
    canvas.drawCircle(Offset.zero, _glowRadius, _glowPaint);
    canvas.restore();

    // paper body
    final body = Path()
      ..moveTo(_cx - rTop, _bodyTop)
      ..cubicTo(
        _cx - rMax,
        _bodyTop + bodyHeight * 0.16,
        _cx - rMax,
        _bodyBottom - bodyHeight * 0.16,
        _cx - rBot,
        _bodyBottom,
      )
      ..lineTo(_cx + rBot, _bodyBottom)
      ..cubicTo(
        _cx + rMax,
        _bodyBottom - bodyHeight * 0.16,
        _cx + rMax,
        _bodyTop + bodyHeight * 0.16,
        _cx + rTop,
        _bodyTop,
      )
      ..close();
    canvas.drawPath(body, Paint()..shader = _paperShader);

    // paper ribs
    for (var i = 1; i <= 4; i++) {
      final t = i / 5;
      final rib = Path()
        ..moveTo(_cx - rTop + (2 * rTop) * t, _bodyTop + 1)
        ..cubicTo(
          _cx - rMax + (2 * rMax) * t,
          _bodyTop + bodyHeight * 0.3,
          _cx - rMax + (2 * rMax) * t,
          _bodyBottom - bodyHeight * 0.3,
          _cx - rBot + (2 * rBot) * t,
          _bodyBottom - 1,
        );
      canvas.drawPath(rib, _ribPaint);
    }

    // brass caps
    final capW = w * 0.28;
    final capH = math.max(3.0, bodyHeight * 0.055);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset(_cx, _bodyTop + capH * 0.4),
          width: capW,
          height: capH,
        ),
        Radius.circular(capH * 0.4),
      ),
      _capPaint,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset(_cx, _bodyBottom - capH * 0.4),
          width: capW,
          height: capH,
        ),
        Radius.circular(capH * 0.4),
      ),
      _capPaint,
    );
    canvas.drawLine(
      Offset(_cx - capW * 0.45, _bodyTop + capH * 0.18),
      Offset(_cx + capW * 0.45, _bodyTop + capH * 0.18),
      _capLight..strokeWidth = 0.8,
    );

    // tassel
    final tasselTop = _bodyBottom + capH * 0.5;
    canvas.drawLine(
      Offset(_cx, tasselTop),
      Offset(_cx, tasselTop + w * 0.12),
      _cordPaint,
    );
    canvas.drawPath(
      Path()
        ..moveTo(_cx, tasselTop + w * 0.12)
        ..lineTo(_cx + w * 0.035, tasselTop + w * 0.18)
        ..lineTo(_cx, tasselTop + w * 0.26)
        ..lineTo(_cx - w * 0.035, tasselTop + w * 0.18)
        ..close(),
      _tasselPaint,
    );

    // warm core
    if (lit) {
      canvas.save();
      canvas.translate(_coreCenter.dx, _coreCenter.dy);
      canvas.drawCircle(Offset.zero, _coreRadius, _corePaint);
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _LanternPainter old) =>
      old.bodySize != bodySize ||
      old.lit != lit ||
      old.warmth != warmth ||
      old.seed != seed;
}

/// Small brass rank medallion shown on the top-3 lanterns.
class RankRibbon extends StatelessWidget {
  const RankRibbon({super.key, required this.rank, this.size = 18});

  final int rank;
  final double size;

  static const List<Color> _gold = [Color(0xFFFFE7B0), DnkColors.gold];
  static const List<Color> _silver = [Color(0xFFE7ECF3), Color(0xFF9FB0C4)];
  static const List<Color> _bronze = [Color(0xFFE7B48A), Color(0xFFA96B3C)];

  @override
  Widget build(BuildContext context) {
    final gradient = rank == 1 ? _gold : (rank == 2 ? _silver : _bronze);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(colors: gradient),
        border: Border.all(color: const Color(0xCC08060A), width: 1.2),
        boxShadow: rank == 1
            ? [
                BoxShadow(
                  color: DnkColors.gold.withValues(alpha: 0.45),
                  blurRadius: 8,
                ),
              ]
            : null,
      ),
      alignment: Alignment.center,
      child: Text(
        '$rank',
        style: TextStyle(
          fontFamily: 'BeVietnamPro',
          fontSize: size * 0.52,
          fontWeight: FontWeight.w800,
          color: const Color(0xFF2A1B05),
          height: 1.0,
        ),
      ),
    );
  }
}

/// The legible plaque that hangs under each lantern.
///
/// One line of room title plus one line of “DJ · N nghe” — deliberately small,
/// but at 390 dp it is the only place the truth of every room is written.
class LanternLabel extends StatelessWidget {
  const LanternLabel({
    super.key,
    required this.room,
    required this.width,
    this.rank,
    this.featured = false,
  });

  final Room room;
  final double width;
  final int? rank;
  final bool featured;

  @override
  Widget build(BuildContext context) {
    final dj = room.dj?.displayName ?? 'DJ';
    return Container(
      width: width,
      padding: EdgeInsets.fromLTRB(
        featured ? 9 : 7,
        featured ? 6 : 4.5,
        featured ? 9 : 7,
        featured ? 6 : 4.5,
      ),
      decoration: BoxDecoration(
        color: const Color(0xC708060A),
        borderRadius: BorderRadius.circular(featured ? 10 : 8),
        border: Border.all(color: DnkColors.gold.withValues(alpha: 0.22)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.35),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            room.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: 'BeVietnamPro',
              fontSize: featured ? 12.5 : 11.5,
              fontWeight: FontWeight.w600,
              height: 1.2,
              letterSpacing: -0.15,
              color: DnkColors.textPrimary,
              shadows: const [
                Shadow(
                  color: Color(0xAA000000),
                  blurRadius: 6,
                  offset: Offset(0, 1),
                ),
              ],
            ),
          ),
          SizedBox(height: featured ? 3 : 2),
          Row(
            children: [
              if (rank != null && rank! <= 3) ...[
                RankRibbon(rank: rank!, size: featured ? 15 : 13),
                const SizedBox(width: 4),
              ],
              // Expanded (not Flexible): a loose fit lets the DJ name keep its
              // intrinsic width and push the listener count off the label on
              // narrow slots. Tight fit forces the ellipsis instead.
              Expanded(
                child: Text(
                  dj,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: 'BeVietnamPro',
                    fontSize: featured ? 10 : 9.5,
                    fontWeight: FontWeight.w500,
                    height: 1.2,
                    color: DnkColors.textSecondary,
                  ),
                ),
              ),
              const SizedBox(width: 4),
              Icon(
                Icons.person_rounded,
                size: featured ? 10 : 9,
                color: DnkColors.gold.withValues(alpha: 0.8),
              ),
              const SizedBox(width: 2),
              Text(
                formatCount(room.listenerCount),
                style: TextStyle(
                  fontFamily: 'BeVietnamPro',
                  fontSize: featured ? 10 : 9.5,
                  fontWeight: FontWeight.w700,
                  height: 1.2,
                  color: DnkColors.goldBright,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Floating peek card shown when a lantern is long-pressed: a bigger version
/// of the truth inside the lantern (title, DJ, listeners, live time).
class LanternPeekCard extends StatelessWidget {
  const LanternPeekCard({
    super.key,
    required this.room,
    required this.avatarUrl,
    required this.onEnter,
    this.width = 252,
  });

  final Room room;
  final String? avatarUrl;
  final VoidCallback onEnter;
  final double width;

  @override
  Widget build(BuildContext context) {
    final dj = room.dj;
    return Material(
      color: Colors.transparent,
      child: Container(
        width: width,
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        decoration: BoxDecoration(
          color: const Color(0xF20D0A12),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: DnkColors.gold.withValues(alpha: 0.34)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.5),
              blurRadius: 22,
              offset: const Offset(0, 10),
            ),
            BoxShadow(
              color: DnkColors.gold.withValues(alpha: 0.10),
              blurRadius: 30,
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                DnkAvatar(
                  imageUrl: avatarUrl,
                  initials: dj?.initials ?? 'DJ',
                  size: 30,
                  borderColor: DnkColors.gold.withValues(alpha: 0.55),
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        room.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontFamily: 'BeVietnamPro',
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          height: 1.25,
                          color: DnkColors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        dj?.displayName ?? 'DJ',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontFamily: 'BeVietnamPro',
                          fontSize: 10.5,
                          color: DnkColors.textTertiary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                _PeekStat(
                  icon: Icons.person_rounded,
                  value: '${formatCount(room.listenerCount)} nghe',
                ),
                const SizedBox(width: 10),
                _PeekStat(
                  icon: Icons.favorite_rounded,
                  value: formatCount(room.likeTotal),
                  color: DnkColors.heart,
                ),
                const SizedBox(width: 10),
                _PeekStat(
                  icon: Icons.timelapse_rounded,
                  value: formatElapsed(room.startedAt),
                  color: DnkColors.gold,
                ),
              ],
            ),
            if ((room.topic ?? '').isNotEmpty) ...[
              const SizedBox(height: 9),
              Row(
                children: [
                  Icon(
                    Icons.tag_rounded,
                    size: 12,
                    color: DnkColors.gold.withValues(alpha: 0.8),
                  ),
                  const SizedBox(width: 4),
                  Flexible(
                    child: Text(
                      room.topic!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontFamily: 'BeVietnamPro',
                        fontSize: 10.5,
                        color: DnkColors.textSecondary,
                      ),
                    ),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 11),
            Row(
              children: [
                Expanded(
                  child: PressableScale(
                    onTap: onEnter,
                    scale: 0.97,
                    child: Container(
                      height: 34,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        gradient: DnkColors.goldSheen,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Text(
                        'Bước vào phòng',
                        style: TextStyle(
                          fontFamily: 'BeVietnamPro',
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: DnkColors.textOnGold,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _PeekStat extends StatelessWidget {
  const _PeekStat({required this.icon, required this.value, this.color});

  final IconData icon;
  final String value;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 12, color: color ?? DnkColors.textTertiary),
        const SizedBox(width: 3),
        Text(
          value,
          style: TextStyle(
            fontFamily: 'BeVietnamPro',
            fontSize: 10.5,
            fontWeight: FontWeight.w600,
            color: color ?? DnkColors.textSecondary,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }
}
