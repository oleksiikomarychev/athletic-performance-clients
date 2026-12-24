import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:workout_app/services/instrument_haptics.dart';
import 'package:workout_app/services/instrument_parallax.dart';
import 'package:workout_app/widgets/instrument_refresh_indicator.dart';

class _RecordingHapticsBackend implements InstrumentHapticsBackend {
  final List<String> log = <String>[];

  @override
  Future<void> impact({
    required HapticImpactStyle style,
    double intensity = 1.0,
  }) async {
    log.add('impact:${style.name}:${intensity.toStringAsFixed(2)}');
  }

  @override
  Future<void> notification(HapticNotificationType type) async {
    log.add('notification:${type.name}');
  }

  @override
  Future<void> pattern({
    required List<HapticEvent> events,
    HapticFallback? fallback,
  }) async {
    log.add('pattern:${events.length}');
  }

  @override
  Future<bool> supportsCoreHaptics() async => true;

  @override
  Future<void> playAhap({
    required String asset,
    double intensityScale = 1.0,
    HapticFallback? fallback,
  }) async {
    log.add('ahap:$asset');
  }

  @override
  Future<void> prepare({required String type, HapticImpactStyle? style}) async {}

  @override
  Future<void> selection() async {
    log.add('selection');
  }

  @override
  Future<void> transient({
    required double intensity,
    required double sharpness,
    HapticFallback? fallback,
  }) async {
    log.add(
      'transient:${intensity.toStringAsFixed(2)}:${sharpness.toStringAsFixed(2)}',
    );
  }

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

  late _RecordingHapticsBackend backend;
  late DateTime now;

  setUp(() {
    backend = _RecordingHapticsBackend();
    now = DateTime(2026, 12, 21, 12, 0, 0);
    InstrumentHaptics.instance.debugConfigure(
      backend: backend,
      clock: () => now,
      mode: AppHapticsMode.instrument,
      reducedMotion: false,
      isLiveExecution: false,
    );
    InstrumentParallax.instance.resetForTest();
  });

  tearDown(() {
    InstrumentHaptics.instance.debugReset();
    InstrumentParallax.instance.resetForTest();
  });

  group('Tilt horizon escapement & hysteresis', () {
    test('fires once at >=0.92, ignores repeat until <0.72 and >=220ms', () {
      InstrumentHaptics.instance.updateTiltHorizon(const Offset(0.95, 0.0));
      expect(backend.log.length, 1);
      expect(backend.log.single, startsWith('transient:0.28:0.85'));

      // Stay past threshold -> must not repeat
      now = now.add(const Duration(milliseconds: 500));
      InstrumentHaptics.instance.updateTiltHorizon(const Offset(0.99, 0.0));
      expect(backend.log.length, 1);

      // Dip only to 0.80 (above hysteresis 0.72) -> still disarmed
      InstrumentHaptics.instance.updateTiltHorizon(const Offset(0.80, 0.0));
      InstrumentHaptics.instance.updateTiltHorizon(const Offset(0.96, 0.0));
      expect(backend.log.length, 1);

      // Return below 0.72 and re-cross after cooldown -> fires once more
      InstrumentHaptics.instance.updateTiltHorizon(const Offset(0.50, 0.0));
      now = now.add(const Duration(milliseconds: 250));
      InstrumentHaptics.instance.updateTiltHorizon(const Offset(0.95, 0.0));
      expect(backend.log.length, 2);
    });

    test('suppressed in liveExecution, subtle, off, and reducedMotion', () {
      InstrumentHaptics.instance.syncEnvironment(isLiveExecution: true);
      InstrumentHaptics.instance.updateTiltHorizon(const Offset(0.98, 0.0));
      InstrumentHaptics.instance.cardCornerDetent(pressed: true);
      expect(backend.log, isEmpty);

      InstrumentHaptics.instance.syncEnvironment(
        isLiveExecution: false,
        reducedMotion: true,
      );
      InstrumentHaptics.instance.updateTiltHorizon(const Offset(0.98, 0.0));
      InstrumentHaptics.instance.cardCornerDetent(pressed: true);
      expect(backend.log, isEmpty);

      InstrumentHaptics.instance.debugConfigure(
        backend: backend,
        mode: AppHapticsMode.subtle,
        reducedMotion: false,
        isLiveExecution: false,
      );
      InstrumentHaptics.instance.updateTiltHorizon(const Offset(0.98, 0.0));
      InstrumentHaptics.instance.cardCornerDetent(pressed: true);
      expect(backend.log, isEmpty);
    });
  });

  group('Avant-garde expressive signatures', () {
    test('avatar die rattle fires 4-event pattern, falls back in subtle', () {
      InstrumentHaptics.instance.avatarDieRattle();
      expect(backend.log.single, 'pattern:4');

      backend.log.clear();
      InstrumentHaptics.instance.setMode(AppHapticsMode.subtle);
      InstrumentHaptics.instance.avatarDieRattle();
      expect(backend.log.single, startsWith('impact:light:'));
    });

    test('PR strike plays personal_record.ahap', () {
      InstrumentHaptics.instance.personalRecordStruck();
      expect(backend.log.single, 'ahap:${InstrumentHaptics.personalRecordAhap}');
    });

    test('social like fires heartbeat pattern, unlike fires soft exhale', () {
      InstrumentHaptics.instance.socialLikeToggled(liked: true);
      expect(backend.log.single, 'pattern:2');

      backend.log.clear();
      InstrumentHaptics.instance.socialLikeToggled(liked: false);
      expect(backend.log.single, 'transient:0.24:0.22');
    });

    test('star rating scales monotonically 1..4 and double-sparkles on 5', () {
      InstrumentHaptics.instance.starRated(1);
      InstrumentHaptics.instance.starRated(3);
      InstrumentHaptics.instance.starRated(5);
      expect(backend.log[0], 'transient:0.35:0.20');
      expect(backend.log[1], 'transient:0.63:0.57');
      expect(backend.log[2], 'pattern:2');
    });

    test('accordion, messageSend, and parallaxModePreviewed emit distinct cues', () {
      InstrumentHaptics.instance.accordionToggled(expanded: true);
      InstrumentHaptics.instance.accordionToggled(expanded: false);
      InstrumentHaptics.instance.messageSent();
      InstrumentHaptics.instance.parallaxModePreviewed('off');
      InstrumentHaptics.instance.parallaxModePreviewed('subtle');
      InstrumentHaptics.instance.parallaxModePreviewed('instrument');
      expect(backend.log, [
        'transient:0.45:0.78',
        'transient:0.28:0.32',
        'transient:0.36:0.74',
        'transient:0.28:0.50',
        'pattern:2',
      ]);
    });
  });

  group('InstrumentRefreshIndicator', () {
    test('refreshTensionTick uses convex deadzone curve and 38ms throttle', () {
      final emitted = <String>[];
      for (final p in InstrumentRefreshIndicator.tensionThresholds) {
        InstrumentHaptics.instance.refreshTensionTick(p);
        emitted.add(backend.log.last);
        // Advance past the 38ms coalescing window.
        now = now.add(const Duration(milliseconds: 45));
      }
      expect(emitted, [
        'transient:0.18:0.30',
        'transient:0.19:0.31',
        'transient:0.21:0.34',
        'transient:0.24:0.39',
        'transient:0.28:0.46',
        'transient:0.34:0.55',
        'transient:0.40:0.66',
      ]);

      // Inside 38ms window -> throttled.
      backend.log.clear();
      InstrumentHaptics.instance.refreshTensionTick(0.40);
      now = now.add(const Duration(milliseconds: 20));
      InstrumentHaptics.instance.refreshTensionTick(0.835);
      expect(backend.log.length, 1);
    });

    test('refreshLatched, refreshUnlatched, and softened refreshTriggered', () {
      InstrumentHaptics.instance.refreshLatched();
      InstrumentHaptics.instance.refreshUnlatched();
      InstrumentHaptics.instance.refreshTriggered();
      InstrumentHaptics.instance.refreshSettled();
      expect(backend.log, [
        'transient:0.72:0.90',
        'transient:0.16:0.25',
        'impact:medium:0.50',
        'transient:0.18:0.25',
      ]);
    });

    testWidgets(
      'full pull emits 7 ticks + latch + softened trigger + settle (10 total) and stays silent inside 0.12 deadzone',
      (tester) async {
        Future<void> dispatchPull(double pixels) async {
          final metrics = FixedScrollMetrics(
            minScrollExtent: 0.0,
            maxScrollExtent: 500.0,
            pixels: pixels,
            viewportDimension: 600.0, // triggerDistance = 600 * 0.25 / 1.5 = 100.0
            axisDirection: AxisDirection.down,
            devicePixelRatio: 1.0,
          );
          final ctx = tester.element(find.byType(ListView));
          ScrollUpdateNotification(
            metrics: metrics,
            context: ctx,
            scrollDelta: -1.0,
            dragDetails: DragUpdateDetails(
              globalPosition: Offset(0, -pixels),
            ),
          ).dispatch(ctx);
          await tester.pump();
        }

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: InstrumentRefreshIndicator(
                onRefresh: () async {},
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(
                    parent: BouncingScrollPhysics(),
                  ),
                  children: const [SizedBox(height: 900, child: Text('Item'))],
                ),
              ),
            ),
          ),
        );

        // Inside 0.12 deadzone (triggerDistance = 100px -> -10px = 0.10) -> silent.
        await dispatchPull(-10.0);
        expect(backend.log, isEmpty);

        // Traverse all 7 thresholds one by one with >= 45ms spacing.
        for (final p in InstrumentRefreshIndicator.tensionThresholds) {
          await dispatchPull(-(p * 100.0));
          now = now.add(const Duration(milliseconds: 45));
        }
        expect(backend.log.length, 7);

        // Cross 100% -> unthrottled hard-stop latch click (8th impulse).
        await dispatchPull(-100.0);
        expect(backend.log.length, 8);
        expect(backend.log.last, 'transient:0.72:0.90');

        // Repeatedly staying past 100% does not re-fire latch.
        await dispatchPull(-110.0);
        expect(backend.log.length, 8);

        // Retreat below 0.85 without refreshing -> single quiet unlatch pulse.
        await dispatchPull(-80.0);
        expect(backend.log.length, 9);
        expect(backend.log.last, 'transient:0.16:0.25');
        await dispatchPull(-75.0);
        expect(backend.log.length, 9);

        // Re-latch and verify fast jump emits only highest crossed tick + latch.
        backend.log.clear();
        await dispatchPull(-105.0);
        expect(backend.log, [
          'transient:0.40:0.66', // coalesced highest crossed (tick 7: 0.835)
          'transient:0.72:0.90', // latch always fires unthrottled
        ]);
      },
    );

    testWidgets(
      'release triggers softened impact + settle and suppresses unlatch during refresh',
      (tester) async {
        var refreshed = false;
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: InstrumentRefreshIndicator(
                onRefresh: () async {
                  refreshed = true;
                  await Future<void>.delayed(const Duration(milliseconds: 20));
                },
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(
                    parent: BouncingScrollPhysics(),
                  ),
                  children: const [SizedBox(height: 900, child: Text('Item'))],
                ),
              ),
            ),
          ),
        );

        final gesture = await tester.startGesture(const Offset(200, 120));
        // Pull slowly past latch (~100+ px on default 600px test viewport).
        for (var i = 0; i < 12; i++) {
          now = now.add(const Duration(milliseconds: 50));
          await gesture.moveBy(const Offset(0, 35));
          await tester.pump();
        }
        await gesture.up();
        await tester.pumpAndSettle();

        expect(refreshed, isTrue);
        expect(backend.log, contains('transient:0.72:0.90'));
        expect(backend.log, contains('impact:medium:0.50'));
        expect(backend.log.last, 'transient:0.18:0.25');
        expect(backend.log, isNot(contains('transient:0.16:0.25')));
      },
    );

    testWidgets('subtle and reducedMotion keep only reduced trigger pulse', (
      tester,
    ) async {
      InstrumentHaptics.instance.debugConfigure(
        backend: backend,
        clock: () => now,
        mode: AppHapticsMode.subtle,
        reducedMotion: false,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: InstrumentRefreshIndicator(
              onRefresh: () async {},
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(
                  parent: BouncingScrollPhysics(),
                ),
                children: const [SizedBox(height: 900, child: Text('Item'))],
              ),
            ),
          ),
        ),
      );

      final gesture = await tester.startGesture(const Offset(200, 120));
      for (var i = 0; i < 12; i++) {
        now = now.add(const Duration(milliseconds: 50));
        await gesture.moveBy(const Offset(0, 35));
        await tester.pump();
      }
      await gesture.up();
      await tester.pumpAndSettle();

      expect(backend.log, ['impact:light:0.22']);
    });
  });
}
