import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import 'live_room_cover_backdrop.dart';

/// Output of [LiveCoverEditorSheet]: exact `2:3` Ultra-HD cropped & sharpened
/// PNG bytes plus the DJ's chosen room display scale and clarity level.
class LiveCoverEditorResult {
  const LiveCoverEditorResult({
    required this.bytes,
    required this.mimeType,
    required this.width,
    required this.height,
    required this.frameScale,
    required this.sharpness,
  });

  final Uint8List bytes;
  final String mimeType;
  final int width;
  final int height;
  final double frameScale;
  final double sharpness;
}

/// Computes the exact source-pixel crop rectangle (`2:3` aspect ratio) given
/// an image of [imageSize], a viewport of [viewportSize], a [zoom] (`1.0..3.0`),
/// and a normalized pan offset [panNormalized] (`-1..+1` across movable slack).
Rect computeCoverCropRect({
  required Size imageSize,
  required Size viewportSize,
  required double zoom,
  required Offset panNormalized,
}) {
  final iw = math.max(1.0, imageSize.width);
  final ih = math.max(1.0, imageSize.height);
  final vw = math.max(1.0, viewportSize.width);
  final vh = math.max(1.0, viewportSize.height);
  final targetRatio = vw / vh;
  final imgRatio = iw / ih;
  final safeZoom = zoom.clamp(1.0, 3.0);

  double baseW;
  double baseH;
  if (imgRatio > targetRatio) {
    // Source is wider than 2:3 -> height-limited base crop.
    baseH = ih;
    baseW = ih * targetRatio;
  } else {
    // Source is taller than 2:3 -> width-limited base crop.
    baseW = iw;
    baseH = iw / targetRatio;
  }

  final cropW = (baseW / safeZoom).clamp(1.0, iw);
  final cropH = (baseH / safeZoom).clamp(1.0, ih);
  final maxShiftX = math.max(0.0, (iw - cropW) * 0.5);
  final maxShiftY = math.max(0.0, (ih - cropH) * 0.5);
  final cx = iw * 0.5 - panNormalized.dx.clamp(-1.0, 1.0) * maxShiftX;
  final cy = ih * 0.5 - panNormalized.dy.clamp(-1.0, 1.0) * maxShiftY;
  final left = (cx - cropW * 0.5).clamp(0.0, iw - cropW);
  final top = (cy - cropH * 0.5).clamp(0.0, ih - cropH);
  return Rect.fromLTWH(left, top, cropW, cropH);
}

class _UnsharpTask {
  const _UnsharpTask(this.rgba, this.width, this.height, this.amount);
  final Uint8List rgba;
  final int width;
  final int height;
  final double amount;
}

/// Edge-aware 3×3 luminance Unsharp Mask on raw RGBA8888 pixels.
///
/// Sharpens fine detail (eyes, hair, lettering, architecture) cleanly without
/// color fringing or noise amplification on smooth gradients (threshold = 5).
Uint8List applyLuminanceUnsharpMaskRgba(
  Uint8List rgba,
  int width,
  int height,
  double amount,
) {
  final a = amount.clamp(0.0, 1.0);
  if (a <= 0.02 || width < 3 || height < 3 || rgba.length < width * height * 4) {
    return rgba;
  }
  final out = Uint8List.fromList(rgba);
  final strength = a * 0.82;
  const threshold = 5;
  final rowStride = width * 4;

  // Precompute integer luma (0..255) once for zero redundant channel multiplies.
  final luma = Uint8List(width * height);
  for (var i = 0, p = 0; i < luma.length; i++, p += 4) {
    luma[i] = (rgba[p] * 77 + rgba[p + 1] * 150 + rgba[p + 2] * 29) >> 8;
  }

  for (var y = 1; y < height - 1; y++) {
    final rowIdx = y * width;
    final upIdx = rowIdx - width;
    final dnIdx = rowIdx + width;
    for (var x = 1; x < width - 1; x++) {
      final cIdx = rowIdx + x;
      final c = luma[cIdx];
      // 3×3 Gaussian weighted blur (1,2,1 / 2,4,2 / 1,2,1) >> 4
      final blur = (luma[upIdx + x - 1] +
              (luma[upIdx + x] << 1) +
              luma[upIdx + x + 1] +
              (luma[rowIdx + x - 1] << 1) +
              (c << 2) +
              (luma[rowIdx + x + 1] << 1) +
              luma[dnIdx + x - 1] +
              (luma[dnIdx + x] << 1) +
              luma[dnIdx + x + 1]) >>
          4;
      final diff = c - blur;
      if (diff.abs() < threshold) continue;
      final delta = (diff * strength).round();
      final p = y * rowStride + x * 4;
      final r = rgba[p] + delta;
      final g = rgba[p + 1] + delta;
      final b = rgba[p + 2] + delta;
      out[p] = r < 0 ? 0 : (r > 255 ? 255 : r);
      out[p + 1] = g < 0 ? 0 : (g > 255 ? 255 : g);
      out[p + 2] = b < 0 ? 0 : (b > 255 ? 255 : b);
    }
  }
  return out;
}

Uint8List _unsharpIsolateEntry(_UnsharpTask t) =>
    applyLuminanceUnsharpMaskRgba(t.rgba, t.width, t.height, t.amount);

/// Chunked Web-safe variant that yields to the browser event loop every 128
/// rows so Flutter Web never triggers `Page Unresponsive` even on large photos.
Future<Uint8List> _applyUnsharpAsync(
  Uint8List rgba,
  int width,
  int height,
  double amount,
) async {
  if (amount <= 0.02 || width < 3 || height < 3) return rgba;
  if (!kIsWeb) {
    return compute(
      _unsharpIsolateEntry,
      _UnsharpTask(rgba, width, height, amount),
    );
  }
  final out = Uint8List.fromList(rgba);
  final strength = amount.clamp(0.0, 1.0) * 0.82;
  const threshold = 5;
  final rowStride = width * 4;
  final luma = Uint8List(width * height);
  for (var i = 0, p = 0; i < luma.length; i++, p += 4) {
    luma[i] = (rgba[p] * 77 + rgba[p + 1] * 150 + rgba[p + 2] * 29) >> 8;
  }
  for (var y = 1; y < height - 1; y++) {
    final rowIdx = y * width;
    final upIdx = rowIdx - width;
    final dnIdx = rowIdx + width;
    for (var x = 1; x < width - 1; x++) {
      final c = luma[rowIdx + x];
      final blur = (luma[upIdx + x - 1] +
              (luma[upIdx + x] << 1) +
              luma[upIdx + x + 1] +
              (luma[rowIdx + x - 1] << 1) +
              (c << 2) +
              (luma[rowIdx + x + 1] << 1) +
              luma[dnIdx + x - 1] +
              (luma[dnIdx + x] << 1) +
              luma[dnIdx + x + 1]) >>
          4;
      final diff = c - blur;
      if (diff.abs() < threshold) continue;
      final delta = (diff * strength).round();
      final p = y * rowStride + x * 4;
      final r = rgba[p] + delta;
      final g = rgba[p + 1] + delta;
      final b = rgba[p + 2] + delta;
      out[p] = r < 0 ? 0 : (r > 255 ? 255 : r);
      out[p + 1] = g < 0 ? 0 : (g > 255 ? 255 : g);
      out[p + 2] = b < 0 ? 0 : (b > 255 ? 255 : b);
    }
    if ((y & 127) == 0) {
      await Future<void>.delayed(Duration.zero);
    }
  }
  return out;
}

/// Opens the interactive `2:3` Ultra-HD Live Cover Crop, Size & Sharpness
/// Editor as a full-height modal sheet.
Future<LiveCoverEditorResult?> showLiveCoverEditorSheet(
  BuildContext context, {
  required Uint8List sourceBytes,
  double initialFrameScale = kLiveCoverDefaultScale,
  double initialSharpness = kLiveCoverDefaultSharpness,
}) {
  return showModalBottomSheet<LiveCoverEditorResult>(
    context: context,
    isScrollControlled: true,
    enableDrag: false,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => LiveCoverEditorSheet(
      sourceBytes: sourceBytes,
      initialFrameScale: initialFrameScale,
      initialSharpness: initialSharpness,
    ),
  );
}

/// Studio-grade `2:3` cover editor:
/// - Exact `2:3` live crop viewport with rule-of-thirds grid, drag-to-pan,
///   pinch-to-zoom, and precision zoom slider (`1.0× – 3.0×`).
/// - Adjustable room display frame size (`70% – 100%`) previewed live.
/// - Ultra-HD sharpness slider (`0% – 100%`, default `85%`) with live visual
///   clarity preview and real pixel-level 3×3 luminance Unsharp Mask export
///   into crisp lossless `2:3` PNG bytes (Web + Mobile safe).
class LiveCoverEditorSheet extends StatefulWidget {
  const LiveCoverEditorSheet({
    super.key,
    required this.sourceBytes,
    this.initialFrameScale = kLiveCoverDefaultScale,
    this.initialSharpness = kLiveCoverDefaultSharpness,
    this.onCompleted,
  });

  final Uint8List sourceBytes;
  final double initialFrameScale;
  final double initialSharpness;
  final ValueChanged<LiveCoverEditorResult>? onCompleted;

  @override
  State<LiveCoverEditorSheet> createState() => _LiveCoverEditorSheetState();
}

class _LiveCoverEditorSheetState extends State<LiveCoverEditorSheet> {
  ui.Image? _decoded;
  String? _decodeError;
  double _zoom = 1.0;
  double _gestureStartZoom = 1.0;
  Offset _pan = Offset.zero; // normalized -1..+1 across movable crop slack
  late double _frameScale = widget.initialFrameScale
      .clamp(kLiveCoverMinScale, kLiveCoverMaxScale);
  late double _sharpness = widget.initialSharpness.clamp(0.0, 1.0);
  bool _exporting = false;
  Size _lastViewportSize = const Size(240, 360);

  @override
  void initState() {
    super.initState();
    unawaited(_decodeSource());
  }

  Future<void> _decodeSource() async {
    try {
      final codec = await ui.instantiateImageCodec(widget.sourceBytes);
      final frame = await codec.getNextFrame();
      codec.dispose();
      if (!mounted) {
        frame.image.dispose();
        return;
      }
      setState(() => _decoded = frame.image);
    } catch (_) {
      if (mounted) {
        setState(() => _decodeError = 'Không đọc được định dạng ảnh này.');
      }
    }
  }

  @override
  void dispose() {
    _decoded?.dispose();
    super.dispose();
  }

  Size get _targetExportSize {
    final img = _decoded;
    final maxOutW = kIsWeb ? 1000 : 1200;
    if (img == null) return Size(maxOutW.toDouble(), maxOutW * 1.5);
    final crop = computeCoverCropRect(
      imageSize: Size(img.width.toDouble(), img.height.toDouble()),
      viewportSize: _lastViewportSize,
      zoom: _zoom,
      panNormalized: _pan,
    );
    // Preserve full crisp source detail up to 1200x1800 (Mobile) / 1000x1500 (Web),
    // floor at 720x1080 so even small picks stay clean & sharp.
    final rawW = crop.width.round().clamp(720, maxOutW);
    final evenW = (rawW ~/ 2) * 2;
    return Size(evenW.toDouble(), (evenW * 3 ~/ 2).toDouble());
  }

  void _resetCrop() {
    setState(() {
      _zoom = 1.0;
      _pan = Offset.zero;
    });
  }

  void _onScaleStart(ScaleStartDetails details) {
    _gestureStartZoom = _zoom;
  }

  void _onScaleUpdate(ScaleUpdateDetails details) {
    final img = _decoded;
    if (img == null) return;
    final nextZoom = (_gestureStartZoom * details.scale).clamp(1.0, 3.0);
    final vw = math.max(1.0, _lastViewportSize.width);
    final vh = math.max(1.0, _lastViewportSize.height);
    final dx = details.focalPointDelta.dx / (vw * 0.42);
    final dy = details.focalPointDelta.dy / (vh * 0.42);
    setState(() {
      _zoom = nextZoom;
      _pan = Offset(
        (_pan.dx + dx).clamp(-1.0, 1.0),
        (_pan.dy + dy).clamp(-1.0, 1.0),
      );
    });
  }

  Future<Uint8List?> _renderPngAt(ui.Image src, Rect srcRect, int outW, int outH) async {
    final rec = ui.PictureRecorder();
    final canvas = Canvas(rec, Rect.fromLTWH(0, 0, outW.toDouble(), outH.toDouble()));
    final paint = Paint()
      ..filterQuality = FilterQuality.high
      ..isAntiAlias = true;
    final hdFilter = buildUltraHdColorFilter(_sharpness);
    if (hdFilter != null) {
      paint.colorFilter = hdFilter;
    }
    canvas.drawImageRect(
      src,
      srcRect,
      Rect.fromLTWH(0, 0, outW.toDouble(), outH.toDouble()),
      paint,
    );
    final pic = rec.endRecording();
    final cropped = await pic.toImage(outW, outH);
    pic.dispose();

    ui.Image finalImage = cropped;
    try {
      if (_sharpness > 0.05) {
        final rawBd = await cropped.toByteData(format: ui.ImageByteFormat.rawRgba);
        if (rawBd != null) {
          final sharpened = await _applyUnsharpAsync(
            rawBd.buffer.asUint8List(rawBd.offsetInBytes, rawBd.lengthInBytes),
            outW,
            outH,
            _sharpness,
          );
          final completer = Completer<ui.Image>();
          ui.decodeImageFromPixels(
            sharpened,
            outW,
            outH,
            ui.PixelFormat.rgba8888,
            completer.complete,
          );
          finalImage = await completer.future;
          cropped.dispose();
        }
      }
      final pngBd = await finalImage.toByteData(format: ui.ImageByteFormat.png);
      return pngBd?.buffer.asUint8List(pngBd.offsetInBytes, pngBd.lengthInBytes);
    } finally {
      finalImage.dispose();
    }
  }

  Future<void> _exportAndReturn() async {
    final src = _decoded;
    if (src == null || _exporting) return;
    setState(() => _exporting = true);
    try {
      final srcRect = computeCoverCropRect(
        imageSize: Size(src.width.toDouble(), src.height.toDouble()),
        viewportSize: _lastViewportSize,
        zoom: _zoom,
        panNormalized: _pan,
      );
      var outW = _targetExportSize.width.round();
      var outH = _targetExportSize.height.round();
      var png = await _renderPngAt(src, srcRect, outW, outH);

      // Keep crisp lossless PNG safely under 3.8 MB so it fits the 4 MB DB mirror.
      const maxUploadSafeBytes = 3800 * 1024;
      if (png != null && png.length > maxUploadSafeBytes && outW > 840) {
        outW = 840;
        outH = 1260;
        png = await _renderPngAt(src, srcRect, outW, outH);
      }

      if (!mounted) return;
      if (png == null || png.isEmpty) {
        setState(() {
          _exporting = false;
          _decodeError = 'Không xuất được ảnh 2:3. Thử lại nhé.';
        });
        return;
      }

      final result = LiveCoverEditorResult(
        bytes: png,
        mimeType: 'image/png',
        width: outW,
        height: outH,
        frameScale: _frameScale,
        sharpness: _sharpness,
      );
      widget.onCompleted?.call(result);
      if (Navigator.of(context).canPop()) {
        Navigator.of(context).pop(result);
      } else {
        setState(() => _exporting = false);
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _exporting = false;
          _decodeError = 'Lỗi xử lý ảnh Ultra-HD. Vui lòng thử lại.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.paddingOf(context).bottom;
    final outSize = _targetExportSize;
    final scalePct = (_frameScale * 100).round();
    final sharpPct = (_sharpness * 100).round();

    return Container(
      key: const ValueKey('live-cover-editor-sheet'),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFA171225), Color(0xFA0C0914)],
        ),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
        border: Border(
          top: BorderSide(color: DnkColors.gold.withValues(alpha: 0.42)),
        ),
      ),
      padding: EdgeInsets.fromLTRB(16, 10, 16, 14 + bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Container(
              width: 38,
              height: 4,
              decoration: BoxDecoration(
                color: Colors.white24,
                borderRadius: BorderRadius.circular(4),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              TextButton(
                key: const ValueKey('cover-editor-cancel'),
                onPressed: _exporting
                    ? null
                    : () => Navigator.of(context).maybePop(),
                child: const Text(
                  'Hủy',
                  style: TextStyle(
                    fontFamily: 'BeVietnamPro',
                    color: DnkColors.textSecondary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Expanded(
                child: Column(
                  children: [
                    const Text(
                      'Chỉnh ảnh Live 2:3',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontFamily: 'BeVietnamPro',
                        fontSize: 14.5,
                        fontWeight: FontWeight.w800,
                        color: DnkColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '2:3 · ${outSize.width.round()}×${outSize.height.round()} Ultra-HD',
                      style: const TextStyle(
                        fontFamily: 'BeVietnamPro',
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        color: DnkColors.goldBright,
                      ),
                    ),
                  ],
                ),
              ),
              FilledButton(
                key: const ValueKey('cover-editor-save'),
                style: FilledButton.styleFrom(
                  backgroundColor: DnkColors.goldBright,
                  foregroundColor: const Color(0xFF1F1400),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
                onPressed: (_decoded == null || _exporting)
                    ? null
                    : _exportAndReturn,
                child: _exporting
                    ? const SizedBox(
                        width: 15,
                        height: 15,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Color(0xFF1F1400),
                        ),
                      )
                    : const Text(
                        'Áp dụng',
                        style: TextStyle(
                          fontFamily: 'BeVietnamPro',
                          fontSize: 12.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          // Interactive 2:3 portrait crop stage (live room scale preview!)
          SizedBox(
            height: 332,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: const Color(0xFF07050C),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: Colors.white10),
              ),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final maxH = constraints.maxHeight - 24;
                  final maxW = constraints.maxWidth - 24;
                  final baseW = math.min(maxW, maxH * kLiveCoverAspectRatio);
                  final displayW = baseW * _frameScale;
                  final displayH = displayW / kLiveCoverAspectRatio;
                  _lastViewportSize = Size(displayW, displayH);

                  if (_decodeError != null) {
                    return Center(
                      child: Text(
                        _decodeError!,
                        style: const TextStyle(color: Colors.redAccent),
                      ),
                    );
                  }
                  final img = _decoded;
                  if (img == null) {
                    return const Center(
                      child: CircularProgressIndicator(
                        color: DnkColors.goldBright,
                      ),
                    );
                  }

                  final srcRect = computeCoverCropRect(
                    imageSize: Size(img.width.toDouble(), img.height.toDouble()),
                    viewportSize: Size(displayW, displayH),
                    zoom: _zoom,
                    panNormalized: _pan,
                  );

                  return Center(
                    child: GestureDetector(
                      onScaleStart: _onScaleStart,
                      onScaleUpdate: _onScaleUpdate,
                      child: SizedBox(
                        width: displayW,
                        height: displayH,
                        child: AspectRatio(
                          key: const ValueKey('cover-editor-2x3-viewport'),
                          aspectRatio: kLiveCoverAspectRatio,
                          child: Container(
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(
                                color: DnkColors.goldBright.withValues(alpha: 0.78),
                                width: 1.5,
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: DnkColors.gold.withValues(alpha: 0.22),
                                  blurRadius: 18,
                                  spreadRadius: -2,
                                ),
                              ],
                            ),
                            clipBehavior: Clip.antiAlias,
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                RepaintBoundary(
                                  child: CustomPaint(
                                    painter: _CroppedCoverPreviewPainter(
                                      image: img,
                                      srcRect: srcRect,
                                      sharpness: _sharpness,
                                    ),
                                  ),
                                ),
                                const IgnorePointer(
                                  child: CustomPaint(
                                    painter: _RuleOfThirdsGridPainter(),
                                  ),
                                ),
                                Positioned(
                                  left: 8,
                                  top: 8,
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 8, vertical: 3),
                                    decoration: BoxDecoration(
                                      color: Colors.black.withValues(alpha: 0.62),
                                      borderRadius: BorderRadius.circular(999),
                                      border: Border.all(
                                        color: DnkColors.gold.withValues(alpha: 0.55),
                                      ),
                                    ),
                                    child: Text(
                                      '2:3 · ${_zoom.toStringAsFixed(1)}×',
                                      style: const TextStyle(
                                        fontFamily: 'BeVietnamPro',
                                        fontSize: 10,
                                        fontWeight: FontWeight.w700,
                                        color: DnkColors.goldBright,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
          const SizedBox(height: 10),
          // 1. Precision Zoom Slider (1.0x - 3.0x)
          _EditorSliderRow(
            icon: Icons.zoom_in_rounded,
            label: 'Thu phóng & Cắt ảnh',
            valueLabel: '${_zoom.toStringAsFixed(2)}×',
            trailing: GestureDetector(
              onTap: _resetCrop,
              child: const Padding(
                padding: EdgeInsets.only(left: 8),
                child: Text(
                  'Đặt lại',
                  style: TextStyle(
                    fontFamily: 'BeVietnamPro',
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: DnkColors.goldBright,
                  ),
                ),
              ),
            ),
            child: Slider(
              key: const ValueKey('cover-editor-zoom-slider'),
              value: _zoom,
              min: 1.0,
              max: 3.0,
              divisions: 40,
              activeColor: DnkColors.goldBright,
              inactiveColor: Colors.white12,
              onChanged: (v) => setState(() => _zoom = v),
            ),
          ),
          // 2. Live Room Display Size Slider (70% - 100%)
          _EditorSliderRow(
            icon: Icons.aspect_ratio_rounded,
            label: 'Kích thước hiển thị trong Live',
            valueLabel: '$scalePct%',
            child: Slider(
              key: const ValueKey('cover-editor-scale-slider'),
              value: _frameScale,
              min: kLiveCoverMinScale,
              max: kLiveCoverMaxScale,
              divisions: 30,
              activeColor: DnkColors.goldBright,
              inactiveColor: Colors.white12,
              onChanged: (v) => setState(() => _frameScale = v),
            ),
          ),
          // 3. Ultra-HD Sharpness Slider (0% - 100%)
          _EditorSliderRow(
            icon: Icons.hd_rounded,
            label: 'Độ nét cực cao (Siêu nét Ultra-HD)',
            valueLabel: sharpPct == 0 ? 'Gốc' : '$sharpPct%',
            child: Slider(
              key: const ValueKey('cover-editor-sharpness-slider'),
              value: _sharpness,
              min: 0.0,
              max: 1.0,
              divisions: 20,
              activeColor: const Color(0xFFFFB74D),
              inactiveColor: Colors.white12,
              onChanged: (v) => setState(() => _sharpness = v),
            ),
          ),
        ],
      ),
    );
  }
}

class _EditorSliderRow extends StatelessWidget {
  const _EditorSliderRow({
    required this.icon,
    required this.label,
    required this.valueLabel,
    required this.child,
    this.trailing,
  });

  final IconData icon;
  final String label;
  final String valueLabel;
  final Widget child;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Icon(icon, size: 15, color: DnkColors.goldBright),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontFamily: 'BeVietnamPro',
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: DnkColors.textSecondary,
                ),
              ),
            ),
            Text(
              valueLabel,
              style: const TextStyle(
                fontFamily: 'BeVietnamPro',
                fontSize: 11.5,
                fontWeight: FontWeight.w800,
                color: DnkColors.goldBright,
              ),
            ),
            ?trailing,
          ],
        ),
        SizedBox(
          height: 30,
          child: SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 3,
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
              overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
            ),
            child: child,
          ),
        ),
      ],
    );
  }
}

class _CroppedCoverPreviewPainter extends CustomPainter {
  _CroppedCoverPreviewPainter({
    required this.image,
    required this.srcRect,
    required this.sharpness,
  });

  final ui.Image image;
  final Rect srcRect;
  final double sharpness;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final paint = Paint()
      ..filterQuality = FilterQuality.high
      ..isAntiAlias = true;
    final filter = buildUltraHdColorFilter(sharpness);
    if (filter != null) {
      paint.colorFilter = filter;
    }
    canvas.drawImageRect(image, srcRect, Offset.zero & size, paint);
  }

  @override
  bool shouldRepaint(covariant _CroppedCoverPreviewPainter old) =>
      old.image != image ||
      old.srcRect != srcRect ||
      old.sharpness != sharpness;
}

class _RuleOfThirdsGridPainter extends CustomPainter {
  const _RuleOfThirdsGridPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final grid = Paint()
      ..color = Colors.white.withValues(alpha: 0.24)
      ..strokeWidth = 0.75;
    final w3 = size.width / 3;
    final h3 = size.height / 3;
    canvas.drawLine(Offset(w3, 0), Offset(w3, size.height), grid);
    canvas.drawLine(Offset(w3 * 2, 0), Offset(w3 * 2, size.height), grid);
    canvas.drawLine(Offset(0, h3), Offset(size.width, h3), grid);
    canvas.drawLine(Offset(0, h3 * 2), Offset(size.width, h3 * 2), grid);

    // Golden corner brackets for crisp framing clarity.
    final corner = Paint()
      ..color = DnkColors.goldBright.withValues(alpha: 0.90)
      ..strokeWidth = 2.2
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    const len = 14.0;
    const pad = 6.0;
    final r = size.width - pad;
    final b = size.height - pad;
    canvas.drawPath(
      Path()
        ..moveTo(pad, pad + len)
        ..lineTo(pad, pad)
        ..lineTo(pad + len, pad)
        ..moveTo(r - len, pad)
        ..lineTo(r, pad)
        ..lineTo(r, pad + len)
        ..moveTo(pad, b - len)
        ..lineTo(pad, b)
        ..lineTo(pad + len, b)
        ..moveTo(r - len, b)
        ..lineTo(r, b)
        ..lineTo(r, b - len),
      corner,
    );
  }

  @override
  bool shouldRepaint(covariant _RuleOfThirdsGridPainter old) => false;
}
