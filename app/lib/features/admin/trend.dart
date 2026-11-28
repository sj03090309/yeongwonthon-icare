import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'api.dart';
import 'ui.dart';

class Trend extends StatefulWidget {
  const Trend(this.series, {super.key});
  final List<Json> series;
  @override
  State<Trend> createState() => _TrendState();
}

class _TrendState extends State<Trend> {
  int? selected;
  final focus = FocusNode();
  @override
  void dispose() {
    focus.dispose();
    super.dispose();
  }

  void choose(int? index) {
    if (index != selected) setState(() => selected = index);
  }

  @override
  Widget build(BuildContext context) {
    final days = widget.series;
    final peak = days.fold<int>(
      0,
      (n, d) => math.max(
        n,
        math.max(
          d['errors'] as int,
          math.max(d['uploads'] as int, d['reports'] as int),
        ),
      ),
    );
    if (peak == 0) {
      return const SizedBox(
        height: 130,
        child: Center(child: MessageBox('선택한 기간에 수신·완료·오류 기록이 없습니다.')),
      );
    }
    final rough = peak / 4;
    final magnitude = math
        .pow(10, (math.log(rough) / math.ln10).floor())
        .toDouble();
    final tick = [
      1,
      2,
      5,
      10,
    ].firstWhere((n) => n * magnitude >= rough, orElse: () => 10);
    final high = math.max(1, (tick * magnitude).ceil()) * 4;
    final current = selected?.clamp(0, days.length - 1);
    final readDay = days[current ?? days.length - 1];
    final reading =
        '${dayText(readDay['day'])}   ·   수신 ${readDay['uploads']}건   ·   완료 ${readDay['reports']}건   ·   오류 ${readDay['errors']}건';
    void step(int direction) => choose(
      ((current ?? days.length - 1) + direction).clamp(0, days.length - 1),
    );
    return Focus(
      focusNode: focus,
      onFocusChange: (hasFocus) {
        if (hasFocus && selected == null) choose(days.length - 1);
      },
      onKeyEvent: (node, event) {
        if (event is KeyUpEvent) return KeyEventResult.ignored;
        if (event.logicalKey == LogicalKeyboardKey.arrowLeft) {
          step(-1);
          return KeyEventResult.handled;
        }
        if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
          step(1);
          return KeyEventResult.handled;
        }
        if (event.logicalKey == LogicalKeyboardKey.escape) {
          choose(null);
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: Semantics(
        container: true,
        slider: true,
        label: '날짜별 통계 수신, 리포트 완료와 오류',
        value: reading,
        onIncrease: () => step(1),
        onDecrease: () => step(-1),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            LayoutBuilder(
              builder: (context, box) {
                void pick(double x) {
                  final width = math.max(
                    1.0,
                    box.maxWidth - _DayBars.left - _DayBars.right,
                  );
                  choose(
                    (((x - _DayBars.left) / width) * days.length).floor().clamp(
                      0,
                      days.length - 1,
                    ),
                  );
                }

                return MouseRegion(
                  onHover: (event) => pick(event.localPosition.dx),
                  onExit: (_) {
                    if (!focus.hasFocus) choose(null);
                  },
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTapDown: (event) {
                      focus.requestFocus();
                      pick(event.localPosition.dx);
                    },
                    child: SizedBox(
                      width: double.infinity,
                      height: 130,
                      child: CustomPaint(
                        painter: _DayBars(days, high, current),
                      ),
                    ),
                  ),
                );
              },
            ),
            ExcludeSemantics(
              child: Wrap(
                spacing: 12,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(dayText(readDay['day']), style: font(11, c: muted)),
                  for (final (label, key, color) in [
                    ('수신', 'uploads', accent),
                    ('완료', 'reports', chartSecondary),
                    ('오류', 'errors', critical),
                  ])
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(width: 7, height: 7, color: color),
                        const SizedBox(width: 4),
                        Text(
                          '$label ${readDay[key]}건',
                          style: font(11, w: FontWeight.w600),
                        ),
                      ],
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DayBars extends CustomPainter {
  const _DayBars(this.days, this.high, this.selected);
  final List<Json> days;
  final int high;
  final int? selected;
  static const left = 28.0, right = 4.0;
  void label(
    Canvas canvas,
    String value,
    double x,
    double y, {
    bool center = false,
  }) {
    final text = TextPainter(
      text: TextSpan(
        text: value,
        style: font(10.5, c: muted),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    text.paint(canvas, Offset(center ? x - text.width / 2 : x, y));
  }

  @override
  void paint(Canvas canvas, Size size) {
    final width = size.width - left - right, baseline = size.height - 20;
    if (width <= 0 || days.isEmpty) return;
    final height = baseline - 8, step = width / days.length;
    final grid = Paint()
      ..color = line
      ..strokeWidth = 1;
    for (var level = 0; level <= 4; level++) {
      final y = baseline - height * level / 4;
      canvas.drawLine(Offset(left, y), Offset(size.width - right, y), grid);
      label(canvas, '${high * level ~/ 4}', 0, y - 6);
    }
    final barWidth = math.min(10.0, step * .21),
        gap = math.min(3.0, step * .09);
    final stride = math.max(
      1,
      (days.length / math.min(7.0, math.max(2.0, width / 43))).ceil(),
    );
    for (var i = 0; i < days.length; i++) {
      final center = left + (i + .5) * step;
      if (i == selected) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(center - step / 2, 4, step, baseline - 4),
            const Radius.circular(4),
          ),
          Paint()..color = accent.withValues(alpha: .07),
        );
      }
      for (final entry in [
        ('uploads', accent, center - 1.5 * barWidth - gap),
        ('reports', chartSecondary, center - .5 * barWidth),
        ('errors', critical, center + .5 * barWidth + gap),
      ]) {
        final h = (days[i][entry.$1] as int) * height / high;
        if (h <= 0) continue;
        canvas.drawRRect(
          RRect.fromRectAndCorners(
            Rect.fromLTWH(entry.$3, baseline - h, barWidth, h),
            topLeft: const Radius.circular(2.5),
            topRight: const Radius.circular(2.5),
          ),
          Paint()..color = entry.$2,
        );
      }
      if (i == 0 ||
          i == days.length - 1 ||
          i % stride == 0 && (days.length - 1 - i) * step >= 36) {
        label(
          canvas,
          dayText(days[i]['day']).substring(5),
          center.clamp(left + 10, size.width - 17),
          baseline + 4,
          center: true,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_DayBars old) =>
      old.days != days || old.high != high || old.selected != selected;
}
