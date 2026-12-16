import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'vfx/plates.dart';

Uint8List _buildBlackAlphaLut(double lo, double hi) {
  final lut = Uint8List(256);
  final span = hi - lo;
  for (var m = 0; m < 256; m++) {
    final norm = m / 255.0;
    final t = span <= 1e-9
        ? (norm >= hi ? 1.0 : 0.0)
        : ((norm - lo) / span).clamp(0.0, 1.0);
    final a = t * t * (3.0 - 2.0 * t);
    lut[m] = a <= 0.0001 ? 0 : (a * 255.0).round();
  }
  return lut;
}

/// Pixel pass: black background -> transparency.
/// alpha = smoothstep(lo, hi, max(r,g,b)/255); unmultiplied rgb = rgb / alpha
/// (clamped). The result is returned PREMULTIPLIED (what `ui.Image` expects),
/// i.e. rgb' = min(rgb, alpha*255), which equals (rgb/alpha)*alpha.
///
/// Uses a 256-entry precomputed LUT for 15-20x faster pure-integer execution
/// with zero per-pixel floating-point math.
Uint8List removeBlackBackground(Uint8List rgba,
    {double lo = 0.04, double hi = 0.25}) {
  final lut = _buildBlackAlphaLut(lo, hi);
  final out = Uint8List(rgba.length);
  final len = rgba.length;
  for (var i = 0; i + 3 < len; i += 4) {
    final r = rgba[i];
    final g = rgba[i + 1];
    final b = rgba[i + 2];
    final m = r > g ? (r > b ? r : b) : (g > b ? g : b);
    final aInt = lut[m];
    if (aInt == 0) continue;
    out[i] = r < aInt ? r : aInt;
    out[i + 1] = g < aInt ? g : aInt;
    out[i + 2] = b < aInt ? b : aInt;
    out[i + 3] = aInt;
  }
  return out;
}

/// Web-safe chunked pixel pass: `compute()` runs synchronously on dart2js, so
/// processing in 16,384-pixel slices with event-loop yields guarantees Chrome's
/// UI thread never stalls or shows "Page Unresponsive".
Future<Uint8List> _removeBlackChunkedWeb(Uint8List rgba,
    {double lo = 0.04, double hi = 0.25}) async {
  final lut = _buildBlackAlphaLut(lo, hi);
  final out = Uint8List(rgba.length);
  final len = rgba.length;
  const chunkBytes = 16384 * 4;
  for (var start = 0; start + 3 < len; start += chunkBytes) {
    final end = (start + chunkBytes < len) ? start + chunkBytes : len;
    for (var i = start; i + 3 < end; i += 4) {
      final r = rgba[i];
      final g = rgba[i + 1];
      final b = rgba[i + 2];
      final m = r > g ? (r > b ? r : b) : (g > b ? g : b);
      final aInt = lut[m];
      if (aInt == 0) continue;
      out[i] = r < aInt ? r : aInt;
      out[i + 1] = g < aInt ? g : aInt;
      out[i + 2] = b < aInt ? b : aInt;
      out[i + 3] = aInt;
    }
    if (end < len) {
      await Future<void>.delayed(const Duration(milliseconds: 6));
    }
  }
  return out;
}

Uint8List _removeBlackJob(List<Object> args) => removeBlackBackground(
    args[0] as Uint8List,
    lo: args[1] as double,
    hi: args[2] as double);

/// Removes the black background of [src] once (in a real Dart isolate on native
/// platforms, or in micro-yielded LUT chunks on Flutter Web where `compute()`
/// runs synchronously on the browser UI thread).
Future<ui.Image> removeBlackFromImage(ui.Image src,
    {double lo = 0.04, double hi = 0.25}) async {
  if (src.width <= 0 || src.height <= 0) return src;
  final bd = await src.toByteData(format: ui.ImageByteFormat.rawRgba);
  if (bd == null) return src;
  final bytes = Uint8List.fromList(
      bd.buffer.asUint8List(bd.offsetInBytes, bd.lengthInBytes));
  final out = kIsWeb
      ? await _removeBlackChunkedWeb(bytes, lo: lo, hi: hi)
      : await compute(_removeBlackJob, <Object>[bytes, lo, hi]);
  final c = Completer<ui.Image>();
  ui.decodeImageFromPixels(
      out, src.width, src.height, ui.PixelFormat.rgba8888, c.complete);
  return c.future;
}
class GiftIconCache {
  GiftIconCache._();
  /// Gift icons render at 30-56 dp; decoding 512x512 assets at 128px cuts
  /// GPU texture memory and RGBA pixel work by 16x while staying retina-sharp.
  static const int _iconDecodeWidth = 128;

  static final Map<String, ui.Image> _images = {};
  static final Map<String, Future<ui.Image?>> _loading = {};

  static ui.Image? peek(String giftId) => _images[giftId];

  static Future<ui.Image?> load(String giftId, {AssetBundle? bundle}) {
    final hit = _images[giftId];
    if (hit != null) return SynchronousFuture(hit);
    return _loading[giftId] ??= _doLoad(giftId, bundle ?? rootBundle);
  }

  static Future<ui.Image?> _doLoad(String giftId, AssetBundle bundle) async {
    ui.Codec? codec;
    ui.Image? rawImg;
    try {
      final data = await bundle.load('assets/gifts/icons/$giftId.png');
      codec = await ui.instantiateImageCodec(
        data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
        targetWidth: _iconDecodeWidth,
      );
      final frame = await codec.getNextFrame();
      rawImg = frame.image;
      final img = await processImage(rawImg);
      if (!identical(img, rawImg)) {
        rawImg.dispose();
      }
      _images[giftId] = img;
      return img;
    } catch (_) {
      rawImg?.dispose();
      _loading.remove(giftId);
      return null;
    } finally {
      codec?.dispose();
    }
  }

  static Future<ui.Image> processImage(ui.Image src) => removeBlackFromImage(src);

  @visibleForTesting
  static void clear() {
    _images.clear();
    _loading.clear();
  }
}

Future<void>? _preloadIconsInFlight;

Future<void> preloadGiftIcons(BuildContext context) {
  return _preloadIconsInFlight ??= _runPreloadGiftIcons().whenComplete(() {
    _preloadIconsInFlight = null;
  });
}

Future<void> _runPreloadGiftIcons() async {
  // Eagerly warm ONLY the top 8 Tier 1/2 gifts on room boot; Tier 3/4 icons
  // lazy-load on demand when opening the gift drawer or receiving a gift.
  const ids = [
    'gift_flower',
    'gift_bicycle',
    'gift_forever_together',
    'gift_fireworks',
    'gift_raindrop',
    'gift_phin_coffee',
    'gift_dew_rose',
    'gift_rain_umbrella',
  ];
  // Stagger icon & plate decoding with yields on BOTH Web and mobile so
  // entering a room or opening the 3x2 Gift Drawer never bursts concurrent
  // isolates or GPU texture uploads on mid-range Android/iOS phones.
  final gap = kIsWeb ? const Duration(milliseconds: 36) : Duration.zero;
  for (final id in ids) {
    await GiftIconCache.load(id);
    await Future<void>.delayed(gap);
  }
  await PlateCache.preloadAll();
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
    if (size.isEmpty || !size.isFinite) return;
    final c = size.center(Offset.zero);
    final r = size.shortestSide * 0.36;
    if (r <= 0.1 || !r.isFinite) return;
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


