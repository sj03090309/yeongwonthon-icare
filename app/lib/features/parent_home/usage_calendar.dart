import 'package:flutter/physics.dart';
import 'package:material_ui/material_ui.dart';

import 'design.dart';
import 'usage_day.dart';

class UsageCalendarPage extends StatefulWidget {
  const UsageCalendarPage({
    super.key,
    required this.days,
    required this.through,
    required this.sourceLabel,
    this.from,
  });

  final List<UsageDay> days;
  final DateTime through;
  final DateTime? from;
  final String sourceLabel;

  @override
  State<UsageCalendarPage> createState() => _UsageCalendarPageState();
}

class _UsageCalendarPageState extends State<UsageCalendarPage>
    with TickerProviderStateMixin {
  // DesignBookmark Date range uses mass 1 for the grid, labels and month push.
  static const _soft = SpringDescription(mass: 1, stiffness: 260, damping: 24);
  static const _fade = SpringDescription(mass: 1, stiffness: 420, damping: 32);
  static const _push = SpringDescription(mass: 1, stiffness: 420, damping: 41);
  static const _markDuration = Duration(milliseconds: 190);
  static const _cellHeight = 48.0;
  static const _weekdays = ['월', '화', '수', '목', '금', '토', '일'];

  late final _records = {for (final day in widget.days) day.date: day};
  late final _through = _dateOf(widget.through);
  late final _from = widget.from == null ? null : _dateOf(widget.from!);
  late DateTime _day = _through;
  late DateTime _weekEnd = _through;
  late DateTime _month = _monthOf(_day);
  bool _showMonth = false;
  DateTime? _outgoingMonth;
  int _direction = 1;
  late final _pushProgress = AnimationController.unbounded(
    vsync: this,
    value: 1,
  );
  late final _titleProgress = AnimationController.unbounded(
    vsync: this,
    value: 1,
  );
  late final _rows = AnimationController.unbounded(
    vsync: this,
    value: _rowCount(_month).toDouble(),
  );

  bool _rangeMode = false;
  DateTime? _anchor;
  DateTime? _end;
  DateTime? _preview;
  DateTime? _dragOrigin;
  bool _dragging = false;

  static DateTime _dateOf(DateTime day) =>
      DateTime.utc(day.year, day.month, day.day);
  static DateTime _monthOf(DateTime day) => DateTime.utc(day.year, day.month);
  static int _offset(DateTime month) => month.weekday - DateTime.monday;
  static int _length(DateTime month) =>
      DateTime.utc(month.year, month.month + 1, 0).day;
  static int _rowCount(DateTime month) =>
      ((_offset(month) + _length(month)) / 7).ceil();
  static String _longDate(DateTime day) =>
      '${day.year}년 ${day.month}월 ${day.day}일';
  static String _shortDate(DateTime day) => '${day.month}월 ${day.day}일';
  static String _monthLabel(DateTime month) => '${month.year}년 ${month.month}월';

  bool get _reduceMotion => MediaQuery.disableAnimationsOf(context);
  DateTime get _weekStart => _weekEnd.subtract(const Duration(days: 6));
  DateTime get _visibleWeekStart =>
      _from != null && _from.isAfter(_weekStart) ? _from : _weekStart;

  @override
  void dispose() {
    _pushProgress.dispose();
    _titleProgress.dispose();
    _rows.dispose();
    super.dispose();
  }

  void _animate(
    AnimationController controller,
    SpringDescription spring,
    double target,
  ) {
    if (_reduceMotion) {
      controller.value = target;
      return;
    }
    controller.animateWith(
      SpringSimulation(
        spring,
        controller.value,
        target,
        controller.velocity,
        tolerance: const Tolerance(distance: .001, velocity: .01),
      ),
    );
  }

  bool _dateAvailable(DateTime date) =>
      !date.isAfter(_through) && (_from == null || !date.isBefore(_from));

  bool _monthAvailable(DateTime month) =>
      !month.isAfter(_monthOf(_through)) &&
      (_from == null || !month.isBefore(_monthOf(_from)));

  void _toggleMonth() {
    final selected = _selection()?.$2 ?? _weekEnd;
    setState(() {
      if (_showMonth) {
        if (selected.isBefore(_weekStart) || selected.isAfter(_weekEnd)) {
          _weekEnd = selected.add(const Duration(days: 6));
          if (_weekEnd.isAfter(_through)) _weekEnd = _through;
        }
      } else {
        _month = _monthOf(selected);
      }
      _showMonth = !_showMonth;
      _outgoingMonth = null;
      _preview = null;
      _dragOrigin = null;
      _dragging = false;
    });
    _pushProgress.value = 1;
    _titleProgress.value = 1;
    _rows.value = _rowCount(_month).toDouble();
  }

  void _changeMonth(int step) {
    final target = DateTime.utc(_month.year, _month.month + step);
    if (!_monthAvailable(target)) return;
    setState(() {
      _outgoingMonth = _month;
      _month = target;
      _direction = step;
      _preview = null;
    });
    _pushProgress.value = 0;
    _titleProgress.value = 0;
    _animate(_pushProgress, _push, 1);
    _animate(_titleProgress, _fade, 1);
    _animate(_rows, _soft, _rowCount(_month).toDouble());
  }

  void _setMode(bool range) {
    if (range == _rangeMode) return;
    setState(() {
      if (!range && _anchor != null) _day = _end ?? _anchor!;
      _rangeMode = range;
      _anchor = null;
      _end = null;
      _preview = null;
      _dragOrigin = null;
      _dragging = false;
    });
  }

  void _pick(DateTime date) => setState(() {
    if (!_rangeMode) {
      _day = date;
    } else if (date == _anchor) {
      _anchor = null;
      _end = null;
    } else if (_anchor != null && _end == null) {
      _end = date;
    } else {
      _anchor = date;
      _end = null;
    }
    _preview = null;
  });

  (DateTime, DateTime)? _selection({bool withPreview = false}) {
    if (!_rangeMode) return (_day, _day);
    final anchor = _anchor;
    if (anchor == null) return null;
    final last = _end ?? (withPreview ? _preview : null) ?? anchor;
    return last.isBefore(anchor) ? (last, anchor) : (anchor, last);
  }

  DateTime? _dateAt(Offset position, double width) {
    final col = (position.dx * 7 / width).floor();
    final row = (position.dy / _cellHeight).floor();
    if (col < 0 || col > 6 || row < 0 || row >= _rowCount(_month)) return null;
    final number = row * 7 + col - _offset(_month) + 1;
    if (number < 1 || number > _length(_month)) return null;
    final date = DateTime.utc(_month.year, _month.month, number);
    return _dateAvailable(date) ? date : null;
  }

  void _hoverDay(DateTime? hovered) {
    if (!_rangeMode || _anchor == null || _end != null) return;
    final next = hovered == _anchor ? null : hovered;
    if (next != _preview) setState(() => _preview = next);
  }

  void _startDrag() {
    final start = _dragOrigin;
    if (start == null) return;
    setState(() {
      _dragging = true;
      _anchor = start;
      _end = null;
      _preview = null;
    });
  }

  void _finishDrag({required bool save}) {
    if (!_dragging) return;
    setState(() {
      if (save) _end = _preview;
      _preview = null;
      _dragOrigin = null;
      _dragging = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = Palette.of(context);
    final selection = _selection();
    final results = selection == null
        ? null
        : _UsageResults(selection: selection, records: _records);
    return Scaffold(
      appBar: AppBar(title: const Text('날짜별 이용 기록')),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    widget.sourceLabel,
                    style: lettering(13, color: colors.muted),
                  ),
                ),
                TextButton.icon(
                  onPressed: _toggleMonth,
                  icon: const Icon(Icons.calendar_today_outlined, size: 16),
                  label: Text(_showMonth ? '달력 접기' : '달력 보기'),
                ),
              ],
            ),
            Material(
              color: colors.white,
              borderRadius: BorderRadius.circular(16),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(4, 6, 4, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_showMonth) ...[
                      _monthHeader(),
                      _weekdayLabels(_weekdays),
                      _calendarGrid(),
                    ] else ...[
                      Padding(
                        padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
                        child: Text(
                          '${_shortDate(_visibleWeekStart)} ~ ${_shortDate(_weekEnd)}',
                          style: lettering(13, weight: FontWeight.w600),
                        ),
                      ),
                      _weekPicker(),
                    ],
                    Padding(
                      padding: const EdgeInsets.fromLTRB(8, 5, 8, 0),
                      child: SegmentedButton<bool>(
                        expandedInsets: EdgeInsets.zero,
                        showSelectedIcon: false,
                        style: ButtonStyle(
                          minimumSize: const WidgetStatePropertyAll(
                            Size(0, 48),
                          ),
                          shape: const WidgetStatePropertyAll(
                            RoundedRectangleBorder(
                              borderRadius: BorderRadius.all(
                                Radius.circular(10),
                              ),
                            ),
                          ),
                          side: WidgetStatePropertyAll(
                            BorderSide(color: colors.line),
                          ),
                          backgroundColor: WidgetStateProperty.resolveWith(
                            (states) => states.contains(WidgetState.selected)
                                ? colors.mint
                                : colors.white,
                          ),
                          foregroundColor: WidgetStatePropertyAll(
                            colors.forest,
                          ),
                        ),
                        segments: const [
                          ButtonSegment(value: false, label: Text('하루 선택')),
                          ButtonSegment(value: true, label: Text('기간 선택')),
                        ],
                        selected: {_rangeMode},
                        onSelectionChanged: (selection) =>
                            _setMode(selection.single),
                      ),
                    ),
                    if (_rangeMode && (_anchor == null || _end == null))
                      Padding(
                        padding: const EdgeInsets.fromLTRB(12, 7, 12, 2),
                        child: Text(
                          _anchor == null ? '시작 날짜를 선택하세요.' : '종료 날짜를 선택하세요.',
                          style: lettering(13, color: colors.muted),
                        ),
                      )
                    else if (_records.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(12, 7, 12, 2),
                        child: Row(
                          children: [
                            SizedBox.square(
                              dimension: 5,
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  color: colors.brand,
                                  shape: BoxShape.circle,
                                ),
                              ),
                            ),
                            const SizedBox(width: 7),
                            Expanded(
                              child: Text(
                                '점은 이용 기록이 있는 날을 뜻해요.',
                                style: lettering(13, color: colors.muted),
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
            if (results != null) ...[
              const SizedBox(height: 20),
              if (_reduceMotion)
                results
              else
                TweenAnimationBuilder<double>(
                  key: ValueKey(selection),
                  tween: Tween(begin: .68, end: 1),
                  duration: const Duration(milliseconds: 160),
                  curve: Curves.easeOutCubic,
                  child: results,
                  builder: (context, value, child) =>
                      Opacity(opacity: value, child: child),
                ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _weekdayLabels(List<String> labels) => Row(
    children: [
      for (final label in labels)
        Expanded(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              label,
              style: lettering(12, color: Palette.of(context).muted),
            ),
          ),
        ),
    ],
  );

  Widget _weekPicker() {
    final dates = [
      for (var day = 0; day < 7; day++) _weekStart.add(Duration(days: day)),
    ];
    final (first, last) = _selection(withPreview: true) ?? (null, null);
    final preview = _rangeMode && _end == null && _preview != null;
    return Column(
      children: [
        _weekdayLabels([
          for (final date in dates)
            _dateAvailable(date) ? _weekdays[date.weekday - 1] : '',
        ]),
        const SizedBox(height: 3),
        LayoutBuilder(
          builder: (context, constraints) {
            DateTime? dateAt(Offset position) {
              final col = (position.dx * 7 / constraints.maxWidth).floor();
              if (col < 0 || col > 6) return null;
              return _dateAvailable(dates[col]) ? dates[col] : null;
            }

            return _rangeInput(
              dateAt: dateAt,
              horizontal: true,
              child: SizedBox(
                height: _cellHeight,
                child: Row(
                  children: [
                    for (final (col, date) in dates.indexed)
                      Expanded(
                        child: _dateAvailable(date)
                            ? _dayCell(
                                date,
                                first: first,
                                last: last,
                                col: col,
                                preview: preview,
                                interactive: true,
                              )
                            : const SizedBox.expand(),
                      ),
                  ],
                ),
              ),
            );
          },
        ),
      ],
    );
  }

  Widget _monthHeader() => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 10),
    child: Row(
      children: [
        Expanded(
          child: AnimatedBuilder(
            animation: _titleProgress,
            child: Text(
              _monthLabel(_month),
              style: lettering(18, weight: FontWeight.w800),
            ),
            builder: (context, child) {
              final progress = _reduceMotion
                  ? 1.0
                  : _titleProgress.value.clamp(0.0, 1.0);
              return ClipRect(
                child: FractionalTranslation(
                  translation: Offset(0, (1 - progress) * _direction),
                  child: Opacity(opacity: progress, child: child),
                ),
              );
            },
          ),
        ),
        IconButton(
          tooltip: '이전 달',
          style: IconButton.styleFrom(
            backgroundColor: Palette.of(context).paper,
          ),
          onPressed:
              _monthAvailable(DateTime.utc(_month.year, _month.month - 1))
              ? () => _changeMonth(-1)
              : null,
          icon: const Icon(Icons.chevron_left_rounded),
        ),
        const SizedBox(width: 3),
        IconButton(
          tooltip: '다음 달',
          style: IconButton.styleFrom(
            backgroundColor: Palette.of(context).paper,
          ),
          onPressed: _month.isBefore(_monthOf(_through))
              ? () => _changeMonth(1)
              : null,
          icon: const Icon(Icons.chevron_right_rounded),
        ),
      ],
    ),
  );

  Widget _calendarGrid() => LayoutBuilder(
    builder: (context, constraints) {
      final width = constraints.maxWidth;
      final animate = !_reduceMotion;
      return _rangeInput(
        dateAt: (offset) => _dateAt(offset, width),
        child: AnimatedBuilder(
          animation: Listenable.merge([_pushProgress, _rows]),
          child: _monthGrid(_month, interactive: true),
          builder: (context, child) {
            final progress = animate
                ? _pushProgress.value.clamp(0.0, 1.0)
                : 1.0;
            final rows = animate ? _rows.value : _rowCount(_month).toDouble();
            final outgoing = _outgoingMonth;
            return SizedBox(
              height: rows * _cellHeight,
              child: Stack(
                clipBehavior: Clip.hardEdge,
                children: [
                  if (outgoing != null && progress < .999)
                    Positioned(
                      top: 0,
                      left: -progress * _direction * width,
                      width: width,
                      child: ExcludeSemantics(
                        child: Opacity(
                          opacity: 1 - progress,
                          child: _monthGrid(outgoing, interactive: false),
                        ),
                      ),
                    ),
                  Positioned(
                    top: 0,
                    left: (1 - progress) * _direction * width,
                    width: width,
                    child: Opacity(opacity: .4 + .6 * progress, child: child),
                  ),
                ],
              ),
            );
          },
        ),
      );
    },
  );

  Widget _rangeInput({
    required DateTime? Function(Offset position) dateAt,
    required Widget child,
    bool horizontal = false,
  }) {
    if (!_rangeMode) return child;
    void begin(DragDownDetails details) {
      _dragOrigin = dateAt(details.localPosition);
    }

    void update(DragUpdateDetails details) {
      if (_dragging) _hoverDay(dateAt(details.localPosition));
    }

    void end(DragEndDetails details) => _finishDrag(save: true);
    void cancel() => _finishDrag(save: false);

    return MouseRegion(
      onHover: _dragging
          ? null
          : (event) => _hoverDay(dateAt(event.localPosition)),
      onExit: _dragging ? null : (_) => _hoverDay(null),
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onPanDown: horizontal ? null : begin,
        onPanStart: horizontal ? null : (_) => _startDrag(),
        onPanUpdate: horizontal ? null : update,
        onPanEnd: horizontal ? null : end,
        onPanCancel: horizontal ? null : cancel,
        onHorizontalDragDown: horizontal ? begin : null,
        onHorizontalDragStart: horizontal ? (_) => _startDrag() : null,
        onHorizontalDragUpdate: horizontal ? update : null,
        onHorizontalDragEnd: horizontal ? end : null,
        onHorizontalDragCancel: horizontal ? cancel : null,
        child: child,
      ),
    );
  }

  Widget _monthGrid(DateTime month, {required bool interactive}) {
    final span = _selection(withPreview: true);
    final preview = _rangeMode && _end == null && _preview != null;
    final (first, last) = span ?? (null, null);
    return Column(
      children: [
        for (var row = 0; row < _rowCount(month); row++)
          SizedBox(
            height: _cellHeight,
            child: Row(
              children: [
                for (var col = 0; col < 7; col++)
                  Expanded(
                    child: _monthCell(
                      month,
                      row * 7 + col - _offset(month) + 1,
                      first: first,
                      last: last,
                      col: col,
                      preview: preview,
                      interactive: interactive,
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _monthCell(
    DateTime month,
    int number, {
    required DateTime? first,
    required DateTime? last,
    required int col,
    required bool preview,
    required bool interactive,
  }) {
    if (number < 1 || number > _length(month)) return const SizedBox.expand();
    return _dayCell(
      DateTime.utc(month.year, month.month, number),
      first: first,
      last: last,
      col: col,
      preview: preview,
      interactive: interactive,
      firstInMonth: number == 1,
      lastInMonth: number == _length(month),
    );
  }

  Widget _dayCell(
    DateTime date, {
    required DateTime? first,
    required DateTime? last,
    required int col,
    required bool preview,
    required bool interactive,
    bool firstInMonth = false,
    bool lastInMonth = false,
  }) {
    final colors = Palette.of(context);
    final selectable = _dateAvailable(date);
    final picked =
        first != null && !date.isBefore(first) && !date.isAfter(last!);
    final selectedEnd = date == first || (date == last && !preview);
    final observed = _records.containsKey(date);
    final accessibilityStatus = !selectable
        ? '조회 범위 밖'
        : observed
        ? '이용 기록 있음'
        : '기록 없음';
    final duration = _reduceMotion ? Duration.zero : _markDuration;
    final VoidCallback? select = selectable && interactive
        ? () => _pick(date)
        : null;
    const cap = Radius.circular(18);
    final markFill = preview ? colors.mint.withValues(alpha: .55) : colors.mint;
    return Semantics(
      button: true,
      enabled: selectable,
      selected: picked,
      label: '${_longDate(date)}, $accessibilityStatus',
      onTap: select,
      child: ExcludeSemantics(
        child: InkWell(
          onTap: select,
          canRequestFocus: selectable,
          borderRadius: BorderRadius.circular(12),
          child: Stack(
            alignment: Alignment.center,
            children: [
              Positioned.fill(
                top: 6,
                bottom: 6,
                child: AnimatedOpacity(
                  duration: duration,
                  curve: picked ? Curves.easeOutCubic : Curves.easeInCubic,
                  opacity: picked && first != last ? 1 : 0,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: markFill,
                      borderRadius: BorderRadius.horizontal(
                        left: date == first || firstInMonth || col == 0
                            ? cap
                            : Radius.zero,
                        right: date == last || lastInMonth || col == 6
                            ? cap
                            : Radius.zero,
                      ),
                    ),
                  ),
                ),
              ),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  '${date.day}',
                  style: lettering(
                    14,
                    color: selectable
                        ? colors.ink
                        : colors.muted.withValues(alpha: .56),
                    weight: picked ? FontWeight.w700 : FontWeight.w500,
                  ),
                ),
              ),
              AnimatedScale(
                duration: duration,
                curve: selectedEnd ? Curves.easeOutCubic : Curves.easeInCubic,
                scale: selectedEnd ? 1 : 0,
                child: SizedBox.square(
                  dimension: 36,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: colors.forest,
                      shape: BoxShape.circle,
                    ),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        '${date.day}',
                        style: lettering(
                          14,
                          color: colors.onForest,
                          weight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              if (observed)
                Positioned(
                  bottom: 5,
                  child: SizedBox.square(
                    dimension: 4,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: selectedEnd ? colors.onForest : colors.brand,
                        shape: BoxShape.circle,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _UsageResults extends StatelessWidget {
  const _UsageResults({required this.selection, required this.records});

  final (DateTime, DateTime) selection;
  final Map<DateTime, UsageDay> records;

  @override
  Widget build(BuildContext context) {
    final colors = Palette.of(context);
    final (first, last) = selection;
    final isRange = first != last;
    final firstLabel = _UsageCalendarPageState._shortDate(first);
    final title = isRange
        ? '$firstLabel ~ ${_UsageCalendarPageState._shortDate(last)}'
        : firstLabel;
    final days =
        records.values
            .where(
              (day) => !day.date.isBefore(first) && !day.date.isAfter(last),
            )
            .toList()
          ..sort((a, b) => a.date.compareTo(b.date));
    final spanDays = last.difference(first).inDays + 1;
    final total = formatUsageDuration(
      totalUsageMs(days.map((day) => day.totalMs)),
    );
    return Semantics(
      liveRegion: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: colors.white,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (isRange || days.isNotEmpty)
                Semantics(
                  header: true,
                  child: Text(
                    title,
                    style: lettering(17, weight: FontWeight.w700),
                  ),
                ),
              if (days.isEmpty)
                Text(
                  isRange ? '선택한 기간에 이용 기록이 없어요.' : '$firstLabel에는 이용 기록이 없어요.',
                  style: lettering(15, color: colors.muted),
                )
              else ...[
                const SizedBox(height: 3),
                Text.rich(
                  TextSpan(
                    text: '기록된 이용시간 ',
                    children: [
                      TextSpan(
                        text: total,
                        style: lettering(24, weight: FontWeight.w800),
                      ),
                      if (isRange)
                        TextSpan(text: ' · ${days.length}/$spanDays일 기록'),
                    ],
                  ),
                  style: lettering(13, color: colors.muted),
                ),
                const SizedBox(height: 14),
                Divider(height: 1, color: colors.line),
                const SizedBox(height: 12),
                Semantics(
                  header: true,
                  child: Text(
                    '앱별 이용시간',
                    style: lettering(14, color: colors.muted),
                  ),
                ),
              ],
              for (final (index, day) in days.indexed) ...[
                if (index != 0) Divider(height: 20, color: colors.line),
                if (isRange)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 5),
                    child: Wrap(
                      spacing: 8,
                      children: [
                        Text(
                          _UsageCalendarPageState._shortDate(day.date),
                          style: lettering(15, weight: FontWeight.w700),
                        ),
                        Text(
                          formatUsageDuration(day.totalMs),
                          style: lettering(14, color: colors.muted),
                        ),
                      ],
                    ),
                  ),
                for (final (index, app) in day.apps.indexed) ...[
                  if (index != 0) Divider(height: 1, color: colors.line),
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Row(
                      children: [
                        Expanded(
                          flex: 3,
                          child: Text(app.name, style: lettering(15)),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          flex: 2,
                          child: Text(
                            formatUsageDuration(app.durationMs),
                            textAlign: TextAlign.end,
                            style: lettering(15, weight: FontWeight.w700),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }
}
