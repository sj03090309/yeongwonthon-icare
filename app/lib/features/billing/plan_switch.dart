import 'dart:math' as math;

import 'package:flutter/rendering.dart' show OverflowBoxFit;
import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import '../parent_home/design.dart';
import 'billing_data.dart';

/// Integrates the two edges independently so reversing direction preserves
/// their velocity, including during a fast series of plan selections.
class BillingPlanSwitch extends StatefulWidget {
  const BillingPlanSwitch({
    super.key,
    required this.plans,
    required this.selected,
    required this.onSelected,
  });

  final List<BillingPlan> plans;
  final BillingPlanId selected;
  final ValueChanged<BillingPlanId>? onSelected;

  @override
  State<BillingPlanSwitch> createState() => _BillingPlanSwitchState();
}

class _BillingPlanSwitchState extends State<BillingPlanSwitch>
    with SingleTickerProviderStateMixin {
  late final _leading = _PlanSpring(index);
  late final _trailing = _PlanSpring(index + 1);
  late final Ticker _ticker = createTicker(_tick);
  final _clock = _SpringClock();
  late bool _movingRight;
  bool _reduceMotion = false;

  double get index =>
      widget.plans.indexWhere((plan) => plan.id == widget.selected).toDouble();

  @override
  void initState() {
    super.initState();
    // Establish the springs at the initial selection before the first update.
    _leading.jump(index);
    _trailing.jump(index + 1);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (_reduceMotion) {
      _ticker.stop();
      _clock.reset();
      _leading.jump(index);
      _trailing.jump(index + 1);
    }
  }

  @override
  void didUpdateWidget(covariant BillingPlanSwitch oldWidget) {
    super.didUpdateWidget(oldWidget);
    final previousIndex = oldWidget.plans.indexWhere(
      (plan) => plan.id == oldWidget.selected,
    );
    if (index == previousIndex) return;
    if (_reduceMotion) {
      _leading.jump(index);
      _trailing.jump(index + 1);
      return;
    }
    _movingRight = index > previousIndex;
    _leading.target = index;
    _trailing.target = index + 1;
    if (!_ticker.isActive) _ticker.start();
  }

  void _tick(Duration time) {
    final dt = _clock.tick(time);
    // DesignBookmark Plan switch: leading edge snaps, trailing edge follows.
    final left = _leading.step(
      dt,
      stiffness: _movingRight ? 190 : 620,
      damping: _movingRight ? 19 : 36,
    );
    final right = _trailing.step(
      dt,
      stiffness: _movingRight ? 620 : 190,
      damping: _movingRight ? 36 : 19,
    );
    if (left && right) {
      _ticker.stop();
      _clock.reset();
    }
    setState(() {});
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: Palette.of(context).paper,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: Palette.of(context).line),
    ),
    child: Padding(
      padding: const EdgeInsets.all(4),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final slot = constraints.maxWidth / widget.plans.length;
          final left = _leading.position * slot;
          final width = math.max(
            math.min(36.0, slot),
            _trailing.position * slot - left,
          );
          return ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: Stack(
              children: [
                Positioned(
                  left: left,
                  width: width,
                  top: 0,
                  bottom: 0,
                  child: DecoratedBox(
                    key: const ValueKey('plan-switch-thumb'),
                    decoration: BoxDecoration(
                      color: Palette.of(context).white,
                      borderRadius: const BorderRadius.all(Radius.circular(12)),
                      boxShadow: const [
                        BoxShadow(
                          color: Color(0x120F1720),
                          blurRadius: 5,
                          offset: Offset(0, 1),
                        ),
                      ],
                    ),
                  ),
                ),
                Material(
                  color: Colors.transparent,
                  child: Row(
                    children: [
                      for (final plan in widget.plans)
                        Expanded(
                          child: Semantics(
                            selected: widget.selected == plan.id,
                            button: true,
                            child: InkWell(
                              borderRadius: BorderRadius.circular(12),
                              onTap: widget.onSelected == null
                                  ? null
                                  : () => widget.onSelected?.call(plan.id),
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(
                                  minHeight: 48,
                                ),
                                child: Center(
                                  child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Text(
                                      plan.id.label,
                                      style: lettering(
                                        14,
                                        color: widget.selected == plan.id
                                            ? Palette.of(context).forest
                                            : Palette.of(context).muted,
                                        weight: FontWeight.w700,
                                      ),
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
              ],
            ),
          );
        },
      ),
    ),
  );
}

class BillingRollingPrice extends StatefulWidget {
  const BillingRollingPrice({
    super.key,
    required this.won,
    required this.spokenPrice,
  });

  final int won;
  final String spokenPrice;

  @override
  State<BillingRollingPrice> createState() => _BillingRollingPriceState();
}

class _BillingRollingPriceState extends State<BillingRollingPrice>
    with SingleTickerProviderStateMixin {
  final _digits = <_PlanSpring>[];
  final _clock = _SpringClock();
  late final Ticker _ticker = createTicker(_tick);
  bool _reduceMotion = false;
  double _elapsed = 0;

  String get _value => widget.won.toString();

  void _retarget({required bool snap}) {
    final length = _value.length;
    while (_digits.length < length) {
      _digits.add(_PlanSpring(0));
    }
    for (var i = 0; i < _digits.length; i++) {
      final digit = i < length ? int.parse(_value[length - i - 1]) : 0;
      if (snap) {
        _digits[i].jump(digit.toDouble());
      } else {
        _digits[i].target = digit.toDouble();
      }
    }
  }

  @override
  void initState() {
    super.initState();
    _retarget(snap: true);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (_reduceMotion) {
      _ticker.stop();
      _clock.reset();
      _retarget(snap: true);
    }
  }

  @override
  void didUpdateWidget(covariant BillingRollingPrice oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.won == oldWidget.won) return;
    _retarget(snap: _reduceMotion);
    _elapsed = 0;
    if (!_reduceMotion && !_ticker.isActive) _ticker.start();
  }

  void _tick(Duration time) {
    final dt = _clock.tick(time);
    _elapsed += dt;
    var done = true;
    for (var i = 0; i < _digits.length; i++) {
      final order = math.max(0, _value.length - i - 1);
      // Each drum starts 45 ms after the digit to its left.
      if (_digits[i].settled) continue;
      if (_elapsed < order * .045) {
        done = false;
        continue;
      }
      final settled = _digits[i].step(
        dt,
        stiffness: 260,
        damping: 22 + 2.0 * order,
      );
      done = done && settled;
    }
    if (done) {
      _ticker.stop();
      _clock.reset();
    }
    setState(() {});
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final style = lettering(38, weight: FontWeight.w800, height: 1);
    final unit = lettering(
      19,
      color: Palette.of(context).muted,
      weight: FontWeight.w700,
    );
    final height = MediaQuery.textScalerOf(context).scale(44);
    final spriteWidth = height * .62;
    final length = _value.length;
    return Semantics(
      label: widget.spokenPrice,
      excludeSemantics: true,
      child: FittedBox(
        alignment: Alignment.centerLeft,
        fit: BoxFit.scaleDown,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            for (var index = length - 1; index >= 0; index--) ...[
              if (index != length - 1 && (index + 1) % 3 == 0)
                Text(',', style: style),
              SizedBox(
                width: spriteWidth,
                height: height,
                child: ClipRect(
                  child: Stack(
                    children: [
                      for (var digit = 0; digit < 10; digit++)
                        Positioned(
                          top: (digit - _digits[index].position) * height,
                          left: 0,
                          right: 0,
                          height: height,
                          child: Center(child: Text('$digit', style: style)),
                        ),
                    ],
                  ),
                ),
              ),
            ],
            Padding(
              padding: const EdgeInsets.only(left: 4),
              child: Text('원', style: unit),
            ),
          ],
        ),
      ),
    );
  }
}

class BillingRollingLine extends StatelessWidget {
  const BillingRollingLine({super.key, required this.label});

  final String label;

  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
    duration: MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 480),
    switchInCurve: const _SpringCurve(stiffness: 420, damping: 32),
    switchOutCurve: const _SpringCurve(stiffness: 420, damping: 32),
    layoutBuilder: (current, previous) => ClipRect(
      child: Stack(
        alignment: Alignment.centerLeft,
        children: [...previous, ?current],
      ),
    ),
    transitionBuilder: (child, animation) => AnimatedBuilder(
      animation: animation,
      child: child,
      builder: (context, child) => Opacity(
        opacity: animation.value.clamp(0, 1),
        child: FractionalTranslation(
          translation: Offset(
            0,
            (animation.status == AnimationStatus.reverse ? -1 : 1) *
                (1 - animation.value),
          ),
          child: child,
        ),
      ),
    ),
    child: Text(
      label,
      key: ValueKey(label),
      style: lettering(14, color: Palette.of(context).muted),
    ),
  );
}

// The reference integrator uses four semi-implicit Euler substeps per frame
// and caps the elapsed time after a suspended frame.
class _PlanSpring {
  _PlanSpring(this.position) : target = position;

  double position;
  double target;
  double _velocity = 0;

  bool get settled =>
      (position - target).abs() < .001 && _velocity.abs() < .001;

  void jump(double value) {
    position = target = value;
    _velocity = 0;
  }

  bool step(double dt, {required double stiffness, required double damping}) {
    final step = dt / 4;
    for (var i = 0; i < 4; i++) {
      final acceleration =
          -stiffness * (position - target) - damping * _velocity;
      _velocity += acceleration * step;
      position += _velocity * step;
    }
    if (!settled) return false;
    jump(target);
    return true;
  }
}

class _SpringClock {
  Duration _previous = Duration.zero;

  double tick(Duration time) {
    final dt =
        (time - _previous).inMicroseconds / Duration.microsecondsPerSecond;
    _previous = time;
    return math.min(dt, 1 / 30);
  }

  void reset() => _previous = Duration.zero;
}

class _SpringCurve extends Curve {
  const _SpringCurve({required this.stiffness, required this.damping});

  final double stiffness;
  final double damping;

  @override
  double transformInternal(double t) {
    final spring = _PlanSpring(0)..target = 1;
    const frames = 29;
    for (var frame = 0; frame < frames * t; frame++) {
      final remainder = t * frames - frame;
      spring.step(
        math.min(remainder, 1) / 60,
        stiffness: stiffness,
        damping: damping,
      );
    }
    return spring.position;
  }
}

class BillingPlanAction extends StatefulWidget {
  const BillingPlanAction({
    super.key,
    required this.busy,
    required this.complete,
    required this.label,
    required this.onPressed,
  });

  final bool busy;
  final bool complete;
  final String label;
  final VoidCallback? onPressed;

  @override
  State<BillingPlanAction> createState() => _BillingPlanActionState();
}

class _BillingPlanActionState extends State<BillingPlanAction>
    with SingleTickerProviderStateMixin {
  late final _width = _PlanSpring(widget.busy ? 0 : 1);
  final _scale = _PlanSpring(1);
  final _clock = _SpringClock();
  late final _ticker = createTicker(_tick);
  double _turns = 0;
  bool _reduceMotion = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (_reduceMotion) {
      _width.jump(widget.busy ? 0 : 1);
      _scale.jump(1);
      _ticker.stop();
      _clock.reset();
    } else if (widget.busy && !_ticker.isActive) {
      _ticker.start();
    }
  }

  @override
  void didUpdateWidget(covariant BillingPlanAction oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.busy == oldWidget.busy &&
        widget.complete == oldWidget.complete) {
      return;
    }
    _width.target = widget.busy ? 0 : 1;
    if (_reduceMotion) {
      _width.jump(_width.target);
      return;
    }
    if (widget.busy) _scale.position = .94;
    if (widget.complete) _scale.position = .92;
    if (!_ticker.isActive) _ticker.start();
  }

  void _tick(Duration time) {
    final dt = _clock.tick(time);
    final widthSettled = _width.step(dt, stiffness: 260, damping: 24);
    final scaleSettled = _scale.step(dt, stiffness: 520, damping: 16);
    if (widget.busy) {
      _turns = (_turns + 1.3 * dt) % 1;
    } else if (widthSettled && scaleSettled) {
      _ticker.stop();
      _clock.reset();
    }
    setState(() {});
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    label: widget.busy ? '이용권 변경 중…' : null,
    child: LayoutBuilder(
      builder: (context, constraints) {
        final full = constraints.maxWidth;
        final minimum = math.min(48.0, full);
        final width =
            minimum + (full - minimum) * _width.position.clamp(0, 1.03);
        return Center(
          heightFactor: 1,
          child: Transform.scale(
            scale: _scale.position,
            child: SizedBox(
              width: width,
              child: FilledButton(
                style: FilledButton.styleFrom(
                  minimumSize: const Size(0, 48),
                  padding: const EdgeInsets.symmetric(vertical: 9),
                  disabledBackgroundColor: widget.busy || widget.complete
                      ? Palette.of(context).forest
                      : null,
                  disabledForegroundColor: widget.busy || widget.complete
                      ? Palette.of(context).onForest
                      : null,
                ),
                onPressed: widget.onPressed,
                child: widget.busy
                    ? RotationTransition(
                        turns: AlwaysStoppedAnimation(_turns),
                        child: SizedBox.square(
                          dimension: 18,
                          child: CircularProgressIndicator(
                            value: .75,
                            color: Palette.of(context).onForest,
                            strokeWidth: 2,
                          ),
                        ),
                      )
                    : ClipRect(
                        child: OverflowBox(
                          fit: OverflowBoxFit.deferToChild,
                          maxWidth: full,
                          minWidth: full,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            child: widget.complete
                                ? Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      const Icon(Icons.check_rounded, size: 18),
                                      const SizedBox(width: 6),
                                      Flexible(
                                        child: Text(
                                          widget.label,
                                          textAlign: TextAlign.center,
                                        ),
                                      ),
                                    ],
                                  )
                                : Text(
                                    widget.label,
                                    textAlign: TextAlign.center,
                                  ),
                          ),
                        ),
                      ),
              ),
            ),
          ),
        );
      },
    ),
  );
}
