import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:workout_app/config/theme/instrument_theme.dart';
import 'package:workout_app/providers/app_parallax_mode_provider.dart';
import 'package:workout_app/services/instrument_parallax.dart';
import 'package:workout_app/widgets/instrument_surface.dart';
import 'package:workout_app/widgets/parallax_depth_child.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    InstrumentParallax.instance.resetForTest();
  });

  tearDown(() {
    InstrumentParallax.instance.resetForTest();
  });

  group('InstrumentParallax signal conditioning', () {
    test('first sample establishes neutral baseline at zero', () {
      final svc = InstrumentParallax.instance;
      final out = svc.processSample(
        rollRad: 0.25,
        pitchRad: 0.80,
        dtSeconds: 1 / 60,
      );
      expect(out, Offset.zero);
    });

    test('micro tremor inside deadzone remains zero', () {
      final svc = InstrumentParallax.instance;
      // Establish baseline at arbitrary 45° posture
      svc.processSample(rollRad: 0.1, pitchRad: 0.785, dtSeconds: 1 / 60);

      // Jitter < 1.2° (~0.021 rad)
      for (var i = 0; i < 30; i++) {
        final wobble = (i.isEven ? 0.01 : -0.01);
        final out = svc.processSample(
          rollRad: 0.1 + wobble,
          pitchRad: 0.785 + wobble,
          dtSeconds: 1 / 60,
        );
        expect(out, Offset.zero);
      }
    });

    test('large tilt angles clamp strictly within [-1, 1]', () {
      final svc = InstrumentParallax.instance;
      svc.processSample(rollRad: 0.0, pitchRad: 0.0, dtSeconds: 1 / 60);

      Offset last = Offset.zero;
      for (var i = 0; i < 40; i++) {
        last = svc.processSample(
          rollRad: 1.2,
          pitchRad: -1.4,
          dtSeconds: 0.05,
        );
      }
      expect(last.dx, lessThanOrEqualTo(1.0));
      expect(last.dx, greaterThan(0.8));
      expect(last.dy, greaterThanOrEqualTo(-1.0));
      expect(last.dy, lessThan(-0.8));
    });

    test('adaptive neutral baseline converges steady posture back to zero', () {
      final svc = InstrumentParallax.instance;
      svc.processSample(rollRad: 0.0, pitchRad: 0.0, dtSeconds: 1 / 60);

      // Hold a steady 10° tilt for ~30 simulated seconds (tau = 5s)
      Offset last = Offset.zero;
      for (var i = 0; i < 200; i++) {
        last = svc.processSample(
          rollRad: 0.175,
          pitchRad: 0.0,
          dtSeconds: 0.15,
        );
      }
      expect(last.dx.abs(), lessThan(0.05));
    });
  });

  group('InstrumentParallax gating & intentional liveExecution policy', () {
    test('mode off disables streaming and resets tilt to zero', () {
      final svc = InstrumentParallax.instance;
      svc.processSample(rollRad: 0.0, pitchRad: 0.0, dtSeconds: 1 / 60);
      svc.processSample(rollRad: 0.25, pitchRad: 0.25, dtSeconds: 0.1);
      expect(svc.tilt.value, isNot(Offset.zero));

      svc.setMode(AppParallaxMode.off);
      expect(svc.shouldStream, isFalse);
      expect(svc.isEffectActive, isFalse);
      expect(svc.isThreeDimensionalActive, isFalse);
      expect(svc.tilt.value, Offset.zero);
    });

    test('subtle mode enables effect but disables 3D tilt', () {
      final svc = InstrumentParallax.instance;
      svc.setMode(AppParallaxMode.subtle);
      expect(svc.isEffectActive, isTrue);
      expect(svc.isThreeDimensionalActive, isFalse);
    });

    test('background lifecycle pauses streaming and resets tilt', () {
      final svc = InstrumentParallax.instance;
      svc.processSample(rollRad: 0.0, pitchRad: 0.0, dtSeconds: 1 / 60);
      svc.processSample(rollRad: 0.25, pitchRad: 0.0, dtSeconds: 0.1);

      svc.setLifecycleState(AppLifecycleState.paused);
      expect(svc.shouldStream, isFalse);
      expect(svc.tilt.value, Offset.zero);

      svc.setLifecycleState(AppLifecycleState.resumed);
      expect(svc.shouldStream, isTrue);
    });

    test('reduced motion stops streaming and keeps tilt zero', () {
      final svc = InstrumentParallax.instance;
      svc.syncEnvironment(reducedMotion: true);
      expect(svc.shouldStream, isFalse);
      expect(svc.isEffectActive, isFalse);
      expect(
        svc.processSample(rollRad: 0.4, pitchRad: 0.4, dtSeconds: 0.1),
        Offset.zero,
      );
    });

    test('intentional liveExecution override keeps parallax active', () {
      final svc = InstrumentParallax.instance;
      svc.syncEnvironment(reducedMotion: false, isLiveExecution: true);
      expect(svc.isLiveExecution, isTrue);
      expect(svc.shouldStream, isTrue);
      expect(svc.isEffectActive, isTrue);
      expect(svc.isThreeDimensionalActive, isTrue);

      svc.processSample(rollRad: 0.0, pitchRad: 0.0, dtSeconds: 1 / 60);
      final out = svc.processSample(
        rollRad: 0.25,
        pitchRad: 0.0,
        dtSeconds: 0.1,
      );
      expect(out.dx, greaterThan(0.0));
    });
  });

  group('AppParallaxModeController persistence', () {
    test('defaults to instrument and persists changes', () async {
      final initial = await AppParallaxModeController.loadInitialMode();
      expect(initial, AppParallaxMode.instrument);

      final controller = AppParallaxModeController(initialMode: initial);
      await controller.setMode(AppParallaxMode.subtle);
      expect(controller.state, AppParallaxMode.subtle);
      expect(InstrumentParallax.instance.mode, AppParallaxMode.subtle);

      final reloaded = await AppParallaxModeController.loadInitialMode();
      expect(reloaded, AppParallaxMode.subtle);

      await controller.setMode(AppParallaxMode.off);
      expect(
        await AppParallaxModeController.loadInitialMode(),
        AppParallaxMode.off,
      );
    });
  });

  group('Skeuomorphic glass cards & ParallaxDepthChild', () {
    Widget wrapApp(
      Widget child, {
      bool disableAnimations = false,
      ThemeData? theme,
    }) {
      return MaterialApp(
        theme: theme ??
            ThemeData.dark().copyWith(extensions: const [InstrumentTheme.dark]),
        home: MediaQuery(
          data: MediaQueryData(
            size: const Size(320, 700),
            disableAnimations: disableAnimations,
            textScaler: const TextScaler.linear(2.0),
          ),
          child: Scaffold(body: Center(child: child)),
        ),
      );
    }

    test('InstrumentTheme enables thin specular bevel rim defaults', () {
      expect(InstrumentTheme.dark.surfaceBorderWidth, greaterThan(0.0));
      expect(InstrumentTheme.light.surfaceBorderWidth, greaterThan(0.0));
    });

    testWidgets(
      'GlassTier.card and GlassTier.hero apply 3D tilt, radial glare, and inner depth shift in instrument mode',
      (tester) async {
        InstrumentParallax.instance.setMode(AppParallaxMode.instrument);
        InstrumentParallax.instance.debugOverrideTilt(const Offset(0.8, -0.6));

        await tester.pumpWidget(
          wrapApp(
            Column(
              mainAxisSize: MainAxisSize.min,
              children: const [
                SizedBox(
                  width: 280,
                  height: 100,
                  child: InstrumentSurface(
                    key: ValueKey('hero_card'),
                    tier: GlassTier.hero,
                    child: ParallaxDepthChild(
                      key: ValueKey('hero_depth'),
                      depth: 1.0,
                      child: Text('Hero'),
                    ),
                  ),
                ),
                SizedBox(height: 12),
                SizedBox(
                  width: 280,
                  height: 80,
                  child: InstrumentSurface(
                    key: ValueKey('list_card'),
                    tier: GlassTier.card,
                    child: Text('Card'),
                  ),
                ),
              ],
            ),
          ),
        );
        await tester.pump();

        expect(tester.takeException(), isNull);

        // World-space sheen layer replaces static synchronized spotlight boxes.
        expect(
          find.byKey(const ValueKey('_instrument_surface_sheen')),
          findsNWidgets(2),
        );

        // Hero & card both receive perspective transforms in instrument mode.
        final heroTransforms = tester.widgetList<Transform>(
          find.descendant(
            of: find.byKey(const ValueKey('hero_card')),
            matching: find.byType(Transform),
          ),
        );
        expect(heroTransforms, isNotEmpty);

        final cardTransforms = tester.widgetList<Transform>(
          find.descendant(
            of: find.byKey(const ValueKey('list_card')),
            matching: find.byType(Transform),
          ),
        );
        expect(cardTransforms, isNotEmpty);

        // Inner ParallaxDepthChild counter-shifts within [-3, 3].
        final depthTransform = tester.widget<Transform>(
          find.descendant(
            of: find.byKey(const ValueKey('hero_depth')),
            matching: find.byType(Transform),
          ),
        );
        final tx = depthTransform.transform.getTranslation().x;
        final ty = depthTransform.transform.getTranslation().y;
        expect(tx, lessThan(0));
        expect(ty, greaterThan(0));
        expect(tx.abs(), lessThanOrEqualTo(3.0));
        expect(ty.abs(), lessThanOrEqualTo(3.0));
      },
    );

    testWidgets(
      'subtle mode and reducedMotion suppress 3D transforms and inner depth shift',
      (tester) async {
        InstrumentParallax.instance.setMode(AppParallaxMode.subtle);
        InstrumentParallax.instance.debugOverrideTilt(const Offset(0.9, 0.9));

        await tester.pumpWidget(
          wrapApp(
            const SizedBox(
              width: 260,
              height: 100,
              child: InstrumentSurface(
                key: ValueKey('subtle_hero'),
                tier: GlassTier.hero,
                child: ParallaxDepthChild(
                  key: ValueKey('subtle_depth'),
                  child: Text('Subtle'),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('subtle_hero')),
            matching: find.byType(Transform),
          ),
          findsNothing,
        );

        InstrumentParallax.instance.setMode(AppParallaxMode.instrument);
        await tester.pumpWidget(
          wrapApp(
            const SizedBox(
              width: 260,
              height: 100,
              child: InstrumentSurface(
                key: ValueKey('rm_hero'),
                tier: GlassTier.hero,
                child: ParallaxDepthChild(child: Text('RM')),
              ),
            ),
            disableAnimations: true,
          ),
        );
        await tester.pump();
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('rm_hero')),
            matching: find.byType(Transform),
          ),
          findsNothing,
        );
      },
    );

    testWidgets(
      'passive touch-press tilts card and still delivers onTap callback',
      (tester) async {
        InstrumentParallax.instance.setMode(AppParallaxMode.instrument);
        InstrumentParallax.instance.debugOverrideTilt(Offset.zero);
        var tapped = false;

        await tester.pumpWidget(
          wrapApp(
            SizedBox(
              width: 260,
              height: 100,
              child: InstrumentSurface(
                key: const ValueKey('press_card'),
                tier: GlassTier.hero,
                onTap: () => tapped = true,
                child: const Center(child: Text('Tap me')),
              ),
            ),
          ),
        );
        await tester.pump();

        final center = tester.getCenter(find.byKey(const ValueKey('press_card')));
        final gesture = await tester.startGesture(center + const Offset(100, 30));
        await tester.pump();

        // While pressing near bottom-right corner, a transform should be active.
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('press_card')),
            matching: find.byType(Transform),
          ),
          findsOneWidget,
        );

        await gesture.up();
        await tester.pumpAndSettle();
        expect(tapped, isTrue);
      },
    );

    testWidgets(
      'GlassTier.chrome orb crossing zero tilt mid-tap still delivers onTap',
      (tester) async {
        InstrumentParallax.instance.setMode(AppParallaxMode.instrument);
        InstrumentParallax.instance.debugOverrideTilt(Offset.zero);
        var tapped = false;

        await tester.pumpWidget(
          wrapApp(
            InstrumentSurface(
              key: const ValueKey('chrome_orb'),
              tier: GlassTier.chrome,
              isCircular: true,
              width: 48,
              height: 48,
              onTap: () => tapped = true,
              child: const Center(child: Icon(Icons.arrow_back)),
            ),
          ),
        );
        await tester.pump();

        final center = tester.getCenter(find.byKey(const ValueKey('chrome_orb')));
        final gesture = await tester.startGesture(center);
        await tester.pump();

        // Simulate micro-movement crossing zero <-> non-zero mid-tap.
        InstrumentParallax.instance.debugOverrideTilt(const Offset(0.9, -0.9));
        await tester.pump();
        InstrumentParallax.instance.debugOverrideTilt(Offset.zero);
        await tester.pump();
        InstrumentParallax.instance.debugOverrideTilt(const Offset(-0.9, 0.9));
        await tester.pump();

        await gesture.up();
        await tester.pumpAndSettle();
        expect(tapped, isTrue);
      },
    );

    testWidgets(
      'tilting GlassTier.card keeps inner edge buttons hit-testable',
      (tester) async {
        InstrumentParallax.instance.setMode(AppParallaxMode.instrument);
        InstrumentParallax.instance.debugOverrideTilt(Offset.zero);
        var innerTapped = false;

        await tester.pumpWidget(
          wrapApp(
            SizedBox(
              width: 280,
              height: 120,
              child: InstrumentSurface(
                key: const ValueKey('tilted_card'),
                tier: GlassTier.card,
                child: Align(
                  alignment: Alignment.topRight,
                  child: SizedBox(
                    width: 48,
                    height: 48,
                    child: InkWell(
                      key: const ValueKey('inner_edge_btn'),
                      onTap: () => innerTapped = true,
                      child: const Center(child: Icon(Icons.settings)),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();

        // Capture the stable layout rect before applying extreme tilt.
        final layoutRect = tester.getRect(
          find.byKey(const ValueKey('inner_edge_btn')),
        );
        InstrumentParallax.instance.debugOverrideTilt(const Offset(0.95, 0.95));
        await tester.pump();

        // Tap right inside the edge of the layout hit box while device tilt swings.
        final gesture = await tester.startGesture(
          Offset(layoutRect.right - 2, layoutRect.top + 2),
        );
        await tester.pump();
        InstrumentParallax.instance.debugOverrideTilt(const Offset(-0.95, -0.95));
        await tester.pump();
        await gesture.up();
        await tester.pumpAndSettle();
        expect(innerTapped, isTrue);
      },
    );
  });
}
