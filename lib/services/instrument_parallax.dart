import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:workout_app/services/instrument_haptics.dart';

/// User-configurable parallax intensity mirroring [AppHapticsMode].
enum AppParallaxMode { off, subtle, instrument }

/// Global, hardware-fused, magnetometer-free motion parallax service backed by
/// the native `InstrumentMotionPlugin` over
/// `EventChannel("workout_app/instrument_motion")`.
///
/// Signal conditioning pipeline (phyphox-inspired):
/// 1. Receive OS-fused `[rollRad, pitchRad]` (~60 Hz, no magnetometer).
/// 2. Compute shortest-path angular delta in `[-pi, pi]`.
/// 3. Adapt a slow neutral resting baseline (`tau ~ 5.0 s`) so any holding
///    posture (lying, seated, standing) settles to `(0, 0)`.
/// 4. Apply a soft deadzone (`~1.2 deg`) to suppress tremor and taps.
/// 5. Normalize by max tilt (`~16 deg`) and clamp each axis to `[-1, 1]`.
/// 6. Smooth exponentially (`tau ~ 0.12 s`) and publish via [ValueListenable]
///    only when delta exceeds epsilon (`0.0015`) — zero `setState` rebuilds.
///
/// INTENTIONAL OVERRIDE (`instrument-motion-parallax` OpenSpec change):
/// Parallax is intentionally NOT suppressed during
/// `TrainingEnvironmentState.liveExecution` in this initial rollout so gym
/// ergonomics can be evaluated on real hardware. System `disableAnimations`
/// (`reducedMotion`) and background lifecycle (`paused`/`inactive`/`detached`)
/// still stop streaming immediately.
class InstrumentParallax {
  InstrumentParallax._();

  static final InstrumentParallax instance = InstrumentParallax._();

  static const String channelName = 'workout_app/instrument_motion';
  static const double defaultDeadzoneRad = 1.2 * math.pi / 180.0;
  static const double defaultMaxTiltRad = 16.0 * math.pi / 180.0;
  static const double defaultBaselineTauSeconds = 5.0;
  static const double defaultSmoothingTauSeconds = 0.12;
  static const double defaultNotifyEpsilon = 0.0015;

  static const EventChannel _channel = EventChannel(channelName);

  final ValueNotifier<Offset> _tilt = ValueNotifier<Offset>(Offset.zero);

  /// Normalized device tilt in `[-1.0, 1.0]` for both `dx` (roll) and `dy`
  /// (pitch). Emits [Offset.zero] when off, reduced-motion, backgrounded, or
  /// unsupported.
  ValueListenable<Offset> get tilt => _tilt;

  /// Current active parallax mode.
  AppParallaxMode _mode = AppParallaxMode.instrument;
  AppParallaxMode get mode => _mode;

  bool _reducedMotion = false;
  bool get reducedMotion => _reducedMotion;

  /// Recorded for observability and future policy toggling.
  /// Intentionally does NOT suppress parallax in `instrument-motion-parallax`.
  bool _isLiveExecution = false;
  bool get isLiveExecution => _isLiveExecution;

  AppLifecycleState _lifecycleState = AppLifecycleState.resumed;
  bool get isForeground => _lifecycleState == AppLifecycleState.resumed;

  StreamSubscription<dynamic>? _subscription;
  bool _channelUnavailable = false;
  Offset? _debugOverrideTilt;

  // Conditioning state (radians)
  bool _hasBaseline = false;
  double _baselineRoll = 0.0;
  double _baselinePitch = 0.0;
  double _smoothX = 0.0;
  double _smoothY = 0.0;
  DateTime? _lastSampleTime;

  /// True when the native sensor stream should be active.
  bool get shouldStream =>
      _debugOverrideTilt == null &&
      !_channelUnavailable &&
      _mode != AppParallaxMode.off &&
      !_reducedMotion &&
      isForeground;

  /// True when UI layers should react to [tilt].
  bool get isEffectActive =>
      _mode != AppParallaxMode.off &&
      (!_reducedMotion || _debugOverrideTilt != null);

  /// True when chrome/hero/modal layers may apply subtle 3D micro-tilt and
  /// translation (only in [AppParallaxMode.instrument]).
  bool get isThreeDimensionalActive =>
      _mode == AppParallaxMode.instrument &&
      (!_reducedMotion || _debugOverrideTilt != null);

  /// Updates the user's selected parallax intensity and reconciles streaming.
  void setMode(AppParallaxMode mode) {
    if (_mode == mode) return;
    _mode = mode;
    if (mode == AppParallaxMode.off) {
      _resetToZero();
    }
    _reconcileStream();
  }

  /// Synchronizes accessibility and environment state from the active shell.
  ///
  /// Note: [isLiveExecution] is recorded for observability only and
  /// intentionally does NOT suppress parallax in this change.
  void syncEnvironment({
    bool? reducedMotion,
    bool? isLiveExecution,
  }) {
    var changed = false;
    if (reducedMotion != null && _reducedMotion != reducedMotion) {
      _reducedMotion = reducedMotion;
      changed = true;
    }
    if (isLiveExecution != null && _isLiveExecution != isLiveExecution) {
      _isLiveExecution = isLiveExecution;
    }
    if (changed && _reducedMotion) {
      _resetToZero();
    }
    _reconcileStream();
  }

  /// Updates foreground/background lifecycle state from `WidgetsBindingObserver`.
  void setLifecycleState(AppLifecycleState state) {
    if (_lifecycleState == state) return;
    _lifecycleState = state;
    if (!isForeground) {
      _stopStream();
      _resetToZero();
      return;
    }
    _reconcileStream();
  }

  /// Processes a single `[rollRad, pitchRad]` sample through the
  /// phyphox-inspired conditioning pipeline.
  ///
  /// Exposed as a public method for deterministic unit testing without a
  /// native platform channel.
  Offset processSample({
    required double rollRad,
    required double pitchRad,
    double? dtSeconds,
  }) {
    if (_mode == AppParallaxMode.off || _reducedMotion) {
      _resetToZero();
      return Offset.zero;
    }

    final now = DateTime.now();
    final dt = (dtSeconds ??
            (_lastSampleTime == null
                ? 1.0 / 60.0
                : now.difference(_lastSampleTime!).inMicroseconds / 1e6))
        .clamp(0.001, 0.25);
    _lastSampleTime = now;

    if (!_hasBaseline) {
      _baselineRoll = rollRad;
      _baselinePitch = pitchRad;
      _hasBaseline = true;
      return _tilt.value;
    }

    // Shortest-path angular deltas keep +/-pi wraparound seamless.
    final deltaRoll = _wrapAngle(rollRad - _baselineRoll);
    final deltaPitch = _wrapAngle(pitchRad - _baselinePitch);

    // Slow adaptive neutral baseline so any holding posture becomes (0, 0).
    final baselineAlpha = math.exp(-dt / defaultBaselineTauSeconds);
    final baselineGain = 1.0 - baselineAlpha;
    _baselineRoll = _wrapAngle(_baselineRoll + baselineGain * deltaRoll);
    _baselinePitch = _wrapAngle(_baselinePitch + baselineGain * deltaPitch);

    final relRoll = _wrapAngle(rollRad - _baselineRoll);
    final relPitch = _wrapAngle(pitchRad - _baselinePitch);

    final targetX = _normalizeWithDeadzone(relRoll);
    final targetY = _normalizeWithDeadzone(relPitch);

    // Exponential smoothing toward target (snappy wrist tilt, zero jitter).
    final smoothAlpha = math.exp(-dt / defaultSmoothingTauSeconds);
    final smoothGain = 1.0 - smoothAlpha;
    _smoothX += smoothGain * (targetX - _smoothX);
    _smoothY += smoothGain * (targetY - _smoothY);

    final next = Offset(
      _smoothX.clamp(-1.0, 1.0),
      _smoothY.clamp(-1.0, 1.0),
    );
    _publishIfSignificant(next);
    return _tilt.value;
  }

  /// Injects a fixed tilt vector for deterministic widget tests or previews.
  /// Pass `null` to clear the override and resume normal gating.
  @visibleForTesting
  void debugOverrideTilt(Offset? value) {
    _debugOverrideTilt = value;
    if (value != null) {
      _stopStream();
      final clamped = Offset(
        value.dx.clamp(-1.0, 1.0),
        value.dy.clamp(-1.0, 1.0),
      );
      _tilt.value = clamped;
    } else {
      _resetToZero();
      _reconcileStream();
    }
  }

  /// Resets singleton state for clean unit/widget tests.
  @visibleForTesting
  void resetForTest({
    AppParallaxMode mode = AppParallaxMode.instrument,
    bool reducedMotion = false,
    bool isLiveExecution = false,
    AppLifecycleState lifecycleState = AppLifecycleState.resumed,
  }) {
    _stopStream();
    _channelUnavailable = false;
    _debugOverrideTilt = null;
    _mode = mode;
    _reducedMotion = reducedMotion;
    _isLiveExecution = isLiveExecution;
    _lifecycleState = lifecycleState;
    _resetToZero();
  }

  void _reconcileStream() {
    if (!shouldStream) {
      _stopStream();
      return;
    }
    if (_subscription != null) return;
    if (kIsWeb) {
      _channelUnavailable = true;
      return;
    }
    try {
      _subscription = _channel.receiveBroadcastStream().listen(
        (dynamic event) {
          if (event is List && event.length >= 2) {
            final roll = (event[0] as num?)?.toDouble();
            final pitch = (event[1] as num?)?.toDouble();
            if (roll != null && pitch != null && roll.isFinite && pitch.isFinite) {
              processSample(rollRad: roll, pitchRad: pitch);
            }
          }
        },
        onError: (Object error) {
          if (error is MissingPluginException) {
            _channelUnavailable = true;
            _stopStream();
            _resetToZero();
          }
        },
        cancelOnError: false,
      );
    } on MissingPluginException {
      _channelUnavailable = true;
      _resetToZero();
    } on PlatformException {
      _channelUnavailable = true;
      _resetToZero();
    }
  }

  void _stopStream() {
    final sub = _subscription;
    _subscription = null;
    if (sub != null) {
      unawaited(sub.cancel().catchError((_) {}));
    }
  }

  void _resetToZero() {
    _hasBaseline = false;
    _baselineRoll = 0.0;
    _baselinePitch = 0.0;
    _smoothX = 0.0;
    _smoothY = 0.0;
    _lastSampleTime = null;
    if (_debugOverrideTilt == null && _tilt.value != Offset.zero) {
      _tilt.value = Offset.zero;
    }
  }

  void _publishIfSignificant(Offset next) {
    final current = _tilt.value;
    if ((next.dx - current.dx).abs() >= defaultNotifyEpsilon ||
        (next.dy - current.dy).abs() >= defaultNotifyEpsilon) {
      _tilt.value = next;
    }
    if (_mode == AppParallaxMode.instrument && !_reducedMotion) {
      InstrumentHaptics.instance.updateTiltHorizon(next);
    }
  }

  static double _wrapAngle(double angle) {
    var wrapped = angle % (2.0 * math.pi);
    if (wrapped > math.pi) wrapped -= 2.0 * math.pi;
    if (wrapped < -math.pi) wrapped += 2.0 * math.pi;
    return wrapped;
  }

  static double _normalizeWithDeadzone(double relRad) {
    final absRad = relRad.abs();
    if (absRad <= defaultDeadzoneRad) return 0.0;
    final effectiveRange = defaultMaxTiltRad - defaultDeadzoneRad;
    final scaled = (absRad - defaultDeadzoneRad) / effectiveRange;
    return (relRad.isNegative ? -scaled : scaled).clamp(-1.0, 1.0);
  }
}
