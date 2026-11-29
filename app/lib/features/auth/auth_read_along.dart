import 'dart:async';
import 'dart:ui' show lerpDouble;

import 'package:material_ui/material_ui.dart';

import '../parent_home/design.dart';

const _readFraction = .8;

class AuthReadAlong extends StatefulWidget {
  const AuthReadAlong({super.key, this.enabled = true});

  final bool enabled;

  @override
  State<AuthReadAlong> createState() => _AuthReadAlongState();
}

class _AuthReadAlongState extends State<AuthReadAlong>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  static const _headline = '아이의 관심사에서\n대화를 시작해요';
  static final _words = RegExp(r'\S+').allMatches(_headline).toList();
  static const _pauseBetweenPasses = Duration(milliseconds: 2300);

  late final _highlight = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 2),
    value: 1,
  );
  Timer? _nextPass;
  bool _visibleWithMotion = false;
  bool _resumed = true;
  bool _playbackAllowed = false;

  bool get _canPlay => widget.enabled && _visibleWithMotion && _resumed;

  @override
  void initState() {
    super.initState();
    final binding = WidgetsBinding.instance;
    final lifecycle = binding.lifecycleState;
    _resumed = lifecycle == null || lifecycle == AppLifecycleState.resumed;
    binding.addObserver(this);
    _highlight.addStatusListener(_onHighlightStatus);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _visibleWithMotion =
        !MediaQuery.disableAnimationsOf(context) &&
        TickerMode.valuesOf(context).enabled &&
        (ModalRoute.of(context)?.isCurrent ?? true);
    _updatePlayback();
  }

  @override
  void didUpdateWidget(covariant AuthReadAlong oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.enabled != widget.enabled) _updatePlayback();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _resumed = state == AppLifecycleState.resumed;
    _updatePlayback();
  }

  void _onHighlightStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed && _canPlay) _scheduleNextPass();
  }

  void _scheduleNextPass() {
    _nextPass ??= Timer(_pauseBetweenPasses, () {
      _nextPass = null;
      if (_canPlay) _highlight.forward(from: 0);
    });
  }

  void _updatePlayback() {
    final canPlay = _canPlay;
    if (_playbackAllowed == canPlay) return;
    _playbackAllowed = canPlay;
    if (canPlay) {
      _highlight.forward(from: 0);
    } else {
      _nextPass?.cancel();
      _nextPass = null;
      _highlight.value = 1;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _nextPass?.cancel();
    _highlight.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Palette.of(context);
    final textScaler = MediaQuery.textScalerOf(context);
    final direction = Directionality.of(context);
    final locale = Localizations.maybeLocaleOf(context);
    final textDefaults = DefaultTextStyle.of(context);

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.hasBoundedWidth
            ? constraints.maxWidth
            : 320.0;
        final style = textDefaults.style.merge(
          lettering(
            width < 300 ? 29 : 33,
            weight: MediaQuery.boldTextOf(context)
                ? FontWeight.bold
                : FontWeight.w800,
            height: 1.35,
          ),
        );
        final paragraph = TextPainter(
          text: TextSpan(text: _headline, style: style),
          textAlign: TextAlign.start,
          textDirection: direction,
          textScaler: textScaler,
          locale: locale,
          textHeightBehavior: textDefaults.textHeightBehavior,
        )..layout(minWidth: width, maxWidth: width);

        final highlights = <({int word, Rect bounds})>[
          for (final (index, word) in _words.indexed)
            for (final box in paragraph.getBoxesForSelection(
              TextSelection(baseOffset: word.start, extentOffset: word.end),
            ))
              (
                word: index,
                bounds: Rect.fromLTRB(
                  (box.left - 4).clamp(0.0, width).toDouble(),
                  box.top + (box.bottom - box.top) * .12,
                  (box.right + 4).clamp(0.0, width).toDouble(),
                  box.bottom - (box.bottom - box.top) * .12,
                ),
              ),
        ];
        paragraph.dispose();

        return CustomPaint(
          painter: _ReadAlongHighlight(
            progress: _highlight,
            highlights: highlights
                .map((highlight) => highlight.bounds)
                .toList(),
            color: Color.lerp(colors.mint, colors.brand, .28)!,
          ),
          child: SizedBox(
            width: width,
            child: Semantics(
              header: true,
              child: AnimatedBuilder(
                animation: _highlight,
                builder: (context, _) {
                  final value = _highlight.value;
                  final activeIndex = highlights.isEmpty
                      ? _words.length - 1
                      : highlights[_activeSegment(value, highlights.length)]
                            .word;
                  final emphasis = _readEmphasis(value);
                  return Text.rich(
                    TextSpan(
                      children: [
                        for (final (index, word) in _words.indexed) ...[
                          if (index > 0)
                            TextSpan(
                              text: _headline.substring(
                                _words[index - 1].end,
                                word.start,
                              ),
                            ),
                          TextSpan(
                            text: word.group(0),
                            style: TextStyle(
                              color: Color.lerp(
                                colors.ink,
                                index == activeIndex
                                    ? colors.forest
                                    : index > activeIndex
                                    ? colors.muted
                                    : colors.ink,
                                emphasis,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    semanticsLabel: _headline,
                    style: style.copyWith(inherit: false, color: colors.ink),
                    textAlign: TextAlign.start,
                    textDirection: direction,
                    textScaler: textScaler,
                    locale: locale,
                    textHeightBehavior: textDefaults.textHeightBehavior,
                  );
                },
              ),
            ),
          ),
        );
      },
    );
  }
}

double _readPosition(double value, int length) =>
    (value / _readFraction).clamp(0.0, 1.0) * length;

int _activeSegment(double value, int length) =>
    _readPosition(value, length).floor().clamp(0, length - 1);

double _readEmphasis(double value) {
  final fade = ((value - _readFraction) / (1 - _readFraction)).clamp(0.0, 1.0);
  return 1 - Curves.easeInOut.transform(fade);
}

class _ReadAlongHighlight extends CustomPainter {
  _ReadAlongHighlight({
    required this.progress,
    required this.highlights,
    required this.color,
  }) : super(repaint: progress);

  final Animation<double> progress;
  final List<Rect> highlights;
  final Color color;

  bool _sharesLine(Rect a, Rect b) =>
      (a.center.dy - b.center.dy).abs() < a.height / 2;

  @override
  void paint(Canvas canvas, Size size) {
    final value = progress.value;
    if (highlights.isEmpty || value >= 1) return;

    final position = _readPosition(value, highlights.length);
    final index = _activeSegment(value, highlights.length);
    final time = (position - index).clamp(0.0, 1.0);
    final travel = (time / .76).clamp(0.0, 1.0);
    final target = highlights[index];
    final previous = index == 0 ? null : highlights[index - 1];
    final next = index + 1 == highlights.length ? null : highlights[index + 1];

    var left = target.left;
    var right = lerpDouble(
      target.left,
      target.right,
      Curves.easeOutCubic.transform(travel),
    )!;
    if (previous != null && _sharesLine(previous, target)) {
      // The leading edge gets there first while the trailing edge catches up.
      left = lerpDouble(
        previous.left,
        target.left,
        Curves.easeInOutCubic.transform(travel),
      )!;
      right = lerpDouble(
        previous.right,
        target.right,
        Curves.easeOutCubic.transform(travel),
      )!;
    }

    if (next != null && !_sharesLine(target, next) && time > .83) {
      final close = Curves.easeInCubic.transform((time - .83) / .17);
      left = lerpDouble(left, right, close)!;
    }

    final shape = Rect.fromLTRB(left, target.top, right, target.bottom);
    canvas.drawRRect(
      RRect.fromRectAndRadius(shape, Radius.circular(target.height * .34)),
      Paint()..color = color.withValues(alpha: _readEmphasis(value)),
    );
  }

  @override
  bool shouldRepaint(covariant _ReadAlongHighlight oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.highlights != highlights ||
      oldDelegate.color != color;
}
