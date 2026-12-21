import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:workout_app/config/constants/route_names.dart';
import 'package:workout_app/config/theme/app_theme.dart';
import 'package:workout_app/l10n/app_localizations.dart';
import 'package:workout_app/models/user_profile.dart';
import 'package:workout_app/providers/app_acoustic_aura_provider.dart';
import 'package:workout_app/providers/providers.dart';
import 'package:workout_app/screens/settings/settings_creative_platform_screen.dart';
import 'package:workout_app/screens/settings/settings_general_screen.dart';
import 'package:workout_app/screens/settings/settings_home_screen.dart';
import 'package:workout_app/services/instrument_audio.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    InstrumentAudio.instance.resetForTest();
  });

  tearDown(() {
    InstrumentAudio.instance.resetForTest();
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

          // Scroll all the way down to ensure the bottom monitor rows also render without overflow.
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
              userProfileProvider.overrideWith((ref) async => profile),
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
