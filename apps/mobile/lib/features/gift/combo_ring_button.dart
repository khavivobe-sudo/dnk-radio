/// ComboRingButton — "Tặng" becomes a 3500 ms countdown ring with COMBO xN.
library;

import 'dart:math' as math;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'gift_config.dart';
import 'tiktok_combo_banner.dart' show BounceCount;

class ComboRingButton extends StatefulWidget {
  const ComboRingButton({
    super.key,
    required this.onSend,
    this.enabled = true,
    this.label = 'Tặng',
    this.windowMs = kComboWindowMs,
    this.resetToken,
    this.onComboEnd,
    this.size = 72,
  });

  /// Sends one gift; returns true on success. Called once per tap.
  final Future<bool> Function() onSend;
  final bool enabled;
  final String label;
  final int windowMs;

  /// Changing this value resets the combo (e.g. another gift/target selected).
  final Object? resetToken;
  final VoidCallback? onComboEnd;
  final double size;

  @override
  State<ComboRingButton> createState() => _ComboRingButtonState();
}

class _ComboRingButtonState extends State<ComboRingButton> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: widget.windowMs),
  )..addStatusListener((s) {
      if (s == AnimationStatus.completed) _endCombo();
    });
  int _count = 0;
  bool _busy = false;

  @override
  void didUpdateWidget(ComboRingButton old) {
    super.didUpdateWidget(old);
    if (old.resetToken != widget.resetToken && _count > 0) _endCombo();
  }

  void _endCombo() {
    if (!mounted) return;
    _c.stop();
    setState(() => _count = 0);
    widget.onComboEnd?.call();
  }

  Future<void> _tap() async {
    if (!widget.enabled || _busy) return;
    if (!kIsWeb && _count > 0) HapticFeedback.lightImpact();
    _busy = true;
    bool ok = false;
    try {
      ok = await widget.onSend();
    } finally {
      _busy = false;
    }
    if (!mounted) return;
    if (ok) {
      setState(() => _count += 1);
      _c.forward(from: 0); // refill to 100 %
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final active = _count > 0;
    return Semantics(
      button: true,
      enabled: widget.enabled,
      label: active ? 'COMBO x$_count' : widget.label,
      child: GestureDetector(
        onTap: _tap,
        behavior: HitTestBehavior.opaque,
        child: SizedBox(
          width: widget.size,
          height: widget.size,
          child: AnimatedBuilder(
            animation: _c,
            builder: (_, _) => CustomPaint(
              painter: _RingPainter(
                remaining: active ? 1 - _c.value : 0,
                active: active,
                enabled: widget.enabled,
              ),
              child: Center(
                child: active
                    ? Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Text(
                            'COMBO',
                            style: TextStyle(color: Color(0xFFFFE9A8), fontSize: 9.5, fontWeight: FontWeight.w800, letterSpacing: 0.6, height: 1),
                          ),
                          const SizedBox(height: 2),
                          BounceCount(count: _count, version: _count, color: const Color(0xFFFFD34E)),
                        ],
                      )
                    : Text(
                        widget.label,
                        style: TextStyle(
                          color: widget.enabled ? const Color(0xFF2A1A00) : Colors.white54,
                          fontSize: 15,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter({required this.remaining, required this.active, required this.enabled});
  final double remaining;
  final bool active;
  final bool enabled;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.width / 2 - 4;
    if (!active) {
      final fill = Paint()
        ..shader = LinearGradient(
          colors: enabled
              ? const [Color(0xFFFFE08A), Color(0xFFFFA928)]
              : const [Color(0xFF3A3D4A), Color(0xFF2A2D38)],
        ).createShader(Rect.fromCircle(center: c, radius: r));
      canvas.drawCircle(c, r, fill);
      return;
    }
    canvas.drawCircle(c, r, Paint()..color = const Color(0xCC14111F));
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 5
        ..color = Colors.white.withValues(alpha: 0.12),
    );
    final rect = Rect.fromCircle(center: c, radius: r);
    canvas.drawArc(
      rect,
      -math.pi / 2,
      2 * math.pi * remaining,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 5
        ..strokeCap = StrokeCap.round
        ..shader = const SweepGradient(
          startAngle: -math.pi / 2,
          endAngle: 3 * math.pi / 2,
          colors: [Color(0xFFFFD34E), Color(0xFFFF8A3D), Color(0xFFFFD34E)],
          transform: GradientRotation(-math.pi / 2),
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.remaining != remaining || old.active != active || old.enabled != enabled;
}
