import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'api.dart';
import 'ui.dart';

class Trend extends StatefulWidget {
  final List<Json> series;
  const Trend(this.series, {super.key});
  @override
  State<Trend> createState() => _TrendState();
}

class _TrendState extends State<Trend> {
  int? hover;
  @override
  Widget build(BuildContext context) {
    final series = widget.series;
    final maxValue = series.fold<int>(
      0,
      (n, r) => math.max(n, math.max(r['uploads'] as int, r['reports'] as int)),
    );
    if (maxValue == 0) {
      return const SizedBox(
        height: 190,
        child: Center(child: MessageBox('선택한 기간에 관측된 성공 기록이 없습니다.')),
      );
    }
    final high = math.max(4, ((maxValue / 4).ceil() / 5).ceil() * 5) * 4;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 17,
          runSpacing: 4,
          children: [
            _legend(green, '통계 수신'),
            _legend(const Color(0xffc3993d), '리포트 완료'),
          ],
        ),
        const SizedBox(height: 14),
        SizedBox(
          height: 154,
          child: LayoutBuilder(
            builder: (context, box) {
              final selected = hover?.clamp(0, series.length - 1);
              void pick(double x) {
                final value =
                    (((x - 30) / (box.maxWidth - 42)) * (series.length - 1))
                        .round()
                        .clamp(0, series.length - 1);
                if (value != hover) setState(() => hover = value);
              }

              return Semantics(
                label: '기간별 통계 수신과 리포트 완료 추이',
                child: MouseRegion(
                  onHover: (e) => pick(e.localPosition.dx),
                  onExit: (_) => setState(() => hover = null),
                  child: GestureDetector(
                    onTapDown: (e) => pick(e.localPosition.dx),
                    child: Stack(
                      children: [
                        Positioned.fill(
                          child: CustomPaint(
                            painter: _Plot(series, high, selected),
                          ),
                        ),
                        if (selected != null)
                          Positioned(
                            right: 8,
                            top: 0,
                            child: IgnorePointer(
                              child: Container(
                                decoration: BoxDecoration(
                                  color: ink,
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                padding: const EdgeInsets.symmetric(
                                  vertical: 4,
                                  horizontal: 8,
                                ),
                                child: Text(
                                  '${dayText(series[selected]['day']).substring(5)}   수신 ${series[selected]['uploads']} · 완료 ${series[selected]['reports']}',
                                  style: font(10, c: white),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _legend(Color color, String label) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 14,
        height: 3,
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(2),
        ),
      ),
      const SizedBox(width: 5),
      Text(label, style: font(11, c: muted)),
    ],
  );
}

class _Plot extends CustomPainter {
  final List<Json> series;
  final int high;
  final int? selected;
  _Plot(this.series, this.high, this.selected);
  void text(
    Canvas canvas,
    String s,
    double x,
    double y, {
    bool center = false,
  }) {
    final p = TextPainter(
      text: TextSpan(
        text: s,
        style: font(10, c: muted),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    p.paint(canvas, Offset(x - (center ? p.width / 2 : 0), y));
  }

  @override
  void paint(Canvas canvas, Size size) {
    const left = 30.0, top = 9.0;
    final right = size.width - 17,
        bottom = size.height - 22,
        width = right - left,
        height = bottom - top;
    if (width < 1) return;
    final grid = Paint()
      ..color = line
      ..strokeWidth = 1;
    for (var i = 0; i <= 4; i++) {
      final y = bottom - height * i / 4;
      canvas.drawLine(Offset(left, y), Offset(right, y), grid);
      text(canvas, '${high * i ~/ 4}', 0, y - 7);
    }
    final count = series.length;
    double x(int i) => left + width * i / (count - 1);
    for (var i = 0; i < count; i++) {
      if (i % (math.max(1, (count / 6).ceil())) == 0 && i < count - 1 ||
          i == count - 1) {
        if (i != count - 1 && x(count - 1) - x(i) < 30) continue;
        text(
          canvas,
          dayText(series[i]['day']).substring(5),
          x(i),
          bottom + 5,
          center: true,
        );
      }
    }
    for (final item in [
      ('uploads', green),
      ('reports', const Color(0xffb68835)),
    ]) {
      final points = List.generate(
        count,
        (i) =>
            Offset(x(i), bottom - (series[i][item.$1] as int) * height / high),
      );
      final path = Path()..moveTo(points.first.dx, points.first.dy);
      for (var i = 1; i < count; i++) {
        final a = points[i - 1], b = points[i], mid = (a.dx + b.dx) / 2;
        path.cubicTo(mid, a.dy, mid, b.dy, b.dx, b.dy);
      }
      if (item.$1 == 'uploads') {
        final fill = Path.from(path)
          ..lineTo(right, bottom)
          ..lineTo(left, bottom)
          ..close();
        canvas.drawPath(
          fill,
          Paint()
            ..shader = LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                mint.withValues(alpha: .95),
                mint.withValues(alpha: .18),
              ],
            ).createShader(Rect.fromLTRB(left, top, right, bottom)),
        );
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = item.$2
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.6
          ..strokeCap = StrokeCap.round,
      );
      if (selected != null) {
        final p = points[selected!];
        canvas.drawCircle(p, 4.5, Paint()..color = white);
        canvas.drawCircle(p, 3, Paint()..color = item.$2);
      }
    }
  }

  @override
  bool shouldRepaint(_Plot old) =>
      old.series != series || old.selected != selected || old.high != high;
}
