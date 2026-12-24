import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:workout_app/config/theme/app_theme.dart';
import 'package:workout_app/services/instrument_haptics.dart';
import 'package:workout_app/widgets/ambient_scaffold_shell.dart';
import 'package:workout_app/widgets/instrument_refresh_indicator.dart';

class _RecordedCall {
  final String method;
  final Map<String, Object?> args;

  const _RecordedCall(this.method, [this.args = const <String, Object?>{}]);

  @override
  String toString() => '_RecordedCall($method, $args)';
}

class _FakeHapticsBackend implements InstrumentHapticsBackend {
  final List<_RecordedCall> calls = <_RecordedCall>[];

  void clear() => calls.clear();

  Iterable<_RecordedCall> ofMethod(String method) =>
      calls.where((c) => c.method == method);

  @override
  Future<bool> supportsCoreHaptics() async => true;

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

  setUp(() {
    backend = _FakeHapticsBackend();
    now = DateTime(2026, 12, 24, 9, 0, 0);
    InstrumentHaptics.instance.debugConfigure(
      backend: backend,
      clock: () => now,
      mode: AppHapticsMode.instrument,
      reducedMotion: false,
      isLiveExecution: false,
      scrollGlassHapticsEnabled: true,
      lifecycleState: AppLifecycleState.resumed,
      refreshPullActive: false,
      slipStickRandom: math.Random(7),
    );
  });

  tearDown(() {
    InstrumentHaptics.instance.debugReset();
  });

  Widget buildShell(Widget body) {
    return MaterialApp(
      theme: AppTheme.darkTheme(),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: false),
        child: child!,
      ),
      home: AmbientScaffoldShell(
        disableAnimationsOverride: false,
        showAura: false,
        body: body,
      ),
    );
  }

  Widget buildVerticalList({ScrollPhysics? physics}) {
    return ListView.builder(
      physics: physics ?? const BouncingScrollPhysics(),
      itemExtent: 80,
      itemCount: 40,
      itemBuilder: (context, index) => Text('Row $index'),
    );
  }

  group('AmbientScaffoldShell frosted-glass scroll haptics', () {
    testWidgets(
      'vertical drag -> inertia -> ScrollEndNotification modulates texture and stops cleanly',
      (tester) async {
        await tester.pumpWidget(buildShell(buildVerticalList()));

        // Active drag within scroll extents (stay away from overscroll).
        final gesture = await tester.startGesture(const Offset(200, 500));
        for (var i = 0; i < 8; i++) {
          now = now.add(const Duration(milliseconds: 20));
          await gesture.moveBy(const Offset(0, -45));
          await tester.pump(const Duration(milliseconds: 20));
        }

        final dragStarts = backend.ofMethod('startScrollTexture').toList();
        final dragUpdates = backend.ofMethod('updateScrollTexture').toList();
        final dragTransients = backend.ofMethod('transient').toList();

        expect(dragStarts.length, 1);
        expect(dragUpdates, isNotEmpty);
        for (final update in dragUpdates) {
          expect(
            update.args['sharpness'] as double,
            inInclusiveRange(0.92, 1.00),
          );
          expect(
            update.args['intensity'] as double,
            inInclusiveRange(0.025, 0.095),
          );
        }
        expect(dragTransients, isNotEmpty);
        for (final transient in dragTransients) {
          expect(transient.args['fallback'], isNull);
        }

        final maxDragIntensity = <double>[
          dragStarts.single.args['intensity'] as double,
          ...dragUpdates.map((u) => u.args['intensity'] as double),
        ].reduce(math.max);

        // Drive ballistic inertia via real ScrollUpdateNotification(dragDetails: null)
        // matching Flutter's BallisticScrollActivity, then ScrollEndNotification.
        final callsBeforeInertia = backend.calls.length;
        final listContext = tester.element(find.byType(ListView));
        for (var i = 0; i < 5; i++) {
          now = now.add(const Duration(milliseconds: 20));
          final delta = 35.0 - (i * 5.0);
          ScrollUpdateNotification(
            metrics: FixedScrollMetrics(
              minScrollExtent: 0.0,
              maxScrollExtent: 2600.0,
              pixels: 400.0 + (i * delta),
              viewportDimension: 600.0,
              axisDirection: AxisDirection.down,
              devicePixelRatio: 1.0,
            ),
            context: listContext,
            scrollDelta: delta,
            dragDetails: null,
          ).dispatch(listContext);
          await tester.pump(const Duration(milliseconds: 20));
        }

        final inertiaCalls = backend.calls.sublist(callsBeforeInertia);
        final inertiaUpdates = inertiaCalls
            .where((c) => c.method == 'updateScrollTexture')
            .toList();
        final inertiaTransients = inertiaCalls
            .where((c) => c.method == 'transient')
            .toList();

        expect(inertiaUpdates, isNotEmpty);
        expect(inertiaTransients, isEmpty);
        for (final update in inertiaUpdates) {
          expect(
            update.args['intensity'] as double,
            lessThan(maxDragIntensity),
          );
        }

        // ScrollEndNotification stops the continuous texture.
        ScrollEndNotification(
          metrics: FixedScrollMetrics(
            minScrollExtent: 0.0,
            maxScrollExtent: 2600.0,
            pixels: 520.0,
            viewportDimension: 600.0,
            axisDirection: AxisDirection.down,
            devicePixelRatio: 1.0,
          ),
          context: listContext,
        ).dispatch(listContext);
        await tester.pump();

        expect(backend.ofMethod('stopScrollTexture').length, 1);

        await gesture.up();
        await tester.pump();
      },
    );

    testWidgets(
      'horizontal ListView scroll emits zero texture or slip-stick calls',
      (tester) async {
        await tester.pumpWidget(
          buildShell(
            ListView.builder(
              scrollDirection: Axis.horizontal,
              physics: const BouncingScrollPhysics(),
              itemExtent: 120,
              itemCount: 30,
              itemBuilder: (context, index) => Text('Col $index'),
            ),
          ),
        );

        final gesture = await tester.startGesture(const Offset(350, 200));
        for (var i = 0; i < 8; i++) {
          now = now.add(const Duration(milliseconds: 20));
          await gesture.moveBy(const Offset(-45, 0));
          await tester.pump(const Duration(milliseconds: 20));
        }
        await gesture.up();
        await tester.pumpAndSettle();

        expect(backend.ofMethod('startScrollTexture'), isEmpty);
        expect(backend.ofMethod('updateScrollTexture'), isEmpty);
        expect(backend.ofMethod('transient'), isEmpty);
      },
    );

    testWidgets(
      'InstrumentRefreshIndicator stops active texture during pull-to-refresh and restores gating after release',
      (tester) async {
        var refreshCalls = 0;
        await tester.pumpWidget(
          buildShell(
            InstrumentRefreshIndicator(
              onRefresh: () async {
                refreshCalls += 1;
              },
              child: buildVerticalList(
                physics: InstrumentRefreshIndicator.scrollPhysics,
              ),
            ),
          ),
        );

        // Start a normal downward scroll first so scroll texture is active.
        final scrollGesture = await tester.startGesture(const Offset(200, 450));
        for (var i = 0; i < 5; i++) {
          now = now.add(const Duration(milliseconds: 20));
          await scrollGesture.moveBy(const Offset(0, -40));
          await tester.pump(const Duration(milliseconds: 20));
        }
        expect(backend.ofMethod('startScrollTexture').length, 1);

        // Now reverse and pull past minScrollExtent to engage refresh pull.
        backend.clear();
        for (var i = 0; i < 16; i++) {
          now = now.add(const Duration(milliseconds: 45));
          await scrollGesture.moveBy(const Offset(0, 40));
          await tester.pump(const Duration(milliseconds: 45));
        }

        // Active scroll texture was stopped when refresh pull engaged.
        expect(backend.ofMethod('stopScrollTexture'), isNotEmpty);

        // Collect tension cues emitted while actively pulling past minScrollExtent.
        final refreshPullStartIndex = backend.calls.length;
        for (var i = 0; i < 4; i++) {
          now = now.add(const Duration(milliseconds: 45));
          await scrollGesture.moveBy(const Offset(0, 30));
          await tester.pump(const Duration(milliseconds: 45));
        }
        final duringPullCalls = backend.calls.sublist(refreshPullStartIndex);
        expect(
          duringPullCalls.where((c) => c.method == 'startScrollTexture'),
          isEmpty,
        );
        expect(
          duringPullCalls.where((c) => c.method == 'updateScrollTexture'),
          isEmpty,
        );

        // All refresh tension ticks fired during the pull carry a fallback
        // (unlike scroll-glass slip-stick ticks, which set fallback: null).
        final pullTensionTransients = backend
            .ofMethod('transient')
            .where((c) => c.args['fallback'] != null)
            .toList();
        expect(pullTensionTransients, isNotEmpty);

        // Release and let refresh settle.
        await scrollGesture.up();
        await tester.pumpAndSettle();
        expect(refreshCalls, 1);

        // Normal gating is restored: a fresh vertical drag starts texture again.
        backend.clear();
        final afterGesture = await tester.startGesture(const Offset(200, 500));
        for (var i = 0; i < 5; i++) {
          now = now.add(const Duration(milliseconds: 20));
          await afterGesture.moveBy(const Offset(0, -45));
          await tester.pump(const Duration(milliseconds: 20));
        }
        await afterGesture.up();
        await tester.pump();

        expect(backend.ofMethod('startScrollTexture').length, 1);
      },
    );

    testWidgets(
      'unmounting AmbientScaffoldShell stops active continuous scroll texture',
      (tester) async {
        await tester.pumpWidget(buildShell(buildVerticalList()));

        final gesture = await tester.startGesture(const Offset(200, 500));
        for (var i = 0; i < 4; i++) {
          now = now.add(const Duration(milliseconds: 20));
          await gesture.moveBy(const Offset(0, -45));
          await tester.pump(const Duration(milliseconds: 20));
        }
        expect(backend.ofMethod('startScrollTexture').length, 1);
        expect(backend.ofMethod('stopScrollTexture'), isEmpty);

        // Dispose shell while drag & continuous texture are still active.
        await tester.pumpWidget(const SizedBox.shrink());
        expect(backend.ofMethod('stopScrollTexture').length, 1);

        await gesture.up();
      },
    );

    testWidgets(
      'defaults opt-in off and stops immediately when disabled mid-scroll',
      (tester) async {
        // Default configuration after debugReset() has scrollGlassHapticsEnabled == false.
        InstrumentHaptics.instance.debugReset();
        InstrumentHaptics.instance.debugConfigure(
          backend: backend,
          clock: () => now,
          mode: AppHapticsMode.instrument,
        );
        expect(InstrumentHaptics.instance.scrollGlassHapticsEnabled, isFalse);

        await tester.pumpWidget(buildShell(buildVerticalList()));

        final offGesture = await tester.startGesture(const Offset(200, 500));
        for (var i = 0; i < 6; i++) {
          now = now.add(const Duration(milliseconds: 20));
          await offGesture.moveBy(const Offset(0, -45));
          await tester.pump(const Duration(milliseconds: 20));
        }
        await offGesture.up();
        await tester.pumpAndSettle();

        expect(backend.ofMethod('startScrollTexture'), isEmpty);
        expect(backend.ofMethod('updateScrollTexture'), isEmpty);
        expect(backend.ofMethod('stopScrollTexture'), isEmpty);
        expect(backend.ofMethod('transient'), isEmpty);

        // Enable live, start scrolling, then disable mid-scroll.
        InstrumentHaptics.instance.setScrollGlassHapticsEnabled(true);
        final onGesture = await tester.startGesture(const Offset(200, 500));
        for (var i = 0; i < 4; i++) {
          now = now.add(const Duration(milliseconds: 20));
          await onGesture.moveBy(const Offset(0, -45));
          await tester.pump(const Duration(milliseconds: 20));
        }
        expect(backend.ofMethod('startScrollTexture').length, 1);
        expect(backend.ofMethod('stopScrollTexture'), isEmpty);

        InstrumentHaptics.instance.setScrollGlassHapticsEnabled(false);
        expect(backend.ofMethod('stopScrollTexture').length, 1);

        // Continued dragging after disabling emits zero new texture or transient calls.
        final callsAfterDisable = backend.calls.length;
        for (var i = 0; i < 4; i++) {
          now = now.add(const Duration(milliseconds: 20));
          await onGesture.moveBy(const Offset(0, -45));
          await tester.pump(const Duration(milliseconds: 20));
        }
        expect(backend.calls.sublist(callsAfterDisable), isEmpty);

        await onGesture.up();
        await tester.pump();
      },
    );

    testWidgets(
      'bottom overscroll stops active scrollTexture and plays suction ticks -> latch -> hollow 2-beat pop',
      (tester) async {
        final controller = ScrollController(initialScrollOffset: 2420.0);
        addTearDown(controller.dispose);

        await tester.pumpWidget(
          buildShell(
            ListView.builder(
              controller: controller,
              physics: const BouncingScrollPhysics(),
              itemExtent: 80,
              itemCount: 40,
              itemBuilder: (context, index) => Text('Row $index'),
            ),
          ),
        );

        // First drag slightly inside bounds so continuous scrollTexture starts.
        final gesture = await tester.startGesture(const Offset(200, 520));
        for (var i = 0; i < 4; i++) {
          now = now.add(const Duration(milliseconds: 20));
          await gesture.moveBy(const Offset(0, -35));
          await tester.pump(const Duration(milliseconds: 20));
        }
        expect(backend.ofMethod('startScrollTexture').length, 1);
        expect(backend.ofMethod('stopScrollTexture'), isEmpty);

        // Continue dragging past maxScrollExtent (2600px) deep into bottom
        // overscroll past the 120px vacuum arm distance.
        final overscrollStartIndex = backend.calls.length;
        for (var i = 0; i < 18; i++) {
          now = now.add(const Duration(milliseconds: 45));
          await gesture.moveBy(const Offset(0, -32));
          await tester.pump(const Duration(milliseconds: 45));
        }
        expect(
          controller.position.pixels - controller.position.maxScrollExtent,
          greaterThanOrEqualTo(InstrumentHaptics.bottomVacuumArmDistancePx),
        );

        final overscrollCalls = backend.calls.sublist(overscrollStartIndex);
        final stopIdx = overscrollCalls.indexWhere(
          (c) => c.method == 'stopScrollTexture',
        );
        expect(stopIdx, isNonNegative);

        // Zero continuous scroll texture buzz stacking once bottom overscroll engages.
        final afterStop = overscrollCalls.sublist(stopIdx + 1);
        expect(
          afterStop.where(
            (c) =>
                c.method == 'startScrollTexture' ||
                c.method == 'updateScrollTexture',
          ),
          isEmpty,
        );

        // Verify suction ticks descended in sharpness, followed by seal-break latch.
        final vacuumTransients = afterStop
            .where((c) => c.method == 'transient')
            .toList();
        expect(vacuumTransients.length, greaterThanOrEqualTo(2));
        for (final t in vacuumTransients) {
          expect(t.args['fallback'], isNull);
        }

        final latchCall = vacuumTransients.last;
        expect(latchCall.args['intensity'] as double, closeTo(0.18, 1e-6));
        expect(latchCall.args['sharpness'] as double, closeTo(0.36, 1e-6));

        final suctionTicks = vacuumTransients.sublist(
          0,
          vacuumTransients.length - 1,
        );
        expect(suctionTicks, isNotEmpty);
        for (var i = 1; i < suctionTicks.length; i++) {
          expect(
            suctionTicks[i].args['sharpness'] as double,
            lessThan(suctionTicks[i - 1].args['sharpness'] as double),
          );
          expect(
            suctionTicks[i].args['intensity'] as double,
            greaterThan(suctionTicks[i - 1].args['intensity'] as double),
          );
        }

        // Release -> exactly one hollow 2-beat vacuum pop pattern.
        final releaseStartIndex = backend.calls.length;
        await gesture.up();
        await tester.pumpAndSettle();

        final releaseCalls = backend.calls.sublist(releaseStartIndex);
        final pops = releaseCalls.where((c) => c.method == 'pattern').toList();
        expect(pops.length, 1);
        expect(pops.single.args['fallback'], isNull);
        final events = pops.single.args['events'] as List<Object?>;
        expect(events.length, 2);
        final beat1 = events[0] as Map<String, Object?>;
        final beat2 = events[1] as Map<String, Object?>;
        expect(beat1['time'] as double, closeTo(0.0, 1e-6));
        expect(beat1['intensity'] as double, closeTo(0.085, 1e-6));
        expect(beat1['sharpness'] as double, closeTo(0.28, 1e-6));
        expect(beat2['time'] as double, closeTo(0.042, 1e-6));
        expect(beat2['intensity'] as double, closeTo(0.050, 1e-6));
        expect(beat2['sharpness'] as double, closeTo(0.18, 1e-6));
      },
    );

    testWidgets(
      'top InstrumentRefreshIndicator pull-to-refresh emits zero bottom vacuum cues',
      (tester) async {
        var refreshCalls = 0;
        await tester.pumpWidget(
          buildShell(
            InstrumentRefreshIndicator(
              onRefresh: () async {
                refreshCalls += 1;
              },
              child: buildVerticalList(
                physics: InstrumentRefreshIndicator.scrollPhysics,
              ),
            ),
          ),
        );

        final gesture = await tester.startGesture(const Offset(200, 120));
        for (var i = 0; i < 16; i++) {
          now = now.add(const Duration(milliseconds: 45));
          await gesture.moveBy(const Offset(0, 35));
          await tester.pump(const Duration(milliseconds: 45));
        }
        await gesture.up();
        await tester.pumpAndSettle();

        expect(refreshCalls, 1);

        // Zero bottom vacuum pops (pattern calls).
        expect(backend.ofMethod('pattern'), isEmpty);

        // Zero bottom vacuum muffled latches or retreat exhales (fallback == null).
        final noFallbackTransients = backend
            .ofMethod('transient')
            .where((c) => c.args['fallback'] == null)
            .toList();
        expect(
          noFallbackTransients.where(
            (c) =>
                (c.args['intensity'] as double) == 0.18 &&
                (c.args['sharpness'] as double) == 0.36,
          ),
          isEmpty,
        );
        expect(
          noFallbackTransients.where(
            (c) =>
                (c.args['intensity'] as double) == 0.045 &&
                (c.args['sharpness'] as double) == 0.24,
          ),
          isEmpty,
        );

        // Top refresh tension ticks (with fallback != null) worked normally.
        expect(
          backend
              .ofMethod('transient')
              .where((c) => c.args['fallback'] != null),
          isNotEmpty,
        );
      },
    );
  });
}
