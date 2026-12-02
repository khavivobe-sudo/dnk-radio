import 'package:flutter/material.dart';

/// The real four-colour Google “G”, painted with vectors so the login screen
/// keeps its crisp, dependency-free identity at any size.
class GoogleMark extends StatelessWidget {
  const GoogleMark({super.key, this.size = 20});

  final double size;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: const CustomPaint(painter: _GoogleGPainter()),
    );
  }
}

class _GoogleGPainter extends CustomPainter {
  const _GoogleGPainter();

  static const Color _blue = Color(0xFF4285F4);
  static const Color _green = Color(0xFF34A853);
  static const Color _yellow = Color(0xFFFBBC05);
  static const Color _red = Color(0xFFEA4335);

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = size.width * 0.225;
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (size.width - stroke) / 2;
    final rect = Rect.fromCircle(center: center, radius: radius);
    Paint arc(Color c) => Paint()
      ..color = c
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.butt;

    canvas.drawArc(rect, -0.44, 1.60, false, arc(_blue));
    canvas.drawArc(rect, 1.16, 1.34, false, arc(_green));
    canvas.drawArc(rect, 2.50, 1.12, false, arc(_yellow));
    canvas.drawArc(rect, 3.62, 2.24, false, arc(_red));

    // The flat crossbar that turns the “C” into a “G”.
    canvas.drawRect(
      Rect.fromLTWH(
        size.width * 0.50,
        size.height / 2 - stroke * 0.48,
        size.width * 0.50,
        stroke * 0.96,
      ),
      Paint()..color = _blue,
    );
  }

  @override
  bool shouldRepaint(covariant _GoogleGPainter oldDelegate) => false;
}
