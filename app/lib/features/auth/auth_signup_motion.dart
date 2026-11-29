import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../parent_home/design.dart';

class AuthStepProgress extends StatelessWidget {
  const AuthStepProgress({
    super.key,
    required this.step,
    required this.labels,
    required this.complete,
  });

  final int step;
  final List<String> labels;
  final bool complete;

  @override
  Widget build(BuildContext context) {
    final colors = Palette.of(context);
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final diameter = math.max(
      34.0,
      MediaQuery.textScalerOf(context).scale(13) + 14,
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final trackInset = constraints.maxWidth / (labels.length * 2);
        return Stack(
          children: [
            Positioned(
              left: trackInset,
              right: trackInset,
              top: diameter / 2 - 1.5,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(3),
                child: SizedBox(
                  height: 3,
                  child: ColoredBox(
                    color: colors.line,
                    child: TweenAnimationBuilder<double>(
                      tween: Tween(begin: 0, end: step / (labels.length - 1)),
                      duration: reduceMotion
                          ? Duration.zero
                          : const Duration(milliseconds: 430),
                      curve: Curves.easeOutCubic,
                      builder: (context, progress, _) => FractionallySizedBox(
                        widthFactor: progress,
                        alignment: Alignment.centerLeft,
                        child: ColoredBox(color: colors.brand),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var index = 0; index < labels.length; index++)
                  Expanded(
                    child: _ProgressStep(
                      number: index + 1,
                      label: labels[index],
                      done: index < step || complete,
                      current: index == step && !complete,
                      diameter: diameter,
                      reduceMotion: reduceMotion,
                    ),
                  ),
              ],
            ),
          ],
        );
      },
    );
  }
}

class _ProgressStep extends StatelessWidget {
  const _ProgressStep({
    required this.number,
    required this.label,
    required this.done,
    required this.current,
    required this.diameter,
    required this.reduceMotion,
  });

  final int number;
  final String label;
  final bool done;
  final bool current;
  final double diameter;
  final bool reduceMotion;

  @override
  Widget build(BuildContext context) {
    final colors = Palette.of(context);
    final status = done
        ? '완료'
        : current
        ? '현재 단계'
        : '예정';
    final fill = done
        ? colors.mint
        : current
        ? colors.forest
        : colors.paper;
    final foreground = current ? colors.onForest : colors.muted;
    final duration = reduceMotion
        ? Duration.zero
        : const Duration(milliseconds: 220);
    return Semantics(
      label: '$number단계 $label, $status',
      child: ExcludeSemantics(
        child: Column(
          children: [
            TweenAnimationBuilder<double>(
              key: ValueKey(current),
              tween: Tween(begin: current ? .79 : 1, end: 1),
              duration: reduceMotion
                  ? Duration.zero
                  : const Duration(milliseconds: 310),
              curve: Curves.easeOutBack,
              builder: (context, scale, child) =>
                  Transform.scale(scale: scale, child: child),
              child: AnimatedContainer(
                duration: duration,
                width: diameter,
                height: diameter,
                decoration: BoxDecoration(color: fill, shape: BoxShape.circle),
                alignment: Alignment.center,
                child: AnimatedSwitcher(
                  duration: duration,
                  child: done
                      ? TweenAnimationBuilder<double>(
                          key: const ValueKey('complete'),
                          tween: Tween(begin: 0, end: 1),
                          duration: reduceMotion
                              ? Duration.zero
                              : const Duration(milliseconds: 260),
                          curve: Curves.easeOutCubic,
                          builder: (context, progress, _) =>
                              _CheckMark(size: 16, progress: progress),
                        )
                      : Text(
                          '$number',
                          key: const ValueKey('number'),
                          style: lettering(
                            13,
                            weight: FontWeight.w700,
                            color: foreground,
                          ),
                        ),
                ),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              label,
              textAlign: TextAlign.center,
              style: lettering(
                12,
                weight: current ? FontWeight.w700 : FontWeight.w600,
                color: current ? colors.ink : colors.muted,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class AuthOtpField extends StatelessWidget {
  const AuthOtpField({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.verified,
    required this.onChanged,
    required this.onSubmitted,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final bool verified;
  final ValueChanged<String> onChanged;
  final ValueChanged<String> onSubmitted;

  static const _length = 6;

  @override
  Widget build(BuildContext context) {
    final colors = Palette.of(context);
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final height = math.max(
      54.0,
      MediaQuery.textScalerOf(context).scale(22) + 19,
    );
    return SizedBox(
      height: height,
      child: Stack(
        fit: StackFit.expand,
        children: [
          ExcludeSemantics(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final gap = constraints.maxWidth < 275 ? 4.0 : 7.0;
                return ListenableBuilder(
                  listenable: Listenable.merge([controller, focusNode]),
                  builder: (context, _) => TweenAnimationBuilder<double>(
                    tween: Tween(begin: 0, end: verified ? 1 : 0),
                    duration: reduceMotion
                        ? Duration.zero
                        : const Duration(milliseconds: 340),
                    curve: Curves.easeOutCubic,
                    builder: (context, merge, _) {
                      final code = controller.text;
                      final selected = controller.selection.isValid
                          ? controller.selection.extentOffset
                          : code.length;
                      return Stack(
                        fit: StackFit.expand,
                        children: [
                          if (merge < 1)
                            Opacity(
                              opacity: 1 - merge,
                              child: Row(
                                children: [
                                  for (
                                    var slot = 0;
                                    slot < _length;
                                    slot++
                                  ) ...[
                                    if (slot > 0)
                                      SizedBox(width: gap * (1 - merge)),
                                    Expanded(
                                      child: _OtpDigit(
                                        digit: slot < code.length
                                            ? code[slot]
                                            : '',
                                        focused:
                                            focusNode.hasFocus &&
                                            slot == selected &&
                                            !verified,
                                        merge: merge,
                                        reduceMotion: reduceMotion,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          if (merge > 0)
                            Opacity(
                              opacity: merge,
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  color: colors.mint,
                                  borderRadius: BorderRadius.circular(
                                    height / 2,
                                  ),
                                ),
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    _CheckMark(size: 20, progress: merge),
                                    const SizedBox(width: 8),
                                    Text(
                                      '인증 완료',
                                      style: lettering(
                                        16,
                                        weight: FontWeight.w700,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                        ],
                      );
                    },
                  ),
                );
              },
            ),
          ),
          if (verified)
            Semantics(label: '인증 완료', liveRegion: true)
          else
            Semantics(
              label: '6자리 이메일 인증번호',
              child: TextField(
                controller: controller,
                focusNode: focusNode,
                onChanged: onChanged,
                onSubmitted: onSubmitted,
                keyboardType: TextInputType.number,
                textInputAction: TextInputAction.done,
                autofillHints: const [AutofillHints.oneTimeCode],
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(_length),
                ],
                textAlign: TextAlign.center,
                textAlignVertical: TextAlignVertical.center,
                style: const TextStyle(color: Colors.transparent, fontSize: 22),
                showCursor: false,
                enableSuggestions: false,
                autocorrect: false,
                decoration: const InputDecoration(
                  border: InputBorder.none,
                  isCollapsed: true,
                  filled: false,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _OtpDigit extends StatelessWidget {
  const _OtpDigit({
    required this.digit,
    required this.focused,
    required this.merge,
    required this.reduceMotion,
  });

  final String digit;
  final bool focused;
  final double merge;
  final bool reduceMotion;

  @override
  Widget build(BuildContext context) {
    final colors = Palette.of(context);
    return AnimatedContainer(
      duration: reduceMotion
          ? Duration.zero
          : const Duration(milliseconds: 160),
      decoration: BoxDecoration(
        color: focused ? colors.mint : colors.paper,
        borderRadius: BorderRadius.circular(14 * (1 - merge)),
        border: Border.all(color: focused ? colors.brand : colors.line),
      ),
      alignment: Alignment.center,
      child: digit.isEmpty
          ? focused
                ? Container(
                    width: 2,
                    height: 20,
                    decoration: BoxDecoration(
                      color: colors.brand,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  )
                : null
          : TweenAnimationBuilder<double>(
              key: ValueKey(digit),
              tween: Tween(begin: .75, end: 1),
              duration: reduceMotion
                  ? Duration.zero
                  : const Duration(milliseconds: 235),
              curve: Curves.easeOutBack,
              builder: (context, scale, child) =>
                  Transform.scale(scale: scale, child: child),
              child: Text(digit, style: lettering(22, weight: FontWeight.w700)),
            ),
    );
  }
}

final _letter = RegExp(r'[a-zA-Z]');
final _digit = RegExp(r'[0-9]');
final _symbol = RegExp(r'[\p{P}\p{S}]', unicode: true);

int authPasswordScore(String password) => [
  password.characters.length >= 8,
  _letter.hasMatch(password),
  _digit.hasMatch(password),
  _symbol.hasMatch(password),
].where((condition) => condition).length;

class AuthPasswordStrength extends StatelessWidget {
  const AuthPasswordStrength({super.key, required this.password});

  final String password;

  static const _labels = ['강도 확인', '약함', '보통', '좋음', '강함'];
  @override
  Widget build(BuildContext context) {
    final colors = Palette.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final strengthColors = [
      colors.line,
      const Color(0xFFA75551),
      const Color(0xFFAD754F),
      const Color(0xFFA18A50),
      colors.brand,
    ];
    if (dark) {
      strengthColors[1] = const Color(0xFFD98D87);
      strengthColors[2] = const Color(0xFFD49B76);
      strengthColors[3] = const Color(0xFFE0C078);
    }
    final score = authPasswordScore(password);
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final duration = reduceMotion
        ? Duration.zero
        : const Duration(milliseconds: 340);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ExcludeSemantics(
          child: Row(
            spacing: 6,
            children: [
              for (var index = 0; index < 4; index++)
                Expanded(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: SizedBox(
                      height: 5,
                      child: ColoredBox(
                        color: colors.line,
                        child: TweenAnimationBuilder<double>(
                          tween: Tween(begin: 0, end: index < score ? 1 : 0),
                          duration: duration,
                          curve: Interval(
                            index * .11,
                            .65 + index * .11,
                            curve: Curves.easeOutCubic,
                          ),
                          builder: (context, fill, _) => FractionallySizedBox(
                            widthFactor: fill,
                            alignment: Alignment.centerLeft,
                            child: AnimatedContainer(
                              duration: duration,
                              color: strengthColors[score],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          runSpacing: 4,
          children: [
            Semantics(
              liveRegion: true,
              label: '비밀번호 ${_labels[score]}',
              child: ExcludeSemantics(
                child: AnimatedSwitcher(
                  duration: reduceMotion
                      ? Duration.zero
                      : const Duration(milliseconds: 185),
                  transitionBuilder: (child, animation) => SlideTransition(
                    position: Tween(
                      begin: const Offset(0, .20),
                      end: Offset.zero,
                    ).animate(animation),
                    child: FadeTransition(opacity: animation, child: child),
                  ),
                  child: Text(
                    _labels[score],
                    key: ValueKey(score),
                    style: lettering(13, weight: FontWeight.w700),
                  ),
                ),
              ),
            ),
            Text(
              '8자 이상 · 영문 · 숫자 · 특수문자',
              style: lettering(12, color: colors.muted),
            ),
          ],
        ),
      ],
    );
  }
}

class _CheckMark extends StatelessWidget {
  const _CheckMark({required this.size, required this.progress});

  final double size;
  final double progress;

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size.square(size),
    painter: _CheckPainter(progress, Palette.of(context).forest),
  );
}

class _CheckPainter extends CustomPainter {
  const _CheckPainter(this.progress, this.color);

  final double progress;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..moveTo(size.width * .22, size.height * .50)
      ..lineTo(size.width * .43, size.height * .70)
      ..lineTo(size.width * .79, size.height * .33);
    final metric = path.computeMetrics().first;
    canvas.drawPath(
      metric.extractPath(0, metric.length * progress),
      Paint()
        ..color = color
        ..strokeWidth = 2.1
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..style = PaintingStyle.stroke,
    );
  }

  @override
  bool shouldRepaint(_CheckPainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.color != color;
}
