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

  late final _records = {for (final day in widget.days) day.date: day};
  late final _through = _dateOf(widget.through);
  late final _from = widget.from == null ? null : _dateOf(widget.from!);
  late DateTime _day = _through;
  late DateTime _month = _monthOf(_day);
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
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('날짜별 이용 기록')),
    body: SafeArea(
      top: false,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(6, 0, 6, 12),
            child: Text(
              _from == null
                  ? '${widget.sourceLabel} · ${_shortDate(_through)} 기준'
                  : '${widget.sourceLabel} · ${_shortDate(_from)} ~ ${_shortDate(_through)}',
              style: lettering(13, color: Palette.muted),
            ),
          ),
          Material(
            color: Palette.white,
            borderRadius: BorderRadius.circular(16),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(0, 10, 0, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _monthHeader(),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      for (final weekday in ['월', '화', '수', '목', '금', '토', '일'])
                        Expanded(
                          child: Center(
                            child: Text(
                              weekday,
                              style: lettering(12, color: Palette.muted),
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 3),
                  _calendarGrid(),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 2,
                      children: [
                        for (final range in [false, true])
                          ChoiceChip(
                            key: ValueKey(
                              range ? 'usage-range-mode' : 'usage-day-mode',
                            ),
                            label: Text(range ? '기간 선택' : '하루 선택'),
                            selected: _rangeMode == range,
                            onSelected: (_) => _setMode(range),
                            selectedColor: Palette.mint,
                          ),
                      ],
                    ),
                  ),
                  if (_rangeMode)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
                      child: Text(
                        _anchor == null
                            ? '시작 날짜를 선택하세요.'
                            : _end == null
                            ? '종료 날짜를 선택하세요.'
                            : '날짜를 눌러 기간을 다시 선택할 수 있어요.',
                        style: lettering(12, color: Palette.muted),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          _UsageResults(selection: _selection(), records: _records),
        ],
      ),
    ),
  );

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
          style: IconButton.styleFrom(backgroundColor: Palette.paper),
          onPressed:
              _monthAvailable(DateTime.utc(_month.year, _month.month - 1))
              ? () => _changeMonth(-1)
              : null,
          icon: const Icon(Icons.chevron_left_rounded),
        ),
        const SizedBox(width: 3),
        IconButton(
          tooltip: '다음 달',
          style: IconButton.styleFrom(backgroundColor: Palette.paper),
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
      return MouseRegion(
        onHover: _rangeMode && !_dragging
            ? (event) => _hoverDay(_dateAt(event.localPosition, width))
            : null,
        onExit: _rangeMode && !_dragging ? (_) => _hoverDay(null) : null,
        child: GestureDetector(
          behavior: HitTestBehavior.translucent,
          onPanDown: _rangeMode
              ? (event) => _dragOrigin = _dateAt(event.localPosition, width)
              : null,
          onPanStart: _rangeMode ? (_) => _startDrag() : null,
          onPanUpdate: _rangeMode
              ? (event) {
                  if (_dragging) _hoverDay(_dateAt(event.localPosition, width));
                }
              : null,
          onPanEnd: _rangeMode ? (_) => _finishDrag(save: true) : null,
          onPanCancel: _rangeMode ? () => _finishDrag(save: false) : null,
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
        ),
      );
    },
  );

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
                    child: _dayCell(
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

  Widget _dayCell(
    DateTime month,
    int number, {
    required DateTime? first,
    required DateTime? last,
    required int col,
    required bool preview,
    required bool interactive,
  }) {
    if (number < 1 || number > _length(month)) return const SizedBox.expand();
    final date = DateTime.utc(month.year, month.month, number);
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
    final markFill = preview
        ? Palette.mint.withValues(alpha: .55)
        : Palette.mint;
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
                        left: date == first || number == 1 || col == 0
                            ? cap
                            : Radius.zero,
                        right:
                            date == last || number == _length(month) || col == 6
                            ? cap
                            : Radius.zero,
                      ),
                    ),
                  ),
                ),
              ),
              Text(
                '$number',
                style: lettering(
                  14,
                  color: selectable
                      ? Palette.ink
                      : Palette.muted.withValues(alpha: .56),
                  weight: picked ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
              AnimatedScale(
                duration: duration,
                curve: selectedEnd ? Curves.easeOutCubic : Curves.easeInCubic,
                scale: selectedEnd ? 1 : 0,
                child: SizedBox.square(
                  dimension: 36,
                  child: DecoratedBox(
                    decoration: const BoxDecoration(
                      color: Palette.forest,
                      shape: BoxShape.circle,
                    ),
                    child: Center(
                      child: Text(
                        '$number',
                        style: lettering(
                          14,
                          color: Palette.white,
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
                        color: selectedEnd ? Palette.white : Palette.brand,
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

  final (DateTime, DateTime)? selection;
  final Map<DateTime, UsageDay> records;

  @override
  Widget build(BuildContext context) {
    final span = selection;
    if (span == null) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6),
        child: Text(
          '기간을 선택하면 이용 기록이 표시돼요.',
          style: lettering(14, color: Palette.muted),
        ),
      );
    }
    final (first, last) = span;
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
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (first != last)
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 0, 6, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${_UsageCalendarPageState._shortDate(first)} ~ ${_UsageCalendarPageState._shortDate(last)}',
                    style: lettering(18, weight: FontWeight.w800),
                  ),
                  if (days.isNotEmpty)
                    Text(
                      '기록된 이용시간 $total · ${days.length}/$spanDays일 기록',
                      style: lettering(13, color: Palette.muted),
                    ),
                ],
              ),
            ),
          if (days.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Text(
                first == last
                    ? '${_UsageCalendarPageState._shortDate(first)}에는 이용 기록이 없어요.'
                    : '선택한 기간에 이용 기록이 없어요.',
                style: lettering(15, color: Palette.muted),
              ),
            ),
          for (final day in days)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Material(
                color: Palette.white,
                borderRadius: BorderRadius.circular(16),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        _UsageCalendarPageState._shortDate(day.date),
                        style: lettering(17, weight: FontWeight.w800),
                      ),
                      Text(
                        '기록된 이용시간 ${formatUsageDuration(day.totalMs)}',
                        style: lettering(
                          13,
                          weight: FontWeight.w700,
                          color: Palette.forest,
                        ),
                      ),
                      const SizedBox(height: 8),
                      for (final app in day.apps)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 3),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(app.name, style: lettering(14)),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                formatUsageDuration(app.durationMs),
                                style: lettering(14, weight: FontWeight.w700),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
