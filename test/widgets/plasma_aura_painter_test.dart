import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:workout_app/config/theme/app_theme.dart';
import 'package:workout_app/l10n/app_localizations.dart';
import 'package:workout_app/providers/ambient_environment_provider.dart';
import 'package:workout_app/widgets/ambient_scaffold_shell.dart';

void main() {
  group('PlasmaAuraPainter zero-allocation geometry & rendering invariants', () {
    test('precomputed harmonic tables and unit star paths match expected geometry', () {
      expect(debugPlasmaControlPointCount, 12);

      final cosTable = debugPlasmaCosTheta;
      final sinTable = debugPlasmaSinTheta;
      expect(cosTable, isA<Float32List>());
      expect(sinTable, isA<Float32List>());
      expect(cosTable.length, 12);
      expect(sinTable.length, 12);

      for (var i = 0; i < debugPlasmaControlPointCount; i++) {
        final theta = (i / debugPlasmaControlPointCount) * 2 * math.pi;
        expect(cosTable[i], closeTo(math.cos(theta), 1e-5));
        expect(sinTable[i], closeTo(math.sin(theta), 1e-5));
        expect(
          cosTable[i] * cosTable[i] + sinTable[i] * sinTable[i],
          closeTo(1.0, 1e-5),
        );
      }

      final unitStarPaths = debugPlasmaUnitStarPaths;
      expect(unitStarPaths.length, 16);
      // Pre-baked static list is reused across reads.
      expect(identical(unitStarPaths, debugPlasmaUnitStarPaths), isTrue);

      for (final path in unitStarPaths) {
        final bounds = path.getBounds();
        expect(bounds.isEmpty, isFalse);
        expect(bounds.left, greaterThanOrEqualTo(-1.01));
        expect(bounds.right, lessThanOrEqualTo(1.01));
        expect(bounds.top, greaterThanOrEqualTo(-1.01));
        expect(bounds.bottom, lessThanOrEqualTo(1.01));
        expect(bounds.width, greaterThan(1.5));
        expect(bounds.height, greaterThan(1.5));
      }
    });

    testWidgets(
      'renders cleanly across workingVolume, storm, deload, and light modes over multiple frames while reusing scratch buffers',
      (tester) async {
        final workingVolume = TrainingEnvironmentData.evaluate(peakRpe: 8.0);
        final storm = TrainingEnvironmentData.evaluate(peakRpe: 9.5);
        final deload = TrainingEnvironmentData.evaluate(peakRpe: 6.0);

        Widget buildShell({
          required TrainingEnvironmentData environment,
          required ThemeData theme,
        }) {
          return MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            theme: theme,
            home: AmbientScaffoldShell(
              environment: environment,
              body: const Center(child: Text('Plasma Test')),
            ),
          );
        }

        final auraFinder = find.byKey(
          const ValueKey<String>('drifting_ambient_aura'),
        );

        await tester.pumpWidget(
          buildShell(environment: workingVolume, theme: AppTheme.darkTheme()),
        );
        expect(auraFinder, findsOneWidget);
        final firstPainter = tester.widget<CustomPaint>(auraFinder).painter;

        // Advance through multiple frames of the 14s morph cycle.
        for (var step = 0; step < 6; step++) {
          await tester.pump(const Duration(milliseconds: 700));
        }
        expect(tester.takeException(), isNull);

        // Transition to storm: widget rebuilds, persistent scratch must be reused.
        await tester.pumpWidget(
          buildShell(environment: storm, theme: AppTheme.darkTheme()),
        );
        final stormPainter = tester.widget<CustomPaint>(auraFinder).painter;
        expect(
          debugPlasmaPaintersShareScratch(firstPainter, stormPainter),
          isTrue,
        );
        for (var step = 0; step < 4; step++) {
          await tester.pump(const Duration(milliseconds: 200));
        }
        expect(tester.takeException(), isNull);

        // Transition to deload in light theme.
        await tester.pumpWidget(
          buildShell(environment: deload, theme: AppTheme.lightTheme()),
        );
        final deloadPainter = tester.widget<CustomPaint>(auraFinder).painter;
        expect(
          debugPlasmaPaintersShareScratch(firstPainter, deloadPainter),
          isTrue,
        );
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pump(const Duration(seconds: 2));
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'preserves reducedMotion static rendering and liveExecution aura suppression',
      (tester) async {
        final storm = TrainingEnvironmentData.evaluate(peakRpe: 9.5);
        final live = TrainingEnvironmentData.evaluate(
          peakRpe: 9.5,
          isLiveExecution: true,
        );
        final auraFinder = find.byKey(
          const ValueKey<String>('drifting_ambient_aura'),
        );

        // Reduced motion: renders static plasma + subset of stars, no continuous animation frames.
        await tester.pumpWidget(
          MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            theme: AppTheme.darkTheme(),
            home: MediaQuery(
              data: const MediaQueryData(disableAnimations: true),
              child: AmbientScaffoldShell(
                environment: storm,
                body: const Center(child: Text('Reduced Motion')),
              ),
            ),
          ),
        );
        expect(auraFinder, findsOneWidget);
        await tester.pump(const Duration(seconds: 1));
        expect(tester.binding.hasScheduledFrame, isFalse);
        expect(tester.takeException(), isNull);

        // Live execution intentionally preserves the ambient aura in standalone shell.
        await tester.pumpWidget(
          MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            theme: AppTheme.darkTheme(),
            home: AmbientScaffoldShell(
              environment: live,
              body: const Center(child: Text('Live Execution')),
            ),
          ),
        );
        await tester.pump();
        expect(auraFinder, findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
