import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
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

  @override
  Future<void> startScrollTexture({
    required double intensity,
    required double sharpness,
  }) async {
    calls.add(
      _RecordedCall('startScrollTexture', {
        'intensity': intensity,
        'sharpness': sharpness,
      }),
    );
  }

  @override
  Future<void> updateScrollTexture({
    required double intensity,
    required double sharpness,
  }) async {
    calls.add(
      _RecordedCall('updateScrollTexture', {
        'intensity': intensity,
        'sharpness': sharpness,
      }),
    );
  }

  @override
  Future<void> stopScrollTexture() async {
    calls.add(const _RecordedCall('stopScrollTexture'));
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
      await backend.startScrollTexture(intensity: 0.25, sharpness: 0.9);
      await backend.updateScrollTexture(intensity: 0.30, sharpness: 0.95);
      await backend.stopScrollTexture();
    });

    test('clamps scroll texture intensity and sharpness to 0.0..1.0', () async {
      const channel = MethodChannel('com.workoutapp.instrument_haptics.scroll');
      final recorded = <MethodCall>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            recorded.add(call);
            return null;
          });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null),
      );

      final backend = MethodChannelInstrumentHapticsBackend(
        channel: channel,
        isSupportedPlatformOverride: () => true,
      );

      await backend.startScrollTexture(intensity: -0.4, sharpness: 1.8);
      await backend.updateScrollTexture(intensity: 1.5, sharpness: -0.2);
      await backend.stopScrollTexture();

      expect(recorded.map((c) => c.method).toList(), <String>[
        'startScrollTexture',
        'updateScrollTexture',
        'stopScrollTexture',
      ]);
      expect(recorded[0].arguments, <String, Object?>{
        'intensity': 0.0,
        'sharpness': 1.0,
      });
      expect(recorded[1].arguments, <String, Object?>{
        'intensity': 1.0,
        'sharpness': 0.0,
      });
      expect(recorded[2].arguments, isNull);
    });
  });

  group('Scroll-glass physics (computeScrollGlassFrame)', () {
    test('returns idle below 60 px/s deadzone and guards invalid dt', () {
      final slow = InstrumentHaptics.computeScrollGlassFrame(
        deltaPixels: 0.5,
        dtSeconds: 0.016,
        isDragging: true,
        overscrollPixels: 0.0,
        isRefreshPullActive: false,
        velocityEmaPxPerSec: 0.0,
      );
      expect(slow.phase, ScrollGlassPhase.idle);
      expect(slow.active, isFalse);
      expect(slow.intensity, 0.0);
      expect(slow.sharpness, 0.0);

      final zeroDt = InstrumentHaptics.computeScrollGlassFrame(
        deltaPixels: 50.0,
        dtSeconds: 0.0,
        isDragging: true,
        overscrollPixels: 0.0,
        isRefreshPullActive: false,
        velocityEmaPxPerSec: 40.0,
      );
      expect(zeroDt.velocityEma.isFinite, isTrue);
      expect(zeroDt.active, isFalse);

      final paused = InstrumentHaptics.computeScrollGlassFrame(
        deltaPixels: 0.0,
        dtSeconds: 0.5,
        isDragging: true,
        overscrollPixels: 0.0,
        isRefreshPullActive: false,
        velocityEmaPxPerSec: 3000.0,
      );
      expect(paused.velocityEma, 0.0);
      expect(paused.active, isFalse);
    });

    test('separates drag, inertia, and overscroll regimes with expected ranges', () {
      final drag = InstrumentHaptics.computeScrollGlassFrame(
        deltaPixels: 32.0,
        dtSeconds: 0.016,
        isDragging: true,
        overscrollPixels: 0.0,
        isRefreshPullActive: false,
        velocityEmaPxPerSec: 1200.0,
      );
      expect(drag.phase, ScrollGlassPhase.drag);
      expect(drag.active, isTrue);
      expect(drag.intensity, inInclusiveRange(0.025, 0.095));
      expect(drag.sharpness, inInclusiveRange(0.92, 1.00));
      expect(drag.slipStickIntensity, inInclusiveRange(0.050, 0.120));
      expect(drag.slipStickSharpness, inInclusiveRange(0.92, 1.00));
      expect(drag.shouldFireSlipStick, isFalse);

      final inertia = InstrumentHaptics.computeScrollGlassFrame(
        deltaPixels: 32.0,
        dtSeconds: 0.016,
        isDragging: false,
        overscrollPixels: 0.0,
        isRefreshPullActive: false,
        velocityEmaPxPerSec: 1200.0,
      );
      expect(inertia.phase, ScrollGlassPhase.inertia);
      expect(inertia.active, isTrue);
      expect(inertia.intensity, inInclusiveRange(0.015, 0.055));
      expect(inertia.sharpness, inInclusiveRange(0.88, 0.98));
      expect(inertia.slipStickIntensity, 0.0);
      expect(inertia.slipStickSharpness, 0.0);
      expect(inertia.intensity, lessThan(drag.intensity));

      final overscroll = InstrumentHaptics.computeScrollGlassFrame(
        deltaPixels: 0.0,
        dtSeconds: 0.016,
        isDragging: true,
        overscrollPixels: 60.0,
        isRefreshPullActive: false,
        velocityEmaPxPerSec: 0.0,
      );
      expect(overscroll.phase, ScrollGlassPhase.overscroll);
      expect(overscroll.active, isTrue);
      expect(overscroll.intensity, inInclusiveRange(0.030, 0.110));
      expect(overscroll.sharpness, inInclusiveRange(0.94, 1.00));
      expect(overscroll.slipStickIntensity, 0.0);

      final suppressedRefresh = InstrumentHaptics.computeScrollGlassFrame(
        deltaPixels: 0.0,
        dtSeconds: 0.016,
        isDragging: true,
        overscrollPixels: -40.0,
        isRefreshPullActive: true,
        velocityEmaPxPerSec: 0.0,
      );
      expect(suppressedRefresh.phase, ScrollGlassPhase.idle);
      expect(suppressedRefresh.active, isFalse);
      expect(suppressedRefresh.intensity, 0.0);
      expect(suppressedRefresh.sharpness, 0.0);
    });
  });

  group('Scroll-glass notification gating & throttling', () {
    ScrollMetrics makeMetrics({
      double pixels = 100.0,
      double min = 0.0,
      double max = 1000.0,
      AxisDirection axisDirection = AxisDirection.down,
    }) {
      return FixedScrollMetrics(
        minScrollExtent: min,
        maxScrollExtent: max,
        pixels: pixels,
        viewportDimension: 600.0,
        axisDirection: axisDirection,
        devicePixelRatio: 1.0,
      );
    }

    ScrollUpdateNotification makeUpdate({
      required BuildContext context,
      required double delta,
      bool dragging = true,
      double pixels = 100.0,
      double min = 0.0,
      double max = 1000.0,
      AxisDirection axisDirection = AxisDirection.down,
    }) {
      return ScrollUpdateNotification(
        metrics: makeMetrics(
          pixels: pixels,
          min: min,
          max: max,
          axisDirection: axisDirection,
        ),
        context: context,
        scrollDelta: delta,
        dragDetails: dragging
            ? DragUpdateDetails(globalPosition: Offset.zero)
            : null,
      );
    }

    Future<BuildContext> pumpCtx(WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox.shrink());
      return tester.element(find.byType(SizedBox));
    }

    testWidgets(
      'defaults off and stays gated by mode, reducedMotion, liveExecution, lifecycle, refresh',
      (tester) async {
        final ctx = await pumpCtx(tester);
        expect(haptics.scrollGlassHapticsEnabled, isFalse);

        haptics.handleScrollNotification(makeUpdate(context: ctx, delta: 24.0));
        expect(backend.calls, isEmpty);

        haptics.setScrollGlassHapticsEnabled(true);
        haptics.handleScrollNotification(
          makeUpdate(
            context: ctx,
            delta: 24.0,
            axisDirection: AxisDirection.right,
          ),
        );
        haptics.handleScrollNotification(
          makeUpdate(context: ctx, delta: 24.0, max: 0.0),
        );
        expect(backend.calls, isEmpty);

        // Starts when eligible.
        haptics.handleScrollNotification(makeUpdate(context: ctx, delta: 24.0));
        expect(backend.calls.single.method, 'startScrollTexture');

        // Disabling immediately stops texture.
        haptics.setScrollGlassHapticsEnabled(false);
        expect(backend.calls.last.method, 'stopScrollTexture');

        // Lifecycle pause stops immediately.
        backend.clear();
        haptics.setScrollGlassHapticsEnabled(true);
        haptics.handleScrollNotification(makeUpdate(context: ctx, delta: 24.0));
        expect(backend.calls.single.method, 'startScrollTexture');
        haptics.setLifecycleState(AppLifecycleState.paused);
        expect(backend.calls.last.method, 'stopScrollTexture');
        haptics.setLifecycleState(AppLifecycleState.resumed);

        // liveExecution stops immediately.
        backend.clear();
        haptics.handleScrollNotification(makeUpdate(context: ctx, delta: 24.0));
        expect(backend.calls.single.method, 'startScrollTexture');
        haptics.syncEnvironment(isLiveExecution: true);
        expect(backend.calls.last.method, 'stopScrollTexture');
        haptics.syncEnvironment(isLiveExecution: false);

        // reducedMotion stops immediately.
        backend.clear();
        haptics.handleScrollNotification(makeUpdate(context: ctx, delta: 24.0));
        expect(backend.calls.single.method, 'startScrollTexture');
        haptics.syncEnvironment(reducedMotion: true);
        expect(backend.calls.last.method, 'stopScrollTexture');
        haptics.syncEnvironment(reducedMotion: false);

        // Mode downgrade stops immediately.
        backend.clear();
        haptics.handleScrollNotification(makeUpdate(context: ctx, delta: 24.0));
        expect(backend.calls.single.method, 'startScrollTexture');
        haptics.setMode(AppHapticsMode.subtle);
        expect(backend.calls.last.method, 'stopScrollTexture');
        haptics.setMode(AppHapticsMode.instrument);

        // Refresh pull stops immediately and suppresses top overscroll.
        backend.clear();
        haptics.handleScrollNotification(makeUpdate(context: ctx, delta: 24.0));
        expect(backend.calls.single.method, 'startScrollTexture');
        haptics.setRefreshPullActive(true);
        expect(backend.calls.last.method, 'stopScrollTexture');
        backend.clear();
        haptics.handleScrollNotification(
          makeUpdate(context: ctx, delta: -12.0, pixels: -20.0),
        );
        expect(backend.calls, isEmpty);
      },
    );

    testWidgets(
      'throttles updates, emits drag-only slip-stick without fallback, stops on end',
      (tester) async {
        final ctx = await pumpCtx(tester);
        haptics.debugConfigure(
          backend: backend,
          clock: () => now,
          mode: AppHapticsMode.instrument,
          scrollGlassHapticsEnabled: true,
          slipStickRandom: math.Random(42),
        );

        // Start scrolling with drag.
        haptics.handleScrollNotification(
          makeUpdate(context: ctx, delta: 16.0, dragging: true),
        );
        expect(backend.calls.length, 1);
        expect(backend.calls.single.method, 'startScrollTexture');

        // Rapid small delta within 16ms throttle window does not send update.
        now = now.add(const Duration(milliseconds: 8));
        haptics.handleScrollNotification(
          makeUpdate(context: ctx, delta: 8.0, dragging: true),
        );
        expect(
          backend.calls.where((c) => c.method == 'updateScrollTexture'),
          isEmpty,
        );

        // UserScrollNotification(idle) must NOT kill texture.
        haptics.handleScrollNotification(
          UserScrollNotification(
            metrics: makeMetrics(),
            context: ctx,
            direction: ScrollDirection.idle,
          ),
        );
        expect(
          backend.calls.where((c) => c.method == 'stopScrollTexture'),
          isEmpty,
        );

        // Continued drag past step threshold and cooldown triggers slip-stick
        // transient with null UIKit fallback.
        now = now.add(const Duration(milliseconds: 52));
        haptics.handleScrollNotification(
          makeUpdate(context: ctx, delta: 64.0, dragging: true),
        );
        final transients = backend.calls
            .where((c) => c.method == 'transient')
            .toList();
        expect(transients, isNotEmpty);
        expect(transients.first.args['fallback'], isNull);

        // Switch to ballistic inertia -> updates continue, zero new slip-stick ticks.
        final transientCountBeforeInertia = transients.length;
        now = now.add(const Duration(milliseconds: 24));
        haptics.handleScrollNotification(
          makeUpdate(context: ctx, delta: 40.0, dragging: false),
        );
        now = now.add(const Duration(milliseconds: 40));
        haptics.handleScrollNotification(
          makeUpdate(context: ctx, delta: 40.0, dragging: false),
        );
        expect(
          backend.calls.where((c) => c.method == 'transient').length,
          transientCountBeforeInertia,
        );
        expect(
          backend.calls.where((c) => c.method == 'updateScrollTexture'),
          isNotEmpty,
        );

        // ScrollEndNotification stops texture once; repeated stop is idempotent.
        haptics.handleScrollNotification(
          ScrollEndNotification(metrics: makeMetrics(), context: ctx),
        );
        haptics.stopScrollTexture();
        expect(
          backend.calls.where((c) => c.method == 'stopScrollTexture').length,
          1,
        );
      },
    );

    testWidgets(
      'OverscrollNotification activates overscroll regime at top edge when not refreshing',
      (tester) async {
        final ctx = await pumpCtx(tester);
        haptics.setScrollGlassHapticsEnabled(true);
        haptics.handleScrollNotification(
          OverscrollNotification(
            metrics: makeMetrics(pixels: 0.0),
            context: ctx,
            overscroll: -60.0,
            dragDetails: DragUpdateDetails(globalPosition: Offset.zero),
          ),
        );
        expect(backend.calls.single.method, 'startScrollTexture');
        expect(
          backend.calls.single.args['sharpness'] as double,
          inInclusiveRange(0.90, 0.99),
        );
      },
    );
  });

  group('Bottom vacuum release haptics', () {
    ScrollMetrics makeMetrics({
      double pixels = 1000.0,
      double min = 0.0,
      double max = 1000.0,
      AxisDirection axisDirection = AxisDirection.down,
    }) {
      return FixedScrollMetrics(
        minScrollExtent: min,
        maxScrollExtent: max,
        pixels: pixels,
        viewportDimension: 600.0,
        axisDirection: axisDirection,
        devicePixelRatio: 1.0,
      );
    }

    ScrollUpdateNotification makeUpdate({
      required BuildContext context,
      required double pixels,
      double delta = 10.0,
      bool dragging = true,
      double min = 0.0,
      double max = 1000.0,
      AxisDirection axisDirection = AxisDirection.down,
    }) {
      return ScrollUpdateNotification(
        metrics: makeMetrics(
          pixels: pixels,
          min: min,
          max: max,
          axisDirection: axisDirection,
        ),
        context: context,
        scrollDelta: delta,
        dragDetails: dragging
            ? DragUpdateDetails(globalPosition: Offset.zero)
            : null,
      );
    }

    OverscrollNotification makeOverscroll({
      required BuildContext context,
      required double overscroll,
      bool dragging = true,
      double pixels = 1000.0,
      double min = 0.0,
      double max = 1000.0,
      AxisDirection axisDirection = AxisDirection.down,
    }) {
      return OverscrollNotification(
        metrics: makeMetrics(
          pixels: pixels,
          min: min,
          max: max,
          axisDirection: axisDirection,
        ),
        context: context,
        overscroll: overscroll,
        dragDetails: dragging
            ? DragUpdateDetails(globalPosition: Offset.zero)
            : null,
      );
    }

    Future<BuildContext> pumpCtx(WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox.shrink());
      return tester.element(find.byType(SizedBox));
    }

    void expectBottomVacuumPop(_RecordedCall call) {
      expect(call.method, 'pattern');
      expect(call.args['fallback'], isNull);
      final events = call.args['events'] as List<Object?>;
      expect(events.length, 2);
      final beat1 = events[0] as Map<String, Object?>;
      final beat2 = events[1] as Map<String, Object?>;
      expect(beat1['kind'], 'transient');
      expect(beat1['time'] as double, closeTo(0.0, 1e-6));
      expect(beat1['intensity'] as double, closeTo(0.085, 1e-6));
      expect(beat1['sharpness'] as double, closeTo(0.28, 1e-6));
      expect(beat2['kind'], 'transient');
      expect(beat2['time'] as double, closeTo(0.042, 1e-6));
      expect(beat2['intensity'] as double, closeTo(0.050, 1e-6));
      expect(beat2['sharpness'] as double, closeTo(0.18, 1e-6));
    }

    test('computeBottomVacuumCue descends in sharpness and rises gently in intensity', () {
      final atDeadzone = InstrumentHaptics.computeBottomVacuumCue(
        InstrumentHaptics.bottomVacuumDeadzone,
      );
      expect(atDeadzone.intensity, closeTo(0.045, 1e-6));
      expect(atDeadzone.sharpness, closeTo(0.90, 1e-6));

      final atFull = InstrumentHaptics.computeBottomVacuumCue(1.0);
      expect(atFull.intensity, closeTo(0.140, 1e-6));
      expect(atFull.sharpness, closeTo(0.38, 1e-6));

      // Verify clamping outside [deadzone, 1.0].
      final below = InstrumentHaptics.computeBottomVacuumCue(0.0);
      expect(below.intensity, closeTo(0.045, 1e-6));
      expect(below.sharpness, closeTo(0.90, 1e-6));
      final above = InstrumentHaptics.computeBottomVacuumCue(1.25);
      expect(above.intensity, closeTo(0.140, 1e-6));
      expect(above.sharpness, closeTo(0.38, 1e-6));

      final cues = InstrumentHaptics.bottomVacuumThresholds
          .map(InstrumentHaptics.computeBottomVacuumCue)
          .toList();
      expect(cues.length, 6);
      for (var i = 1; i < cues.length; i++) {
        expect(cues[i].sharpness, lessThan(cues[i - 1].sharpness));
        expect(cues[i].intensity, greaterThan(cues[i - 1].intensity));
      }
    });

    testWidgets('deadzone <= 0.12 stays silent', (tester) async {
      final ctx = await pumpCtx(tester);
      for (final overscrollPx in <double>[0.1, 6.0, 12.0, 14.4]) {
        now = now.add(const Duration(milliseconds: 50));
        haptics.handleScrollNotification(
          makeUpdate(context: ctx, pixels: 1000.0 + overscrollPx),
        );
      }
      expect(backend.calls, isEmpty);

      // Releasing from inside deadzone also stays silent.
      haptics.handleScrollNotification(
        makeUpdate(context: ctx, pixels: 1008.0, dragging: false),
      );
      haptics.handleScrollNotification(
        ScrollEndNotification(metrics: makeMetrics(), context: ctx),
      );
      expect(backend.calls, isEmpty);
    });

    testWidgets(
      '42ms tick coalescing fires highest threshold without suppressing seal-break latch',
      (tester) async {
        final ctx = await pumpCtx(tester);

        // Jump straight across thresholds 0.22, 0.36, 0.50, 0.64 in one step.
        haptics.handleScrollNotification(
          makeUpdate(context: ctx, pixels: 1000.0 + 0.66 * 120.0),
        );
        expect(backend.calls.length, 1);
        final firstCue = InstrumentHaptics.computeBottomVacuumCue(0.64);
        expect(backend.calls.single.method, 'transient');
        expect(
          backend.calls.single.args['intensity'] as double,
          closeTo(firstCue.intensity, 1e-6),
        );
        expect(
          backend.calls.single.args['sharpness'] as double,
          closeTo(firstCue.sharpness, 1e-6),
        );
        expect(backend.calls.single.args['fallback'], isNull);

        // Crossing 0.78 and 0.92 inside the 42ms window is coalesced.
        now = now.add(const Duration(milliseconds: 20));
        haptics.handleScrollNotification(
          makeUpdate(context: ctx, pixels: 1000.0 + 0.93 * 120.0),
        );
        expect(backend.calls.length, 1);

        // Crossing >= 1.00 inside the SAME 42ms window MUST still fire latch.
        now = now.add(const Duration(milliseconds: 5));
        haptics.handleScrollNotification(
          makeUpdate(context: ctx, pixels: 1000.0 + 1.00 * 120.0),
        );
        expect(backend.calls.length, 2);
        final latch = backend.calls.last;
        expect(latch.method, 'transient');
        expect(latch.args['intensity'] as double, closeTo(0.18, 1e-6));
        expect(latch.args['sharpness'] as double, closeTo(0.36, 1e-6));
        expect(latch.args['fallback'], isNull);
      },
    );

    testWidgets(
      'suction ticks descend in sharpness, rise in intensity, and omit fallback',
      (tester) async {
        final ctx = await pumpCtx(tester);
        for (final threshold in InstrumentHaptics.bottomVacuumThresholds) {
          now = now.add(const Duration(milliseconds: 50));
          haptics.handleScrollNotification(
            makeUpdate(context: ctx, pixels: 1000.0 + (threshold + 0.01) * 120.0),
          );
        }

        expect(
          backend.calls.length,
          InstrumentHaptics.bottomVacuumThresholds.length,
        );
        for (var i = 0; i < backend.calls.length; i++) {
          final call = backend.calls[i];
          expect(call.method, 'transient');
          expect(call.args['fallback'], isNull);
          if (i > 0) {
            expect(
              call.args['sharpness'] as double,
              lessThan(backend.calls[i - 1].args['sharpness'] as double),
            );
            expect(
              call.args['intensity'] as double,
              greaterThan(backend.calls[i - 1].args['intensity'] as double),
            );
          }
        }
      },
    );

    testWidgets(
      'retreat hysteresis emits one quiet exhale below 0.80 and re-arms latch',
      (tester) async {
        final ctx = await pumpCtx(tester);

        // Pull to latched >= 1.00.
        haptics.handleScrollNotification(
          makeUpdate(context: ctx, pixels: 1000.0 + 122.0),
        );
        expect(backend.calls.length, 1);
        expect(backend.calls.last.args['intensity'] as double, closeTo(0.18, 1e-6));
        expect(backend.calls.last.args['sharpness'] as double, closeTo(0.36, 1e-6));

        // Staying >= 0.80 keeps latch armed and emits no exhale.
        now = now.add(const Duration(milliseconds: 50));
        haptics.handleScrollNotification(
          makeUpdate(context: ctx, pixels: 1000.0 + 0.85 * 120.0),
        );
        expect(backend.calls.length, 1);

        // Retreating below 0.80 emits one quiet retreat exhale and re-arms latch.
        now = now.add(const Duration(milliseconds: 50));
        haptics.handleScrollNotification(
          makeUpdate(context: ctx, pixels: 1000.0 + 0.78 * 120.0),
        );
        expect(backend.calls.length, 2);
        final exhale = backend.calls.last;
        expect(exhale.method, 'transient');
        expect(exhale.args['intensity'] as double, closeTo(0.045, 1e-6));
        expect(exhale.args['sharpness'] as double, closeTo(0.24, 1e-6));
        expect(exhale.args['fallback'], isNull);

        // Continued retreat emits no duplicate exhale.
        now = now.add(const Duration(milliseconds: 50));
        haptics.handleScrollNotification(
          makeUpdate(context: ctx, pixels: 1000.0 + 0.70 * 120.0),
        );
        expect(backend.calls.length, 2);

        // Pulling back to >= 1.00 fires the seal-break latch again.
        now = now.add(const Duration(milliseconds: 50));
        haptics.handleScrollNotification(
          makeUpdate(context: ctx, pixels: 1000.0 + 1.02 * 120.0),
        );
        expect(backend.calls.length, 3);
        expect(backend.calls.last.method, 'transient');
        expect(backend.calls.last.args['intensity'] as double, closeTo(0.18, 1e-6));
        expect(backend.calls.last.args['sharpness'] as double, closeTo(0.36, 1e-6));
        expect(backend.calls.last.args['fallback'], isNull);
      },
    );

    testWidgets(
      'hollow 2-beat vacuum pop fires once on release via ScrollUpdateNotification(dragDetails: null)',
      (tester) async {
        final ctx = await pumpCtx(tester);

        haptics.handleScrollNotification(
          makeUpdate(context: ctx, pixels: 1000.0 + 125.0),
        );
        expect(backend.calls.length, 1);

        // Release into rebound inertia -> pop fires once.
        haptics.handleScrollNotification(
          makeUpdate(context: ctx, pixels: 1000.0 + 110.0, dragging: false),
        );
        expect(backend.calls.length, 2);
        expectBottomVacuumPop(backend.calls.last);

        // Subsequent rebound frames and ScrollEndNotification do not double-fire.
        haptics.handleScrollNotification(
          makeUpdate(context: ctx, pixels: 1000.0 + 40.0, dragging: false),
        );
        haptics.handleScrollNotification(
          ScrollEndNotification(metrics: makeMetrics(), context: ctx),
        );
        expect(backend.calls.length, 2);
      },
    );

    testWidgets(
      'hollow 2-beat vacuum pop fires once on direct ScrollEndNotification and stays silent when unlatched',
      (tester) async {
        final ctx = await pumpCtx(tester);

        // Latched -> direct ScrollEndNotification.
        haptics.handleScrollNotification(
          makeUpdate(context: ctx, pixels: 1000.0 + 120.0),
        );
        expect(backend.calls.length, 1);
        haptics.handleScrollNotification(
          ScrollEndNotification(metrics: makeMetrics(pixels: 1120.0), context: ctx),
        );
        expect(backend.calls.length, 2);
        expectBottomVacuumPop(backend.calls.last);

        // Second ScrollEndNotification does not double-fire.
        haptics.handleScrollNotification(
          ScrollEndNotification(metrics: makeMetrics(), context: ctx),
        );
        expect(backend.calls.length, 2);

        // Unlatched pull -> release emits zero vacuum pops.
        backend.clear();
        now = now.add(const Duration(milliseconds: 50));
        haptics.handleScrollNotification(
          makeUpdate(context: ctx, pixels: 1000.0 + 0.70 * 120.0),
        );
        expect(backend.calls.length, 1);
        haptics.handleScrollNotification(
          makeUpdate(context: ctx, pixels: 1000.0 + 0.50 * 120.0, dragging: false),
        );
        haptics.handleScrollNotification(
          ScrollEndNotification(metrics: makeMetrics(), context: ctx),
        );
        expect(backend.calls.where((c) => c.method == 'pattern'), isEmpty);
      },
    );

    testWidgets(
      'momentum-only bottom bounce emits zero vacuum ticks, latch, or pop',
      (tester) async {
        final ctx = await pumpCtx(tester);

        // BouncingScrollPhysics momentum frames with dragDetails: null.
        for (final px in <double>[1020.0, 1080.0, 1135.0, 1050.0, 1000.0]) {
          now = now.add(const Duration(milliseconds: 50));
          haptics.handleScrollNotification(
            makeUpdate(context: ctx, pixels: px, dragging: false),
          );
        }
        haptics.handleScrollNotification(
          ScrollEndNotification(metrics: makeMetrics(), context: ctx),
        );

        // ClampingScrollPhysics momentum overscroll with dragDetails: null.
        haptics.handleScrollNotification(
          makeOverscroll(context: ctx, overscroll: 140.0, dragging: false),
        );
        haptics.handleScrollNotification(
          ScrollEndNotification(metrics: makeMetrics(), context: ctx),
        );
        expect(backend.calls, isEmpty);
      },
    );

    testWidgets(
      'ClampingScrollPhysics positive OverscrollNotification accumulates to latch and pops on ScrollEndNotification',
      (tester) async {
        final ctx = await pumpCtx(tester);

        // ScrollStart resets accumulated overscroll.
        haptics.handleScrollNotification(
          ScrollStartNotification(metrics: makeMetrics(), context: ctx),
        );

        // Accumulate past deadzone -> suction tick.
        haptics.handleScrollNotification(
          makeOverscroll(context: ctx, overscroll: 30.0),
        );
        expect(backend.calls.length, 1);
        expect(backend.calls.last.method, 'transient');
        expect(backend.calls.last.args['fallback'], isNull);
        final firstSharpness = backend.calls.last.args['sharpness'] as double;

        // Accumulate further after throttle window -> lower sharpness suction tick.
        now = now.add(const Duration(milliseconds: 50));
        haptics.handleScrollNotification(
          makeOverscroll(context: ctx, overscroll: 60.0),
        );
        expect(backend.calls.length, 2);
        expect(backend.calls.last.method, 'transient');
        expect(backend.calls.last.args['fallback'], isNull);
        expect(
          backend.calls.last.args['sharpness'] as double,
          lessThan(firstSharpness),
        );

        // Accumulate past 120px arm distance -> seal-break latch.
        now = now.add(const Duration(milliseconds: 50));
        haptics.handleScrollNotification(
          makeOverscroll(context: ctx, overscroll: 40.0),
        );
        expect(backend.calls.length, 3);
        expect(backend.calls.last.method, 'transient');
        expect(backend.calls.last.args['intensity'] as double, closeTo(0.18, 1e-6));
        expect(backend.calls.last.args['sharpness'] as double, closeTo(0.36, 1e-6));
        expect(backend.calls.last.args['fallback'], isNull);

        // Release -> ScrollEndNotification fires hollow 2-beat vacuum pop.
        haptics.handleScrollNotification(
          ScrollEndNotification(metrics: makeMetrics(), context: ctx),
        );
        expect(backend.calls.length, 4);
        expectBottomVacuumPop(backend.calls.last);
      },
    );

    testWidgets(
      'ignores horizontal scroll and non-scrollable lists',
      (tester) async {
        final ctx = await pumpCtx(tester);

        haptics.handleScrollNotification(
          makeUpdate(
            context: ctx,
            pixels: 1130.0,
            axisDirection: AxisDirection.right,
          ),
        );
        haptics.handleScrollNotification(
          makeOverscroll(
            context: ctx,
            overscroll: 130.0,
            axisDirection: AxisDirection.left,
          ),
        );
        haptics.handleScrollNotification(
          makeUpdate(context: ctx, pixels: 130.0, max: 0.0),
        );
        haptics.handleScrollNotification(
          makeOverscroll(context: ctx, overscroll: 130.0, pixels: 0.0, max: 0.0),
        );
        expect(backend.calls, isEmpty);
      },
    );

    testWidgets(
      'works with scrollGlassHapticsEnabled == false and stays silent when gated off',
      (tester) async {
        final ctx = await pumpCtx(tester);
        expect(haptics.scrollGlassHapticsEnabled, isFalse);

        // Active in instrument mode even when scroll-glass texture is disabled.
        haptics.handleScrollNotification(
          makeUpdate(context: ctx, pixels: 1000.0 + 125.0),
        );
        expect(backend.calls.length, 1);
        expect(backend.calls.single.method, 'transient');
        expect(backend.calls.single.args['intensity'] as double, closeTo(0.18, 1e-6));
        expect(backend.calls.single.args['fallback'], isNull);

        // Gating off mid-pull resets state so releasing after re-enable is silent.
        haptics.setMode(AppHapticsMode.off);
        backend.clear();
        haptics.handleScrollNotification(
          makeUpdate(context: ctx, pixels: 1000.0 + 125.0),
        );
        expect(backend.calls, isEmpty);
        haptics.setMode(AppHapticsMode.instrument);
        haptics.handleScrollNotification(
          ScrollEndNotification(metrics: makeMetrics(), context: ctx),
        );
        expect(backend.calls, isEmpty);

        // AppHapticsMode.subtle -> silent.
        haptics.setMode(AppHapticsMode.subtle);
        haptics.handleScrollNotification(
          makeUpdate(context: ctx, pixels: 1000.0 + 125.0),
        );
        haptics.handleScrollNotification(
          ScrollEndNotification(metrics: makeMetrics(), context: ctx),
        );
        expect(backend.calls, isEmpty);
        haptics.setMode(AppHapticsMode.instrument);

        // reducedMotion == true -> silent.
        haptics.syncEnvironment(reducedMotion: true);
        haptics.handleScrollNotification(
          makeUpdate(context: ctx, pixels: 1000.0 + 125.0),
        );
        haptics.handleScrollNotification(
          ScrollEndNotification(metrics: makeMetrics(), context: ctx),
        );
        expect(backend.calls, isEmpty);
        haptics.syncEnvironment(reducedMotion: false);

        // isLiveExecution == true -> silent.
        haptics.syncEnvironment(isLiveExecution: true);
        haptics.handleScrollNotification(
          makeUpdate(context: ctx, pixels: 1000.0 + 125.0),
        );
        haptics.handleScrollNotification(
          ScrollEndNotification(metrics: makeMetrics(), context: ctx),
        );
        expect(backend.calls, isEmpty);
        haptics.syncEnvironment(isLiveExecution: false);

        // lifecycle != resumed -> silent.
        for (final state in <AppLifecycleState>[
          AppLifecycleState.inactive,
          AppLifecycleState.hidden,
          AppLifecycleState.paused,
        ]) {
          haptics.setLifecycleState(state);
          haptics.handleScrollNotification(
            makeUpdate(context: ctx, pixels: 1000.0 + 125.0),
          );
          haptics.handleScrollNotification(
            ScrollEndNotification(metrics: makeMetrics(), context: ctx),
          );
        }
        expect(backend.calls, isEmpty);
      },
    );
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
