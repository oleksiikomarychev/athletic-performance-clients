import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:workout_app/config/theme/instrument_motion.dart';
import 'package:workout_app/config/theme/instrument_theme.dart';
import 'package:workout_app/providers/ambient_environment_provider.dart';
import 'package:workout_app/widgets/ambient_scaffold_shell.dart';
import 'package:workout_app/widgets/instrument_modal.dart';
import 'package:workout_app/widgets/interface_maker_sheet.dart';
import 'package:workout_app/widgets/spring_motion.dart';

Widget _wrap({
  required Widget child,
  bool disableAnimations = false,
  TrainingEnvironmentData? environment,
}) {
  Widget body = child;
  if (environment != null) {
    body = GlobalAmbientStage(
      child: AmbientScaffoldShell(environment: environment, body: body),
    );
  }
  return MaterialApp(
    theme: ThemeData.dark().copyWith(
      extensions: const [InstrumentTheme.dark],
    ),
    builder: (context, inner) => MediaQuery(
      data: MediaQuery.of(context).copyWith(
        disableAnimations: disableAnimations,
      ),
      child: inner!,
    ),
    home: Scaffold(body: Center(child: body)),
  );
}

void main() {
  group('InstrumentMotion & SpringCurve', () {
    test('SpringCurve satisfies Curve endpoints and clamped bounds', () {
      for (final curve in [
        InstrumentMotion.snappyCurve,
        InstrumentMotion.snappyClampedCurve,
        InstrumentMotion.sheetCurve,
        InstrumentMotion.sheetFadeCurve,
        InstrumentMotion.routeCurve,
      ]) {
        expect(curve.transform(0.0), equals(0.0));
        expect(curve.transform(1.0), equals(1.0));
      }

      // Clamped and critically-damped curves never overshoot [0, 1].
      for (var i = 0; i <= 100; i++) {
        final t = i / 100.0;
        for (final clamped in [
          InstrumentMotion.snappyClampedCurve,
          InstrumentMotion.sheetFadeCurve,
          InstrumentMotion.routeCurve,
        ]) {
          final v = clamped.transform(t);
          expect(v, inInclusiveRange(0.0, 1.0));
        }
      }
    });

    testWidgets(
      'shouldAnimate respects disableAnimations and liveExecution suppression',
      (tester) async {
        bool? normalAllowed;
        bool? reducedAllowed;
        bool? liveAllowed;
        bool? liveSuppressed;

        await tester.pumpWidget(
          _wrap(
            child: Builder(
              builder: (context) {
                normalAllowed = InstrumentMotion.shouldAnimate(
                  context,
                  suppressInLiveExecution: true,
                );
                return const SizedBox.shrink();
              },
            ),
          ),
        );
        expect(normalAllowed, isTrue);

        await tester.pumpWidget(
          _wrap(
            disableAnimations: true,
            child: Builder(
              builder: (context) {
                reducedAllowed = InstrumentMotion.shouldAnimate(context);
                return const SizedBox.shrink();
              },
            ),
          ),
        );
        expect(reducedAllowed, isFalse);

        const liveEnv = TrainingEnvironmentData(
          state: TrainingEnvironmentState.liveExecution,
          badgeLabel: 'LIVE',
          tacticalBriefing: 'Live',
          carrotSnarkBriefing: 'Live',
        );
        await tester.pumpWidget(
          _wrap(
            environment: liveEnv,
            child: Builder(
              builder: (context) {
                liveAllowed = InstrumentMotion.shouldAnimate(
                  context,
                  suppressInLiveExecution: false,
                );
                liveSuppressed = InstrumentMotion.shouldAnimate(
                  context,
                  suppressInLiveExecution: true,
                );
                return const SizedBox.shrink();
              },
            ),
          ),
        );
        await tester.pump();
        expect(liveAllowed, isTrue);
        expect(liveSuppressed, isFalse);
      },
    );
  });

  group('SpringPressable & shared hubs', () {
    testWidgets('SpringPressable scales on pointer down and rebounds on up', (
      tester,
    ) async {
      await tester.pumpWidget(
        _wrap(
          child: const SpringPressable(
            child: ColoredBox(
              color: Colors.transparent,
              child: SizedBox(
                key: ValueKey('pressable_box'),
                width: 120,
                height: 48,
              ),
            ),
          ),
        ),
      );

      final gesture = await tester.startGesture(
        tester.getCenter(find.byKey(const ValueKey('pressable_box'))),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      final pressedTransform = tester.widget<Transform>(
        find.ancestor(
          of: find.byKey(const ValueKey('pressable_box')),
          matching: find.byType(Transform),
        ),
      );
      // Transform.scale sets X/Y diagonal entries [0] and [5] to `scale` (Z stays 1.0).
      expect(pressedTransform.transform.storage[0], lessThan(1.0));
      expect(pressedTransform.transform.storage[5], lessThan(1.0));

      await gesture.up();
      await tester.pumpAndSettle();

      // Settled back to identity (no Transform wrapper needed at scale == 1.0).
      expect(
        find.ancestor(
          of: find.byKey(const ValueKey('pressable_box')),
          matching: find.byType(Transform),
        ),
        findsNothing,
      );
    });

    testWidgets(
      'CanvasPillStrip fires onTap cleanly through SpringPressable wrapper',
      (tester) async {
        var tapped = false;
        await tester.pumpWidget(
          _wrap(
            child: CanvasPillStrip(
              items: [
                CanvasPillItem(
                  label: 'All',
                  selected: true,
                  onTap: () => tapped = true,
                ),
                CanvasPillItem(label: 'Strength', onTap: () {}),
              ],
            ),
          ),
        );

        await tester.tap(find.text('All'));
        await tester.pumpAndSettle();
        expect(tapped, isTrue);
      },
    );

    testWidgets(
      'showInstrumentDialog opens with spring transition and closes cleanly',
      (tester) async {
        bool? dialogResult;
        await tester.pumpWidget(
          _wrap(
            child: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () async {
                  dialogResult = await showInstrumentDialog<bool>(
                    context: context,
                    title: 'Confirm Action',
                    message: 'Spring dialog test',
                    actionsBuilder: (dialogCtx) => [
                      InstrumentActionButton(
                        label: 'OK',
                        onPressed: () => Navigator.of(dialogCtx).pop(true),
                      ),
                    ],
                  );
                },
                child: const Text('Open'),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Open'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 120));
        expect(find.text('Confirm Action'), findsOneWidget);

        await tester.pumpAndSettle();
        await tester.tap(find.text('OK'));
        await tester.pumpAndSettle();
        expect(dialogResult, isTrue);
      },
    );
  });
}
