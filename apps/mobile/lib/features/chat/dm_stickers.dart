import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/widgets/motion_kit.dart';
import 'dm_api.dart';
import 'dm_models.dart';

/// Where a sticker is drawn from (v3.5.0 R1).
///
/// The server only sends an id: the art itself is bundled with the app. Ids are
/// grouped into three families so each one gets a distinct, recognizable
/// silhouette instead of 18 identical smileys — a sticker that looks the same
/// as every other one defeats the point of sending a sticker.
enum _StickerFamily {
  /// Round face with expressive eyes (cảm xúc).
  face,

  /// Heart / creature shapes (đáng yêu).
  cute,

  /// Symbolic badges (phong cách).
  badge,
}

_StickerFamily _familyOf(String id) {
  switch (id) {
    case 'vui_ve':
    case 'cuoi_ngat':
    case 'khoc_vo':
    case 'tuc_gian':
    case 'ngai_ngung':
    case 'ngac_nhien':
      return _StickerFamily.face;
    case 'yeu_thuong':
    case 'om_ap':
    case 'hon_gio':
    case 'tim_rong':
    case 'meo_con':
    case 'gau_bong':
      return _StickerFamily.cute;
    default:
      return _StickerFamily.badge;
  }
}

Color _accentFor(String id) {
  // Stable per-id hue so a sticker always has the same colour way.
  const palette = <Color>[
    DnkColors.goldBright,
    DnkColors.lotus,
    DnkColors.jade,
    DnkColors.moon,
    DnkColors.heart,
    DnkColors.warning,
  ];
  var hash = 0;
  for (final unit in id.codeUnits) {
    hash = (hash * 31 + unit) & 0x7FFFFFFF;
  }
  return palette[hash % palette.length];
}

/// Paints one sticker at [size] logical pixels.
///
/// Deliberately pure CustomPainter art (no sprites, no network): a sticker must
/// render instantly, offline, on every platform. The emoji fallback is drawn as
/// text on top when the platform font has it, so the art never looks empty.
class DmStickerArt extends StatelessWidget {
  const DmStickerArt({
    super.key,
    required this.stickerId,
    this.emoji,
    this.size = 132,
  });

  final String stickerId;
  final String? emoji;
  final double size;

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return RepaintBoundary(
      child: SizedBox(
        width: size,
        height: size,
        child: Stack(
          alignment: Alignment.center,
          children: [
            CustomPaint(
              size: Size.square(size),
              painter: _StickerPainter(
                family: _familyOf(stickerId),
                accent: _accentFor(stickerId),
              ),
            ),
            // The emoji is the same glyph the server stores as the fallback
            // text, so web/desktop and mobile agree on what was sent.
            if ((emoji ?? '').isNotEmpty)
              Text(
                emoji!,
                style: TextStyle(
                  fontSize: size * (reduceMotion ? 0.40 : 0.36),
                  height: 1,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _StickerPainter extends CustomPainter {
  _StickerPainter({required this.family, required this.accent});

  final _StickerFamily family;
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.shortestSide * 0.42;

    // Soft outer glow so the sticker lifts off the chat background.
    final glow = Paint()
      ..shader = RadialGradient(
        colors: [accent.withValues(alpha: 0.34), accent.withValues(alpha: 0)],
      ).createShader(Rect.fromCircle(center: center, radius: radius * 1.6));
    canvas.drawCircle(center, radius * 1.55, glow);

    switch (family) {
      case _StickerFamily.face:
        _paintFace(canvas, center, radius);
        break;
      case _StickerFamily.cute:
        _paintCute(canvas, center, radius);
        break;
      case _StickerFamily.badge:
        _paintBadge(canvas, center, radius);
        break;
    }
  }

  void _paintFace(Canvas canvas, Offset center, double radius) {
    final fill = Paint()
      ..shader = RadialGradient(
        colors: [accent.withValues(alpha: 0.95), accent.withValues(alpha: 0.55)],
        center: const Alignment(-0.3, -0.35),
      ).createShader(Rect.fromCircle(center: center, radius: radius));
    canvas.drawCircle(center, radius, fill);

    final rim = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = radius * 0.075
      ..color = Colors.white.withValues(alpha: 0.42);
    canvas.drawCircle(center, radius * 0.96, rim);

    // Highlight arc (upper-left) — reads as a glossy ceramic finish.
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius * 0.74),
      math.pi * 1.05,
      math.pi * 0.55,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = radius * 0.09
        ..strokeCap = StrokeCap.round
        ..color = Colors.white.withValues(alpha: 0.30),
    );
  }

  void _paintCute(Canvas canvas, Offset center, double radius) {
    final path = Path();
    // Rounded heart: two lobes + a soft point, drawn with cubics so the
    // silhouette stays smooth at every size.
    path.moveTo(center.dx, center.dy + radius * 0.92);
    path.cubicTo(
      center.dx - radius * 1.42,
      center.dy - radius * 0.10,
      center.dx - radius * 0.62,
      center.dy - radius * 1.16,
      center.dx,
      center.dy - radius * 0.44,
    );
    path.cubicTo(
      center.dx + radius * 0.62,
      center.dy - radius * 1.16,
      center.dx + radius * 1.42,
      center.dy - radius * 0.10,
      center.dx,
      center.dy + radius * 0.92,
    );
    path.close();

    final fill = Paint()
      ..shader = RadialGradient(
        colors: [accent.withValues(alpha: 0.98), accent.withValues(alpha: 0.52)],
        center: const Alignment(-0.35, -0.4),
      ).createShader(Rect.fromCircle(center: center, radius: radius));
    canvas.drawPath(path, fill);

    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = radius * 0.07
        ..color = Colors.white.withValues(alpha: 0.40),
    );
  }

  void _paintBadge(Canvas canvas, Offset center, double radius) {
    // Six-point rosette: two rotated triangles, golden-ratio offset for depth.
    final outer = _polygon(center, radius, 6, offset: -math.pi / 2);
    final inner = _polygon(center, radius * 0.58, 6, offset: -math.pi / 6);

    canvas.drawPath(
      outer,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [accent.withValues(alpha: 0.98), accent.withValues(alpha: 0.48)],
        ).createShader(Rect.fromCircle(center: center, radius: radius)),
    );
    canvas.drawPath(
      inner,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = radius * 0.07
        ..color = Colors.white.withValues(alpha: 0.46),
    );
    canvas.drawCircle(center, radius * 0.20, Paint()..color = Colors.white.withValues(alpha: 0.34));
  }

  Path _polygon(Offset center, double radius, int sides, {double offset = 0}) {
    final path = Path();
    for (var index = 0; index < sides; index += 1) {
      final angle = offset + (math.pi * 2 * index) / sides;
      final point = Offset(
        center.dx + radius * math.cos(angle),
        center.dy + radius * math.sin(angle),
      );
      if (index == 0) {
        path.moveTo(point.dx, point.dy);
      } else {
        path.lineTo(point.dx, point.dy);
      }
    }
    path.close();
    return path;
  }

  @override
  bool shouldRepaint(_StickerPainter oldDelegate) =>
      oldDelegate.family != family || oldDelegate.accent != accent;
}

/// Opens the sticker picker and resolves with the picked sticker id.
Future<String?> showDmStickerPicker(
  BuildContext context, {
  required DmApi api,
}) {
  return showModalBottomSheet<String>(
    context: context,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withValues(alpha: 0.66),
    isScrollControlled: true,
    builder: (_) => _StickerPickerSheet(api: api),
  );
}

class _StickerPickerSheet extends StatefulWidget {
  const _StickerPickerSheet({required this.api});

  final DmApi api;

  @override
  State<_StickerPickerSheet> createState() => _StickerPickerSheetState();
}

class _StickerPickerSheetState extends State<_StickerPickerSheet>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs;
  List<DmStickerPack> _packs = const [];
  bool _loading = true;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: 1, vsync: this);
    _load();
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final packs = await widget.api.stickerPacks();
      if (!mounted) return;
      // Re-create the controller only when the pack count actually changes,
      // otherwise TabController.dispose would race the rebuild.
      if (_tabs.length != packs.length && packs.isNotEmpty) {
        _tabs.dispose();
        _tabs = TabController(length: packs.length, vsync: this);
      }
      setState(() {
        _packs = packs;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final height = MediaQuery.sizeOf(context).height * 0.52;
    return Container(
      height: height,
      decoration: const BoxDecoration(
        color: DnkColors.surface,
        borderRadius: BorderRadius.vertical(top: Radius.circular(DnkRadius.xl)),
        border: Border(top: BorderSide(color: DnkColors.border)),
      ),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 14, 10, 6),
            child: Row(
              children: [
                const Icon(
                  Icons.emoji_emotions_rounded,
                  size: 18,
                  color: DnkColors.goldBright,
                ),
                const SizedBox(width: 9),
                const Expanded(
                  child: Text(
                    'Nhãn dán',
                    style: TextStyle(
                      fontFamily: 'BeVietnamPro',
                      fontSize: 15.5,
                      fontWeight: FontWeight.w700,
                      color: DnkColors.textPrimary,
                    ),
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(
                    Icons.close_rounded,
                    size: 20,
                    color: DnkColors.textTertiary,
                  ),
                  tooltip: 'Đóng',
                ),
              ],
            ),
          ),
          if (_loading)
            // Stickers are a grid of tiles, so the skeleton is a grid of tiles.
            const Expanded(
              child: Padding(
                padding: EdgeInsets.fromLTRB(14, 8, 14, 4),
                child: ShimmerGrid(count: 8, crossAxisCount: 4, aspectRatio: 1),
              ),
            )
          else if (_error != null)
            Expanded(
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text(
                      'Không tải được nhãn dán',
                      style: TextStyle(
                        fontFamily: 'BeVietnamPro',
                        fontSize: 13,
                        color: DnkColors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextButton(
                      onPressed: _load,
                      child: const Text('Thử lại'),
                    ),
                  ],
                ),
              ),
            )
          else ...[
            if (_packs.length > 1)
              TabBar(
                controller: _tabs,
                isScrollable: true,
                labelColor: DnkColors.goldBright,
                unselectedLabelColor: DnkColors.textTertiary,
                indicatorColor: DnkColors.goldBright,
                labelStyle: const TextStyle(
                  fontFamily: 'BeVietnamPro',
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                ),
                tabs: [for (final pack in _packs) Tab(text: pack.label)],
              ),
            Expanded(
              child: TabBarView(
                controller: _tabs,
                children: [
                  for (final pack in _packs) _packGrid(pack),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _packGrid(DmStickerPack pack) {
    return GridView.builder(
      padding: const EdgeInsets.all(12),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 4,
        mainAxisSpacing: 10,
        crossAxisSpacing: 10,
      ),
      itemCount: pack.items.length,
      itemBuilder: (context, index) {
        final sticker = pack.items[index];
        return InkWell(
          borderRadius: BorderRadius.circular(DnkRadius.md),
          onTap: () => Navigator.of(context).pop(sticker.id),
          child: Semantics(
            label: sticker.name,
            button: true,
            child: Container(
              decoration: BoxDecoration(
                color: DnkColors.surface2,
                borderRadius: BorderRadius.circular(DnkRadius.md),
                border: Border.all(color: DnkColors.borderSoft),
              ),
              padding: const EdgeInsets.all(4),
              child: Center(
                child: DmStickerArt(
                  stickerId: sticker.id,
                  emoji: sticker.emoji,
                  size: 52,
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
