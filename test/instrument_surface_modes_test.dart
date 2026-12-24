import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:workout_app/config/theme/app_theme.dart';
import 'package:workout_app/providers/app_surface_mode_provider.dart';
import 'package:workout_app/services/instrument_parallax.dart';
import 'package:workout_app/widgets/instrument_surface.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const fillKey = ValueKey('_instrument_surface_fill');
  const sheenKey = ValueKey('_instrument_surface_sheen');
  const blurKey = ValueKey('_instrument_surface_blur');

  Finder rimInside(Finder root) => find.descendant(
    of: root,
    matching: find.byWidgetPredicate(
      (widget) => widget is CustomPaint && widget.foregroundPainter != null,
    ),
  );

  Finder rimAbsentCheck(Finder root) => find.descendant(
    of: root,
    matching: find.byWidgetPredicate(
      (widget) => widget is CustomPaint && widget.foregroundPainter == null,
    ),
  );

  Finder shadowBoxInside(Finder root) => find.descendant(
    of: root,
    matching: find.byWidgetPredicate((widget) {
      if (widget is! DecoratedBox) return false;
      final dec = widget.decoration;
      return dec is BoxDecoration &&
          dec.boxShadow != null &&
          dec.boxShadow!.isNotEmpty;
    }),
  );

  Finder nonIdentityTransformInside(Finder root) => find.descendant(
    of: root,
    matching: find.byWidgetPredicate(
      (widget) =>
          widget is Transform && !widget.transform.isIdentity(),
    ),
  );

  Widget wrapApp(Widget child, {bool disableAnimations = false}) {
    return MaterialApp(
      theme: AppTheme.darkTheme(),
      builder: (context, appChild) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          disableAnimations: disableAnimations,
        ),
        child: appChild!,
      ),
      home: Scaffold(
        body: Center(child: child),
      ),
    );
  }

  setUp(() {
    InstrumentSurfaceStyle.instance.setMode(AppSurfaceMode.glass);
    InstrumentParallax.instance.resetForTest();
  });

  tearDown(() {
    InstrumentSurfaceStyle.instance.setMode(AppSurfaceMode.glass);
    InstrumentParallax.instance.resetForTest();
  });

  group('InstrumentSurface modes', () {
    testWidgets(
      'glass baseline intact on GlassTier.card and GlassTier.hero',
      (tester) async {
        const heroKey = ValueKey('hero');
        const cardKey = ValueKey('card');

        await tester.pumpWidget(
          wrapApp(
            const Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                InstrumentSurface(
                  key: heroKey,
                  tier: GlassTier.hero,
                  width: 240,
                  height: 96,
                  padding: EdgeInsets.all(16),
                  child: Text('Hero'),
                ),
                SizedBox(height: 12),
                InstrumentSurface(
                  key: cardKey,
                  tier: GlassTier.card,
                  width: 240,
                  height: 96,
                  padding: EdgeInsets.all(16),
                  child: Text('Card'),
                ),
              ],
            ),
          ),
        );
        await tester.pump();

        for (final key in [heroKey, cardKey]) {
          final root = find.byKey(key);
          expect(
            find.descendant(of: root, matching: find.byKey(fillKey)),
            findsOneWidget,
          );
          expect(
            find.descendant(of: root, matching: find.byKey(sheenKey)),
            findsOneWidget,
          );
          expect(rimInside(root), findsOneWidget);
        }
      },
    );

    testWidgets(
      'veil uses ultra-thin borderless tint without blur or shadow while keeping 3D parallax and onTap',
      (tester) async {
        InstrumentSurfaceStyle.instance.setMode(AppSurfaceMode.veil);
        InstrumentParallax.instance.setMode(AppParallaxMode.instrument);
        InstrumentParallax.instance.debugOverrideTilt(const Offset(0.8, -0.6));

        var cardTapped = false;
        var heroTapped = false;
        const heroKey = ValueKey('hero');
        const cardKey = ValueKey('card');

        await tester.pumpWidget(
          wrapApp(
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                InstrumentSurface(
                  key: heroKey,
                  tier: GlassTier.hero,
                  width: 240,
                  height: 96,
                  padding: const EdgeInsets.all(16),
                  onTap: () => heroTapped = true,
                  child: const Text('Hero Veil'),
                ),
                const SizedBox(height: 12),
                InstrumentSurface(
                  key: cardKey,
                  tier: GlassTier.card,
                  width: 240,
                  height: 96,
                  padding: const EdgeInsets.all(16),
                  onTap: () => cardTapped = true,
                  child: const Text('Card Veil'),
                ),
              ],
            ),
          ),
        );
        await tester.pump();

        for (final key in [heroKey, cardKey]) {
          final root = find.byKey(key);
          final fillFinder = find.descendant(
            of: root,
            matching: find.byKey(fillKey),
          );
          expect(fillFinder, findsOneWidget);
          final decoratedBox = tester.widget<DecoratedBox>(
            find.descendant(
              of: fillFinder,
              matching: find.byType(DecoratedBox),
            ),
          );
          final gradient =
              (decoratedBox.decoration as BoxDecoration).gradient!
                  as LinearGradient;
          for (final color in gradient.colors) {
            expect(color.a, closeTo(0.08, 0.005));
          }

          expect(
            find.descendant(of: root, matching: find.byKey(sheenKey)),
            findsOneWidget,
          );
          expect(
            find.descendant(of: root, matching: find.byKey(blurKey)),
            findsNothing,
          );
          expect(rimInside(root), findsNothing);
          expect(nonIdentityTransformInside(root), findsOneWidget);
          expect(shadowBoxInside(root), findsNothing);
        }

        await tester.tap(find.text('Hero Veil'));
        await tester.tap(find.text('Card Veil'));
        await tester.pump();
        expect(heroTapped, isTrue);
        expect(cardTapped, isTrue);
      },
    );

    testWidgets(
      'ghost skips fill, sheen, blur, and rim while preserving content, onTap, and restores glass with zero layout jump',
      (tester) async {
        InstrumentSurfaceStyle.instance.setMode(AppSurfaceMode.ghost);

        var heroTapped = false;
        var cardTapped = false;
        const heroKey = ValueKey('hero');
        const cardKey = ValueKey('card');

        await tester.pumpWidget(
          wrapApp(
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                InstrumentSurface(
                  key: heroKey,
                  tier: GlassTier.hero,
                  width: 240,
                  padding: const EdgeInsets.all(16),
                  onTap: () => heroTapped = true,
                  child: const Text('Hero Ghost'),
                ),
                const SizedBox(height: 12),
                InstrumentSurface(
                  key: cardKey,
                  tier: GlassTier.card,
                  width: 240,
                  padding: const EdgeInsets.all(16),
                  onTap: () => cardTapped = true,
                  child: const Text('Card Ghost'),
                ),
              ],
            ),
          ),
        );
        await tester.pump();

        expect(find.text('Hero Ghost'), findsOneWidget);
        expect(find.text('Card Ghost'), findsOneWidget);

        final ghostHeroSize = tester.getSize(find.byKey(heroKey));
        final ghostCardSize = tester.getSize(find.byKey(cardKey));

        for (final key in [heroKey, cardKey]) {
          final root = find.byKey(key);
          expect(
            find.descendant(of: root, matching: find.byKey(fillKey)),
            findsNothing,
          );
          expect(
            find.descendant(of: root, matching: find.byKey(sheenKey)),
            findsNothing,
          );
          expect(
            find.descendant(of: root, matching: find.byKey(blurKey)),
            findsNothing,
          );
          expect(rimInside(root), findsNothing);
        }

        await tester.tap(find.text('Hero Ghost'));
        await tester.tap(find.text('Card Ghost'));
        await tester.pump();
        expect(heroTapped, isTrue);
        expect(cardTapped, isTrue);

        // Instant rollback to glass restores all layers with identical size.
        InstrumentSurfaceStyle.instance.setMode(AppSurfaceMode.glass);
        await tester.pump();

        expect(tester.getSize(find.byKey(heroKey)), equals(ghostHeroSize));
        expect(tester.getSize(find.byKey(cardKey)), equals(ghostCardSize));

        for (final key in [heroKey, cardKey]) {
          final root = find.byKey(key);
          expect(
            find.descendant(of: root, matching: find.byKey(fillKey)),
            findsOneWidget,
          );
          expect(
            find.descendant(of: root, matching: find.byKey(sheenKey)),
            findsOneWidget,
          );
          expect(rimInside(root), findsOneWidget);
        }
      },
    );

    testWidgets(
      'chrome obeys ghost and reactiveGhost while modal remains protected full glass',
      (tester) async {
        const chromeKey = ValueKey('chrome');
        const modalKey = ValueKey('modal');

        for (final mode in [
          AppSurfaceMode.ghost,
          AppSurfaceMode.reactiveGhost,
        ]) {
          InstrumentSurfaceStyle.instance.setMode(mode);

          await tester.pumpWidget(
            wrapApp(
              const Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  InstrumentSurface(
                    key: chromeKey,
                    tier: GlassTier.chrome,
                    width: 240,
                    height: 56,
                    child: Text('Chrome'),
                  ),
                  SizedBox(height: 12),
                  InstrumentSurface(
                    key: modalKey,
                    tier: GlassTier.modal,
                    width: 240,
                    height: 120,
                    child: Text('Modal'),
                  ),
                ],
              ),
            ),
          );
          await tester.pump();

          // Chrome obeys ghost / reactiveGhost at rest.
          final chromeRoot = find.byKey(chromeKey);
          expect(
            find.descendant(of: chromeRoot, matching: find.byKey(fillKey)),
            findsNothing,
            reason: 'fill should be hidden on chrome in $mode',
          );
          expect(
            find.descendant(of: chromeRoot, matching: find.byKey(sheenKey)),
            findsNothing,
            reason: 'sheen should be hidden on chrome in $mode',
          );
          expect(
            find.descendant(of: chromeRoot, matching: find.byKey(blurKey)),
            findsNothing,
            reason: 'blur should be hidden on chrome in $mode',
          );
          expect(
            rimInside(chromeRoot),
            findsNothing,
            reason: 'rim foregroundPainter should be null on chrome in $mode',
          );
          expect(
            rimAbsentCheck(chromeRoot),
            findsOneWidget,
            reason:
                'CustomPaint stays mounted with null foregroundPainter on chrome in $mode',
          );

          // Modal remains protected full glass.
          final modalRoot = find.byKey(modalKey);
          expect(
            find.descendant(of: modalRoot, matching: find.byKey(fillKey)),
            findsOneWidget,
            reason: 'fill missing on modal in $mode',
          );
          expect(
            find.descendant(of: modalRoot, matching: find.byKey(sheenKey)),
            findsOneWidget,
            reason: 'sheen missing on modal in $mode',
          );
          expect(
            find.descendant(of: modalRoot, matching: find.byKey(blurKey)),
            findsOneWidget,
            reason: 'blur missing on modal in $mode',
          );
          expect(
            rimInside(modalRoot),
            findsOneWidget,
            reason: 'rim missing on modal in $mode',
          );
        }
      },
    );

    testWidgets(
      'very first tap on InstrumentSurface.onTap and nested InkWell fires immediately in reactiveGhost',
      (tester) async {
        InstrumentSurfaceStyle.instance.setMode(AppSurfaceMode.reactiveGhost);
        var surfaceTaps = 0;
        var nestedInkWellTaps = 0;
        const surfaceKey = ValueKey('first_tap_surface');
        const nestedKey = ValueKey('first_tap_nested');

        await tester.pumpWidget(
          wrapApp(
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                InstrumentSurface(
                  key: surfaceKey,
                  tier: GlassTier.card,
                  width: 240,
                  height: 72,
                  padding: const EdgeInsets.all(16),
                  onTap: () => surfaceTaps++,
                  child: const Text('Direct Surface Tap'),
                ),
                const SizedBox(height: 12),
                InstrumentSurface(
                  key: nestedKey,
                  tier: GlassTier.card,
                  width: 240,
                  height: 72,
                  child: Material(
                    color: Colors.transparent,
                    child: InkWell(
                      onTap: () => nestedInkWellTaps++,
                      child: const Center(child: Text('Nested InkWell Tap')),
                    ),
                  ),
                ),
              ],
            ),
            disableAnimations: false,
          ),
        );
        await tester.pump();

        // Tap immediately on the very first interaction without any warmup tap.
        await tester.tap(find.text('Direct Surface Tap'));
        await tester.pump();
        expect(surfaceTaps, 1);

        await tester.tap(find.text('Nested InkWell Tap'));
        await tester.pump();
        expect(nestedInkWellTaps, 1);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'reactiveGhost hides at rest, animates in on press, fades out on release',
      (tester) async {
        InstrumentSurfaceStyle.instance.setMode(AppSurfaceMode.reactiveGhost);
        const cardKey = ValueKey('reactive_card');

        await tester.pumpWidget(
          wrapApp(
            const InstrumentSurface(
              key: cardKey,
              tier: GlassTier.card,
              width: 240,
              height: 96,
              padding: EdgeInsets.all(16),
              child: Text('Reactive Card'),
            ),
          ),
        );
        await tester.pump();

        final root = find.byKey(cardKey);
        expect(
          find.descendant(of: root, matching: find.byKey(fillKey)),
          findsNothing,
        );
        expect(
          find.descendant(of: root, matching: find.byKey(sheenKey)),
          findsNothing,
        );
        expect(rimInside(root), findsNothing);

        final gesture = await tester.startGesture(tester.getCenter(root));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 120));

        expect(
          find.descendant(of: root, matching: find.byKey(fillKey)),
          findsOneWidget,
        );
        expect(
          find.descendant(of: root, matching: find.byKey(sheenKey)),
          findsOneWidget,
        );
        expect(rimInside(root), findsOneWidget);

        await gesture.up();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 260));

        expect(
          find.descendant(of: root, matching: find.byKey(fillKey)),
          findsNothing,
        );
        expect(
          find.descendant(of: root, matching: find.byKey(sheenKey)),
          findsNothing,
        );
        expect(rimInside(root), findsNothing);
      },
    );

    testWidgets(
      'reactiveGhost cancels reveal and fades out on vertical scroll slop',
      (tester) async {
        InstrumentSurfaceStyle.instance.setMode(AppSurfaceMode.reactiveGhost);
        const cardKey = ValueKey('reactive_scroll_card');

        await tester.pumpWidget(
          wrapApp(
            const InstrumentSurface(
              key: cardKey,
              tier: GlassTier.card,
              width: 240,
              height: 96,
              padding: EdgeInsets.all(16),
              child: Text('Scrollable Card'),
            ),
          ),
        );
        await tester.pump();

        final root = find.byKey(cardKey);
        final gesture = await tester.startGesture(tester.getCenter(root));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 120));

        expect(
          find.descendant(of: root, matching: find.byKey(fillKey)),
          findsOneWidget,
        );
        expect(
          find.descendant(of: root, matching: find.byKey(sheenKey)),
          findsOneWidget,
        );
        expect(rimInside(root), findsOneWidget);

        // Exceed kTouchSlop vertically -> triggers cancel & conceal.
        await gesture.moveBy(const Offset(0, -40));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 260));

        expect(
          find.descendant(of: root, matching: find.byKey(fillKey)),
          findsNothing,
        );
        expect(
          find.descendant(of: root, matching: find.byKey(sheenKey)),
          findsNothing,
        );
        expect(rimInside(root), findsNothing);

        await gesture.up();
        await tester.pump();
      },
    );

    testWidgets(
      'reactiveGhost snaps instantaneously when disableAnimations is true',
      (tester) async {
        InstrumentSurfaceStyle.instance.setMode(AppSurfaceMode.reactiveGhost);
        const cardKey = ValueKey('reactive_reduced_motion');

        await tester.pumpWidget(
          wrapApp(
            const InstrumentSurface(
              key: cardKey,
              tier: GlassTier.card,
              width: 240,
              height: 96,
              padding: EdgeInsets.all(16),
              child: Text('Instant Snap Card'),
            ),
            disableAnimations: true,
          ),
        );
        await tester.pump();

        final root = find.byKey(cardKey);
        expect(
          find.descendant(of: root, matching: find.byKey(fillKey)),
          findsNothing,
        );
        expect(
          find.descendant(of: root, matching: find.byKey(sheenKey)),
          findsNothing,
        );
        expect(rimInside(root), findsNothing);

        final gesture = await tester.startGesture(tester.getCenter(root));
        await tester.pump();

        expect(
          find.descendant(of: root, matching: find.byKey(fillKey)),
          findsOneWidget,
        );
        expect(
          find.descendant(of: root, matching: find.byKey(sheenKey)),
          findsOneWidget,
        );
        expect(rimInside(root), findsOneWidget);

        await gesture.up();
        await tester.pump();

        expect(
          find.descendant(of: root, matching: find.byKey(fillKey)),
          findsNothing,
        );
        expect(
          find.descendant(of: root, matching: find.byKey(sheenKey)),
          findsNothing,
        );
        expect(rimInside(root), findsNothing);
      },
    );
  });
}
