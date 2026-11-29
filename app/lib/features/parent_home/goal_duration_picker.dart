import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'design.dart';

/// Flutter adaptation of Kokonut UI Wheel Picker by @dorianbaffier (MIT).
/// https://kokonutui.com
class GoalDurationPicker extends StatefulWidget {
  const GoalDurationPicker({
    super.key,
    required this.initialMinutes,
    required this.enabled,
    required this.onSelection,
  });

  final int initialMinutes;
  final bool enabled;

  /// A null value means at least one wheel has not settled on an option yet.
  final ValueChanged<int?> onSelection;

  @override
  State<GoalDurationPicker> createState() => _GoalDurationPickerState();
}

class _GoalDurationPickerState extends State<GoalDurationPicker> {
  late int _hours = widget.initialMinutes ~/ 60;
  late int _minutes = widget.initialMinutes % 60;
  bool _hourMoving = false;
  bool _minuteMoving = false;

  void _report() {
    widget.onSelection(
      _hourMoving || _minuteMoving ? null : _hours * 60 + _minutes,
    );
  }

  void _hourSettled(int value) {
    setState(() {
      _hourMoving = false;
      _hours = value;
      if (value == 24) {
        _minutes = 0;
        _minuteMoving = false;
      }
    });
    _report();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Palette.of(context);
    final itemExtent = math.max(
      48.0,
      MediaQuery.textScalerOf(context).scale(22) * 1.25 + 8,
    );
    return Container(
      height: itemExtent * 4,
      decoration: BoxDecoration(
        color: colors.paper,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          Positioned(
            left: 8,
            right: 8,
            child: Container(
              height: itemExtent,
              decoration: BoxDecoration(
                color: colors.mint,
                borderRadius: BorderRadius.circular(10),
              ),
            ),
          ),
          Row(
            children: [
              Expanded(
                child: _DurationDrum(
                  key: const ValueKey('goal-hours-wheel'),
                  label: '시간',
                  initial: _hours,
                  maximum: 24,
                  itemExtent: itemExtent,
                  enabled: widget.enabled,
                  display: (value) => '$value시간',
                  onMoving: () {
                    _hourMoving = true;
                    _report();
                  },
                  onSettled: _hourSettled,
                ),
              ),
              Expanded(
                child: _hours == 24
                    ? Semantics(
                        label: '분',
                        value: '0분',
                        excludeSemantics: true,
                        child: Center(child: Text('00분', style: _wheelType)),
                      )
                    : _DurationDrum(
                        key: const ValueKey('goal-minutes-wheel'),
                        label: '분',
                        initial: _minutes,
                        maximum: 59,
                        itemExtent: itemExtent,
                        enabled: widget.enabled,
                        display: (value) =>
                            '${value.toString().padLeft(2, '0')}분',
                        onMoving: () {
                          if (_hours == 24) return;
                          _minuteMoving = true;
                          _report();
                        },
                        onSettled: (value) {
                          if (_hours == 24) return;
                          _minuteMoving = false;
                          _minutes = value;
                          _report();
                        },
                      ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

final _wheelType = lettering(22, weight: FontWeight.w700, height: 1.16);

class _DurationDrum extends StatefulWidget {
  const _DurationDrum({
    super.key,
    required this.label,
    required this.initial,
    required this.maximum,
    required this.itemExtent,
    required this.enabled,
    required this.display,
    required this.onMoving,
    required this.onSettled,
  });

  final String label;
  final int initial, maximum;
  final double itemExtent;
  final bool enabled;
  final String Function(int) display;
  final VoidCallback onMoving;
  final ValueChanged<int> onSettled;

  @override
  State<_DurationDrum> createState() => _DurationDrumState();
}

class _DurationDrumState extends State<_DurationDrum> {
  late int _selected = widget.initial;
  late final _controller = FixedExtentScrollController(
    initialItem: widget.initial,
    keepScrollOffset: false,
  );

  bool _onScroll(ScrollNotification notification) {
    final metrics = notification.metrics;
    if (notification.depth != 0 || metrics is! FixedExtentMetrics) return false;
    if (notification is ScrollStartNotification && widget.enabled) {
      widget.onMoving();
    }
    if (notification is ScrollEndNotification &&
        (metrics.pixels - metrics.itemIndex * widget.itemExtent).abs() < .01) {
      setState(() => _selected = metrics.itemIndex);
      widget.onSettled(_selected);
    }
    return false;
  }

  void _select(int index) {
    if (!widget.enabled || !_controller.hasClients) return;
    final target = index.clamp(0, widget.maximum);
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.jumpToItem(target);
    } else {
      _controller.animateToItem(
        target,
        duration: const Duration(milliseconds: 380),
        curve: Curves.easeOutCubic,
      );
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final increase = widget.enabled && _selected < widget.maximum;
    final decrease = widget.enabled && _selected > 0;
    return Semantics(
      label: widget.label,
      value: widget.display(_selected),
      increasedValue: increase ? widget.display(_selected + 1) : null,
      decreasedValue: decrease ? widget.display(_selected - 1) : null,
      onIncrease: increase ? () => _select(_selected + 1) : null,
      onDecrease: decrease ? () => _select(_selected - 1) : null,
      child: ExcludeSemantics(
        child: CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.arrowUp): () =>
                _select(_selected + 1),
            const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
                _select(_selected - 1),
            const SingleActivator(LogicalKeyboardKey.home): () => _select(0),
            const SingleActivator(LogicalKeyboardKey.end): () =>
                _select(widget.maximum),
          },
          child: Focus(
            canRequestFocus: widget.enabled,
            child: NotificationListener<ScrollNotification>(
              onNotification: _onScroll,
              child: ListWheelScrollView.useDelegate(
                controller: _controller,
                physics: widget.enabled
                    ? _DurationWheelPhysics(
                        itemExtent: widget.itemExtent,
                        reduceMotion: MediaQuery.disableAnimationsOf(context),
                        parent: const BouncingScrollPhysics(),
                      )
                    : const NeverScrollableScrollPhysics(),
                itemExtent: widget.itemExtent,
                diameterRatio: 1.0,
                perspective: .001,
                squeeze: 1.3,
                overAndUnderCenterOpacity: .48,
                childDelegate: ListWheelChildBuilderDelegate(
                  childCount: widget.maximum + 1,
                  builder: (_, index) => GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: widget.enabled ? () => _select(index) : null,
                    child: Center(
                      child: Text(widget.display(index), style: _wheelType),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DurationWheelPhysics extends FixedExtentScrollPhysics {
  const _DurationWheelPhysics({
    required this.itemExtent,
    required this.reduceMotion,
    super.parent,
  });

  final double itemExtent;
  final bool reduceMotion;

  @override
  _DurationWheelPhysics applyTo(ScrollPhysics? ancestor) =>
      _DurationWheelPhysics(
        itemExtent: itemExtent,
        reduceMotion: reduceMotion,
        parent: buildParent(ancestor),
      );

  @override
  Simulation? createBallisticSimulation(
    ScrollMetrics position,
    double velocity,
  ) {
    final start = position.pixels;
    final projected = start + (reduceMotion ? 0 : velocity * .32);
    final target = ((projected / itemExtent).round() * itemExtent).clamp(
      position.minScrollExtent,
      position.maxScrollExtent,
    );
    if ((start - target).abs() < .01) return null;
    final atEdge =
        target == position.minScrollExtent ||
        target == position.maxScrollExtent;
    return ScrollSpringSimulation(
      reduceMotion
          ? const SpringDescription(mass: 1, stiffness: 3600, damping: 120)
          : const SpringDescription(mass: 1, stiffness: 140, damping: 24),
      start,
      target,
      reduceMotion || atEdge ? 0 : velocity,
      tolerance: toleranceFor(position),
    );
  }
}
