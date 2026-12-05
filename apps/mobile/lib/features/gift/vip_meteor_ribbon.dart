/// VIPMeteorRibbon — golden sparkle ribbon sliding from the top for 12 s.
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'gift_config.dart';
import 'gift_coordinator.dart';
import 'vfx/vip_timeline.dart';

/// Same length as the VIP effect so the banner leaves together with it.
const int kVipRibbonMs = kVipDurationMs;

class VIPMeteorRibbon extends StatefulWidget {
  const VIPMeteorRibbon({super.key, required this.coordinator, this.durationMs = kVipRibbonMs});

  final GiftCoordinator coordinator;
  final int durationMs;

  @override
  State<VIPMeteorRibbon> createState() => _VIPMeteorRibbonState();
}

class _VIPMeteorRibbonState extends State<VIPMeteorRibbon> with SingleTickerProviderStateMixin {
  late final AnimationController _c;
  VipRibbonData? _data;

  @override
  void initState() {
    super.initState();
    _c = AnimationController(vsync: this, duration: Duration(milliseconds: widget.durationMs))
      ..addStatusListener((s) {
        if (s == AnimationStatus.completed) {
          widget.coordinator.clearRibbon();
        }
      });
    widget.coordinator.ribbon.addListener(_onRibbon);
    _onRibbon();
  }

  void _onRibbon() {
    final d = widget.coordinator.ribbon.value;
    if (d == null) {
      if (_data != null) setState(() => _data = null);
      _c.stop();
      return;
    }
    if (_data?.eventId == d.eventId && _c.isAnimating) return;
    _c.duration = Duration(milliseconds: d.durationMs);
    setState(() => _data = d);
    _c.forward(from: 0);
  }

  @override
  void dispose() {
    widget.coordinator.ribbon.removeListener(_onRibbon);
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final d = _data;
    if (d == null) return const SizedBox.shrink();
    return IgnorePointer(
      child: RepaintBoundary(
        child: AnimatedBuilder(
          animation: _c,
          builder: (_, _) {
            final totalMs = _data?.durationMs ?? widget.durationMs;
            final ms = _c.value * totalMs;
            final inT = (ms / 600).clamp(0.0, 1.0);
            final outT = ((totalMs - ms) / 600).clamp(0.0, 1.0);
            final slide = Curves.easeOutBack.transform(math.min(inT, 1)) * Curves.easeIn.transform(outT);
            return FractionalTranslation(
              translation: Offset(0, -1.2 * (1 - slide)),
              child: Opacity(
                opacity: math.min(inT, outT).clamp(0.0, 1.0),
                child: CustomPaint(
                  foregroundPainter: _SparklePainter(_c.value * totalMs / 1000),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(14),
                      gradient: const LinearGradient(
                        colors: [Color(0xE61A1030), Color(0xE62A1A4A), Color(0xE61A1030)],
                      ),
                      border: Border.all(color: const Color(0xFFFFD34E), width: 1.6),
                      boxShadow: [
                        BoxShadow(color: const Color(0xFFFFB300).withValues(alpha: 0.55), blurRadius: 22),
                      ],
                    ),
                    child: Text(
                      d.text,
                      textAlign: TextAlign.center,
                      maxLines: 3,
                      style: const TextStyle(
                        color: Color(0xFFFFE9A8),
                        fontWeight: FontWeight.w800,
                        fontSize: 12.5,
                        height: 1.25,
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _SparklePainter extends CustomPainter {
  _SparklePainter(this.t);
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()..color = const Color(0xFFFFF1B8);
    for (var i = 0; i < 14; i++) {
      final phase = (t * 0.9 + i * 0.137) % 1.0;
      final onTop = i.isEven;
      final x = size.width * ((phase + i * 0.071) % 1.0);
      final y = onTop ? 0.0 : size.height;
      final a = math.sin(phase * math.pi);
      p.color = const Color(0xFFFFF1B8).withValues(alpha: a.clamp(0.0, 1.0));
      final r = 1.2 + 2.2 * a;
      canvas.drawCircle(Offset(x, y), r, p);
      canvas.drawLine(Offset(x - r * 2, y), Offset(x + r * 2, y), p..strokeWidth = 0.8);
    }
  }

  @override
  bool shouldRepaint(_SparklePainter old) => old.t != t;
}

/// Helper for tests: the exact ribbon sentence.
String vipRibbonText(String sender, String receiver) =>
    '🌟 $sender vừa thắp sáng bầu trời bằng Vũ Điệu Sao Băng tặng cho $receiver!';

bool ribbonFor(String giftId) => isVipGift(giftId);
