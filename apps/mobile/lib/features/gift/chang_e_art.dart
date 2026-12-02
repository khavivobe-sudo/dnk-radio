part of 'chang_e_painters.dart';

// =============================================================================
// THE PAINTING — cached decode + the 2.5D mesh warp that makes it “breathe”.
//
// The client asked us to stop drawing the character ourselves and animate the
// artwork they supplied instead. The artwork is decoded exactly once and kept
// in a static cache; the first frame of the effect therefore shows the stage
// immediately and the figure fades in as soon as the bitmap is ready (typically
// well under 200 ms).
// =============================================================================

/// Loads and caches `assets/brand/chang_e_art.png`.
///
/// The supplied file is a pre-feathered RGBA painting: its four edges fade to
/// transparent (~6 %) and the corners carry a soft vignette, so it can be
/// drawn straight over the stage as a luminous “vision” — no scrim of our own
/// is needed. The draw path keeps the texture's alpha (plain `srcOver`).
abstract final class ChangEArt {
  static const String assetKey = 'assets/brand/chang_e_art.png';

  /// Intrinsic size of the supplied painting.
  static const int sourceWidth = 800;
  static const int sourceHeight = 1043;

  /// Height of the painted slice, in source pixels (the full file).
  static const double visibleHeight = sourceHeight * 1.0;

  static ui.Image? _image;
  static Future<void>? _pending;
  static List<_GoldSpark> _sparks = const <_GoldSpark>[];

  /// Bumped whenever the bitmap finishes decoding so painters repaint.
  static final ValueNotifier<int> _epoch = ValueNotifier<int>(0);

  /// Notified when the bitmap finishes decoding.
  static Listenable get changes => _epoch;

  static ui.Image? get image => _image;
  static bool get isReady => _image != null;

  /// Decodes the artwork once. Never throws: a broken/missing asset simply
  /// leaves [image] null and the stage still plays.
  static Future<void> ensureLoaded() {
    if (_image != null) return Future<void>.value();
    final pending = _pending;
    if (pending != null) return pending;
    return _pending = _decode().whenComplete(() => _pending = null);
  }

  static Future<void> _decode() async {
    try {
      final data = await rootBundle.load(assetKey);
      final bytes = data.buffer.asUint8List(
        data.offsetInBytes,
        data.lengthInBytes,
      );
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      _image = frame.image;
      _sparks = await _sampleSparks(frame.image);
      _epoch.value++;
    } catch (error) {
      debugPrint('ChangEArt: could not decode $assetKey ($error)');
    }
  }

  /// Samples the bright, opaque pixels (headdress, embroidery, moon) once so
  /// the gold shimmer can twinkle on them as the figure moves.
  static Future<List<_GoldSpark>> _sampleSparks(ui.Image image) async {
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      if (data == null) return const <_GoldSpark>[];
      final px = data.buffer.asUint8List(
        data.offsetInBytes,
        data.lengthInBytes,
      );
      final w = image.width;
      final h = image.height;
      final sparks = <_GoldSpark>[];
      var hash = 0x2545F491;
      for (var y = 0; y < h; y += 3) {
        final row = (y * w) * 4;
        for (var x = 0; x < w; x += 3) {
          final o = row + x * 4;
          if (o + 3 >= px.length) break;
          final a = px[o + 3];
          if (a < 200) continue; // feathered border: nothing to sparkle
          final r = px[o];
          final g = px[o + 1];
          final b = px[o + 2];
          final lum = (r * 2126 + g * 7152 + b * 722) ~/ 10000;
          if (lum < 190) continue;
          // Favour warm gold (headdress, embroidery) over the cool moon disc.
          final goldness = (((r + g) / 2 - b).clamp(0, 255)) / 255.0;
          if (goldness < 0.12) continue;
          hash = (hash * 1103515245 + 12345) & 0x7fffffff;
          if ((hash >> 9) % 4 != 0) continue;
          sparks.add(
            _GoldSpark(
              x: x / w,
              y: y / ChangEArt.visibleHeight,
              brightness: (lum / 255).clamp(0.0, 1.0) * 0.5 +
                  goldness * 0.5,
            ),
          );
          if (sparks.length >= 220) return sparks;
        }
      }
      return sparks;
    } catch (_) {
      return const <_GoldSpark>[];
    }
  }
}

Future<void> precacheChangEArtwork() => ChangEArt.ensureLoaded();

class _GoldSpark {
  const _GoldSpark({
    required this.x,
    required this.y,
    required this.brightness,
  });

  /// Normalized coordinates inside the visible artwork (0..1).
  final double x;
  final double y;
  final double brightness;
}

