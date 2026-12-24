import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:workout_app/providers/ambient_environment_provider.dart';

/// User-configurable haptic feedback intensity mode.
enum AppHapticsMode { off, subtle, instrument }

/// UIKit `UIImpactFeedbackGenerator.FeedbackStyle` mirror.
enum HapticImpactStyle { light, medium, heavy, soft, rigid }

/// UIKit `UINotificationFeedbackGenerator.FeedbackType` mirror.
enum HapticNotificationType { success, warning, error }

/// Semantic category controlling restraint policies across modes,
/// reduced-motion, and `liveExecution`.
enum HapticEventCategory { utility, execution, scrub, ambient }

/// Core Haptics event kind for procedural patterns.
enum HapticEventKind { transient, continuous }

/// Immutable procedural haptic event serialized to native iOS Core Haptics.
@immutable
class HapticEvent {
  final HapticEventKind kind;
  final double timeSeconds;
  final double? durationSeconds;
  final double intensity;
  final double sharpness;

  const HapticEvent.transient({
    this.timeSeconds = 0.0,
    required this.intensity,
    required this.sharpness,
  }) : kind = HapticEventKind.transient,
       durationSeconds = null;

  const HapticEvent.continuous({
    this.timeSeconds = 0.0,
    required double this.durationSeconds,
    required this.intensity,
    required this.sharpness,
  }) : kind = HapticEventKind.continuous;

  Map<String, Object?> toMap() => <String, Object?>{
    'kind': kind.name,
    'time': timeSeconds,
    if (durationSeconds != null) 'duration': durationSeconds,
    'intensity': intensity.clamp(0.0, 1.0),
    'sharpness': sharpness.clamp(0.0, 1.0),
  };
}

/// Tier 1 UIKit fallback specification used when Core Haptics is unavailable
/// or downgraded (e.g., `subtle` mode or `reducedMotion`).
@immutable
class HapticFallback {
  final String kind;
  final HapticImpactStyle? style;
  final double? intensity;
  final HapticNotificationType? type;

  const HapticFallback.selection()
    : kind = 'selection',
      style = null,
      intensity = null,
      type = null;

  const HapticFallback.impact({
    required HapticImpactStyle this.style,
    this.intensity = 0.7,
  }) : kind = 'impact',
       type = null;

  const HapticFallback.notification(HapticNotificationType this.type)
    : kind = 'notification',
      style = null,
      intensity = null;

  Map<String, Object?> toMap() => <String, Object?>{
    'kind': kind,
    if (style != null) 'style': style!.name,
    if (intensity != null) 'intensity': intensity!.clamp(0.0, 1.0),
    if (type != null) 'type': type!.name,
  };
}

/// Platform abstraction enabling silent non-iOS behavior and deterministic
/// fake injection inside `flutter_test`.
abstract class InstrumentHapticsBackend {
  Future<bool> supportsCoreHaptics();

  Future<void> prepare({required String type, HapticImpactStyle? style});

  Future<void> selection();

  Future<void> impact({
    required HapticImpactStyle style,
    double intensity = 1.0,
  });

  Future<void> notification(HapticNotificationType type);

  Future<void> transient({
    required double intensity,
    required double sharpness,
    HapticFallback? fallback,
  });

  Future<void> pattern({
    required List<HapticEvent> events,
    HapticFallback? fallback,
  });

  Future<void> playAhap({
    required String asset,
    double intensityScale = 1.0,
    HapticFallback? fallback,
  });

  Future<void> startScrollTexture({
    required double intensity,
    required double sharpness,
  });

  Future<void> updateScrollTexture({
    required double intensity,
    required double sharpness,
  });

  Future<void> stopScrollTexture();
}

/// Safe no-op backend used on Android/macOS/Web until native backends land.
class NoopInstrumentHapticsBackend implements InstrumentHapticsBackend {
  const NoopInstrumentHapticsBackend();

  @override
  Future<bool> supportsCoreHaptics() async => false;

  @override
  Future<void> prepare({required String type, HapticImpactStyle? style}) async {}

  @override
  Future<void> selection() async {}

  @override
  Future<void> impact({
    required HapticImpactStyle style,
    double intensity = 1.0,
  }) async {}

  @override
  Future<void> notification(HapticNotificationType type) async {}

  @override
  Future<void> transient({
    required double intensity,
    required double sharpness,
    HapticFallback? fallback,
  }) async {}

  @override
  Future<void> pattern({
    required List<HapticEvent> events,
    HapticFallback? fallback,
  }) async {}

  @override
  Future<void> playAhap({
    required String asset,
    double intensityScale = 1.0,
    HapticFallback? fallback,
  }) async {}

  @override
  Future<void> startScrollTexture({
    required double intensity,
    required double sharpness,
  }) async {}

  @override
  Future<void> updateScrollTexture({
    required double intensity,
    required double sharpness,
  }) async {}

  @override
  Future<void> stopScrollTexture() async {}
}

/// iOS `MethodChannel` backend talking to `InstrumentHapticsPlugin.swift`.
class MethodChannelInstrumentHapticsBackend implements InstrumentHapticsBackend {
  static const String channelName = 'com.workoutapp.instrument_haptics';

  final MethodChannel _channel;
  final bool Function()? _isSupportedPlatformOverride;

  MethodChannelInstrumentHapticsBackend({
    MethodChannel? channel,
    bool Function()? isSupportedPlatformOverride,
  }) : _channel = channel ?? const MethodChannel(channelName),
       _isSupportedPlatformOverride = isSupportedPlatformOverride;

  bool get _isSupportedPlatform {
    if (_isSupportedPlatformOverride != null) {
      return _isSupportedPlatformOverride();
    }
    return !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;
  }

  Future<void> _invokeSafe(String method, [Object? arguments]) async {
    if (!_isSupportedPlatform) return;
    try {
      await _channel.invokeMethod<void>(method, arguments);
    } on MissingPluginException {
      // Safe no-op in headless widget tests or non-iOS hosts.
    } on PlatformException {
      // Never break user interactions on transient haptic engine failures.
    }
  }

  @override
  Future<bool> supportsCoreHaptics() async {
    if (!_isSupportedPlatform) return false;
    try {
      return await _channel.invokeMethod<bool>('supportsCoreHaptics') ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  @override
  Future<void> prepare({required String type, HapticImpactStyle? style}) {
    return _invokeSafe('prepare', <String, Object?>{
      'type': type,
      if (style != null) 'style': style.name,
    });
  }

  @override
  Future<void> selection() => _invokeSafe('selection');

  @override
  Future<void> impact({
    required HapticImpactStyle style,
    double intensity = 1.0,
  }) {
    return _invokeSafe('impact', <String, Object?>{
      'style': style.name,
      'intensity': intensity.clamp(0.0, 1.0),
    });
  }

  @override
  Future<void> notification(HapticNotificationType type) {
    return _invokeSafe('notification', <String, Object?>{'type': type.name});
  }

  @override
  Future<void> transient({
    required double intensity,
    required double sharpness,
    HapticFallback? fallback,
  }) {
    return _invokeSafe('transient', <String, Object?>{
      'intensity': intensity.clamp(0.0, 1.0),
      'sharpness': sharpness.clamp(0.0, 1.0),
      if (fallback != null) 'fallback': fallback.toMap(),
    });
  }

  @override
  Future<void> pattern({
    required List<HapticEvent> events,
    HapticFallback? fallback,
  }) {
    return _invokeSafe('pattern', <String, Object?>{
      'events': events.map((e) => e.toMap()).toList(growable: false),
      if (fallback != null) 'fallback': fallback.toMap(),
    });
  }

  @override
  Future<void> playAhap({
    required String asset,
    double intensityScale = 1.0,
    HapticFallback? fallback,
  }) {
    return _invokeSafe('playAhap', <String, Object?>{
      'asset': asset,
      'intensityScale': intensityScale.clamp(0.0, 1.0),
      if (fallback != null) 'fallback': fallback.toMap(),
    });
  }

  @override
  Future<void> startScrollTexture({
    required double intensity,
    required double sharpness,
  }) {
    return _invokeSafe('startScrollTexture', <String, Object?>{
      'intensity': intensity.clamp(0.0, 1.0),
      'sharpness': sharpness.clamp(0.0, 1.0),
    });
  }

  @override
  Future<void> updateScrollTexture({
    required double intensity,
    required double sharpness,
  }) {
    return _invokeSafe('updateScrollTexture', <String, Object?>{
      'intensity': intensity.clamp(0.0, 1.0),
      'sharpness': sharpness.clamp(0.0, 1.0),
    });
  }

  @override
  Future<void> stopScrollTexture() => _invokeSafe('stopScrollTexture');
}

/// Physical regime for continuous frosted-glass scroll haptics.
enum ScrollGlassPhase { idle, drag, inertia, overscroll }

/// Immutable snapshot produced by [InstrumentHaptics.computeScrollGlassFrame].
@immutable
class ScrollGlassFrame {
  final ScrollGlassPhase phase;
  final double intensity;
  final double sharpness;
  final double velocityEma;
  final bool active;
  final bool shouldFireSlipStick;
  final double slipStickIntensity;
  final double slipStickSharpness;

  const ScrollGlassFrame({
    required this.phase,
    required this.intensity,
    required this.sharpness,
    required this.velocityEma,
    required this.active,
    this.shouldFireSlipStick = false,
    this.slipStickIntensity = 0.0,
    this.slipStickSharpness = 0.0,
  });

  static const ScrollGlassFrame idle = ScrollGlassFrame(
    phase: ScrollGlassPhase.idle,
    intensity: 0.0,
    sharpness: 0.0,
    velocityEma: 0.0,
    active: false,
  );
}

/// Centralized semantic tactile engine for the Adaptive Training Instrument.
///
/// Mirrors `InstrumentMotion` and `InstrumentTheme`: widgets emit domain
/// intents instead of raw platform calls.
class InstrumentHaptics {
  static const String sessionStartAhap = 'assets/haptics/session_start.ahap';
  static const String restTimerDoneAhap = 'assets/haptics/rest_timer_done.ahap';
  static const String workoutCompleteAhap =
      'assets/haptics/workout_complete.ahap';
  static const String cnsStormPulseAhap = 'assets/haptics/cns_storm_pulse.ahap';
  static const String personalRecordAhap =
      'assets/haptics/personal_record.ahap';

  static const Duration defaultScrubThrottle = Duration(milliseconds: 40);
  static const Duration defaultRefreshTickThrottle = Duration(milliseconds: 38);
  static const Duration defaultAutoDeriveThrottle = Duration(milliseconds: 80);
  static const Duration defaultScrollUpdateThrottle = Duration(milliseconds: 16);
  static const Duration defaultSlipStickCooldown = Duration(milliseconds: 48);
  static const double bottomVacuumArmDistancePx = 120.0;
  static const double bottomVacuumDeadzone = 0.12;
  static const double bottomVacuumUnlatchThreshold = 0.80;
  static const Duration defaultVacuumTickThrottle = Duration(milliseconds: 42);
  static const List<double> bottomVacuumThresholds = <double>[
    0.22,
    0.36,
    0.50,
    0.64,
    0.78,
    0.92,
  ];
  static const double scrollDeadzonePxPerSec = 95.0;
  static const double _scrollVelocityNormRange = 2400.0;
  static const double _scrollVelocityMaxPxPerSec = 6000.0;
  static const double _scrollMinDtSeconds = 0.004;
  static const double _scrollMaxDtSeconds = 0.25;
  static const double _scrollOverscrollThresholdPx = 0.5;
  static const double _scrollOverscrollNormPx = 120.0;
  static const double _scrollUpdateEpsilon = 0.004;
  static const double _defaultSlipStickStepPx = 62.0;
  static const double _subtleIntensityScale = 0.55;

  static InstrumentHaptics instance = InstrumentHaptics();

  InstrumentHapticsBackend _backend;
  DateTime Function() _clock;
  AppHapticsMode _mode;
  bool _reducedMotion = false;
  bool _isLiveExecution = false;
  bool _scrollGlassHapticsEnabled = false;
  AppLifecycleState _lifecycleState = AppLifecycleState.resumed;
  bool _isRefreshPullActive = false;
  bool _scrollTextureActive = false;
  double _scrollVelocityEma = 0.0;
  double _slipStickAccumPx = 0.0;
  double _lastSentScrollIntensity = -1.0;
  double _lastSentScrollSharpness = -1.0;
  DateTime? _lastScrollSampleTime;
  DateTime? _lastScrollUpdateSent;
  DateTime? _lastSlipStickSent;
  double _nextSlipStickStepPx = _defaultSlipStickStepPx;
  math.Random _slipStickRandom = math.Random();
  final Map<String, DateTime> _lastFiredByKey = <String, DateTime>{};
  String? _lastChartSpotKey;
  TrainingEnvironmentState? _lastEnvironmentState;
  bool _horizonArmed = true;
  bool _audioKickArmed = true;
  bool _audioGrowlArmed = true;
  int _bottomVacuumLastTickCount = 0;
  bool _bottomVacuumLatched = false;
  double _bottomVacuumAccumOverscroll = 0.0;

  InstrumentHaptics({
    InstrumentHapticsBackend? backend,
    DateTime Function()? clock,
    AppHapticsMode initialMode = AppHapticsMode.instrument,
  }) : _backend = backend ?? _defaultBackend(),
       _clock = clock ?? DateTime.now,
       _mode = initialMode;

  static InstrumentHapticsBackend _defaultBackend() {
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.iOS) {
      return MethodChannelInstrumentHapticsBackend();
    }
    return const NoopInstrumentHapticsBackend();
  }

  AppHapticsMode get mode => _mode;
  bool get reducedMotion => _reducedMotion;
  bool get isLiveExecution => _isLiveExecution;
  bool get scrollGlassHapticsEnabled => _scrollGlassHapticsEnabled;

  void setMode(AppHapticsMode mode) {
    _mode = mode;
    if (!_allowScrollGlass) {
      stopScrollTexture();
    }
    if (!_allowBottomVacuum) {
      _resetBottomVacuumState();
    }
  }

  void syncEnvironment({bool? reducedMotion, bool? isLiveExecution}) {
    if (reducedMotion != null) {
      _reducedMotion = reducedMotion;
    }
    if (isLiveExecution != null) {
      _isLiveExecution = isLiveExecution;
    }
    if (!_allowScrollGlass) {
      stopScrollTexture();
    }
    if (!_allowBottomVacuum) {
      _resetBottomVacuumState();
    }
  }

  void setScrollGlassHapticsEnabled(bool enabled) {
    _scrollGlassHapticsEnabled = enabled;
    if (!enabled) {
      stopScrollTexture();
    }
  }

  void setLifecycleState(AppLifecycleState state) {
    _lifecycleState = state;
    if (state != AppLifecycleState.resumed) {
      stopScrollTexture();
    }
    if (!_allowBottomVacuum) {
      _resetBottomVacuumState();
    }
  }

  void setRefreshPullActive(bool active) {
    _isRefreshPullActive = active;
    if (active) {
      stopScrollTexture();
    }
  }

  /// Test hook for injecting a fake backend and deterministic clock.
  @visibleForTesting
  void debugConfigure({
    InstrumentHapticsBackend? backend,
    DateTime Function()? clock,
    AppHapticsMode? mode,
    bool? reducedMotion,
    bool? isLiveExecution,
    bool? scrollGlassHapticsEnabled,
    AppLifecycleState? lifecycleState,
    bool? refreshPullActive,
    math.Random? slipStickRandom,
  }) {
    if (backend != null) _backend = backend;
    if (clock != null) _clock = clock;
    if (mode != null) _mode = mode;
    if (reducedMotion != null) _reducedMotion = reducedMotion;
    if (isLiveExecution != null) _isLiveExecution = isLiveExecution;
    if (scrollGlassHapticsEnabled != null) {
      _scrollGlassHapticsEnabled = scrollGlassHapticsEnabled;
    }
    if (lifecycleState != null) _lifecycleState = lifecycleState;
    if (refreshPullActive != null) _isRefreshPullActive = refreshPullActive;
    if (slipStickRandom != null) _slipStickRandom = slipStickRandom;
    _lastFiredByKey.clear();
    _lastChartSpotKey = null;
    _lastEnvironmentState = null;
    _horizonArmed = true;
    _audioKickArmed = true;
    _audioGrowlArmed = true;
    _scrollTextureActive = false;
    _scrollVelocityEma = 0.0;
    _slipStickAccumPx = 0.0;
    _lastSentScrollIntensity = -1.0;
    _lastSentScrollSharpness = -1.0;
    _lastScrollSampleTime = null;
    _lastScrollUpdateSent = null;
    _lastSlipStickSent = null;
    _nextSlipStickStepPx = _defaultSlipStickStepPx;
    _resetBottomVacuumState();
  }

  @visibleForTesting
  void debugReset() {
    _backend = _defaultBackend();
    _clock = DateTime.now;
    _mode = AppHapticsMode.instrument;
    _reducedMotion = false;
    _isLiveExecution = false;
    _scrollGlassHapticsEnabled = false;
    _lifecycleState = AppLifecycleState.resumed;
    _isRefreshPullActive = false;
    _scrollTextureActive = false;
    _scrollVelocityEma = 0.0;
    _slipStickAccumPx = 0.0;
    _lastSentScrollIntensity = -1.0;
    _lastSentScrollSharpness = -1.0;
    _lastScrollSampleTime = null;
    _lastScrollUpdateSent = null;
    _lastSlipStickSent = null;
    _nextSlipStickStepPx = _defaultSlipStickStepPx;
    _slipStickRandom = math.Random();
    _lastFiredByKey.clear();
    _lastChartSpotKey = null;
    _lastEnvironmentState = null;
    _horizonArmed = true;
    _audioKickArmed = true;
    _audioGrowlArmed = true;
    _resetBottomVacuumState();
  }

  // ---------------------------------------------------------------------------
  // Pure Telemetry-to-Tactile Mapping Helpers
  // ---------------------------------------------------------------------------

  /// Maps set RPE (`6.0..10.0`) or relative intensity (`60..100% 1RM`) into
  /// Core Haptics transient intensity/sharpness and optional resonance beat.
  static ({double intensity, double sharpness, bool doubleBeat}) mapSetLoad({
    double? rpe,
    double? intensityPercent,
  }) {
    double? rpeNorm;
    if (rpe != null && rpe > 0) {
      rpeNorm = ((rpe - 6.0) / 4.0).clamp(0.0, 1.0);
    }

    double? pctNorm;
    if (intensityPercent != null && intensityPercent > 0) {
      pctNorm = ((intensityPercent - 60.0) / 40.0).clamp(0.0, 1.0);
    }

    final double norm;
    if (rpeNorm != null && pctNorm != null) {
      norm = rpeNorm > pctNorm ? rpeNorm : pctNorm;
    } else {
      norm = rpeNorm ?? pctNorm ?? 0.35;
    }

    final intensity = (0.40 + 0.55 * norm).clamp(0.40, 0.95);
    final sharpness = (0.30 + 0.60 * norm).clamp(0.30, 0.90);
    final doubleBeat =
        (rpe != null && rpe >= 9.0) ||
        (intensityPercent != null && intensityPercent >= 85.0);

    return (
      intensity: intensity,
      sharpness: sharpness,
      doubleBeat: doubleBeat,
    );
  }

  /// Maps readiness score (`0..10`) to a monotonically scaling impact intensity.
  static double mapReadinessIntensity(int score) {
    final clamped = score.clamp(0, 10);
    return (0.30 + 0.055 * clamped).clamp(0.30, 0.85);
  }

  /// Pure deterministic physics mapper for continuous frosted-glass scroll
  /// haptics. Distance-based slip-stick accumulation, cooldown, and jitter
  /// live inside [handleScrollNotification].
  static ScrollGlassFrame computeScrollGlassFrame({
    required double deltaPixels,
    required double dtSeconds,
    required bool isDragging,
    required double overscrollPixels,
    required bool isRefreshPullActive,
    required double velocityEmaPxPerSec,
  }) {
    final safePrev =
        velocityEmaPxPerSec.isFinite && velocityEmaPxPerSec > 0.0
            ? velocityEmaPxPerSec
            : 0.0;
    final safeDelta = deltaPixels.isFinite ? deltaPixels.abs() : 0.0;
    final safeOverscroll =
        overscrollPixels.isFinite ? overscrollPixels.abs() : 0.0;

    double vPrev = safePrev;
    final double vInst;
    if (!dtSeconds.isFinite || dtSeconds <= 0.0) {
      vInst = 0.0;
    } else if (dtSeconds > _scrollMaxDtSeconds) {
      vPrev = 0.0;
      vInst = (safeDelta / _scrollMaxDtSeconds)
          .clamp(0.0, _scrollVelocityMaxPxPerSec);
    } else {
      final clampedDt = dtSeconds.clamp(
        _scrollMinDtSeconds,
        _scrollMaxDtSeconds,
      );
      vInst = (safeDelta / clampedDt).clamp(0.0, _scrollVelocityMaxPxPerSec);
    }

    final alpha = isDragging ? 0.35 : 0.20;
    final velocityEma = alpha * vInst + (1.0 - alpha) * vPrev;

    if (safeOverscroll > _scrollOverscrollThresholdPx) {
      if (isRefreshPullActive) {
        return ScrollGlassFrame.idle;
      }
      final s = (safeOverscroll / _scrollOverscrollNormPx).clamp(0.0, 1.0);
      return ScrollGlassFrame(
        phase: ScrollGlassPhase.overscroll,
        intensity: (0.030 + 0.080 * s).clamp(0.0, 1.0),
        sharpness: (0.94 + 0.06 * s).clamp(0.0, 1.0),
        velocityEma: velocityEma,
        active: true,
      );
    }

    if (velocityEma < scrollDeadzonePxPerSec) {
      return ScrollGlassFrame(
        phase: ScrollGlassPhase.idle,
        intensity: 0.0,
        sharpness: 0.0,
        velocityEma: velocityEma,
        active: false,
      );
    }

    final u = ((velocityEma - scrollDeadzonePxPerSec) /
            _scrollVelocityNormRange)
        .clamp(0.0, 1.0);
    final e = math.pow(u, 1.15).toDouble();

    if (isDragging) {
      return ScrollGlassFrame(
        phase: ScrollGlassPhase.drag,
        intensity: (0.025 + 0.070 * e).clamp(0.0, 1.0),
        sharpness: (0.92 + 0.08 * e).clamp(0.0, 1.0),
        velocityEma: velocityEma,
        active: true,
        slipStickIntensity: (0.050 + 0.070 * e).clamp(0.0, 1.0),
        slipStickSharpness: (0.92 + 0.08 * e).clamp(0.0, 1.0),
      );
    }

    return ScrollGlassFrame(
      phase: ScrollGlassPhase.inertia,
      intensity: (0.015 + 0.040 * e).clamp(0.0, 1.0),
      sharpness: (0.88 + 0.10 * e).clamp(0.0, 1.0),
      velocityEma: velocityEma,
      active: true,
    );
  }

  /// Pure deterministic mapping for bottom overscroll vacuum-release suction
  /// ticks. Sharpness descends (`0.90 -> 0.38`) while intensity rises gently
  /// (`0.045 -> 0.140`) across `(bottomVacuumDeadzone, 1.00]`.
  static ({double intensity, double sharpness}) computeBottomVacuumCue(
    double progress,
  ) {
    final u = ((progress - bottomVacuumDeadzone) / (1.0 - bottomVacuumDeadzone))
        .clamp(0.0, 1.0);
    return (
      intensity: (0.045 + 0.095 * u).clamp(0.0, 1.0), // 0.045 -> 0.140
      sharpness: (0.90 - 0.52 * u).clamp(0.0, 1.0), // 0.90 -> 0.38 (descending!)
    );
  }

  bool get _allowScrollGlass =>
      _scrollGlassHapticsEnabled &&
      _mode == AppHapticsMode.instrument &&
      !_reducedMotion &&
      !_isLiveExecution &&
      _lifecycleState == AppLifecycleState.resumed;

  bool get _allowBottomVacuum =>
      _mode == AppHapticsMode.instrument &&
      !_reducedMotion &&
      !_isLiveExecution &&
      _lifecycleState == AppLifecycleState.resumed;

  // ---------------------------------------------------------------------------
  // Internal Gating & Dispatch
  // ---------------------------------------------------------------------------

  bool _shouldThrottle(String key, Duration window) {
    final now = _clock();
    final last = _lastFiredByKey[key];
    if (last != null && now.difference(last) < window) {
      return true;
    }
    _lastFiredByKey[key] = now;
    return false;
  }

  bool _allows(HapticEventCategory category) {
    if (_mode == AppHapticsMode.off) return false;
    switch (category) {
      case HapticEventCategory.ambient:
        return _mode == AppHapticsMode.instrument &&
            !_reducedMotion &&
            !_isLiveExecution;
      case HapticEventCategory.scrub:
      case HapticEventCategory.utility:
      case HapticEventCategory.execution:
        return true;
    }
  }

  bool get _allowExpressive =>
      _mode == AppHapticsMode.instrument && !_reducedMotion;

  double _scaleUtilityIntensity(double base) {
    final scaled = _mode == AppHapticsMode.subtle
        ? base * _subtleIntensityScale
        : base;
    return scaled.clamp(0.0, 1.0);
  }

  void _fire(Future<void> future) {
    unawaited(future);
  }

  void _playFallback(HapticFallback fallback) {
    switch (fallback.kind) {
      case 'selection':
        _fire(_backend.selection());
      case 'impact':
        _fire(
          _backend.impact(
            style: fallback.style ?? HapticImpactStyle.medium,
            intensity: _scaleUtilityIntensity(fallback.intensity ?? 0.7),
          ),
        );
      case 'notification':
        _fire(
          _backend.notification(
            fallback.type ?? HapticNotificationType.success,
          ),
        );
    }
  }

  void _dispatchExpressiveOrFallback({
    required HapticEventCategory category,
    required Future<void> Function() expressive,
    required HapticFallback fallback,
  }) {
    if (!_allows(category)) return;
    if (_allowExpressive) {
      _fire(expressive());
    } else {
      _playFallback(fallback);
    }
  }

  void prepareEngine() {
    if (!_allowExpressive) return;
    _fire(_backend.prepare(type: 'engine'));
  }

  // ---------------------------------------------------------------------------
  // Wave 1 — Navigation, Chrome, Configurator & Overlay
  // ---------------------------------------------------------------------------

  void tabSelected() {
    if (!_allows(HapticEventCategory.utility)) return;
    _fire(_backend.selection());
  }

  void tabRetapped() {
    if (!_allows(HapticEventCategory.utility)) return;
    _fire(
      _backend.impact(
        style: HapticImpactStyle.soft,
        intensity: _scaleUtilityIntensity(0.35),
      ),
    );
  }

  void chromeOrbTap() {
    if (!_allows(HapticEventCategory.utility)) return;
    _fire(
      _backend.impact(
        style: HapticImpactStyle.light,
        intensity: _scaleUtilityIntensity(0.55),
      ),
    );
  }

  void aiCapsuleTap() {
    if (!_allows(HapticEventCategory.utility)) return;
    _fire(
      _backend.impact(
        style: HapticImpactStyle.light,
        intensity: _scaleUtilityIntensity(0.58),
      ),
    );
  }

  void pillTap() {
    if (!_allows(HapticEventCategory.utility)) return;
    _fire(_backend.selection());
  }

  void switchToggled({required bool value}) {
    if (!_allows(HapticEventCategory.utility)) return;
    _fire(
      _backend.impact(
        style: value ? HapticImpactStyle.light : HapticImpactStyle.soft,
        intensity: _scaleUtilityIntensity(value ? 0.50 : 0.35),
      ),
    );
  }

  void matrixCellSelected() {
    if (!_allows(HapticEventCategory.utility)) return;
    _fire(_backend.selection());
  }

  void modalAction({required bool destructive, bool primary = false}) {
    if (!_allows(HapticEventCategory.utility)) return;
    if (destructive) {
      _fire(
        _backend.impact(
          style: HapticImpactStyle.rigid,
          intensity: _scaleUtilityIntensity(0.80),
        ),
      );
    } else if (primary) {
      _fire(
        _backend.impact(
          style: HapticImpactStyle.light,
          intensity: _scaleUtilityIntensity(0.50),
        ),
      );
    } else {
      _fire(
        _backend.impact(
          style: HapticImpactStyle.soft,
          intensity: _scaleUtilityIntensity(0.35),
        ),
      );
    }
  }

  void moduleReordered() {
    if (!_allows(HapticEventCategory.utility)) return;
    _fire(
      _backend.impact(
        style: HapticImpactStyle.rigid,
        intensity: _scaleUtilityIntensity(0.45),
      ),
    );
  }

  void carouselDotSelected() {
    if (!_allows(HapticEventCategory.utility)) return;
    _fire(_backend.selection());
  }

  void chatThresholdCrossed() {
    if (!_allows(HapticEventCategory.scrub)) return;
    if (_shouldThrottle('chat_threshold', defaultScrubThrottle)) return;
    if (_mode == AppHapticsMode.subtle || _reducedMotion) {
      _fire(_backend.selection());
    } else {
      _fire(
        _backend.impact(style: HapticImpactStyle.rigid, intensity: 0.62),
      );
    }
  }

  void chatRebound() {
    if (!_allows(HapticEventCategory.utility)) return;
    _fire(
      _backend.impact(
        style: HapticImpactStyle.soft,
        intensity: _scaleUtilityIntensity(0.30),
      ),
    );
  }

  void copiedToClipboard() {
    if (!_allows(HapticEventCategory.utility)) return;
    _fire(_backend.notification(HapticNotificationType.success));
  }

  /// Short confirmation pulse played when the user selects a mode in Settings.
  void previewMode(AppHapticsMode mode) {
    if (mode == AppHapticsMode.off) return;
    final previous = _mode;
    _mode = mode;
    try {
      if (mode == AppHapticsMode.subtle) {
        _fire(_backend.impact(style: HapticImpactStyle.light, intensity: 0.45));
      } else {
        _fire(
          _backend.transient(
            intensity: 0.72,
            sharpness: 0.76,
            fallback: const HapticFallback.impact(
              style: HapticImpactStyle.medium,
              intensity: 0.7,
            ),
          ),
        );
      }
    } finally {
      _mode = previous;
    }
  }

  // ---------------------------------------------------------------------------
  // Wave 1 — Live Workout Execution & Rest Timer
  // ---------------------------------------------------------------------------

  void sessionStarted() {
    _dispatchExpressiveOrFallback(
      category: HapticEventCategory.execution,
      fallback: const HapticFallback.impact(
        style: HapticImpactStyle.medium,
        intensity: 0.80,
      ),
      expressive: () => _backend.playAhap(
        asset: sessionStartAhap,
        fallback: const HapticFallback.impact(
          style: HapticImpactStyle.medium,
          intensity: 0.80,
        ),
      ),
    );
  }

  void sessionFinished() {
    _dispatchExpressiveOrFallback(
      category: HapticEventCategory.execution,
      fallback: const HapticFallback.notification(
        HapticNotificationType.success,
      ),
      expressive: () => _backend.playAhap(
        asset: workoutCompleteAhap,
        fallback: const HapticFallback.notification(
          HapticNotificationType.success,
        ),
      ),
    );
  }

  void sessionCancelled() {
    if (!_allows(HapticEventCategory.execution)) return;
    _fire(_backend.notification(HapticNotificationType.warning));
  }

  void setCompleted({double? rpe, double? intensityPercent}) {
    final mapped = mapSetLoad(rpe: rpe, intensityPercent: intensityPercent);
    final fallback = HapticFallback.impact(
      style: mapped.intensity >= 0.72
          ? HapticImpactStyle.rigid
          : HapticImpactStyle.medium,
      intensity: mapped.intensity,
    );

    _dispatchExpressiveOrFallback(
      category: HapticEventCategory.execution,
      fallback: fallback,
      expressive: () {
        if (mapped.doubleBeat) {
          return _backend.pattern(
            events: <HapticEvent>[
              HapticEvent.transient(
                timeSeconds: 0.0,
                intensity: mapped.intensity,
                sharpness: mapped.sharpness,
              ),
              HapticEvent.transient(
                timeSeconds: 0.055,
                intensity: (mapped.intensity * 0.58).clamp(0.0, 1.0),
                sharpness: (mapped.sharpness * 0.72).clamp(0.0, 1.0),
              ),
            ],
            fallback: fallback,
          );
        }
        return _backend.transient(
          intensity: mapped.intensity,
          sharpness: mapped.sharpness,
          fallback: fallback,
        );
      },
    );
  }

  void setUnchecked() {
    if (!_allows(HapticEventCategory.execution)) return;
    _fire(
      _backend.impact(
        style: HapticImpactStyle.soft,
        intensity: _scaleUtilityIntensity(0.40),
      ),
    );
  }

  void toggleRollbackError() {
    if (!_allows(HapticEventCategory.execution)) return;
    _fire(_backend.notification(HapticNotificationType.error));
  }

  void rpeAutoDerived() {
    if (!_allows(HapticEventCategory.execution)) return;
    if (_shouldThrottle('rpe_auto_derive', defaultAutoDeriveThrottle)) return;
    const fallback = HapticFallback.impact(
      style: HapticImpactStyle.light,
      intensity: 0.35,
    );
    if (_allowExpressive) {
      _fire(
        _backend.transient(
          intensity: 0.32,
          sharpness: 0.85,
          fallback: fallback,
        ),
      );
    } else {
      _playFallback(fallback);
    }
  }

  void readinessStepped(int score) {
    if (!_allows(HapticEventCategory.execution)) return;
    if (_shouldThrottle('readiness_step', defaultScrubThrottle)) return;
    _fire(
      _backend.impact(
        style: HapticImpactStyle.light,
        intensity: _scaleUtilityIntensity(mapReadinessIntensity(score)),
      ),
    );
  }

  void readinessApplied() {
    if (!_allows(HapticEventCategory.execution)) return;
    _fire(_backend.notification(HapticNotificationType.success));
  }

  void itemDeleted() {
    if (!_allows(HapticEventCategory.execution)) return;
    _fire(
      _backend.impact(
        style: HapticImpactStyle.rigid,
        intensity: _scaleUtilityIntensity(0.65),
      ),
    );
  }

  void markAllCompleted() {
    const fallback = HapticFallback.impact(
      style: HapticImpactStyle.medium,
      intensity: 0.65,
    );
    _dispatchExpressiveOrFallback(
      category: HapticEventCategory.execution,
      fallback: fallback,
      expressive: () => _backend.pattern(
        events: const <HapticEvent>[
          HapticEvent.transient(
            timeSeconds: 0.0,
            intensity: 0.58,
            sharpness: 0.62,
          ),
          HapticEvent.transient(
            timeSeconds: 0.075,
            intensity: 0.78,
            sharpness: 0.78,
          ),
        ],
        fallback: fallback,
      ),
    );
  }

  void restControl({
    bool isStart = false,
    bool isPause = false,
    bool isReset = false,
    bool isAdjust = false,
  }) {
    if (!_allows(HapticEventCategory.execution)) return;
    if (isStart) {
      _fire(
        _backend.impact(
          style: HapticImpactStyle.medium,
          intensity: _scaleUtilityIntensity(0.60),
        ),
      );
    } else if (isPause) {
      _fire(
        _backend.impact(
          style: HapticImpactStyle.soft,
          intensity: _scaleUtilityIntensity(0.45),
        ),
      );
    } else if (isReset) {
      _fire(
        _backend.impact(
          style: HapticImpactStyle.soft,
          intensity: _scaleUtilityIntensity(0.40),
        ),
      );
    } else if (isAdjust) {
      if (_shouldThrottle('rest_adjust', defaultScrubThrottle)) return;
      _fire(
        _backend.impact(
          style: HapticImpactStyle.light,
          intensity: _scaleUtilityIntensity(0.45),
        ),
      );
    } else {
      _fire(_backend.selection());
    }
  }

  void restCountdownTick(int secondsRemaining) {
    if (secondsRemaining < 1 || secondsRemaining > 3) return;
    if (!_allows(HapticEventCategory.execution)) return;
    final ({double intensity, double sharpness}) spec = switch (secondsRemaining) {
      3 => (intensity: 0.38, sharpness: 0.55),
      2 => (intensity: 0.52, sharpness: 0.68),
      _ => (intensity: 0.68, sharpness: 0.82),
    };
    final fallback = HapticFallback.impact(
      style: secondsRemaining == 1
          ? HapticImpactStyle.rigid
          : HapticImpactStyle.light,
      intensity: spec.intensity,
    );
    if (_allowExpressive) {
      _fire(
        _backend.transient(
          intensity: spec.intensity,
          sharpness: spec.sharpness,
          fallback: fallback,
        ),
      );
    } else {
      _playFallback(fallback);
    }
  }

  void restFinished({required bool manual}) {
    if (manual) {
      if (!_allows(HapticEventCategory.execution)) return;
      _fire(
        _backend.impact(
          style: HapticImpactStyle.soft,
          intensity: _scaleUtilityIntensity(0.42),
        ),
      );
      return;
    }
    _dispatchExpressiveOrFallback(
      category: HapticEventCategory.execution,
      fallback: const HapticFallback.notification(
        HapticNotificationType.success,
      ),
      expressive: () => _backend.playAhap(
        asset: restTimerDoneAhap,
        fallback: const HapticFallback.notification(
          HapticNotificationType.success,
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Wave 2 — Telemetry Exploration & Ambient Environment Signatures
  // ---------------------------------------------------------------------------

  void chartSpotCrossed({
    required String spotKey,
    required double normalizedValue,
  }) {
    if (spotKey == _lastChartSpotKey) return;
    _lastChartSpotKey = spotKey;
    if (!_allows(HapticEventCategory.scrub)) return;
    if (_shouldThrottle('chart_scrub', defaultScrubThrottle)) return;
    if (_mode == AppHapticsMode.subtle || _reducedMotion) {
      _fire(_backend.selection());
      return;
    }
    final norm = normalizedValue.clamp(0.0, 1.0);
    _fire(
      _backend.transient(
        intensity: 0.35 + 0.35 * norm,
        sharpness: 0.50 + 0.40 * norm,
        fallback: const HapticFallback.selection(),
      ),
    );
  }

  void clearChartSpot() {
    _lastChartSpotKey = null;
  }

  void heatmapDayTapped({required double volumeRatio}) {
    if (!_allows(HapticEventCategory.scrub)) return;
    final ratio = volumeRatio.clamp(0.0, 1.0);
    if (_mode == AppHapticsMode.subtle || _reducedMotion) {
      _fire(_backend.selection());
      return;
    }
    final style = ratio <= 0.01
        ? HapticImpactStyle.soft
        : (ratio >= 0.7 ? HapticImpactStyle.rigid : HapticImpactStyle.light);
    final intensity = 0.25 + 0.55 * ratio;
    _fire(_backend.impact(style: style, intensity: intensity));
  }

  void environmentChanged(
    TrainingEnvironmentState nextState, {
    bool isIdle = false,
  }) {
    if (isIdle) {
      _lastEnvironmentState = null;
      return;
    }
    final previous = _lastEnvironmentState;
    _lastEnvironmentState = nextState;
    // Never fire on initial mount, identical state, or entering/inside liveExecution.
    if (previous == null ||
        previous == nextState ||
        nextState == TrainingEnvironmentState.liveExecution) {
      return;
    }
    if (!_allows(HapticEventCategory.ambient)) return;
    if (_shouldThrottle('ambient_env', const Duration(milliseconds: 220))) {
      return;
    }

    switch (nextState) {
      case TrainingEnvironmentState.deload:
        _fire(
          _backend.transient(
            intensity: 0.30,
            sharpness: 0.22,
            fallback: const HapticFallback.impact(
              style: HapticImpactStyle.soft,
              intensity: 0.35,
            ),
          ),
        );
      case TrainingEnvironmentState.workingVolume:
        _fire(
          _backend.transient(
            intensity: 0.48,
            sharpness: 0.56,
            fallback: const HapticFallback.impact(
              style: HapticImpactStyle.light,
              intensity: 0.48,
            ),
          ),
        );
      case TrainingEnvironmentState.cnsStorm:
        _fire(
          _backend.playAhap(
            asset: cnsStormPulseAhap,
            fallback: const HapticFallback.notification(
              HapticNotificationType.warning,
            ),
          ),
        );
      case TrainingEnvironmentState.liveExecution:
        break;
    }
  }

  // ---------------------------------------------------------------------------
  // Wave 3 — Avant-Garde Physics & Expressive Feature Signatures (iOS-first)
  // ---------------------------------------------------------------------------

  /// Tracks continuous device tilt `[-1, 1]` and fires a single whisper-sharp
  /// compass escapement click when crossing `|dx| >= 0.92` or `|dy| >= 0.92`.
  /// Re-arms only after both axes settle below `0.72` with `>= 220ms` cooldown.
  /// Suppressed in `subtle`, `off`, `reducedMotion`, and `liveExecution`.
  void updateTiltHorizon(Offset tilt) {
    final peak = tilt.dx.abs() > tilt.dy.abs() ? tilt.dx.abs() : tilt.dy.abs();
    if (peak < 0.72) {
      _horizonArmed = true;
      return;
    }
    if (peak >= 0.92 && _horizonArmed) {
      _horizonArmed = false;
      tiltHorizonEscapement();
    }
  }

  /// Whisper-soft mechanical compass escapement at tilt boundary.
  /// Suppressed in `subtle`, `off`, `reducedMotion`, and `liveExecution`.
  void tiltHorizonEscapement() {
    if (!_allows(HapticEventCategory.ambient)) return;
    if (_shouldThrottle('tilt_horizon', const Duration(milliseconds: 220))) {
      return;
    }
    _fire(
      _backend.transient(
        intensity: 0.28,
        sharpness: 0.85,
        fallback: const HapticFallback.impact(
          style: HapticImpactStyle.light,
          intensity: 0.28,
        ),
      ),
    );
  }

  /// Ceramic-tile detent when pressing a skeuomorphic card past `0.65` toward
  /// an edge or corner (`pressed: true`), with a softer release pulse on lift.
  /// Suppressed in `subtle`, `off`, `reducedMotion`, and `liveExecution`.
  void cardCornerDetent({required bool pressed}) {
    if (!_allows(HapticEventCategory.ambient)) return;
    if (pressed) {
      _fire(
        _backend.transient(
          intensity: 0.42,
          sharpness: 0.78,
          fallback: const HapticFallback.impact(
            style: HapticImpactStyle.light,
            intensity: 0.42,
          ),
        ),
      );
    } else {
      _fire(
        _backend.transient(
          intensity: 0.20,
          sharpness: 0.35,
          fallback: const HapticFallback.impact(
            style: HapticImpactStyle.soft,
            intensity: 0.22,
          ),
        ),
      );
    }
  }

  /// Progressive convex bow-tension tick during pull-to-refresh overscroll
  /// across the active `[0.12, 1.00]` band (`u = (p - 0.12) / 0.88`, `e = u^1.45`).
  /// Coalesced via a `38 ms` throttle window so fast drags do not buzz.
  /// Suppressed in `subtle`, `off`, and `reducedMotion`.
  void refreshTensionTick(double progress) {
    if (!_allowExpressive) return;
    if (_shouldThrottle('refresh_tension', defaultRefreshTickThrottle)) return;
    final u = ((progress - 0.12) / 0.88).clamp(0.0, 1.0);
    final e = math.pow(u, 1.45).toDouble();
    _fire(
      _backend.transient(
        intensity: 0.18 + 0.30 * e,
        sharpness: 0.30 + 0.48 * e,
        fallback: const HapticFallback.selection(),
      ),
    );
  }

  /// Crisp hard-stop latch click when pull-to-refresh reaches `100%` arm
  /// distance while the user is still pulling. Never throttled.
  /// Suppressed in `subtle`, `off`, and `reducedMotion`.
  void refreshLatched() {
    if (!_allowExpressive) return;
    _fire(
      _backend.transient(
        intensity: 0.72,
        sharpness: 0.90,
        fallback: const HapticFallback.impact(
          style: HapticImpactStyle.rigid,
          intensity: 0.72,
        ),
      ),
    );
  }

  /// Quiet unlatch pulse when the user retreats below `0.85` after latching
  /// without releasing into a refresh.
  /// Suppressed in `subtle`, `off`, and `reducedMotion`.
  void refreshUnlatched() {
    if (!_allowExpressive) return;
    _fire(
      _backend.transient(
        intensity: 0.16,
        sharpness: 0.25,
        fallback: const HapticFallback.impact(
          style: HapticImpactStyle.soft,
          intensity: 0.18,
        ),
      ),
    );
  }

  /// Softened trigger confirmation when pull-to-refresh releases and starts
  /// reloading (paired with the sharper in-drag [refreshLatched] click).
  void refreshTriggered() {
    if (!_allows(HapticEventCategory.utility)) return;
    if (_mode == AppHapticsMode.subtle || _reducedMotion) {
      _fire(
        _backend.impact(
          style: HapticImpactStyle.light,
          intensity: _scaleUtilityIntensity(0.40),
        ),
      );
      return;
    }
    _fire(_backend.impact(style: HapticImpactStyle.medium, intensity: 0.50));
  }

  /// Gentle exhale settle when pull-to-refresh finishes.
  /// Suppressed in `subtle`, `off`, `reducedMotion`, and `liveExecution`.
  void refreshSettled() {
    if (!_allows(HapticEventCategory.ambient)) return;
    _fire(
      _backend.transient(
        intensity: 0.18,
        sharpness: 0.25,
        fallback: const HapticFallback.impact(
          style: HapticImpactStyle.soft,
          intensity: 0.20,
        ),
      ),
    );
  }

  /// Decelerating 4-tap machined brass-die rattle for avatar prompt randomize.
  void avatarDieRattle() {
    _dispatchExpressiveOrFallback(
      category: HapticEventCategory.utility,
      fallback: const HapticFallback.impact(
        style: HapticImpactStyle.light,
        intensity: 0.40,
      ),
      expressive: () => _backend.pattern(
        events: const [
          HapticEvent.transient(
            timeSeconds: 0.0,
            intensity: 0.65,
            sharpness: 0.88,
          ),
          HapticEvent.transient(
            timeSeconds: 0.038,
            intensity: 0.50,
            sharpness: 0.80,
          ),
          HapticEvent.transient(
            timeSeconds: 0.092,
            intensity: 0.36,
            sharpness: 0.72,
          ),
          HapticEvent.transient(
            timeSeconds: 0.165,
            intensity: 0.24,
            sharpness: 0.62,
          ),
        ],
        fallback: const HapticFallback.impact(
          style: HapticImpactStyle.light,
          intensity: 0.48,
        ),
      ),
    );
  }

  /// Soft ascending shimmer cue when AI avatar generation succeeds.
  /// Suppressed in `liveExecution`, `subtle`, `off`, and `reducedMotion`.
  void avatarGenerated() {
    if (!_allows(HapticEventCategory.ambient)) return;
    _fire(
      _backend.pattern(
        events: const [
          HapticEvent.transient(
            timeSeconds: 0.0,
            intensity: 0.32,
            sharpness: 0.55,
          ),
          HapticEvent.transient(
            timeSeconds: 0.075,
            intensity: 0.58,
            sharpness: 0.88,
          ),
        ],
        fallback: const HapticFallback.notification(
          HapticNotificationType.success,
        ),
      ),
    );
  }

  /// Heavy initial strike with decaying metallic resonance for a new 1RM PR.
  void personalRecordStruck() {
    _dispatchExpressiveOrFallback(
      category: HapticEventCategory.utility,
      fallback: const HapticFallback.notification(
        HapticNotificationType.success,
      ),
      expressive: () => _backend.playAhap(
        asset: personalRecordAhap,
        fallback: const HapticFallback.notification(
          HapticNotificationType.success,
        ),
      ),
    );
  }

  /// Organic heartbeat double-pulse (`ba-dum`) on social like, soft exhale on unlike.
  void socialLikeToggled({required bool liked}) {
    if (!liked) {
      if (!_allows(HapticEventCategory.utility)) return;
      if (_mode == AppHapticsMode.subtle || _reducedMotion) {
        _fire(_backend.selection());
        return;
      }
      _fire(
        _backend.transient(
          intensity: 0.24,
          sharpness: 0.22,
          fallback: const HapticFallback.selection(),
        ),
      );
      return;
    }

    _dispatchExpressiveOrFallback(
      category: HapticEventCategory.utility,
      fallback: const HapticFallback.impact(
        style: HapticImpactStyle.light,
        intensity: 0.42,
      ),
      expressive: () => _backend.pattern(
        events: const [
          HapticEvent.transient(
            timeSeconds: 0.0,
            intensity: 0.50,
            sharpness: 0.35,
          ),
          HapticEvent.transient(
            timeSeconds: 0.068,
            intensity: 0.92,
            sharpness: 0.55,
          ),
        ],
        fallback: const HapticFallback.impact(
          style: HapticImpactStyle.medium,
          intensity: 0.65,
        ),
      ),
    );
  }

  /// Crisp pneumatic launch micro-tick when sending a chat message or comment.
  void messageSent() {
    if (!_allows(HapticEventCategory.utility)) return;
    if (_mode == AppHapticsMode.subtle || _reducedMotion) {
      _fire(_backend.selection());
      return;
    }
    _fire(
      _backend.transient(
        intensity: 0.36,
        sharpness: 0.74,
        fallback: const HapticFallback.selection(),
      ),
    );
  }

  /// Ascending tactile harmonic scale from `1` to `5` stars (with subtle
  /// crystalline double-sparkle on `5` stars when expressive haptics are active).
  void starRated(int stars) {
    if (!_allows(HapticEventCategory.utility)) return;
    final clamped = stars.clamp(1, 5);
    final t = (clamped - 1) / 4.0;
    final intensity = 0.35 + 0.55 * t;
    final sharpness = 0.20 + 0.75 * t;
    if (_mode == AppHapticsMode.subtle || _reducedMotion) {
      _fire(
        _backend.impact(
          style: HapticImpactStyle.light,
          intensity: _scaleUtilityIntensity(intensity),
        ),
      );
      return;
    }
    if (clamped == 5) {
      _fire(
        _backend.pattern(
          events: [
            HapticEvent.transient(
              timeSeconds: 0.0,
              intensity: intensity,
              sharpness: sharpness,
            ),
            const HapticEvent.transient(
              timeSeconds: 0.065,
              intensity: 0.48,
              sharpness: 0.98,
            ),
          ],
          fallback: const HapticFallback.impact(
            style: HapticImpactStyle.medium,
            intensity: 0.85,
          ),
        ),
      );
      return;
    }
    _fire(
      _backend.transient(
        intensity: intensity,
        sharpness: sharpness,
        fallback: HapticFallback.impact(
          style: HapticImpactStyle.light,
          intensity: intensity,
        ),
      ),
    );
  }

  /// Camera-shutter click for accordion expand (crisp) vs. collapse (softer).
  void accordionToggled({required bool expanded}) {
    if (!_allows(HapticEventCategory.utility)) return;
    if (_mode == AppHapticsMode.subtle || _reducedMotion) {
      _fire(_backend.selection());
      return;
    }
    _fire(
      _backend.transient(
        intensity: expanded ? 0.45 : 0.28,
        sharpness: expanded ? 0.78 : 0.32,
        fallback: const HapticFallback.selection(),
      ),
    );
  }

  /// Tactile preview when selecting a Parallax Mode in Settings.
  /// Expects `'off'`, `'subtle'`, or `'instrument'` (avoiding circular imports).
  void parallaxModePreviewed(String modeName) {
    if (modeName == 'off') return;
    if (!_allows(HapticEventCategory.utility)) return;
    if (_mode == AppHapticsMode.subtle || _reducedMotion) {
      _fire(_backend.selection());
      return;
    }
    if (modeName == 'subtle') {
      _fire(
        _backend.transient(
          intensity: 0.28,
          sharpness: 0.50,
          fallback: const HapticFallback.selection(),
        ),
      );
      return;
    }
    _fire(
      _backend.pattern(
        events: const [
          HapticEvent.transient(
            timeSeconds: 0.0,
            intensity: 0.35,
            sharpness: 0.45,
          ),
          HapticEvent.transient(
            timeSeconds: 0.065,
            intensity: 0.68,
            sharpness: 0.80,
          ),
        ],
        fallback: const HapticFallback.impact(
          style: HapticImpactStyle.light,
          intensity: 0.55,
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Wave 4 — Opt-In Audio-Synced Haptics (DnB Kick Punch & Growl Grit)
  // ---------------------------------------------------------------------------

  /// Evaluates `bassFlux` against hysteresis (`>= 0.58` trigger, `< 0.34` re-arm)
  /// and fires a deep low-sharpness kick punch (`>= 190ms` cooldown).
  /// Strictly gated to `AppHapticsMode.instrument`, `!reducedMotion`, `!liveExecution`.
  void audioBassKickPunch(double bassFlux) {
    final v = bassFlux.clamp(0.0, 1.0);
    if (v < 0.34) {
      _audioKickArmed = true;
      return;
    }
    if (v < 0.58 || !_audioKickArmed) return;
    if (!_allows(HapticEventCategory.ambient)) return;
    if (_shouldThrottle('audio_kick', const Duration(milliseconds: 190))) {
      return;
    }
    _audioKickArmed = false;
    final norm = ((v - 0.58) / 0.42).clamp(0.0, 1.0);
    _fire(
      _backend.transient(
        intensity: 0.45 + 0.40 * norm,
        sharpness: 0.22 + 0.13 * norm,
        fallback: HapticFallback.impact(
          style: HapticImpactStyle.heavy,
          intensity: 0.45 + 0.40 * norm,
        ),
      ),
    );
  }

  /// Evaluates `growlGrit` (`growl * flatness`) against hysteresis (`>= 0.55`
  /// trigger, `< 0.32` re-arm) and fires a crisp metallic micro-tick
  /// (`>= 105ms` cooldown). Strictly gated to `AppHapticsMode.instrument`,
  /// `!reducedMotion`, `!liveExecution`.
  void audioGrowlGrit(double growlGrit) {
    final v = growlGrit.clamp(0.0, 1.0);
    if (v < 0.32) {
      _audioGrowlArmed = true;
      return;
    }
    if (v < 0.55 || !_audioGrowlArmed) return;
    if (!_allows(HapticEventCategory.ambient)) return;
    if (_shouldThrottle('audio_growl', const Duration(milliseconds: 105))) {
      return;
    }
    _audioGrowlArmed = false;
    final norm = ((v - 0.55) / 0.45).clamp(0.0, 1.0);
    _fire(
      _backend.transient(
        intensity: 0.16 + 0.16 * norm,
        sharpness: 0.88 + 0.10 * norm,
        fallback: HapticFallback.impact(
          style: HapticImpactStyle.rigid,
          intensity: 0.22 + 0.16 * norm,
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Wave 5 — Opt-In Continuous Frosted-Glass Scroll Texture
  // ---------------------------------------------------------------------------

  /// Immediately stops any active continuous frosted-glass scroll texture and
  /// resets velocity, distance, and throttle state. Idempotent when idle.
  void stopScrollTexture() {
    _scrollVelocityEma = 0.0;
    _slipStickAccumPx = 0.0;
    _lastSentScrollIntensity = -1.0;
    _lastSentScrollSharpness = -1.0;
    _lastScrollSampleTime = null;
    _lastScrollUpdateSent = null;
    _lastSlipStickSent = null;
    _nextSlipStickStepPx = _defaultSlipStickStepPx;
    if (_scrollTextureActive) {
      _scrollTextureActive = false;
      _fire(_backend.stopScrollTexture());
    }
  }

  void _resetBottomVacuumState() {
    _bottomVacuumLastTickCount = 0;
    _bottomVacuumLatched = false;
    _bottomVacuumAccumOverscroll = 0.0;
  }

  void _emitBottomVacuumPop() {
    _fire(
      _backend.pattern(
        events: const <HapticEvent>[
          HapticEvent.transient(
            timeSeconds: 0.0,
            intensity: 0.085,
            sharpness: 0.28,
          ),
          HapticEvent.transient(
            timeSeconds: 0.042,
            intensity: 0.050,
            sharpness: 0.18,
          ),
        ],
      ),
    );
  }

  int _countBottomVacuumThresholds(double progress) {
    var count = 0;
    for (final threshold in bottomVacuumThresholds) {
      if (threshold <= progress) {
        count++;
      } else {
        break;
      }
    }
    return count;
  }

  void _handleBottomVacuumOverscroll({
    required double overscrollPx,
    required bool isDragging,
  }) {
    if (!_allowBottomVacuum) {
      _resetBottomVacuumState();
      return;
    }

    stopScrollTexture();

    final progress = (overscrollPx / bottomVacuumArmDistancePx).clamp(
      0.0,
      1.25,
    );

    if (!isDragging) {
      if (_bottomVacuumLatched) {
        _emitBottomVacuumPop();
        _resetBottomVacuumState();
      } else if (progress <= 0.05) {
        _resetBottomVacuumState();
      }
      return;
    }

    if (_bottomVacuumLatched && progress < bottomVacuumUnlatchThreshold) {
      _bottomVacuumLatched = false;
      _bottomVacuumLastTickCount = _countBottomVacuumThresholds(progress);
      _fire(_backend.transient(intensity: 0.045, sharpness: 0.24));
      if (progress <= 0.05) {
        _resetBottomVacuumState();
      }
      return;
    }

    if (progress <= bottomVacuumDeadzone) {
      if (progress <= 0.05) {
        _bottomVacuumLastTickCount = 0;
      }
      return;
    }

    if (progress >= 1.00) {
      if (!_bottomVacuumLatched) {
        _bottomVacuumLatched = true;
        _bottomVacuumLastTickCount = bottomVacuumThresholds.length;
        _fire(_backend.transient(intensity: 0.18, sharpness: 0.36));
      }
      return;
    }

    if (!_bottomVacuumLatched) {
      final count = _countBottomVacuumThresholds(progress);
      if (count > _bottomVacuumLastTickCount) {
        _bottomVacuumLastTickCount = count;
        if (!_shouldThrottle('bottom_vacuum_tick', defaultVacuumTickThrottle)) {
          final cue = computeBottomVacuumCue(bottomVacuumThresholds[count - 1]);
          _fire(
            _backend.transient(
              intensity: cue.intensity,
              sharpness: cue.sharpness,
            ),
          );
        }
      }
    }
  }

  /// Processes vertical [ScrollNotification] events and routes bottom overscroll
  /// through the pure-tactile vacuum-release FSM, while driving the opt-in
  /// continuous frosted-glass Core Haptics texture during normal scrolling.
  void handleScrollNotification(ScrollNotification notification) {
    if (notification is ScrollMetricsNotification) return;
    final metrics = notification.metrics;
    if (metrics.axis != Axis.vertical) return;
    if (metrics.maxScrollExtent <= metrics.minScrollExtent) return;

    if (!_allowScrollGlass && !_allowBottomVacuum) {
      stopScrollTexture();
      _resetBottomVacuumState();
      return;
    }

    if (notification is ScrollEndNotification) {
      if (_bottomVacuumLatched && _allowBottomVacuum) {
        _emitBottomVacuumPop();
      }
      _resetBottomVacuumState();
      stopScrollTexture();
      return;
    }

    if (notification is UserScrollNotification) {
      return;
    }

    if (notification is ScrollStartNotification) {
      _lastScrollSampleTime = _clock();
      _slipStickAccumPx = 0.0;
      _bottomVacuumAccumOverscroll = 0.0;
      return;
    }

    final double deltaPixels;
    final bool isDragging;
    final double overscrollPixels;

    if (notification is ScrollUpdateNotification) {
      if (metrics.pixels > metrics.maxScrollExtent) {
        _handleBottomVacuumOverscroll(
          overscrollPx: metrics.pixels - metrics.maxScrollExtent,
          isDragging: notification.dragDetails != null,
        );
        return;
      }

      if (_bottomVacuumLatched ||
          _bottomVacuumAccumOverscroll > 0.0 ||
          _bottomVacuumLastTickCount > 0) {
        if (_bottomVacuumLatched && _allowBottomVacuum) {
          _emitBottomVacuumPop();
        }
        _resetBottomVacuumState();
      }

      if (!_allowScrollGlass) {
        stopScrollTexture();
        return;
      }

      deltaPixels = notification.scrollDelta ?? 0.0;
      isDragging = notification.dragDetails != null;
      if (metrics.pixels < metrics.minScrollExtent) {
        overscrollPixels = metrics.minScrollExtent - metrics.pixels;
        if (_isRefreshPullActive) {
          stopScrollTexture();
          return;
        }
      } else {
        overscrollPixels = 0.0;
      }
    } else if (notification is OverscrollNotification) {
      if (notification.overscroll > 0) {
        if (notification.dragDetails != null) {
          _bottomVacuumAccumOverscroll += notification.overscroll;
          _handleBottomVacuumOverscroll(
            overscrollPx: _bottomVacuumAccumOverscroll,
            isDragging: true,
          );
        } else {
          _handleBottomVacuumOverscroll(
            overscrollPx: _bottomVacuumAccumOverscroll,
            isDragging: false,
          );
        }
        return;
      }

      if (_bottomVacuumLatched ||
          _bottomVacuumAccumOverscroll > 0.0 ||
          _bottomVacuumLastTickCount > 0) {
        _resetBottomVacuumState();
      }

      if (!_allowScrollGlass) {
        stopScrollTexture();
        return;
      }

      deltaPixels = 0.0;
      isDragging = notification.dragDetails != null;
      overscrollPixels = notification.overscroll;
      if (_isRefreshPullActive && notification.overscroll < 0) {
        stopScrollTexture();
        return;
      }
    } else {
      return;
    }

    final now = _clock();
    final dtSeconds = _lastScrollSampleTime == null
        ? 0.016
        : now.difference(_lastScrollSampleTime!).inMicroseconds / 1000000.0;
    _lastScrollSampleTime = now;

    final frame = computeScrollGlassFrame(
      deltaPixels: deltaPixels,
      dtSeconds: dtSeconds,
      isDragging: isDragging,
      overscrollPixels: overscrollPixels,
      isRefreshPullActive: _isRefreshPullActive,
      velocityEmaPxPerSec: _scrollVelocityEma,
    );
    _scrollVelocityEma = frame.velocityEma;

    if (!frame.active) {
      stopScrollTexture();
      return;
    }

    if (!_scrollTextureActive) {
      _scrollTextureActive = true;
      _lastScrollUpdateSent = now;
      _lastSentScrollIntensity = frame.intensity;
      _lastSentScrollSharpness = frame.sharpness;
      _fire(
        _backend.startScrollTexture(
          intensity: frame.intensity,
          sharpness: frame.sharpness,
        ),
      );
    } else {
      final elapsedEnough = _lastScrollUpdateSent == null ||
          now.difference(_lastScrollUpdateSent!) >= defaultScrollUpdateThrottle;
      final deltaI = (frame.intensity - _lastSentScrollIntensity).abs();
      final deltaS = (frame.sharpness - _lastSentScrollSharpness).abs();
      if (elapsedEnough &&
          (deltaI >= _scrollUpdateEpsilon || deltaS >= _scrollUpdateEpsilon)) {
        _lastScrollUpdateSent = now;
        _lastSentScrollIntensity = frame.intensity;
        _lastSentScrollSharpness = frame.sharpness;
        _fire(
          _backend.updateScrollTexture(
            intensity: frame.intensity,
            sharpness: frame.sharpness,
          ),
        );
      }
    }

    if (frame.phase == ScrollGlassPhase.drag) {
      _slipStickAccumPx += deltaPixels.abs();
      if (_slipStickAccumPx >= _nextSlipStickStepPx) {
        final cooldownElapsed = _lastSlipStickSent == null ||
            now.difference(_lastSlipStickSent!) >= defaultSlipStickCooldown;
        if (cooldownElapsed) {
          _slipStickAccumPx = 0.0;
          _lastSlipStickSent = now;
          final u = ((frame.velocityEma - scrollDeadzonePxPerSec) /
                  _scrollVelocityNormRange)
              .clamp(0.0, 1.0);
          final e = math.pow(u, 1.15).toDouble();
          _nextSlipStickStepPx = (44.0 + 48.0 * (1.0 - e)) *
              (0.65 + 0.80 * _slipStickRandom.nextDouble());
          // Omit UIKit fallback so non-Core-Haptics iOS stays silent on scroll.
          _fire(
            _backend.transient(
              intensity: frame.slipStickIntensity,
              sharpness: frame.slipStickSharpness,
            ),
          );
        }
      }
    } else {
      _slipStickAccumPx = 0.0;
    }
  }
}
