import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:workout_app/services/instrument_parallax.dart';

/// Exposes the enclosing [InstrumentSurface]'s combined device + touch-press
/// tilt vector (`[-1.0, 1.0]` per axis) so nested [ParallaxDepthChild] widgets
/// can counter-shift cleanly with zero sibling rebuilds.
class ParallaxSurfaceScope extends InheritedWidget {
  final ValueListenable<Offset> tilt;

  const ParallaxSurfaceScope({
    super.key,
    required this.tilt,
    required super.child,
  });

  static ValueListenable<Offset>? maybeOf(BuildContext context) {
    return context
        .dependOnInheritedWidgetOfExactType<ParallaxSurfaceScope>()
        ?.tilt;
  }

  @override
  bool updateShouldNotify(covariant ParallaxSurfaceScope oldWidget) =>
      !identical(tilt, oldWidget.tilt);
}

/// Lightweight inner-acrylic depth wrapper for foreground accents (avatars,
/// badges, hero icons) placed inside an [InstrumentSurface].
///
/// Shifts [child] by a bounded offset (`<= 3.0px` per axis) driven by the
/// enclosing [ParallaxSurfaceScope] tilt vector when [AppParallaxMode.instrument]
/// is active and reduced motion is disabled. Returns [child] directly with zero
/// transform overhead otherwise.
class ParallaxDepthChild extends StatelessWidget {
  final Widget child;

  /// Depth multiplier mapped to pixels (`depth * 2.5px`, clamped to `[-3.0, 3.0]`).
  final double depth;

  const ParallaxDepthChild({
    super.key,
    required this.child,
    this.depth = 1.0,
  });

  @override
  Widget build(BuildContext context) {
    final reducedMotion = MediaQuery.disableAnimationsOf(context);
    final scopeTilt = ParallaxSurfaceScope.maybeOf(context);
    if (reducedMotion || scopeTilt == null || depth == 0.0) {
      return child;
    }

    final maxShift = (depth.abs() * 2.5).clamp(0.0, 3.0);
    final sign = depth.isNegative ? -1.0 : 1.0;

    return ValueListenableBuilder<Offset>(
      valueListenable: scopeTilt,
      child: child,
      builder: (context, tilt, staticChild) {
        if (!InstrumentParallax.instance.isThreeDimensionalActive) {
          return staticChild!;
        }
        final dx = tilt == Offset.zero
            ? 0.0
            : (-tilt.dx * maxShift * sign).clamp(-3.0, 3.0);
        final dy = tilt == Offset.zero
            ? 0.0
            : (-tilt.dy * maxShift * sign).clamp(-3.0, 3.0);
        return Transform.translate(
          offset: Offset(dx, dy),
          transformHitTests: false,
          child: staticChild,
        );
      },
    );
  }
}
