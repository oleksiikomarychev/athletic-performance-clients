import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:workout_app/config/constants/route_names.dart';
import 'package:workout_app/config/theme/app_theme.dart';
import 'package:workout_app/l10n/app_localizations.dart';
import 'package:workout_app/models/user_profile.dart';
import 'package:workout_app/providers/app_acoustic_aura_provider.dart';
import 'package:workout_app/providers/app_surface_mode_provider.dart';
import 'package:workout_app/providers/providers.dart';
import 'package:workout_app/screens/settings/settings_creative_platform_screen.dart';
import 'package:workout_app/screens/settings/settings_general_screen.dart';
import 'package:workout_app/screens/settings/settings_home_screen.dart';
import 'package:workout_app/services/instrument_audio.dart';
import 'package:workout_app/services/instrument_haptics.dart';
import 'package:workout_app/widgets/instrument_surface.dart';

class _RecordingScrollHapticsBackend implements InstrumentHapticsBackend {
  final List<String> calls = <String>[];

  @override
  Future<bool> supportsCoreHaptics() async => true;

  @override
  Future<void> prepare({required String type, HapticImpactStyle? style}) async {}

  @override
  Future<void> selection() async {}

  @override
  Future<void> impact({
    required HapticImpactStyle style,
    double intensity = 1.0,
  }) async {}

  @override
  Future<void> notification(HapticNotificationType type) async {}

  @override
  Future<void> transient({
    required double intensity,
    required double sharpness,
    HapticFallback? fallback,
  }) async {}

  @override
  Future<void> pattern({
    required List<HapticEvent> events,
    HapticFallback? fallback,
  }) async {}

  @override
  Future<void> playAhap({
    required String asset,
    double intensityScale = 1.0,
    HapticFallback? fallback,
  }) async {}

  @override
  Future<void> startScrollTexture({
    required double intensity,
    required double sharpness,
  }) async {
    calls.add('startScrollTexture');
  }

  @override
  Future<void> updateScrollTexture({
    required double intensity,
    required double sharpness,
  }) async {
    calls.add('updateScrollTexture');
  }

  @override
  Future<void> stopScrollTexture() async {
    calls.add('stopScrollTexture');
  }
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    InstrumentAudio.instance.resetForTest();
    InstrumentSurfaceStyle.instance.setMode(AppSurfaceMode.glass);
  });

  tearDown(() {
    InstrumentAudio.instance.resetForTest();
    InstrumentSurfaceStyle.instance.setMode(AppSurfaceMode.glass);
  });

  Widget buildApp(
    Widget home, {
    Key? scopeKey,
    double textScale = 1.0,
    List<Override> overrides = const [],
    RouteFactory? onGenerateRoute,
  }) {
    return ProviderScope(
      key: scopeKey,
      overrides: overrides,
      child: MaterialApp(
        theme: AppTheme.darkTheme(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        onGenerateRoute: onGenerateRoute,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            disableAnimations: true,
            textScaler: TextScaler.linear(textScale),
          ),
          child: child!,
        ),
        home: home,
      ),
    );
  }

  UserProfile buildSampleProfile() {
    final now = DateTime.utc(2026, 1, 1);
    return UserProfile(
      userId: 'user-1',
      displayName: 'Test Athlete',
      bio: null,
      photoUrl: null,
      isPublic: true,
      createdAt: now,
      updatedAt: now,
      settings: const UserSettings(
        unitSystem: 'metric',
        locale: 'en',
        timezone: 'Europe/Kyiv',
        notificationsEnabled: true,
      ),
    );
  }

  group('SettingsCreativePlatformScreen', () {
    testWidgets(
      'SettingsHomeScreen navigates to SettingsCreativePlatformScreen',
      (WidgetTester tester) async {
        await tester.pumpWidget(
          buildApp(
            const SettingsHomeScreen(),
            onGenerateRoute: (settings) {
              if (settings.name == RouteNames.settingsCreativePlatform) {
                return MaterialPageRoute(
                  builder: (_) => const SettingsCreativePlatformScreen(),
                  settings: settings,
                );
              }
              return null;
            },
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Creative Platform'), findsOneWidget);
        await tester.tap(find.text('Creative Platform'));
        await tester.pumpAndSettle();

        expect(find.byType(SettingsCreativePlatformScreen), findsOneWidget);
        expect(find.text('SENSORY ENGINE'), findsOneWidget);
        expect(find.text('ACOUSTIC TUNING'), findsOneWidget);
        expect(find.text('Haptics'), findsOneWidget);
        expect(find.text('Motion Parallax'), findsOneWidget);
        expect(find.text('Acoustic Aura'), findsOneWidget);
        expect(find.text('Surface Style'), findsOneWidget);
      },
    );

    testWidgets(
      'Surface Style defaults to Glass, opens GlassTier.modal picker, updates provider/singleton, persists, and keeps modal glass while Ghost is active',
      (WidgetTester tester) async {
        final container = ProviderContainer(
          overrides: [
            appAcousticAuraModeProvider.overrideWith(
              (_) => AppAcousticAuraModeController(
                initialMode: AppAcousticAuraMode.off,
              ),
            ),
            appSurfaceModeProvider.overrideWith(
              (_) => AppSurfaceModeController(
                initialMode: AppSurfaceMode.glass,
              ),
            ),
          ],
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: AppTheme.darkTheme(),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(disableAnimations: false),
                child: child!,
              ),
              home: const SettingsCreativePlatformScreen(),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        expect(container.read(appSurfaceModeProvider), AppSurfaceMode.glass);
        expect(
          InstrumentSurfaceStyle.instance.currentMode,
          AppSurfaceMode.glass,
        );

        final surfaceStyleTitle = find.text('Surface Style');
        expect(surfaceStyleTitle, findsOneWidget);
        expect(find.text('Glass'), findsOneWidget);

        final rowInkWell = find
            .ancestor(of: surfaceStyleTitle, matching: find.byType(InkWell))
            .first;
        expect(tester.getSize(rowInkWell).height, greaterThanOrEqualTo(48.0));

        // Open picker sheet -> verify GlassTier.modal backing and all 4 options.
        await tester.tap(surfaceStyleTitle);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        final modalSurfaceFinder = find.byWidgetPredicate(
          (w) => w is InstrumentSurface && w.tier == GlassTier.modal,
        );
        expect(modalSurfaceFinder, findsOneWidget);
        expect(find.text('Veil'), findsOneWidget);
        expect(find.text('Ghost'), findsOneWidget);
        expect(find.text('Reactive Ghost'), findsOneWidget);

        // Select Ghost -> updates provider, singleton, and persists to SharedPreferences.
        await tester.tap(find.text('Ghost'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));

        expect(container.read(appSurfaceModeProvider), AppSurfaceMode.ghost);
        expect(
          InstrumentSurfaceStyle.instance.currentMode,
          AppSurfaceMode.ghost,
        );
        final stored = await SharedPreferences.getInstance();
        expect(stored.getString('app_surface_mode'), 'ghost');

        // Re-open picker while Ghost is active -> modal keeps full glass backing.
        await tester.tap(surfaceStyleTitle);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        expect(modalSurfaceFinder, findsOneWidget);
        expect(
          find.descendant(
            of: modalSurfaceFinder,
            matching: find.byKey(const ValueKey('_instrument_surface_fill')),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: modalSurfaceFinder,
            matching: find.byKey(const ValueKey('_instrument_surface_sheen')),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: modalSurfaceFinder,
            matching: find.byKey(const ValueKey('_instrument_surface_blur')),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: modalSurfaceFinder,
            matching: find.byWidgetPredicate(
              (w) => w is CustomPaint && w.foregroundPainter != null,
            ),
          ),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'toggling Audio Color Shift, Rim Glow, and Audio Haptics updates state and persists to SharedPreferences',
      (WidgetTester tester) async {
        final container = ProviderContainer(
          overrides: [
            appAcousticAuraModeProvider.overrideWith(
              (_) => AppAcousticAuraModeController(
                initialMode: AppAcousticAuraMode.off,
              ),
            ),
            creativePlatformPrefsProvider.overrideWith(
              (_) => CreativePlatformPrefsController(
                initial: const CreativePlatformPrefs(
                  audioColorShiftEnabled: true,
                  audioRimGlowEnabled: true,
                  audioHapticsEnabled: false,
                ),
              ),
            ),
          ],
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: AppTheme.darkTheme(),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(disableAnimations: true),
                child: child!,
              ),
              home: const SettingsCreativePlatformScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.scrollUntilVisible(
          find.text('Audio Color Shift'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(find.text('Audio Color Shift'));
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.text('Audio Rim Glow'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(find.text('Audio Rim Glow'));
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.text('Audio Haptics'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(find.text('Audio Haptics'));
        await tester.pumpAndSettle();

        final prefs = container.read(creativePlatformPrefsProvider);
        expect(prefs.audioColorShiftEnabled, isFalse);
        expect(prefs.audioRimGlowEnabled, isFalse);
        expect(prefs.audioHapticsEnabled, isTrue);

        expect(InstrumentAudio.instance.audioColorShiftEnabled, isFalse);
        expect(InstrumentAudio.instance.audioRimGlowEnabled, isFalse);
        expect(InstrumentAudio.instance.audioHapticsEnabled, isTrue);

        final stored = await SharedPreferences.getInstance();
        expect(stored.getBool('creative_audio_color_shift'), isFalse);
        expect(stored.getBool('creative_audio_rim_glow'), isFalse);
        expect(stored.getBool('creative_audio_haptics'), isTrue);
      },
    );

    testWidgets(
      'Frosted-Glass Scroll defaults off, persists toggle, and stops active texture on disable',
      (WidgetTester tester) async {
        final backend = _RecordingScrollHapticsBackend();
        var now = DateTime(2026, 12, 24, 10, 0, 0);
        InstrumentHaptics.instance.debugConfigure(
          backend: backend,
          clock: () => now,
          mode: AppHapticsMode.instrument,
          reducedMotion: false,
          isLiveExecution: false,
          scrollGlassHapticsEnabled: false,
          lifecycleState: AppLifecycleState.resumed,
        );
        addTearDown(InstrumentHaptics.instance.debugReset);

        final container = ProviderContainer(
          overrides: [
            appAcousticAuraModeProvider.overrideWith(
              (_) => AppAcousticAuraModeController(
                initialMode: AppAcousticAuraMode.off,
              ),
            ),
            creativePlatformPrefsProvider.overrideWith(
              (_) => CreativePlatformPrefsController(
                initial: const CreativePlatformPrefs(),
              ),
            ),
          ],
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: AppTheme.darkTheme(),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(disableAnimations: false),
                child: child!,
              ),
              home: const SettingsCreativePlatformScreen(),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        expect(
          container.read(creativePlatformPrefsProvider).scrollGlassHapticsEnabled,
          isFalse,
        );
        expect(InstrumentHaptics.instance.scrollGlassHapticsEnabled, isFalse);

        final scrollGlassTitle = find.text('Frosted-Glass Scroll');
        await tester.scrollUntilVisible(
          scrollGlassTitle,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        final rowInkWell = find
            .ancestor(of: scrollGlassTitle, matching: find.byType(InkWell))
            .first;
        expect(tester.getSize(rowInkWell).height, greaterThanOrEqualTo(48.0));

        // Toggle on.
        await tester.tap(scrollGlassTitle);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        expect(
          container.read(creativePlatformPrefsProvider).scrollGlassHapticsEnabled,
          isTrue,
        );
        expect(InstrumentHaptics.instance.scrollGlassHapticsEnabled, isTrue);

        final stored = await SharedPreferences.getInstance();
        expect(stored.getBool('creative_scroll_glass_haptics'), isTrue);

        // Start a live continuous scroll texture via the notification pipeline.
        final listContext = tester.element(find.byType(ListView));
        backend.calls.clear();
        now = now.add(const Duration(milliseconds: 20));
        ScrollUpdateNotification(
          metrics: FixedScrollMetrics(
            minScrollExtent: 0.0,
            maxScrollExtent: 800.0,
            pixels: 120.0,
            viewportDimension: 500.0,
            axisDirection: AxisDirection.down,
            devicePixelRatio: 1.0,
          ),
          context: listContext,
          scrollDelta: 32.0,
          dragDetails: DragUpdateDetails(globalPosition: Offset.zero),
        ).dispatch(listContext);
        expect(backend.calls, contains('startScrollTexture'));

        // Toggle back off -> stops active scroll texture immediately and persists.
        await tester.tap(scrollGlassTitle);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        expect(
          container.read(creativePlatformPrefsProvider).scrollGlassHapticsEnabled,
          isFalse,
        );
        expect(InstrumentHaptics.instance.scrollGlassHapticsEnabled, isFalse);
        expect(stored.getBool('creative_scroll_glass_haptics'), isFalse);
        expect(backend.calls, contains('stopScrollTexture'));
      },
    );

    testWidgets(
      'Live Signal Monitor is hidden when off and visible with all 7 channels when subtle or reactive',
      (WidgetTester tester) async {
        // Off -> hidden
        await tester.pumpWidget(
          buildApp(
            const SettingsCreativePlatformScreen(),
            scopeKey: const ValueKey('mode-off'),
            overrides: [
              appAcousticAuraModeProvider.overrideWith(
                (_) => AppAcousticAuraModeController(
                  initialMode: AppAcousticAuraMode.off,
                ),
              ),
            ],
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('LIVE SIGNAL'), findsNothing);
        expect(find.text('SUB'), findsNothing);

        // Subtle -> visible
        await tester.pumpWidget(
          buildApp(
            const SettingsCreativePlatformScreen(),
            scopeKey: const ValueKey('mode-subtle'),
            overrides: [
              appAcousticAuraModeProvider.overrideWith(
                (_) => AppAcousticAuraModeController(
                  initialMode: AppAcousticAuraMode.subtle,
                ),
              ),
            ],
          ),
        );
        await tester.pumpAndSettle();

        await tester.scrollUntilVisible(
          find.text('LIVE SIGNAL'),
          250,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();

        expect(find.text('LIVE SIGNAL'), findsOneWidget);
        for (final label in [
          'SUB',
          'MID',
          'GROWL',
          'AIR',
          'KICK',
          'GRIT',
          'BRIGHT',
        ]) {
          await tester.scrollUntilVisible(
            find.text(label),
            120,
            scrollable: find.byType(Scrollable).first,
          );
          expect(find.text(label), findsOneWidget);
        }

        // Reactive + live features update
        InstrumentAudio.instance.resetForTest(
          mode: AppAcousticAuraMode.reactive,
        );
        await tester.pumpWidget(
          buildApp(
            const SettingsCreativePlatformScreen(),
            scopeKey: const ValueKey('mode-reactive'),
            overrides: [
              appAcousticAuraModeProvider.overrideWith(
                (_) => AppAcousticAuraModeController(
                  initialMode: AppAcousticAuraMode.reactive,
                ),
              ),
            ],
          ),
        );
        await tester.pumpAndSettle();

        InstrumentAudio.instance.debugInjectFeatures(
          const AcousticFeatures(
            rms: 0.7,
            bass: 0.81,
            mid: 0.42,
            growl: 0.65,
            air: 0.33,
            bassFlux: 0.90,
            trebleFlux: 0.50,
            pitchNorm: 0.4,
            clarity: 0.5,
            flatness: 0.8,
            centroid: 0.74,
          ),
        );
        await tester.pump();

        for (final val in ['0.81', '0.42', '0.65', '0.33', '0.90', '0.74']) {
          await tester.scrollUntilVisible(
            find.text(val),
            150,
            scrollable: find.byType(Scrollable).first,
          );
          expect(find.text(val), findsOneWidget);
        }
      },
    );

    testWidgets(
      'fits 320px @ 2.0x textScale without overflow (monitor hidden and visible)',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(320, 720));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        for (final mode in [
          AppAcousticAuraMode.off,
          AppAcousticAuraMode.reactive,
        ]) {
          await tester.pumpWidget(
            buildApp(
              const SettingsCreativePlatformScreen(),
              scopeKey: ValueKey('overflow-$mode'),
              textScale: 2.0,
              overrides: [
                appAcousticAuraModeProvider.overrideWith(
                  (_) => AppAcousticAuraModeController(initialMode: mode),
                ),
              ],
            ),
          );
          await tester.pumpAndSettle();

          expect(
            find.byType(Card),
            findsNothing,
            reason: 'Legacy Card found in mode=$mode',
          );
          expect(
            tester.takeException(),
            isNull,
            reason: 'Layout overflow in mode=$mode',
          );

          // Verify Surface Style row meets 48dp minimum and does not overflow.
          await tester.scrollUntilVisible(
            find.text('Surface Style'),
            180,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.pumpAndSettle();
          final surfaceStyleRow = find
              .ancestor(
                of: find.text('Surface Style'),
                matching: find.byType(InkWell),
              )
              .first;
          expect(
            tester.getSize(surfaceStyleRow).height,
            greaterThanOrEqualTo(48.0),
            reason: 'Surface Style row below 48dp in mode=$mode',
          );
          expect(
            tester.takeException(),
            isNull,
            reason: 'Layout overflow at Surface Style in mode=$mode',
          );

          // Scroll all the way down to ensure Frosted-Glass Scroll and bottom monitor rows render cleanly.
          await tester.scrollUntilVisible(
            find.text('Frosted-Glass Scroll'),
            180,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.pumpAndSettle();
          final scrollGlassRow = find
              .ancestor(
                of: find.text('Frosted-Glass Scroll'),
                matching: find.byType(InkWell),
              )
              .first;
          expect(
            tester.getSize(scrollGlassRow).height,
            greaterThanOrEqualTo(48.0),
            reason: 'Frosted-Glass Scroll row below 48dp in mode=$mode',
          );

          await tester.drag(find.byType(ListView), const Offset(0, -1000));
          await tester.pumpAndSettle();
          expect(
            tester.takeException(),
            isNull,
            reason: 'Layout overflow after scroll in mode=$mode',
          );
        }
      },
    );

    testWidgets(
      'SettingsGeneralScreen no longer renders relocated sensory rows',
      (WidgetTester tester) async {
        final profile = buildSampleProfile();
        await tester.pumpWidget(
          buildApp(
            const SettingsGeneralScreen(),
            overrides: [
              userProfileProvider.overrideWith((ref) => Stream.value(profile)),
            ],
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Haptics'), findsNothing);
        expect(find.text('Motion Parallax'), findsNothing);
        expect(find.text('Acoustic Aura'), findsNothing);
      },
    );
  });
}
