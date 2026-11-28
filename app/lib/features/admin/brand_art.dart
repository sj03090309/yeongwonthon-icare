import 'dart:math' as math;
import 'dart:typed_data';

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

/// A tray of flagged community reports. The surrounding banner supplies the
/// action label, so this illustration is excluded from accessibility traversal.
class QueueArt extends StatelessWidget {
  const QueueArt({super.key});

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: AspectRatio(
      aspectRatio: 225 / 125,
      child: const CustomPaint(painter: _QueuePainter()),
    ),
  );
}

class _QueuePainter extends CustomPainter {
  const _QueuePainter();

  void _plane(Canvas canvas, Offset origin, Offset u, Offset v) {
    canvas.transform(
      Float64List.fromList(<double>[
        u.dx,
        u.dy,
        0,
        0,
        v.dx,
        v.dy,
        0,
        0,
        0,
        0,
        1,
        0,
        origin.dx,
        origin.dy,
        0,
        1,
      ]),
    );
  }

  void _sheet(
    Canvas canvas,
    Offset origin,
    Size size,
    Color color, {
    bool printed = false,
  }) {
    canvas.save();
    _plane(canvas, origin, const Offset(1, -.26), const Offset(.13, .92));
    final paint = Paint();
    final sheet = RRect.fromRectAndRadius(
      Offset.zero & size,
      const Radius.circular(4),
    );
    canvas.drawRRect(sheet, paint..color = color);
    if (printed) {
      final title = RRect.fromRectAndRadius(
        const Rect.fromLTWH(12, 13, 23, 4),
        const Radius.circular(2),
      );
      canvas.drawRRect(title, paint..color = const Color(0xff6d927a));
      for (final (double y, double width) in [
        (25.0, 46.0),
        (32.0, 38.0),
        (39.0, 43.0),
      ]) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(12, y, width, 2.5),
            const Radius.circular(1.25),
          ),
          paint..color = const Color(0xffb8cabb),
        );
      }
      final flag = Path()
        ..moveTo(47, 0)
        ..lineTo(60, 0)
        ..lineTo(60, 18)
        ..lineTo(53.5, 13.8)
        ..lineTo(47, 18)
        ..close();
      canvas.drawPath(flag, paint..color = const Color(0xffebbd57));
    }
    canvas.restore();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final scale = math.min(size.width / 225, size.height / 125);
    canvas.save();
    canvas.translate(
      (size.width - 225 * scale) / 2,
      (size.height - 125 * scale) / 2,
    );
    canvas.scale(scale);

    final paint = Paint();
    canvas.drawOval(
      const Rect.fromLTWH(35, 92, 153, 25),
      paint..color = const Color(0x33203e32),
    );

    final interior = Path()
      ..moveTo(35, 71)
      ..lineTo(104, 43)
      ..quadraticBezierTo(107, 42, 110, 43)
      ..lineTo(188, 65)
      ..lineTo(116, 96)
      ..close();
    canvas.drawPath(interior, paint..color = const Color(0xff8bb399));
    final back = Path()
      ..moveTo(36, 72)
      ..lineTo(104, 43.7)
      ..lineTo(105, 54)
      ..lineTo(47, 77)
      ..close();
    canvas.drawPath(back, paint..color = const Color(0xff6f9a80));

    _sheet(
      canvas,
      const Offset(77, 33),
      const Size(63, 56),
      const Color(0xffa9c4a9),
    );
    _sheet(
      canvas,
      const Offset(88, 37),
      const Size(65, 51),
      const Color(0xffdde6c9),
    );
    _sheet(
      canvas,
      const Offset(66.5, 45),
      const Size(75, 60),
      const Color(0xfffaf4da),
      printed: true,
    );

    final right = Path()
      ..moveTo(114, 94.5)
      ..lineTo(187.6, 64.0)
      ..lineTo(184.2, 89.0)
      ..quadraticBezierTo(183.9, 91, 181.8, 92.1)
      ..lineTo(117.2, 121.5)
      ..quadraticBezierTo(114.6, 122.4, 112.6, 121)
      ..close();
    canvas.drawPath(right, paint..color = const Color(0xff84af96));

    final front = Path()
      ..moveTo(35, 70.6)
      ..lineTo(62.2, 78.3)
      ..lineTo(64.6, 83.4)
      ..quadraticBezierTo(65.3, 84.8, 67.5, 85.4)
      ..lineTo(82.4, 89.6)
      ..quadraticBezierTo(83.7, 90, 85.1, 89.2)
      ..lineTo(88.6, 85.9)
      ..lineTo(114.8, 93.3)
      ..lineTo(114.5, 121.7)
      ..lineTo(40.6, 100.1)
      ..quadraticBezierTo(38, 99.2, 37.7, 96.5)
      ..close();
    canvas.drawPath(front, paint..color = const Color(0xffafcdb3));

    final rim = Paint()
      ..color = const Color(0xffd3e4c6)
      ..strokeWidth = 1.65
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(const Offset(115, 93.9), const Offset(187.1, 64.3), rim);
    canvas.save();
    _plane(
      canvas,
      const Offset(64, 89.1),
      const Offset(1, .29),
      const Offset(.045, 1),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(0, 0, 24, 5),
        const Radius.circular(2.3),
      ),
      paint..color = const Color(0xff6c957c),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(2, .7, 20, 2.6),
        const Radius.circular(1.2),
      ),
      paint..color = const Color(0xff527d65),
    );
    canvas.restore();
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _QueuePainter oldDelegate) => false;
}
