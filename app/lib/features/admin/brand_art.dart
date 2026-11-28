import 'dart:math' as math;

import 'package:flutter/widgets.dart';

/// The two speech bubbles in the I-Care mark.
class IcareMark extends StatelessWidget {
  const IcareMark({super.key, this.size = 40});

  final double size;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: SizedBox.square(
      dimension: size,
      child: const CustomPaint(painter: _MarkPainter()),
    ),
  );
}

class _MarkPainter extends CustomPainter {
  const _MarkPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final scale = math.min(size.width, size.height) / 40;
    canvas.save();
    canvas.translate(
      (size.width - 40 * scale) / 2,
      (size.height - 40 * scale) / 2,
    );
    canvas.scale(scale);
    final paint = Paint()..isAntiAlias = true;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(0, 0, 40, 40),
        const Radius.circular(11),
      ),
      paint..color = const Color(0xff285642),
    );

    final large = Path()
      ..moveTo(7.6, 18.0)
      ..cubicTo(7.6, 12.7, 11.4, 8.9, 17, 8.9)
      ..cubicTo(22.8, 8.9, 26.1, 12.6, 26.1, 17.4)
      ..cubicTo(26.1, 22.4, 22.7, 25.9, 17.1, 25.9)
      ..cubicTo(16.3, 25.9, 15.4, 25.8, 14.6, 25.6)
      ..lineTo(9.0, 28.3)
      ..quadraticBezierTo(8.4, 28.5, 8.5, 27.7)
      ..lineTo(9.3, 23.1)
      ..quadraticBezierTo(7.6, 20.9, 7.6, 18.0)
      ..close();
    canvas.drawPath(large, paint..color = const Color(0xffedf7e1));

    final small = Path()
      ..moveTo(18.9, 23.3)
      ..cubicTo(18.9, 19.0, 21.8, 16.1, 26.0, 16.1)
      ..cubicTo(30.4, 16.1, 33.1, 19.1, 33.1, 23.2)
      ..quadraticBezierTo(33.1, 26.0, 31.2, 28.0)
      ..lineTo(32.0, 31.3)
      ..quadraticBezierTo(32.1, 32.0, 31.4, 31.7)
      ..lineTo(28.1, 30.1)
      ..quadraticBezierTo(27.1, 30.4, 26.0, 30.4)
      ..cubicTo(22.0, 30.4, 18.9, 27.7, 18.9, 23.3)
      ..close();
    canvas.drawPath(
      small,
      Paint()
        ..color = const Color(0xff285642)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5
        ..strokeJoin = StrokeJoin.round,
    );
    canvas.drawPath(small, paint..color = const Color(0xffe3eaa5));
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _MarkPainter oldDelegate) => false;
}
