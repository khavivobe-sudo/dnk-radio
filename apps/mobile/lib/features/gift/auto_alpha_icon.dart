import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'vfx/plates.dart';

/// Pixel pass: black background -> transparency.
/// alpha = smoothstep(lo, hi, max(r,g,b)/255); unmultiplied rgb = rgb / alpha
/// (clamped). The result is returned PREMULTIPLIED (what `ui.Image` expects),
/// i.e. rgb' = min(rgb, alpha*255), which equals (rgb/alpha)*alpha.
Uint8List removeBlackBackground(Uint8List rgba,
    {double lo = 0.04, double hi = 0.25}) {
  final out = Uint8List(rgba.length);
  for (var i = 0; i + 3 < rgba.length; i += 4) {
    final r = rgba[i], g = rgba[i + 1], b = rgba[i + 2];
    final m = (r > g ? (r > b ? r : b) : (g > b ? g : b)) / 255.0;
    final t = ((m - lo) / (hi - lo)).clamp(0.0, 1.0);
    final a = t * t * (3 - 2 * t);
    if (a <= 0.0001) continue;
    final a255 = a * 255;
    out[i] = r < a255 ? r : a255.round();
    out[i + 1] = g < a255 ? g : a255.round();
    out[i + 2] = b < a255 ? b : a255.round();
    out[i + 3] = a255.round();
  }
  return out;
}

Uint8List _removeBlackJob(List<Object> args) => removeBlackBackground(
    args[0] as Uint8List,
    lo: args[1] as double,
    hi: args[2] as double);

/// Removes the black background of [src] once (in an isolate).
Future<ui.Image> removeBlackFromImage(ui.Image src,
    {double lo = 0.04, double hi = 0.25}) async {
  final bd = await src.toByteData(format: ui.ImageByteFormat.rawRgba);
  if (bd == null) return src;
  final bytes = Uint8List.fromList(
      bd.buffer.asUint8List(bd.offsetInBytes, bd.lengthInBytes));
  final out = await compute(_removeBlackJob, <Object>[bytes, lo, hi]);
  final c = Completer<ui.Image>();
  ui.decodeImageFromPixels(
      out, src.width, src.height, ui.PixelFormat.rgba8888, c.complete);
  return c.future;
}
class GiftIconCache {
  GiftIconCache._();
  static final Map<String, ui.Image> _images = {};
  static final Map<String, Future<ui.Image?>> _loading = {};

  static ui.Image? peek(String giftId) => _images[giftId];

  static Future<ui.Image?> load(String giftId, {AssetBundle? bundle}) {
    final hit = _images[giftId];
    if (hit != null) return SynchronousFuture(hit);
    return _loading[giftId] ??= _doLoad(giftId, bundle ?? rootBundle);
  }

  static Future<ui.Image?> _doLoad(String giftId, AssetBundle bundle) async {
    try {
      final data = await bundle.load('assets/gifts/icons/$giftId.png');
      final codec = await ui.instantiateImageCodec(
          data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes));
      final frame = await codec.getNextFrame();
      final img = await processImage(frame.image);
      _images[giftId] = img;
      return img;
    } catch (_) {
      _loading.remove(giftId);
      return null;
    }
  }

  static Future<ui.Image> processImage(ui.Image src) => removeBlackFromImage(src);

  @visibleForTesting
  static void clear() {
    _images.clear();
    _loading.clear();
  }
}

Future<void> preloadGiftIcons(BuildContext context) async {
  const ids = [
    'gift_flower',
    'gift_bicycle',
    'gift_fireworks',
    'gift_countryside_couple',
    'gift_campfire_meteor_vip',
  ];
  await Future.wait([...ids.map((e) => GiftIconCache.load(e)), PlateCache.preloadAll()]);
}

class AutoAlphaIcon extends StatefulWidget {
  const AutoAlphaIcon({super.key, required this.giftId, this.size = 48});

  final String giftId;
  final double size;

  @override
  State<AutoAlphaIcon> createState() => _AutoAlphaIconState();
}

class _AutoAlphaIconState extends State<AutoAlphaIcon>
    with SingleTickerProviderStateMixin {
  ui.Image? _img;
  bool _failed = false;
  late final AnimationController _shimmer;

  @override
  void initState() {
    super.initState();
    _shimmer = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 1400));
    _resolve();
  }

  @override
  void didUpdateWidget(covariant AutoAlphaIcon old) {
    super.didUpdateWidget(old);
    if (old.giftId != widget.giftId) {
      _img = null;
      _failed = false;
      _resolve();
    }
  }

  void _resolve() {
    final hit = GiftIconCache.peek(widget.giftId);
    if (hit != null) {
      _img = hit;
      return;
    }
    _shimmer.repeat();
    final id = widget.giftId;
    GiftIconCache.load(id).then((img) {
      if (!mounted || id != widget.giftId) return;
      _shimmer.stop();
      setState(() {
        _img = img;
        _failed = img == null;
      });
    });
  }

  @override
  void dispose() {
    _shimmer.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.size;
    if (_img != null) {
      return SizedBox(
          width: s,
          height: s,
          child: RawImage(image: _img, fit: BoxFit.contain));
    }
    return SizedBox(
      width: s,
      height: s,
      child: CustomPaint(
        painter: _FallbackPainter(_failed ? null : _shimmer),
      ),
    );
  }
}

class _FallbackPainter extends CustomPainter {
  _FallbackPainter(this.shimmer) : super(repaint: shimmer);
  final Animation<double>? shimmer;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.shortestSide * 0.36;
    final ph = shimmer?.value ?? 0.5;
    final a = shimmer == null ? 0.7 : 0.35 + 0.35 * (1 - (ph * 2 - 1).abs());
    canvas.drawCircle(
        c,
        r * 1.3,
        Paint()
          ..shader = ui.Gradient.radial(c, r * 1.3, [
            const Color(0xFFFFD9A0).withValues(alpha: a),
            const Color(0x00FFD9A0),
          ]));
    if (shimmer == null) {
      // drawn gift-box glyph
      final box = RRect.fromRectAndRadius(
          Rect.fromCenter(center: c.translate(0, r * 0.2), width: r * 1.4, height: r * 1.1),
          Radius.circular(r * 0.15));
      canvas.drawRRect(box, Paint()..color = const Color(0xFFE85D8F));
      canvas.drawRect(
          Rect.fromCenter(center: c.translate(0, r * 0.2), width: r * 0.22, height: r * 1.1),
          Paint()..color = const Color(0xFFFFD27A));
    }
  }

  @override
  bool shouldRepaint(covariant _FallbackPainter old) => false;
}


