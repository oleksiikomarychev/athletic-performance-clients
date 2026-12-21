import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:workout_app/services/instrument_haptics.dart';

/// User-configurable opt-in acoustic aura reactivity mode.
enum AppAcousticAuraMode { off, subtle, reactive }

/// Normalized real-time acoustic feature tuple emitted by
/// `InstrumentAudioPlugin` (v2: 2048 FFT, V-curve EQ, split flux,
/// spectral flatness & centroid).
@immutable
class AcousticFeatures {
  final double rms;
  final double bass;
  final double mid;
  final double growl;
  final double air;
  final double bassFlux;
  final double trebleFlux;
  final double pitchNorm;
  final double clarity;
  final double flatness;
  final double centroid;

  /// Slow-smoothed mood signals (`tau ~ 3.0s`) driving non-strobing palette drift.
  final double moodCentroid;
  final double moodFlatness;

  const AcousticFeatures({
    required this.rms,
    required this.bass,
    required this.mid,
    required this.growl,
    required this.air,
    required this.bassFlux,
    required this.trebleFlux,
    required this.pitchNorm,
    required this.clarity,
    required this.flatness,
    required this.centroid,
    this.moodCentroid = 0.0,
    this.moodFlatness = 0.0,
  });

  /// Combined distortion/scream roughness signal (`0..1`).
  double get growlGrit => (growl * (0.45 + 0.55 * flatness)).clamp(0.0, 1.0);

  /// Combined overall transient energy (`0..1`).
  double get flux => math.max(bassFlux, trebleFlux);

  /// High-frequency sparkle band alias for star dynamics.
  double get treble => air;

  static const double _blueHueRad = 222.0 * math.pi / 180.0;
  static const double _greenHueRad = 142.0 * math.pi / 180.0;
  static const double _redHueRad = 356.0 * math.pi / 180.0;

  /// Pure physical mapping from normalized acoustic bands into 3 RGB-spectrum
  /// energy weights:
  /// - **Blue (`222°`)**: deep sub-bass & low-centroid weight
  /// - **Green (`142°`)**: clean harmonic body (`mid` + `clarity`, damped by noise)
  /// - **Red (`356°`)**: distortion, vocal growl, aggression & kick punch
  static ({double blue, double green, double red}) spectralRgbWeights(
    AcousticFeatures feat,
  ) {
    final blue = (feat.bass * (0.72 + 0.28 * (1.0 - feat.centroid)))
        .clamp(0.0, 1.0);
    final green = ((feat.mid * 0.65 + feat.clarity * 0.42) *
            (1.0 - 0.50 * feat.flatness))
        .clamp(0.0, 1.0);
    final red = (feat.growl * 0.72 +
            feat.growlGrit * 0.55 +
            feat.air * 0.18 +
            feat.bassFlux * 0.25)
        .clamp(0.0, 1.0);
    return (blue: blue, green: green, red: red);
  }

  /// Blends `(blue, green, red)` weights along the full circular RGB hue wheel
  /// (Blue → Cyan → Green → Amber → Red → Magenta → Blue) with competitive
  /// contrast so mixed tracks stay vivid instead of collapsing to gray/brown.
  static ({Color primary, Color secondary, double purity})
  resolveSpectralPalette({
    required double blue,
    required double green,
    required double red,
    bool isDark = true,
    double punchBoost = 0.0,
  }) {
    final wb = blue * blue;
    final wg = green * green;
    final wr = red * red;
    final total = wb + wg + wr;
    if (total <= 1e-6) {
      return (
        primary: const Color(0xFF38BDF8),
        secondary: const Color(0xFF2DD4BF),
        purity: 0.0,
      );
    }

    final vx = wb * math.cos(_blueHueRad) +
        wg * math.cos(_greenHueRad) +
        wr * math.cos(_redHueRad);
    final vy = wb * math.sin(_blueHueRad) +
        wg * math.sin(_greenHueRad) +
        wr * math.sin(_redHueRad);
    final primaryHue = (math.atan2(vy, vx) * 180.0 / math.pi + 360.0) % 360.0;
    final purity = (math.sqrt(vx * vx + vy * vy) / total).clamp(0.0, 1.0);

    // Secondary companion hue leans toward the runner-up spectral channel
    // (giving layered Crimson + Cobalt/Ember or Blue + Cyan/Violet depth).
    final maxW = math.max(wb, math.max(wg, wr));
    double secHue;
    if (maxW == wr) {
      final runnerB = wb >= wg;
      final sw1 = runnerB ? wb : wg;
      final sw2 = wr * 0.30;
      final sh = runnerB ? _blueHueRad : _greenHueRad;
      final svx = sw1 * math.cos(sh) + sw2 * math.cos(_redHueRad);
      final svy = sw1 * math.sin(sh) + sw2 * math.sin(_redHueRad);
      secHue = (math.atan2(svy, svx) * 180.0 / math.pi + 360.0) % 360.0;
    } else if (maxW == wb) {
      final runnerR = wr >= wg;
      final sw1 = runnerR ? wr : wg;
      final sw2 = wb * 0.30;
      final sh = runnerR ? _redHueRad : _greenHueRad;
      final svx = sw1 * math.cos(sh) + sw2 * math.cos(_blueHueRad);
      final svy = sw1 * math.sin(sh) + sw2 * math.sin(_blueHueRad);
      secHue = (math.atan2(svy, svx) * 180.0 / math.pi + 360.0) % 360.0;
    } else {
      final runnerR = wr >= wb;
      final sw1 = runnerR ? wr : wb;
      final sw2 = wg * 0.30;
      final sh = runnerR ? _redHueRad : _blueHueRad;
      final svx = sw1 * math.cos(sh) + sw2 * math.cos(_greenHueRad);
      final svy = sw1 * math.sin(sh) + sw2 * math.sin(_greenHueRad);
      secHue = (math.atan2(svy, svx) * 180.0 / math.pi + 360.0) % 360.0;
    }

    final punch = punchBoost.clamp(0.0, 1.0);
    final sat = (0.74 + 0.22 * purity + 0.08 * punch).clamp(0.68, 0.96);
    final light = isDark
        ? (0.50 + 0.08 * punch).clamp(0.46, 0.60)
        : (0.44 + 0.06 * punch).clamp(0.40, 0.54);
    final secSat = (sat * 0.90).clamp(0.62, 0.92);
    final secLight = isDark
        ? (0.48 + 0.06 * punch).clamp(0.44, 0.56)
        : (0.42 + 0.05 * punch).clamp(0.38, 0.50);

    return (
      primary: HSLColor.fromAHSL(1.0, primaryHue, sat, light).toColor(),
      secondary: HSLColor.fromAHSL(1.0, secHue, secSat, secLight).toColor(),
      purity: purity,
    );
  }

  /// Convenience short-arc HSL blend preventing desaturated gray midpoints when
  /// shifting between opposing hues (e.g., teal aura → crimson rock/metal).
  static Color lerpHueVivid(Color from, Color to, double t) {
    final ct = t.clamp(0.0, 1.0);
    if (ct <= 0.0) return from;
    if (ct >= 1.0) return to;
    final a = HSLColor.fromColor(from);
    final b = HSLColor.fromColor(to);
    final blended = HSLColor.lerp(a, b, ct);
    if (blended == null) return Color.lerp(from, to, ct) ?? to;
    return blended.toColor();
  }

  static const AcousticFeatures zero = AcousticFeatures(
    rms: 0.0,
    bass: 0.0,
    mid: 0.0,
    growl: 0.0,
    air: 0.0,
    bassFlux: 0.0,
    trebleFlux: 0.0,
    pitchNorm: 0.0,
    clarity: 0.0,
    flatness: 0.0,
    centroid: 0.0,
    moodCentroid: 0.0,
    moodFlatness: 0.0,
  );

  bool get isZero =>
      rms == 0.0 &&
      bass == 0.0 &&
      mid == 0.0 &&
      growl == 0.0 &&
      air == 0.0 &&
      bassFlux == 0.0 &&
      trebleFlux == 0.0 &&
      pitchNorm == 0.0 &&
      clarity == 0.0 &&
      flatness == 0.0 &&
      centroid == 0.0;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AcousticFeatures &&
          rms == other.rms &&
          bass == other.bass &&
          mid == other.mid &&
          growl == other.growl &&
          air == other.air &&
          bassFlux == other.bassFlux &&
          trebleFlux == other.trebleFlux &&
          pitchNorm == other.pitchNorm &&
          clarity == other.clarity &&
          flatness == other.flatness &&
          centroid == other.centroid &&
          moodCentroid == other.moodCentroid &&
          moodFlatness == other.moodFlatness;

  @override
  int get hashCode => Object.hash(
    rms,
    bass,
    mid,
    growl,
    air,
    bassFlux,
    trebleFlux,
    pitchNorm,
    clarity,
    flatness,
    centroid,
    moodCentroid,
    moodFlatness,
  );
}

/// Global, opt-in, privacy-preserving acoustic reactivity service backed by
/// native iOS `InstrumentAudioPlugin` (`AVAudioEngine` + `Accelerate/vDSP`).
class InstrumentAudio {
  InstrumentAudio._();

  static final InstrumentAudio instance = InstrumentAudio._();

  static const String eventChannelName = 'workout_app/instrument_audio';
  static const String controlChannelName =
      'workout_app/instrument_audio_control';

  static const double _noiseFloorTauSeconds = 6.0;
  static const double _attackTauSeconds = 0.032;
  static const double _decayTauSeconds = 0.22;
  static const double _kickAttackTauSeconds = 0.018;
  static const double _kickDecayTauSeconds = 0.11;
  static const double _growlAttackTauSeconds = 0.024;
  static const double _growlDecayTauSeconds = 0.10;
  static const double _moodTauSeconds = 3.0;
  static const double _subtleScale = 0.52;

  static const EventChannel _eventChannel = EventChannel(eventChannelName);
  static const MethodChannel _controlChannel = MethodChannel(
    controlChannelName,
  );

  final ValueNotifier<AcousticFeatures> _features =
      ValueNotifier<AcousticFeatures>(AcousticFeatures.zero);

  ValueListenable<AcousticFeatures> get features => _features;

  AppAcousticAuraMode _mode = AppAcousticAuraMode.off;
  AppAcousticAuraMode get mode => _mode;

  bool _colorShiftEnabled = true;
  bool get audioColorShiftEnabled => _colorShiftEnabled;

  bool _rimGlowEnabled = true;
  bool get audioRimGlowEnabled => _rimGlowEnabled;

  bool _audioHapticsEnabled = false;
  bool get audioHapticsEnabled => _audioHapticsEnabled;

  bool _reducedMotion = false;
  bool get reducedMotion => _reducedMotion;

  AppLifecycleState _lifecycleState = AppLifecycleState.resumed;
  bool get isForeground => _lifecycleState == AppLifecycleState.resumed;

  StreamSubscription<dynamic>? _subscription;
  bool _channelUnavailable = false;
  AcousticFeatures? _debugOverride;

  // Conditioning state
  double _noiseFloor = 0.0;
  double _envRms = 0.0;
  double _envBass = 0.0;
  double _envMid = 0.0;
  double _envGrowl = 0.0;
  double _envAir = 0.0;
  double _envBassFlux = 0.0;
  double _envTrebleFlux = 0.0;
  double _envPitch = 0.0;
  double _envClarity = 0.0;
  double _envFlatness = 0.0;
  double _envCentroid = 0.0;
  double _moodCentroid = 0.4;
  double _moodFlatness = 0.0;
  DateTime? _lastSampleTime;

  bool get isEffectActive =>
      _mode != AppAcousticAuraMode.off &&
      (!_reducedMotion || _debugOverride != null);

  bool get isColorShiftActive =>
      _mode == AppAcousticAuraMode.reactive &&
      _colorShiftEnabled &&
      (!_reducedMotion || _debugOverride != null);

  bool get isRimGlowActive =>
      _mode == AppAcousticAuraMode.reactive &&
      _rimGlowEnabled &&
      (!_reducedMotion || _debugOverride != null);

  bool get shouldStream =>
      _debugOverride == null &&
      !_channelUnavailable &&
      !kIsWeb &&
      defaultTargetPlatform == TargetPlatform.iOS &&
      _mode != AppAcousticAuraMode.off &&
      !_reducedMotion &&
      isForeground;

  Future<String> checkPermission() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.iOS) {
      return 'denied';
    }
    try {
      final result = await _controlChannel.invokeMethod<String>(
        'checkPermission',
      );
      return result ?? 'undetermined';
    } on MissingPluginException {
      return 'denied';
    } on PlatformException {
      return 'denied';
    }
  }

  Future<bool> ensurePermission() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.iOS) {
      return false;
    }
    final status = await checkPermission();
    if (status == 'granted') return true;
    if (status == 'denied') return false;
    try {
      final requested = await _controlChannel.invokeMethod<String>(
        'requestPermission',
      );
      return requested == 'granted';
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  void setMode(AppAcousticAuraMode mode) {
    if (_mode == mode) return;
    _mode = mode;
    if (mode == AppAcousticAuraMode.off) {
      _resetToZero();
    }
    _reconcileStream();
  }

  void syncCreativePrefs({
    bool? colorShiftEnabled,
    bool? rimGlowEnabled,
    bool? audioHapticsEnabled,
  }) {
    if (colorShiftEnabled != null) _colorShiftEnabled = colorShiftEnabled;
    if (rimGlowEnabled != null) _rimGlowEnabled = rimGlowEnabled;
    if (audioHapticsEnabled != null) _audioHapticsEnabled = audioHapticsEnabled;
  }

  void syncEnvironment({bool? reducedMotion}) {
    if (reducedMotion != null && _reducedMotion != reducedMotion) {
      _reducedMotion = reducedMotion;
      if (_reducedMotion) {
        _resetToZero();
      }
      _reconcileStream();
    }
  }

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

  /// Conditions a raw normalized 11-tuple through the gentler adaptive noise
  /// floor (`0.45`), punch contrast curve, fast kick/growl envelopes, and
  /// slow mood-color tracker.
  AcousticFeatures processSample(
    AcousticFeatures raw, {
    double? dtSeconds,
  }) {
    if (_mode == AppAcousticAuraMode.off || _reducedMotion) {
      _resetToZero();
      return AcousticFeatures.zero;
    }

    final now = DateTime.now();
    final dt = (dtSeconds ??
            (_lastSampleTime == null
                ? 1.0 / 30.0
                : now.difference(_lastSampleTime!).inMicroseconds / 1e6))
        .clamp(0.001, 0.25);
    _lastSampleTime = now;

    // Native Parseval AGC already applies the silence gate and dynamic window,
    // so keep Dart subtraction gentle to avoid crushing quiet/medium rooms.
    final floorRate = raw.rms < _noiseFloor ? 0.30 : 1.0 / _noiseFloorTauSeconds;
    _noiseFloor += (raw.rms - _noiseFloor) * (1.0 - math.exp(-dt * floorRate));
    final floor = (_noiseFloor * 0.18).clamp(0.0, 0.12);

    double lift(double v) {
      return ((v - floor) / math.max(1.0 - floor, 0.50)).clamp(0.0, 1.0);
    }

    final scale = _mode == AppAcousticAuraMode.subtle ? _subtleScale : 1.0;

    _envRms = _smooth(_envRms, lift(raw.rms), dt, _attackTauSeconds, _decayTauSeconds);
    _envBass = _smooth(_envBass, lift(raw.bass), dt, _kickAttackTauSeconds, _decayTauSeconds);
    _envMid = _smooth(_envMid, lift(raw.mid), dt, _attackTauSeconds, _decayTauSeconds);
    _envGrowl = _smooth(_envGrowl, lift(raw.growl), dt, _growlAttackTauSeconds, _growlDecayTauSeconds);
    _envAir = _smooth(_envAir, lift(raw.air), dt, _growlAttackTauSeconds, _growlDecayTauSeconds);
    _envBassFlux = _smooth(_envBassFlux, raw.bassFlux.clamp(0.0, 1.0), dt, _kickAttackTauSeconds, _kickDecayTauSeconds);
    _envTrebleFlux = _smooth(_envTrebleFlux, raw.trebleFlux.clamp(0.0, 1.0), dt, _growlAttackTauSeconds, _growlDecayTauSeconds);
    _envPitch = _smooth(_envPitch, raw.pitchNorm.clamp(0.0, 1.0), dt, 0.06, 0.18);
    _envClarity = _smooth(_envClarity, raw.clarity.clamp(0.0, 1.0), dt, 0.08, 0.22);
    _envFlatness = _smooth(_envFlatness, raw.flatness.clamp(0.0, 1.0), dt, 0.05, 0.16);
    _envCentroid = _smooth(_envCentroid, raw.centroid.clamp(0.0, 1.0), dt, 0.06, 0.22);

    // Slow mood envelope (tau ~ 3.0s) so repertoire colors drift smoothly.
    final moodGain = 1.0 - math.exp(-dt / _moodTauSeconds);
    _moodCentroid += (raw.centroid.clamp(0.0, 1.0) - _moodCentroid) * moodGain;
    _moodFlatness += (raw.flatness.clamp(0.0, 1.0) - _moodFlatness) * moodGain;

    final next = AcousticFeatures(
      rms: (_envRms * scale).clamp(0.0, 1.0),
      bass: (_envBass * scale).clamp(0.0, 1.0),
      mid: (_envMid * scale).clamp(0.0, 1.0),
      growl: (_envGrowl * scale).clamp(0.0, 1.0),
      air: (_envAir * scale).clamp(0.0, 1.0),
      bassFlux: (_envBassFlux * scale).clamp(0.0, 1.0),
      trebleFlux: (_envTrebleFlux * scale).clamp(0.0, 1.0),
      pitchNorm: _envPitch.clamp(0.0, 1.0),
      clarity: _envClarity.clamp(0.0, 1.0),
      flatness: _envFlatness.clamp(0.0, 1.0),
      centroid: _envCentroid.clamp(0.0, 1.0),
      moodCentroid: _moodCentroid.clamp(0.0, 1.0),
      moodFlatness: _moodFlatness.clamp(0.0, 1.0),
    );
    _features.value = next;

    // Optional beat & growl-grit haptics (strictly gated in reactive + opt-in).
    if (_audioHapticsEnabled && _mode == AppAcousticAuraMode.reactive) {
      InstrumentHaptics.instance.audioBassKickPunch(next.bassFlux);
      InstrumentHaptics.instance.audioGrowlGrit(next.growlGrit);
    }

    return next;
  }

  @visibleForTesting
  void debugInjectFeatures(AcousticFeatures? value) {
    _debugOverride = value;
    if (value != null) {
      _stopStream();
      _features.value = value;
    } else {
      _resetToZero();
      _reconcileStream();
    }
  }

  @visibleForTesting
  void resetForTest({
    AppAcousticAuraMode mode = AppAcousticAuraMode.off,
    bool reducedMotion = false,
    bool colorShiftEnabled = true,
    bool rimGlowEnabled = true,
    bool audioHapticsEnabled = false,
    AppLifecycleState lifecycleState = AppLifecycleState.resumed,
  }) {
    _stopStream();
    _channelUnavailable = false;
    _debugOverride = null;
    _mode = mode;
    _reducedMotion = reducedMotion;
    _colorShiftEnabled = colorShiftEnabled;
    _rimGlowEnabled = rimGlowEnabled;
    _audioHapticsEnabled = audioHapticsEnabled;
    _lifecycleState = lifecycleState;
    _resetToZero();
  }

  double _smooth(
    double current,
    double target,
    double dt,
    double attackTau,
    double decayTau,
  ) {
    final tau = target > current ? attackTau : decayTau;
    final gain = 1.0 - math.exp(-dt / tau);
    return current + (target - current) * gain;
  }

  void _reconcileStream() {
    if (!shouldStream) {
      _stopStream();
      return;
    }
    if (_subscription != null) return;
    try {
      _subscription = _eventChannel.receiveBroadcastStream().listen(
        (dynamic event) {
          if (event is List && event.length >= 11) {
            final vals = List<double>.generate(
              11,
              (i) => (event[i] as num?)?.toDouble() ?? 0.0,
              growable: false,
            );
            processSample(
              AcousticFeatures(
                rms: vals[0],
                bass: vals[1],
                mid: vals[2],
                growl: vals[3],
                air: vals[4],
                bassFlux: vals[5],
                trebleFlux: vals[6],
                pitchNorm: vals[7],
                clarity: vals[8],
                flatness: vals[9],
                centroid: vals[10],
              ),
            );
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
    _noiseFloor = 0.0;
    _envRms = 0.0;
    _envBass = 0.0;
    _envMid = 0.0;
    _envGrowl = 0.0;
    _envAir = 0.0;
    _envBassFlux = 0.0;
    _envTrebleFlux = 0.0;
    _envPitch = 0.0;
    _envClarity = 0.0;
    _envFlatness = 0.0;
    _envCentroid = 0.0;
    _moodCentroid = 0.4;
    _moodFlatness = 0.0;
    _lastSampleTime = null;
    if (_debugOverride == null && !_features.value.isZero) {
      _features.value = AcousticFeatures.zero;
    }
  }
}
