import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:workout_app/providers/ambient_environment_provider.dart';
import 'package:workout_app/providers/app_acoustic_aura_provider.dart';
import 'package:workout_app/services/instrument_audio.dart';
import 'package:workout_app/services/instrument_haptics.dart';
import 'package:workout_app/widgets/ambient_scaffold_shell.dart';

class _FakeHapticsBackend implements InstrumentHapticsBackend {
  final List<({double intensity, double sharpness})> transients = [];

  @override
  Future<bool> supportsCoreHaptics() async => true;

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
  }) async {
    transients.add((intensity: intensity, sharpness: sharpness));
  }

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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _FakeHapticsBackend fakeHaptics;
  late DateTime fakeNow;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    fakeHaptics = _FakeHapticsBackend();
    fakeNow = DateTime(2026, 12, 21, 12, 0, 0);
    InstrumentHaptics.instance.debugConfigure(
      backend: fakeHaptics,
      clock: () => fakeNow,
      mode: AppHapticsMode.instrument,
      reducedMotion: false,
      isLiveExecution: false,
    );
    InstrumentAudio.instance.resetForTest();
  });

  tearDown(() {
    InstrumentAudio.instance.resetForTest();
    InstrumentHaptics.instance.debugReset();
  });

  const loudHit = AcousticFeatures(
    rms: 0.85,
    bass: 0.88,
    mid: 0.30,
    growl: 0.72,
    air: 0.65,
    bassFlux: 0.90,
    trebleFlux: 0.75,
    pitchNorm: 0.65,
    clarity: 0.75,
    flatness: 0.80,
    centroid: 0.85,
  );

  group('InstrumentAudio v2 conditioning & gating', () {
    test('defaults to off (strict opt-in) with audio haptics disabled', () {
      expect(InstrumentAudio.instance.mode, AppAcousticAuraMode.off);
      expect(InstrumentAudio.instance.isEffectActive, isFalse);
      expect(InstrumentAudio.instance.shouldStream, isFalse);
      expect(InstrumentAudio.instance.audioColorShiftEnabled, isTrue);
      expect(InstrumentAudio.instance.audioRimGlowEnabled, isTrue);
      expect(InstrumentAudio.instance.audioHapticsEnabled, isFalse);
    });

    test('off and reducedMotion keep features at zero', () {
      expect(
        InstrumentAudio.instance.processSample(loudHit, dtSeconds: 0.05),
        AcousticFeatures.zero,
      );

      InstrumentAudio.instance.setMode(AppAcousticAuraMode.reactive);
      InstrumentAudio.instance.syncEnvironment(reducedMotion: true);
      expect(
        InstrumentAudio.instance.processSample(loudHit, dtSeconds: 0.05),
        AcousticFeatures.zero,
      );
      expect(InstrumentAudio.instance.isColorShiftActive, isFalse);
      expect(InstrumentAudio.instance.isRimGlowActive, isFalse);
    });

    test('reactive responds stronger than subtle and follows fast kick decay', () {
      InstrumentAudio.instance.resetForTest(mode: AppAcousticAuraMode.subtle);
      final subtlePeak = InstrumentAudio.instance.processSample(
        loudHit,
        dtSeconds: 0.08,
      );

      InstrumentAudio.instance.resetForTest(mode: AppAcousticAuraMode.reactive);
      final reactivePeak = InstrumentAudio.instance.processSample(
        loudHit,
        dtSeconds: 0.08,
      );

      expect(reactivePeak.rms, greaterThan(subtlePeak.rms));
      expect(reactivePeak.bassFlux, greaterThan(subtlePeak.bassFlux));
      expect(reactivePeak.flux, greaterThan(subtlePeak.flux));
      expect(reactivePeak.treble, equals(reactivePeak.air));
      expect(reactivePeak.growlGrit, greaterThan(subtlePeak.growlGrit));

      final decayed = InstrumentAudio.instance.processSample(
        AcousticFeatures.zero,
        dtSeconds: 0.12,
      );
      expect(decayed.bassFlux, lessThan(reactivePeak.bassFlux));
      expect(decayed.rms, lessThan(reactivePeak.rms));
      expect(decayed.rms, greaterThan(0.0));
    });

    test('growlGrit scales with both growl band and spectral flatness', () {
      const tonalLead = AcousticFeatures(
        rms: 0.5,
        bass: 0.2,
        mid: 0.3,
        growl: 0.8,
        air: 0.4,
        bassFlux: 0.1,
        trebleFlux: 0.2,
        pitchNorm: 0.6,
        clarity: 0.9,
        flatness: 0.0,
        centroid: 0.6,
      );
      final harshGrowl = AcousticFeatures(
        rms: tonalLead.rms,
        bass: tonalLead.bass,
        mid: tonalLead.mid,
        growl: tonalLead.growl,
        air: tonalLead.air,
        bassFlux: tonalLead.bassFlux,
        trebleFlux: tonalLead.trebleFlux,
        pitchNorm: tonalLead.pitchNorm,
        clarity: 0.2,
        flatness: 1.0,
        centroid: 0.85,
      );
      expect(harshGrowl.growlGrit, greaterThan(tonalLead.growlGrit));
      expect(harshGrowl.growlGrit, closeTo(0.8, 0.001));
      expect(tonalLead.growlGrit, closeTo(0.36, 0.001));
    });

    test('slow mood envelope drifts smoothly toward bright centroid', () {
      InstrumentAudio.instance.resetForTest(mode: AppAcousticAuraMode.reactive);
      final first = InstrumentAudio.instance.processSample(
        loudHit,
        dtSeconds: 0.1,
      );
      // After 100ms, fast centroid moves much faster than slow moodCentroid (~3s tau).
      expect(first.centroid, greaterThan(first.moodCentroid));

      AcousticFeatures latest = first;
      for (int i = 0; i < 60; i++) {
        latest = InstrumentAudio.instance.processSample(
          loudHit,
          dtSeconds: 0.1,
        );
      }
      expect(latest.moodCentroid, greaterThan(0.75));
      expect(latest.moodFlatness, greaterThan(0.68));
    });

    test('background lifecycle resets features to zero', () {
      InstrumentAudio.instance.resetForTest(mode: AppAcousticAuraMode.reactive);
      InstrumentAudio.instance.processSample(loudHit, dtSeconds: 0.05);
      expect(InstrumentAudio.instance.features.value.isZero, isFalse);

      InstrumentAudio.instance.setLifecycleState(AppLifecycleState.paused);
      expect(InstrumentAudio.instance.features.value, AcousticFeatures.zero);
    });

    test('processSample only triggers audio haptics when reactive & opt-in', () {
      // Default off.
      InstrumentAudio.instance.resetForTest(mode: AppAcousticAuraMode.reactive);
      InstrumentAudio.instance.processSample(loudHit, dtSeconds: 0.15);
      expect(fakeHaptics.transients, isEmpty);

      // Subtle mode does not trigger audio haptics even when enabled.
      InstrumentAudio.instance.resetForTest(
        mode: AppAcousticAuraMode.subtle,
        audioHapticsEnabled: true,
      );
      InstrumentAudio.instance.processSample(loudHit, dtSeconds: 0.15);
      expect(fakeHaptics.transients, isEmpty);

      // Reactive + opt-in fires kick punch (and growl grit).
      InstrumentAudio.instance.resetForTest(
        mode: AppAcousticAuraMode.reactive,
        audioHapticsEnabled: true,
      );
      InstrumentAudio.instance.processSample(loudHit, dtSeconds: 0.15);
      expect(fakeHaptics.transients, isNotEmpty);
    });
  });

  group('InstrumentHaptics audio kick & growl gating', () {
    test('audioBassKickPunch enforces hysteresis, cooldown, and low sharpness', () {
      // Below threshold: no fire.
      InstrumentHaptics.instance.audioBassKickPunch(0.50);
      expect(fakeHaptics.transients, isEmpty);

      // First kick fires low-sharpness heavy punch.
      InstrumentHaptics.instance.audioBassKickPunch(0.85);
      expect(fakeHaptics.transients.length, 1);
      expect(fakeHaptics.transients.first.sharpness, lessThanOrEqualTo(0.36));
      expect(fakeHaptics.transients.first.intensity, greaterThan(0.5));

      // Still above re-arm threshold (0.34): suppressed even after cooldown.
      fakeNow = fakeNow.add(const Duration(milliseconds: 250));
      InstrumentHaptics.instance.audioBassKickPunch(0.90);
      expect(fakeHaptics.transients.length, 1);

      // Re-arm below 0.34 -> kick #2 fires immediately (cooldown already elapsed).
      InstrumentHaptics.instance.audioBassKickPunch(0.20);
      InstrumentHaptics.instance.audioBassKickPunch(0.80);
      expect(fakeHaptics.transients.length, 2);

      // Re-arm and try firing inside 190ms cooldown after kick #2: suppressed.
      InstrumentHaptics.instance.audioBassKickPunch(0.20);
      fakeNow = fakeNow.add(const Duration(milliseconds: 100));
      InstrumentHaptics.instance.audioBassKickPunch(0.80);
      expect(fakeHaptics.transients.length, 2);

      // Wait past 190ms since kick #2 -> kick #3 fires.
      fakeNow = fakeNow.add(const Duration(milliseconds: 120));
      InstrumentHaptics.instance.audioBassKickPunch(0.80);
      expect(fakeHaptics.transients.length, 3);
    });

    test('audioGrowlGrit enforces hysteresis, cooldown, and high sharpness', () {
      InstrumentHaptics.instance.audioGrowlGrit(0.80);
      expect(fakeHaptics.transients.length, 1);
      expect(fakeHaptics.transients.first.sharpness, greaterThanOrEqualTo(0.88));
      expect(fakeHaptics.transients.first.intensity, lessThanOrEqualTo(0.33));

      // Needs < 0.32 re-arm and >= 105ms cooldown.
      InstrumentHaptics.instance.audioGrowlGrit(0.20);
      fakeNow = fakeNow.add(const Duration(milliseconds: 60));
      InstrumentHaptics.instance.audioGrowlGrit(0.90);
      expect(fakeHaptics.transients.length, 1);

      fakeNow = fakeNow.add(const Duration(milliseconds: 60));
      InstrumentHaptics.instance.audioGrowlGrit(0.90);
      expect(fakeHaptics.transients.length, 2);
    });

    test('audio haptics suppressed in liveExecution, subtle, and reducedMotion', () {
      InstrumentHaptics.instance.debugConfigure(
        backend: fakeHaptics,
        clock: () => fakeNow,
        mode: AppHapticsMode.instrument,
        isLiveExecution: true,
      );
      InstrumentHaptics.instance.audioBassKickPunch(0.95);
      InstrumentHaptics.instance.audioGrowlGrit(0.95);
      expect(fakeHaptics.transients, isEmpty);

      InstrumentHaptics.instance.debugConfigure(
        backend: fakeHaptics,
        clock: () => fakeNow,
        mode: AppHapticsMode.subtle,
        isLiveExecution: false,
      );
      InstrumentHaptics.instance.audioBassKickPunch(0.95);
      InstrumentHaptics.instance.audioGrowlGrit(0.95);
      expect(fakeHaptics.transients, isEmpty);

      InstrumentHaptics.instance.debugConfigure(
        backend: fakeHaptics,
        clock: () => fakeNow,
        mode: AppHapticsMode.instrument,
        reducedMotion: true,
        isLiveExecution: false,
      );
      InstrumentHaptics.instance.audioBassKickPunch(0.95);
      InstrumentHaptics.instance.audioGrowlGrit(0.95);
      expect(fakeHaptics.transients, isEmpty);
    });
  });

  group('AppAcousticAuraModeController & CreativePlatformPrefsController', () {
    test('acoustic mode defaults to off and persists opt-in changes', () async {
      final initial = await AppAcousticAuraModeController.loadInitialMode();
      expect(initial, AppAcousticAuraMode.off);

      final controller = AppAcousticAuraModeController(initialMode: initial);
      await controller.setMode(AppAcousticAuraMode.reactive);
      expect(controller.state, AppAcousticAuraMode.reactive);
      expect(
        await AppAcousticAuraModeController.loadInitialMode(),
        AppAcousticAuraMode.reactive,
      );

      await controller.setMode(AppAcousticAuraMode.subtle);
      expect(
        await AppAcousticAuraModeController.loadInitialMode(),
        AppAcousticAuraMode.subtle,
      );
    });

    test('creative platform prefs persist defaults and toggle updates', () async {
      final initial = await CreativePlatformPrefsController.loadInitial();
      expect(initial.audioColorShiftEnabled, isTrue);
      expect(initial.audioRimGlowEnabled, isTrue);
      expect(initial.audioHapticsEnabled, isFalse);

      final controller = CreativePlatformPrefsController(initial: initial);
      await controller.setAudioColorShift(false);
      await controller.setAudioRimGlow(false);
      await controller.setAudioHaptics(true);

      expect(InstrumentAudio.instance.audioColorShiftEnabled, isFalse);
      expect(InstrumentAudio.instance.audioRimGlowEnabled, isFalse);
      expect(InstrumentAudio.instance.audioHapticsEnabled, isTrue);

      final reloaded = await CreativePlatformPrefsController.loadInitial();
      expect(reloaded.audioColorShiftEnabled, isFalse);
      expect(reloaded.audioRimGlowEnabled, isFalse);
      expect(reloaded.audioHapticsEnabled, isTrue);
    });
  });

  group('liveExecution visual suppression removed', () {
    testWidgets('AmbientScaffoldShell keeps aura visible during liveExecution', (
      tester,
    ) async {
      const liveEnv = TrainingEnvironmentData(
        state: TrainingEnvironmentState.liveExecution,
        badgeLabel: 'LIVE',
        tacticalBriefing: 'Live session',
        carrotSnarkBriefing: 'Live session',
        isIdle: false,
      );

      await tester.pumpWidget(
        const MaterialApp(
          home: AmbientScaffoldShell(
            environment: liveEnv,
            showAura: true,
            body: Center(child: Text('Workout')),
          ),
        ),
      );
      await tester.pump();

      final opacity = tester.widget<AnimatedOpacity>(
        find.byKey(const ValueKey<String>('drifting_ambient_aura_opacity')),
      );
      expect(opacity.opacity, 1.0);
    });
  });

  group('Full RGB circular hue-vector spectral palette', () {
    test('separates sub-bass blue, clean harmonic green, and growl/rock red', () {
      const dnb = AcousticFeatures(
        rms: 0.75,
        bass: 0.85,
        mid: 0.15,
        growl: 0.08,
        air: 0.35,
        bassFlux: 0.55,
        trebleFlux: 0.25,
        pitchNorm: 0.18,
        clarity: 0.45,
        flatness: 0.10,
        centroid: 0.28,
      );
      const acoustic = AcousticFeatures(
        rms: 0.60,
        bass: 0.32,
        mid: 0.72,
        growl: 0.16,
        air: 0.28,
        bassFlux: 0.12,
        trebleFlux: 0.10,
        pitchNorm: 0.45,
        clarity: 0.88,
        flatness: 0.06,
        centroid: 0.48,
      );
      const tripleH = AcousticFeatures(
        rms: 0.82,
        bass: 0.60,
        mid: 0.45,
        growl: 0.74,
        air: 0.38,
        bassFlux: 0.42,
        trebleFlux: 0.55,
        pitchNorm: 0.35,
        clarity: 0.28,
        flatness: 0.62,
        centroid: 0.62,
      );

      final wDnb = AcousticFeatures.spectralRgbWeights(dnb);
      final pDnb = AcousticFeatures.resolveSpectralPalette(
        blue: wDnb.blue,
        green: wDnb.green,
        red: wDnb.red,
      );
      final dnbHue = HSLColor.fromColor(pDnb.primary).hue;
      expect(dnbHue, inInclusiveRange(195.0, 250.0)); // Electric blue

      final wAcoustic = AcousticFeatures.spectralRgbWeights(acoustic);
      final pAcoustic = AcousticFeatures.resolveSpectralPalette(
        blue: wAcoustic.blue,
        green: wAcoustic.green,
        red: wAcoustic.red,
      );
      final acousticHue = HSLColor.fromColor(pAcoustic.primary).hue;
      expect(acousticHue, inInclusiveRange(115.0, 170.0)); // Emerald green

      final wTripleH = AcousticFeatures.spectralRgbWeights(tripleH);
      final pTripleH = AcousticFeatures.resolveSpectralPalette(
        blue: wTripleH.blue,
        green: wTripleH.green,
        red: wTripleH.red,
      );
      final tripleHHue = HSLColor.fromColor(pTripleH.primary).hue;
      // Crimson / blood-red wraps around 0° (330..360 or 0..20).
      expect(tripleHHue >= 330.0 || tripleHHue <= 20.0, isTrue);
      expect(pTripleH.primary.r, greaterThan(pTripleH.primary.g));
    });
  });
}
