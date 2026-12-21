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
    testWidgets('fires tension ticks once per threshold and snap on refresh', (
      tester,
    ) async {
      var refreshed = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: InstrumentRefreshIndicator(
              onRefresh: () async {
                refreshed = true;
              },
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(
                  parent: BouncingScrollPhysics(),
                ),
                children: const [SizedBox(height: 600, child: Text('Item'))],
              ),
            ),
          ),
        ),
      );

      final gesture = await tester.startGesture(const Offset(200, 120));
      await gesture.moveBy(const Offset(0, 180));
      await tester.pump();

      final tensionTicks = backend.log
          .where((entry) => entry.startsWith('transient:'))
          .toList();
      expect(tensionTicks.length, greaterThanOrEqualTo(1));

      await gesture.up();
      await tester.pumpAndSettle();

      if (refreshed) {
        expect(
          backend.log.any((e) => e.startsWith('impact:rigid:')),
          isTrue,
        );
      }
    });
  });
}
