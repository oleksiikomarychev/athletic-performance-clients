import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:workout_app/config/theme/app_theme.dart';
import 'package:workout_app/l10n/app_localizations.dart';
import 'package:workout_app/providers/ambient_environment_provider.dart';
import 'package:workout_app/providers/app_surface_mode_provider.dart';
import 'package:workout_app/widgets/ambient_scaffold_shell.dart';
import 'package:workout_app/widgets/custom_bottom_nav_bar.dart';
import 'package:workout_app/widgets/instrument_surface.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const navItems = [
    BottomNavBarItem(icon: Icons.fitness_center, label: 'Workouts'),
    BottomNavBarItem(icon: Icons.calendar_today, label: 'Plans'),
    BottomNavBarItem(icon: Icons.people, label: 'Social'),
    BottomNavBarItem(icon: Icons.business, label: 'Clients'),
    BottomNavBarItem(icon: Icons.person, label: 'Profile'),
  ];

  setUp(() {
    InstrumentSurfaceStyle.instance.setMode(AppSurfaceMode.glass);
  });

  tearDown(() {
    InstrumentSurfaceStyle.instance.setMode(AppSurfaceMode.glass);
  });

  group('CustomBottomNavBar minimal text chrome', () {
    testWidgets(
      'renders single-line text with zero Icon and zero InstrumentSurface across all AppSurfaceModes and >=48dp tap targets',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        for (final mode in AppSurfaceMode.values) {
          InstrumentSurfaceStyle.instance.setMode(mode);

          await tester.pumpWidget(
            MaterialApp(
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              theme: AppTheme.darkTheme(),
              home: Scaffold(
                body: const SizedBox.expand(),
                bottomNavigationBar: CustomBottomNavBar(
                  currentIndex: 0,
                  onTap: (_) {},
                  items: navItems,
                ),
              ),
            ),
          );
          await tester.pump();

          final navFinder = find.byType(CustomBottomNavBar);
          expect(
            find.descendant(of: navFinder, matching: find.byType(Icon)),
            findsNothing,
            reason: 'Expected zero Icons in $mode',
          );
          expect(
            find.descendant(
              of: navFinder,
              matching: find.byType(InstrumentSurface),
            ),
            findsNothing,
            reason: 'Expected zero InstrumentSurface wrappers in $mode',
          );

          for (final item in navItems) {
            final textWidget = tester.widget<Text>(
              find.descendant(of: navFinder, matching: find.text(item.label)),
            );
            expect(textWidget.maxLines, 1, reason: '${item.label} in $mode');
            expect(textWidget.softWrap, isFalse, reason: '${item.label} in $mode');
            expect(
              textWidget.overflow,
              TextOverflow.ellipsis,
              reason: '${item.label} in $mode',
            );
          }

          final inkWells = find.descendant(
            of: navFinder,
            matching: find.byType(InkWell),
          );
          expect(inkWells, findsNWidgets(navItems.length));
          for (var i = 0; i < navItems.length; i++) {
            final size = tester.getSize(inkWells.at(i));
            expect(size.width, greaterThanOrEqualTo(48.0));
            expect(size.height, greaterThanOrEqualTo(48.0));
          }
          expect(tester.takeException(), isNull);
        }
      },
    );

    testWidgets(
      'bottom_nav_spring_indicator slides smoothly between tabs',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        var currentIndex = 0;

        await tester.pumpWidget(
          MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            theme: AppTheme.darkTheme(),
            home: StatefulBuilder(
              builder: (context, setState) => Scaffold(
                body: const SizedBox.expand(),
                bottomNavigationBar: CustomBottomNavBar(
                  currentIndex: currentIndex,
                  onTap: (index) => setState(() => currentIndex = index),
                  items: navItems,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final indicatorFinder = find.byKey(
          const ValueKey('bottom_nav_spring_indicator'),
        );
        expect(indicatorFinder, findsOneWidget);

        final initialLeft = tester.getTopLeft(indicatorFinder).dx;
        final targetCenter = tester.getCenter(find.text('Social'));

        await tester.tap(find.text('Social'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 45));

        final midLeft = tester.getTopLeft(indicatorFinder).dx;
        expect(midLeft, greaterThan(initialLeft));

        await tester.pumpAndSettle();
        final settledRect = tester.getRect(indicatorFinder);
        expect(settledRect.center.dx, closeTo(targetCenter.dx, 2.0));
        expect(currentIndex, 2);
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('AmbientScaffoldShell lower plasma aura, feather scrim & insets', () {
    testWidgets(
      'lower plasma aura renders beneath top aura when showAura is true, suppresses when false, and respects disableAnimations',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final topAura = find.byKey(const ValueKey<String>('drifting_ambient_aura'));
        final lowerAura = find.byKey(
          const ValueKey<String>('drifting_lower_ambient_aura'),
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.darkTheme(),
            home: const AmbientScaffoldShell(
              environment: TrainingEnvironmentData.idle(),
              showAura: true,
              body: Center(child: Text('Body')),
            ),
          ),
        );
        await tester.pump();

        expect(topAura, findsOneWidget);
        expect(lowerAura, findsOneWidget);

        final topRect = tester.getRect(topAura);
        final lowerRect = tester.getRect(lowerAura);
        expect(lowerRect.center.dy, greaterThan(topRect.center.dy));

        // Standalone AmbientScaffoldShell omits both auras when showAura is false.
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.darkTheme(),
            home: const AmbientScaffoldShell(
              environment: TrainingEnvironmentData.idle(),
              showAura: false,
              body: Center(child: Text('Body')),
            ),
          ),
        );
        await tester.pump();

        expect(topAura, findsNothing);
        expect(lowerAura, findsNothing);

        // Hosted under GlobalAmbientStage, showAura: false fades both auras to 0.0.
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.darkTheme(),
            builder: (context, child) => GlobalAmbientStage(child: child!),
            home: const AmbientScaffoldShell(
              environment: TrainingEnvironmentData.idle(),
              showAura: false,
              body: Center(child: Text('Hosted Body')),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));

        final topOpacity = tester.widget<AnimatedOpacity>(
          find.byKey(const ValueKey<String>('drifting_ambient_aura_opacity')),
        );
        final lowerOpacity = tester.widget<AnimatedOpacity>(
          find.byKey(
            const ValueKey<String>('drifting_lower_ambient_aura_opacity'),
          ),
        );
        expect(topOpacity.opacity, 0.0);
        expect(lowerOpacity.opacity, 0.0);

        // Reduced motion stops the morph ticker so no repeating frames are scheduled.
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.darkTheme(),
            home: const MediaQuery(
              data: MediaQueryData(
                size: Size(390, 844),
                disableAnimations: true,
              ),
              child: AmbientScaffoldShell(
                environment: TrainingEnvironmentData.idle(),
                showAura: true,
                body: Center(child: Text('Reduced Motion')),
              ),
            ),
          ),
        );
        await tester.pump();
        expect(topAura, findsOneWidget);
        expect(lowerAura, findsOneWidget);
        expect(tester.binding.hasScheduledFrame, isFalse);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'ambient_top_feather_scrim deepens in ghost and reactiveGhost compared to glass',
      (tester) async {
        const scrimKey = ValueKey<String>('ambient_top_feather_scrim');
        Future<({double height, double topAlpha, double midAlpha})> readScrim(
          AppSurfaceMode mode,
        ) async {
          InstrumentSurfaceStyle.instance.setMode(mode);
          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.darkTheme(),
              home: const MediaQuery(
                data: MediaQueryData(
                  size: Size(390, 844),
                  padding: EdgeInsets.only(top: 59, bottom: 34),
                  disableAnimations: true,
                ),
                child: AmbientScaffoldShell(
                  extendBodyBehindAppBar: true,
                  featherTopEdge: true,
                  body: SizedBox.expand(),
                ),
              ),
            ),
          );
          await tester.pump();

          final scrimFinder = find.byKey(scrimKey);
          expect(scrimFinder, findsOneWidget);
          final box = tester.widget<DecoratedBox>(scrimFinder);
          final gradient =
              (box.decoration as BoxDecoration).gradient! as LinearGradient;
          return (
            height: tester.getSize(scrimFinder).height,
            topAlpha: gradient.colors[0].a,
            midAlpha: gradient.colors[1].a,
          );
        }

        final glass = await readScrim(AppSurfaceMode.glass);
        final ghost = await readScrim(AppSurfaceMode.ghost);
        final reactiveGhost = await readScrim(AppSurfaceMode.reactiveGhost);

        expect(ghost.height, greaterThan(glass.height));
        expect(ghost.topAlpha, greaterThan(glass.topAlpha));
        expect(ghost.midAlpha, greaterThan(glass.midAlpha));

        expect(reactiveGhost.height, equals(ghost.height));
        expect(reactiveGhost.topAlpha, equals(ghost.topAlpha));
        expect(reactiveGhost.midAlpha, equals(ghost.midAlpha));
      },
    );

    testWidgets(
      'AmbientScaffoldShell.bottomContentInset returns safeBottom + 56 + extra',
      (tester) async {
        late double defaultInset;
        late double customInset;

        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(
              padding: EdgeInsets.only(bottom: 34),
            ),
            child: Builder(
              builder: (context) {
                defaultInset = AmbientScaffoldShell.bottomContentInset(context);
                customInset = AmbientScaffoldShell.bottomContentInset(
                  context,
                  extra: 24,
                );
                return const SizedBox.shrink();
              },
            ),
          ),
        );

        expect(defaultInset, 34 + 56 + 16);
        expect(customInset, 34 + 56 + 24);
      },
    );
  });

  group('Page transitions', () {
    test('AppTheme uses ReducedMotionCupertinoPageTransitionsBuilder on Apple platforms and SeamlessWidgetPageTransitionsBuilder elsewhere', () {
      final builders = AppTheme.darkTheme().pageTransitionsTheme.builders;

      expect(
        builders[TargetPlatform.iOS],
        isA<ReducedMotionCupertinoPageTransitionsBuilder>(),
      );
      expect(
        builders[TargetPlatform.macOS],
        isA<ReducedMotionCupertinoPageTransitionsBuilder>(),
      );
      expect(
        builders[TargetPlatform.android],
        isA<SeamlessWidgetPageTransitionsBuilder>(),
      );
      expect(
        builders[TargetPlatform.linux],
        isA<SeamlessWidgetPageTransitionsBuilder>(),
      );
      expect(
        builders[TargetPlatform.windows],
        isA<SeamlessWidgetPageTransitionsBuilder>(),
      );
      expect(
        builders[TargetPlatform.fuchsia],
        isA<SeamlessWidgetPageTransitionsBuilder>(),
      );
    });

    testWidgets(
      'ReducedMotionCupertinoPageTransitionsBuilder returns child directly under disableAnimations and wraps in CupertinoPageTransition otherwise',
      (tester) async {
        const builder = ReducedMotionCupertinoPageTransitionsBuilder();
        const child = Text('Route Body', key: ValueKey('route_body'));
        final route = MaterialPageRoute<void>(builder: (_) => child);
        const anim = AlwaysStoppedAnimation<double>(1.0);
        const secondaryAnim = AlwaysStoppedAnimation<double>(0.0);

        late Widget reducedResult;
        await tester.pumpWidget(
          MaterialApp(
            home: MediaQuery(
              data: const MediaQueryData(disableAnimations: true),
              child: Builder(
                builder: (context) {
                  reducedResult = builder.buildTransitions<void>(
                    route,
                    context,
                    anim,
                    secondaryAnim,
                    child,
                  );
                  return reducedResult;
                },
              ),
            ),
          ),
        );
        expect(identical(reducedResult, child), isTrue);
        expect(find.byType(CupertinoPageTransition), findsNothing);

        late Widget normalResult;
        await tester.pumpWidget(
          MaterialApp(
            home: MediaQuery(
              data: const MediaQueryData(disableAnimations: false),
              child: Builder(
                builder: (context) {
                  final activeRoute = ModalRoute.of(context)! as PageRoute<void>;
                  normalResult = builder.buildTransitions<void>(
                    activeRoute,
                    context,
                    anim,
                    secondaryAnim,
                    child,
                  );
                  return normalResult;
                },
              ),
            ),
          ),
        );
        expect(normalResult, isA<CupertinoPageTransition>());
        expect(find.byType(CupertinoPageTransition), findsOneWidget);
      },
    );
  });
}
