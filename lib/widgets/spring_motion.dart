import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:workout_app/config/theme/instrument_motion.dart';

/// Lightweight tactile press-feedback wrapper driven by [SpringSimulation].
///
/// Uses a passive [Listener] so it never competes in the gesture arena with
/// child [InkWell]s, [GestureDetector]s, or enclosing horizontal scroll views
/// (such as [CanvasPillStrip]). Automatically disables itself when reduced
/// motion is active or (optionally) during `liveExecution`.
class SpringPressable extends StatefulWidget {
  final Widget child;
  final double pressedScale;
  final SpringDescription spring;
  final bool enabled;
  final bool suppressInLiveExecution;

  const SpringPressable({
    super.key,
    required this.child,
    this.pressedScale = 0.96,
    this.spring = InstrumentMotion.tactile,
    this.enabled = true,
    this.suppressInLiveExecution = true,
  });

  @override
  State<SpringPressable> createState() => _SpringPressableState();
}

class _SpringPressableState extends State<SpringPressable>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController.unbounded(vsync: this, value: 1.0);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _animateTo(double target) {
    if (!mounted) return;
    if (!widget.enabled ||
        !InstrumentMotion.shouldAnimate(
          context,
          suppressInLiveExecution: widget.suppressInLiveExecution,
        )) {
      if (_controller.value != 1.0) {
        _controller.value = 1.0;
      }
      return;
    }
    _controller.animateWith(
      InstrumentMotion.simulation(
        spring: widget.spring,
        from: _controller.value,
        to: target,
        velocity: _controller.velocity,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final active =
        widget.enabled &&
        InstrumentMotion.shouldAnimate(
          context,
          suppressInLiveExecution: widget.suppressInLiveExecution,
        );
    if (!active) {
      return widget.child;
    }

    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => _animateTo(widget.pressedScale),
      onPointerUp: (_) => _animateTo(1.0),
      onPointerCancel: (_) => _animateTo(1.0),
      child: AnimatedBuilder(
        animation: _controller,
        child: widget.child,
        builder: (context, child) {
          final scale = _controller.value;
          if ((scale - 1.0).abs() < 0.0005) {
            return child!;
          }
          return Transform.scale(
            scale: scale,
            alignment: Alignment.center,
            child: child,
          );
        },
      ),
    );
  }
}
