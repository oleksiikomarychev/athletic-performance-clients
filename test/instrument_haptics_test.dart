import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:workout_app/config/constants/app_constants.dart';
import 'package:workout_app/providers/ambient_environment_provider.dart';
import 'package:workout_app/providers/app_haptics_mode_provider.dart';
import 'package:workout_app/services/instrument_haptics.dart';
import 'package:workout_app/widgets/workout_detail/rest_timer_module.dart';

class _RecordedCall {
  final String method;
  final Map<String, Object?> args;

  const _RecordedCall(this.method, [this.args = const <String, Object?>{}]);

  @override
  String toString() => '_RecordedCall($method, $args)';
}

class _FakeHapticsBackend implements InstrumentHapticsBackend {
  final List<_RecordedCall> calls = <_RecordedCall>[];
  bool supportsHaptics = true;

  void clear() => calls.clear();

  @override
  Future<bool> supportsCoreHaptics() async => supportsHaptics;

  @override
  Future<void> prepare({required String type, HapticImpactStyle? style}) async {
    calls.add(_RecordedCall('prepare', {'type': type, 'style': style?.name}));
  }

  @override
  Future<void> selection() async {
    calls.add(const _RecordedCall('selection'));
  }

  @override
  Future<void> impact({
    required HapticImpactStyle style,
    double intensity = 1.0,
  }) async {
    calls.add(
      _RecordedCall('impact', {'style': style.name, 'intensity': intensity}),
    );
  }

  @override
  Future<void> notification(HapticNotificationType type) async {
    calls.add(_RecordedCall('notification', {'type': type.name}));
  }

  @override
  Future<void> transient({
    required double intensity,
    required double sharpness,
    HapticFallback? fallback,
  }) async {
    calls.add(
      _RecordedCall('transient', {
        'intensity': intensity,
        'sharpness': sharpness,
        'fallback': fallback?.toMap(),
      }),
    );
  }

  @override
  Future<void> pattern({
    required List<HapticEvent> events,
    HapticFallback? fallback,
  }) async {
    calls.add(
      _RecordedCall('pattern', {
        'events': events.map((e) => e.toMap()).toList(growable: false),
        'fallback': fallback?.toMap(),
      }),
    );
  }

  @override
  Future<void> playAhap({
    required String asset,
    double intensityScale = 1.0,
    HapticFallback? fallback,
  }) async {
    calls.add(
      _RecordedCall('playAhap', {
        'asset': asset,
        'intensityScale': intensityScale,
        'fallback': fallback?.toMap(),
      }),
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _FakeHapticsBackend backend;
  late DateTime now;
  late InstrumentHaptics haptics;

  setUp(() {
    backend = _FakeHapticsBackend();
    now = DateTime(2026, 12, 21, 10, 0, 0);
    haptics = InstrumentHaptics(
      backend: backend,
      clock: () => now,
      initialMode: AppHapticsMode.instrument,
    );
  });

  tearDown(() {
    InstrumentHaptics.instance.debugReset();
  });

  group('AppHapticsMode gating', () {
    test('off suppresses every category', () {
      haptics.setMode(AppHapticsMode.off);

      haptics.tabSelected();
      haptics.chromeOrbTap();
      haptics.sessionStarted();
      haptics.setCompleted(rpe: 9.5);
      haptics.toggleRollbackError();
      haptics.restFinished(manual: false);
      haptics.chartSpotCrossed(spotKey: '0:1', normalizedValue: 0.8);
      haptics.heatmapDayTapped(volumeRatio: 1.0);
      haptics.environmentChanged(TrainingEnvironmentState.workingVolume);
      haptics.environmentChanged(TrainingEnvironmentState.cnsStorm);

      expect(backend.calls, isEmpty);
    });

    test('subtle scales utility impacts and downgrades expressive cues', () {
      haptics.setMode(AppHapticsMode.subtle);

      haptics.chromeOrbTap();
      expect(backend.calls.last.method, 'impact');
      expect(
        backend.calls.last.args['intensity'],
        closeTo(0.55 * 0.55, 1e-6),
      );

      haptics.sessionFinished();
      expect(backend.calls.last.method, 'notification');
      expect(backend.calls.last.args['type'], 'success');

      haptics.chartSpotCrossed(spotKey: '0:1', normalizedValue: 0.9);
      expect(backend.calls.last.method, 'selection');

      backend.clear();
      haptics.environmentChanged(TrainingEnvironmentState.workingVolume);
      haptics.environmentChanged(TrainingEnvironmentState.cnsStorm);
      expect(backend.calls, isEmpty);
    });

    test('previewMode plays a confirmation unless mode is off', () {
      haptics.setMode(AppHapticsMode.off);

      haptics.previewMode(AppHapticsMode.off);
      expect(backend.calls, isEmpty);

      haptics.previewMode(AppHapticsMode.subtle);
      expect(backend.calls.length, 1);
      expect(backend.calls.single.method, 'impact');
      expect(haptics.mode, AppHapticsMode.off);

      haptics.previewMode(AppHapticsMode.instrument);
      expect(backend.calls.length, 2);
      expect(backend.calls.last.method, 'transient');
      expect(haptics.mode, AppHapticsMode.off);
    });
  });

  group('Reduced motion & liveExecution policies', () {
    test('reducedMotion suppresses multi-beat flourishes but keeps utility confirmations', () {
      haptics.syncEnvironment(reducedMotion: true);

      haptics.sessionFinished();
      expect(backend.calls.single.method, 'notification');
      expect(backend.calls.single.args['type'], 'success');

      haptics.setCompleted(rpe: 9.5);
      expect(backend.calls.last.method, 'impact');

      backend.clear();
      haptics.environmentChanged(TrainingEnvironmentState.workingVolume);
      haptics.environmentChanged(TrainingEnvironmentState.cnsStorm);
      expect(backend.calls, isEmpty);
    });

    test('liveExecution preserves execution cues and suppresses ambient pulses', () {
      haptics.syncEnvironment(isLiveExecution: true);

      haptics.setCompleted(rpe: 8.0);
      expect(backend.calls.single.method, 'transient');

      haptics.toggleRollbackError();
      expect(backend.calls.last.method, 'notification');
      expect(backend.calls.last.args['type'], 'error');

      backend.clear();
      haptics.environmentChanged(TrainingEnvironmentState.workingVolume);
      haptics.environmentChanged(TrainingEnvironmentState.cnsStorm);
      expect(backend.calls, isEmpty);
    });
  });

  group('Telemetry mapping & throttling', () {
    test('setCompleted scales intensity and sharpness monotonically with RPE', () {
      final warmUp = InstrumentHaptics.mapSetLoad(rpe: 6.0);
      final moderate = InstrumentHaptics.mapSetLoad(rpe: 8.0);
      final peak = InstrumentHaptics.mapSetLoad(rpe: 9.5);

      expect(warmUp.intensity, lessThan(moderate.intensity));
      expect(moderate.intensity, lessThan(peak.intensity));
      expect(warmUp.sharpness, lessThan(moderate.sharpness));
      expect(moderate.sharpness, lessThan(peak.sharpness));
      expect(warmUp.doubleBeat, isFalse);
      expect(peak.doubleBeat, isTrue);

      haptics.setCompleted(rpe: 6.0);
      expect(backend.calls.last.method, 'transient');

      haptics.setCompleted(rpe: 9.5);
      expect(backend.calls.last.method, 'pattern');
      final events = backend.calls.last.args['events'] as List<Object?>;
      expect(events.length, 2);
    });

    test('readinessStepped scales intensity monotonically across 0..10', () {
      final low = InstrumentHaptics.mapReadinessIntensity(0);
      final mid = InstrumentHaptics.mapReadinessIntensity(5);
      final high = InstrumentHaptics.mapReadinessIntensity(10);
      expect(low, lessThan(mid));
      expect(mid, lessThan(high));
    });

    test('chartSpotCrossed deduplicates same spot and enforces 40ms throttle', () {
      haptics.chartSpotCrossed(spotKey: '0:0', normalizedValue: 0.2);
      expect(backend.calls.length, 1);

      // Same spot ignored.
      now = now.add(const Duration(milliseconds: 20));
      haptics.chartSpotCrossed(spotKey: '0:0', normalizedValue: 0.2);
      expect(backend.calls.length, 1);

      // New spot within 40ms of first fire is throttled.
      haptics.chartSpotCrossed(spotKey: '0:1', normalizedValue: 0.9);
      expect(backend.calls.length, 1);

      // New spot after 40ms fires with higher intensity & sharpness.
      now = now.add(const Duration(milliseconds: 45));
      haptics.chartSpotCrossed(spotKey: '0:2', normalizedValue: 0.95);
      expect(backend.calls.length, 2);

      // Same spot ignored even after throttle window.
      now = now.add(const Duration(milliseconds: 150));
      haptics.chartSpotCrossed(spotKey: '0:2', normalizedValue: 0.95);
      expect(backend.calls.length, 2);

      final firstIntensity = backend.calls.first.args['intensity'] as double;
      final secondIntensity = backend.calls.last.args['intensity'] as double;
      expect(secondIntensity, greaterThan(firstIntensity));
    });

    test('rpeAutoDerived throttles rapid consecutive snaps to 80ms', () {
      haptics.rpeAutoDerived();
      now = now.add(const Duration(milliseconds: 30));
      haptics.rpeAutoDerived();
      expect(backend.calls.length, 1);

      now = now.add(const Duration(milliseconds: 60));
      haptics.rpeAutoDerived();
      expect(backend.calls.length, 2);
    });

    test('heatmapDayTapped scales impact intensity by volumeRatio', () {
      haptics.heatmapDayTapped(volumeRatio: 0.0);
      haptics.heatmapDayTapped(volumeRatio: 1.0);

      expect(backend.calls.length, 2);
      expect(backend.calls.first.args['style'], 'soft');
      expect(backend.calls.last.args['style'], 'rigid');
      expect(
        backend.calls.last.args['intensity'] as double,
        greaterThan(backend.calls.first.args['intensity'] as double),
      );
    });

    test('environmentChanged skips initial mount, idle, duplicates, and liveExecution', () {
      haptics.environmentChanged(TrainingEnvironmentState.workingVolume);
      expect(backend.calls, isEmpty);

      haptics.environmentChanged(TrainingEnvironmentState.workingVolume);
      expect(backend.calls, isEmpty);

      haptics.environmentChanged(TrainingEnvironmentState.cnsStorm);
      expect(backend.calls.length, 1);
      expect(backend.calls.single.method, 'playAhap');
      expect(
        backend.calls.single.args['asset'],
        InstrumentHaptics.cnsStormPulseAhap,
      );

      haptics.environmentChanged(TrainingEnvironmentState.liveExecution);
      expect(backend.calls.length, 1);

      haptics.environmentChanged(
        TrainingEnvironmentState.deload,
        isIdle: true,
      );
      expect(backend.calls.length, 1);
    });
  });

  group('RestTimer haptic contracts', () {
    test('escalates 3-2-1 ticks and distinguishes natural vs manual finish', () {
      haptics.restCountdownTick(4);
      expect(backend.calls, isEmpty);

      haptics.restCountdownTick(3);
      haptics.restCountdownTick(2);
      haptics.restCountdownTick(1);
      expect(backend.calls.length, 3);
      expect(
        backend.calls[0].args['intensity'] as double,
        lessThan(backend.calls[1].args['intensity'] as double),
      );
      expect(
        backend.calls[1].args['intensity'] as double,
        lessThan(backend.calls[2].args['intensity'] as double),
      );

      haptics.restFinished(manual: true);
      expect(backend.calls.last.method, 'impact');

      haptics.restFinished(manual: false);
      expect(backend.calls.last.method, 'playAhap');
      expect(
        backend.calls.last.args['asset'],
        InstrumentHaptics.restTimerDoneAhap,
      );
    });

    test('RestTimerController manual adjust to zero emits soft stop without countdown ticks', () {
      InstrumentHaptics.instance.debugConfigure(
        backend: backend,
        clock: () => now,
        mode: AppHapticsMode.instrument,
      );

      final timer = RestTimerController(initialPresetSeconds: 15);
      addTearDown(timer.dispose);

      timer.adjustBy(-15);
      expect(timer.isFinished, isTrue);
      expect(backend.calls.length, 1);
      expect(backend.calls.single.method, 'impact');
      expect(backend.calls.single.args['style'], 'soft');
    });
  });

  group('Decommission checks', () {
    test('AppConstants.defaultSettings no longer contains unused vibration stub', () {
      expect(AppConstants.defaultSettings.containsKey('vibration'), isFalse);
    });
  });

  group('AppHapticsModeController persistence', () {
    test('persists selected mode and syncs InstrumentHaptics.instance', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final controller = AppHapticsModeController(
        initialMode: AppHapticsMode.instrument,
      );

      await controller.setMode(AppHapticsMode.subtle);
      expect(controller.state, AppHapticsMode.subtle);
      expect(InstrumentHaptics.instance.mode, AppHapticsMode.subtle);

      final reloaded = await AppHapticsModeController.loadInitialMode();
      expect(reloaded, AppHapticsMode.subtle);

      controller.dispose();
    });
  });

  group('MethodChannelInstrumentHapticsBackend safety', () {
    test('handles MissingPluginException gracefully without throwing', () async {
      const channel = MethodChannel('com.workoutapp.instrument_haptics.test');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            throw MissingPluginException('not registered');
          });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null),
      );

      final backend = MethodChannelInstrumentHapticsBackend(
        channel: channel,
        isSupportedPlatformOverride: () => true,
      );

      expect(await backend.supportsCoreHaptics(), isFalse);
      await backend.selection();
      await backend.impact(style: HapticImpactStyle.rigid, intensity: 0.7);
      await backend.notification(HapticNotificationType.success);
      await backend.playAhap(asset: InstrumentHaptics.sessionStartAhap);
    });
  });

  group('Bundled .ahap assets', () {
    test('all four .ahap files exist and contain valid Core Haptics JSON', () {
      const paths = <String>[
        InstrumentHaptics.sessionStartAhap,
        InstrumentHaptics.restTimerDoneAhap,
        InstrumentHaptics.workoutCompleteAhap,
        InstrumentHaptics.cnsStormPulseAhap,
      ];

      for (final asset in paths) {
        final file = File(asset);
        expect(file.existsSync(), isTrue, reason: 'Missing $asset');
        final decoded = jsonDecode(file.readAsStringSync());
        expect(decoded, isA<Map<String, dynamic>>());
        final map = decoded as Map<String, dynamic>;
        expect(map['Version'], 1.0);
        final pattern = map['Pattern'];
        expect(pattern, isA<List<dynamic>>());
        expect((pattern as List<dynamic>).isNotEmpty, isTrue);
      }
    });
  });
}
