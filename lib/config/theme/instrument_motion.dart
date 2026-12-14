import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:workout_app/providers/ambient_environment_provider.dart';
import 'package:workout_app/widgets/ambient_scaffold_shell.dart';

/// A [Curve] backed by a real [SpringSimulation] so standard Flutter widgets
/// (`AnimatedSwitcher`, `AnimatedSize`, `AnimatedContainer`, `CurvedAnimation`,
/// `PageTransitionsBuilder`, `showGeneralDialog`) share the exact same physical
/// motion signature as imperative `AnimationController.unbounded` springs.
class SpringCurve extends Curve {
  final SpringDescription spring;
  final double initialVelocity;
  final double durationSeconds;
  final bool clampOutput;
  final SpringSimulation _simulation;
  final double _endValue;

  SpringCurve({
    required this.spring,
    this.initialVelocity = 0.0,
    this.durationSeconds = 0.45,
    this.clampOutput = false,
  }) : assert(durationSeconds > 0, 'durationSeconds must be positive'),
       _simulation = SpringSimulation(spring, 0.0, 1.0, initialVelocity),
       _endValue = SpringSimulation(
         spring,
         0.0,
         1.0,
         initialVelocity,
       ).x(durationSeconds);

  @override
  double transformInternal(double t) {
    final raw = _simulation.x(t * durationSeconds);
    // Normalize out any tiny residual (<0.005) at t = 1.0 so there is no
    // discontinuity when Curve.transform(1.0) returns 1.0.
    final normalized = _endValue.abs() > 1e-6 ? raw / _endValue : raw;
    if (clampOutput) {
      return normalized.clamp(0.0, 1.0);
    }
    return normalized;
  }
}

/// Single Source of Truth for spring physics, curves, durations, and
/// reduced-motion / `liveExecution` motion policy across the application.
///
/// Mirrors [InstrumentTheme] and [UiDimensions] as a centralized token layer
/// so screens and shared hubs never duplicate spring parameters.
class InstrumentMotion {
  InstrumentMotion._();

  // ---------------------------------------------------------------------------
  // Calibrated SpringDescription presets
  // ---------------------------------------------------------------------------

  /// Crisp, lightly-underdamped spring for tab indicators, pill selections,
  /// metric slot highlights, and banner indicators.
  static const SpringDescription snappy = SpringDescription(
    mass: 1.0,
    stiffness: 420.0,
    damping: 30.0,
  );

  /// Balanced spring for floating overlays (`AssistantChatOverlay`),
  /// obsidian dialogs (`showInstrumentDialog`), and modal sheets.
  static const SpringDescription sheet = SpringDescription(
    mass: 1.0,
    stiffness: 360.0,
    damping: 28.0,
  );

  /// Critically-damped spring (zero overshoot, strictly monotonic in `[0, 1]`)
  /// for route push/pop transitions and top-level tab transitions.
  static const SpringDescription route = SpringDescription(
    mass: 1.0,
    stiffness: 320.0,
    damping: 36.0,
  );

  /// High-stiffness micro-spring for tactile press-down / release rebound on
  /// pills, orbs, and interactive controls.
  static const SpringDescription tactile = SpringDescription(
    mass: 1.0,
    stiffness: 520.0,
    damping: 28.0,
  );

  // ---------------------------------------------------------------------------
  // Matching durations for implicit widgets & route builders
  // ---------------------------------------------------------------------------

  static const Duration snappyDuration = Duration(milliseconds: 300);
  static const Duration sheetDuration = Duration(milliseconds: 360);
  static const Duration routeDuration = Duration(milliseconds: 320);
  static const Duration routeReverseDuration = Duration(milliseconds: 280);
  static const Duration tactileDuration = Duration(milliseconds: 220);

  // ---------------------------------------------------------------------------
  // Prebuilt SpringCurve instances (zero per-build allocations)
  // ---------------------------------------------------------------------------

  /// Transform/layout spring curve for snappy controls (allows subtle spring feel).
  static final SpringCurve snappyCurve = SpringCurve(
    spring: snappy,
    durationSeconds: 0.36,
  );

  /// Clamped `[0, 1]` snappy curve safe for opacity, progress factors, and colors.
  static final SpringCurve snappyClampedCurve = SpringCurve(
    spring: snappy,
    durationSeconds: 0.36,
    clampOutput: true,
  );

  /// Transform spring curve for dialogs and floating sheets.
  static final SpringCurve sheetCurve = SpringCurve(
    spring: sheet,
    durationSeconds: 0.42,
  );

  /// Clamped `[0, 1]` sheet curve safe for scrim / panel opacity.
  static final SpringCurve sheetFadeCurve = SpringCurve(
    spring: sheet,
    durationSeconds: 0.36,
    clampOutput: true,
  );

  /// Critically-damped monotonic curve (`[0, 1]`) for route & tab transitions.
  static final SpringCurve routeCurve = SpringCurve(
    spring: route,
    durationSeconds: 0.40,
    clampOutput: true,
  );

  // ---------------------------------------------------------------------------
  // Simulation & Motion Policy helpers
  // ---------------------------------------------------------------------------

  /// Creates a [SpringSimulation] from [from] to [to] preserving [velocity].
  static SpringSimulation simulation({
    required SpringDescription spring,
    required double from,
    required double to,
    double velocity = 0.0,
    Tolerance tolerance = Tolerance.defaultTolerance,
  }) {
    return SpringSimulation(spring, from, to, velocity, tolerance: tolerance);
  }

  /// Returns `true` when system accessibility settings request reduced motion.
  static bool isReducedMotion(BuildContext context) {
    return MediaQuery.disableAnimationsOf(context);
  }

  /// Returns `true` when the surrounding [AmbientScaffoldShell] is in
  /// [TrainingEnvironmentState.liveExecution].
  static bool isLiveExecution(BuildContext context) {
    return AmbientScaffoldShell.currentEnvironmentOf(context)?.state ==
        TrainingEnvironmentState.liveExecution;
  }

  /// Central motion gate respecting both `MediaQuery.disableAnimationsOf` and
  /// (optionally) `TrainingEnvironmentState.liveExecution`.
  static bool shouldAnimate(
    BuildContext context, {
    bool suppressInLiveExecution = false,
  }) {
    if (isReducedMotion(context)) return false;
    if (suppressInLiveExecution && isLiveExecution(context)) return false;
    return true;
  }

  /// Returns [Duration.zero] when motion is disabled, otherwise [duration].
  static Duration effectiveDuration(
    BuildContext context,
    Duration duration, {
    bool suppressInLiveExecution = false,
  }) {
    return shouldAnimate(
          context,
          suppressInLiveExecution: suppressInLiveExecution,
        )
        ? duration
        : Duration.zero;
  }
}
