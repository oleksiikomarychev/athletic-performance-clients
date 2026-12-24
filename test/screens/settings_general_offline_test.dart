import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:workout_app/config/theme/app_theme.dart';
import 'package:workout_app/l10n/app_localizations.dart';
import 'package:workout_app/models/user_profile.dart';
import 'package:workout_app/providers/app_theme_mode_provider.dart';
import 'package:workout_app/providers/profile_screen_sections_provider.dart';
import 'package:workout_app/providers/providers.dart';
import 'package:workout_app/screens/settings/settings_general_screen.dart';
import 'package:workout_app/services/api_client.dart';
import 'package:workout_app/widgets/offline_snapshot_pill.dart';

void main() {
  UserProfile sampleProfile({
    String timezone = 'Europe/Kyiv',
    bool isPublic = true,
    bool trainingDataPublic = true,
  }) {
    final now = DateTime.utc(2026, 12, 24, 10, 30);
    return UserProfile(
      userId: 'user-offline-1',
      displayName: 'Offline Tester',
      bio: null,
      photoUrl: null,
      isPublic: isPublic,
      createdAt: now,
      updatedAt: now,
      settings: UserSettings(
        unitSystem: 'metric',
        locale: 'en',
        timezone: timezone,
        notificationsEnabled: true,
        trainingDataPublic: trainingDataPublic,
      ),
      coaching: CoachingProfile(
        enabled: false,
        tagline: 'Coach tagline',
        description: 'Coach description',
        specializations: const ['strength'],
        languages: const ['en'],
        ratePlan: null,
        createdAt: now,
        updatedAt: now,
      ),
      coachingEligibility: const CoachingEligibility(
        eligible: true,
        threshold: 100,
        maxUniqueAdopters: 120,
        bestRootPlanId: 1,
      ),
    );
  }

  Widget buildApp({
    required List<Override> overrides,
    Locale locale = const Locale('en'),
    double textScale = 1.0,
    ProviderContainer? container,
  }) {
    final app = MaterialApp(
      locale: locale,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      theme: AppTheme.darkTheme(),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          disableAnimations: true,
          textScaler: TextScaler.linear(textScale),
        ),
        child: child!,
      ),
      home: const SettingsGeneralScreen(),
    );

    if (container != null) {
      return UncontrolledProviderScope(container: container, child: app);
    }
    return ProviderScope(key: UniqueKey(), overrides: overrides, child: app);
  }

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('SettingsGeneralScreen offline SWR behavior', () {
    testWidgets(
      'warm cache renders cached profile, OfflineSnapshotPill, editable local prefs, and clears on retry',
      (tester) async {
        final profile = sampleProfile();
        final savedAt = DateTime.now().subtract(const Duration(minutes: 12));
        var offline = true;
        var metaCalls = 0;

        final container = ProviderContainer(
          overrides: [
            userProfileSWRMetaProvider.overrideWith((ref) {
              metaCalls++;
              return Stream.value(
                SwrSnapshot<UserProfile>(
                  data: profile,
                  fromCache: offline,
                  isExpired: offline,
                  isOfflineFallback: offline,
                  savedAt: savedAt,
                ),
              );
            }),
            userProfileProvider.overrideWith((ref) => Stream.value(profile)),
          ],
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          buildApp(overrides: const [], container: container),
        );
        await tester.pumpAndSettle();

        expect(find.byType(OfflineSnapshotPill), findsOneWidget);
        expect(find.text('Europe/Kyiv'), findsOneWidget);
        expect(find.text('PROFILE LOAD ERROR'), findsNothing);

        final retryFinder = find.byTooltip('Retry');
        expect(retryFinder, findsOneWidget);
        final retrySize = tester.getSize(retryFinder);
        expect(retrySize.width, greaterThanOrEqualTo(48));
        expect(retrySize.height, greaterThanOrEqualTo(48));

        // Local preference stays editable while offline.
        await tester.tap(find.text('Dark'));
        await tester.pumpAndSettle();
        expect(container.read(appThemeModeProvider), ThemeMode.dark);

        // Retry comes back online and clears the offline pill.
        offline = false;
        final callsBeforeRetry = metaCalls;
        await tester.tap(retryFinder);
        await tester.pumpAndSettle();

        expect(metaCalls, greaterThan(callsBeforeRetry));
        expect(find.byType(OfflineSnapshotPill), findsNothing);
        expect(find.text('Europe/Kyiv'), findsOneWidget);
      },
    );

    testWidgets(
      'cold cache shows inline notice with >=48x48 retry while all local prefs remain visible & editable',
      (tester) async {
        var metaCalls = 0;
        var profileCalls = 0;

        final container = ProviderContainer(
          overrides: [
            userProfileSWRMetaProvider.overrideWith((ref) {
              metaCalls++;
              return Stream<SwrSnapshot<UserProfile>>.error(
                const SocketException('No internet'),
              );
            }),
            userProfileProvider.overrideWith((ref) {
              profileCalls++;
              return Stream<UserProfile>.error(
                const SocketException('No internet'),
              );
            }),
          ],
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          buildApp(overrides: const [], container: container),
        );
        await tester.pumpAndSettle();

        // No full-screen Retry blocker.
        expect(find.text('PROFILE LOAD ERROR'), findsNothing);
        expect(find.byType(OfflineSnapshotPill), findsNothing);
        expect(find.text('Profile unavailable offline'), findsOneWidget);

        // Retry target is >= 48x48dp and invalidates both providers.
        final retryFinder = find.byTooltip('Retry');
        expect(retryFinder, findsOneWidget);
        final retrySize = tester.getSize(retryFinder);
        expect(retrySize.width, greaterThanOrEqualTo(48));
        expect(retrySize.height, greaterThanOrEqualTo(48));

        final prevMetaCalls = metaCalls;
        final prevProfileCalls = profileCalls;
        await tester.tap(retryFinder);
        await tester.pumpAndSettle();
        expect(metaCalls, greaterThan(prevMetaCalls));
        expect(profileCalls, greaterThan(prevProfileCalls));

        // Local theme pill remains interactive.
        await tester.tap(find.text('Light'));
        await tester.pumpAndSettle();
        expect(container.read(appThemeModeProvider), ThemeMode.light);

        // Scroll to Visibility & Charts and toggle local section preference.
        await tester.scrollUntilVisible(
          find.text('Show activity chart'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(find.text('Show activity chart'));
        await tester.drag(
          find.byType(ListView).first,
          const Offset(0, 140),
        );
        await tester.pumpAndSettle();

        final beforeChartPref = container
            .read(profileScreenSectionsProvider)
            .showActivityChart;
        await tester.tap(find.text('Show activity chart'));
        await tester.pumpAndSettle();
        expect(
          container.read(profileScreenSectionsProvider).showActivityChart,
          isNot(beforeChartPref),
        );

        // Profile-backed switches are disabled cleanly (no crash on tap).
        final publicProfileText = find.text('Public profile');
        await tester.scrollUntilVisible(
          publicProfileText,
          -200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        final publicRow = tester.widget<InkWell>(
          find.ancestor(
            of: publicProfileText,
            matching: find.byType(InkWell),
          ),
        );
        expect(publicRow.onTap, isNull);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'loading state keeps local preference modules interactive immediately',
      (tester) async {
        final metaController = StreamController<SwrSnapshot<UserProfile>>();
        final profileController = StreamController<UserProfile>();
        addTearDown(() async {
          await metaController.close();
          await profileController.close();
        });

        final container = ProviderContainer(
          overrides: [
            userProfileSWRMetaProvider.overrideWith(
              (ref) => metaController.stream,
            ),
            userProfileProvider.overrideWith(
              (ref) => profileController.stream,
            ),
          ],
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          buildApp(overrides: const [], container: container),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        expect(find.text('Theme'), findsOneWidget);
        expect(find.text('Language'), findsOneWidget);
        await tester.tap(find.text('Dark'));
        await tester.pump();
        expect(container.read(appThemeModeProvider), ThemeMode.dark);
        expect(tester.takeException(), isNull);
      },
    );

    for (final locale in const [Locale('en'), Locale('uk')]) {
      testWidgets(
        'zero overflow at 320px @ 2.0x textScale (${locale.languageCode}) for warm cache & cold cache',
        (tester) async {
          await tester.binding.setSurfaceSize(const Size(320, 720));
          addTearDown(() => tester.binding.setSurfaceSize(null));

          final profile = sampleProfile();
          final savedAt = DateTime.now().subtract(const Duration(minutes: 5));

          // Warm cache offline
          await tester.pumpWidget(
            buildApp(
              locale: locale,
              textScale: 2.0,
              overrides: [
                userProfileSWRMetaProvider.overrideWith(
                  (ref) => Stream.value(
                    SwrSnapshot<UserProfile>(
                      data: profile,
                      fromCache: true,
                      isExpired: true,
                      isOfflineFallback: true,
                      savedAt: savedAt,
                    ),
                  ),
                ),
                userProfileProvider.overrideWith(
                  (ref) => Stream.value(profile),
                ),
              ],
            ),
          );
          await tester.pumpAndSettle();
          expect(find.byType(OfflineSnapshotPill), findsOneWidget);
          expect(tester.takeException(), isNull);

          await tester.drag(
            find.byType(ListView).first,
            const Offset(0, -600),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);

          // Cold cache offline
          await tester.pumpWidget(
            buildApp(
              locale: locale,
              textScale: 2.0,
              overrides: [
                userProfileSWRMetaProvider.overrideWith(
                  (ref) => Stream<SwrSnapshot<UserProfile>>.error(
                    const SocketException('Offline'),
                  ),
                ),
                userProfileProvider.overrideWith(
                  (ref) => Stream<UserProfile>.error(
                    const SocketException('Offline'),
                  ),
                ),
              ],
            ),
          );
          await tester.pumpAndSettle();

          final expectedNotice = locale.languageCode == 'uk'
              ? 'Профіль недоступний офлайн'
              : 'Profile unavailable offline';
          expect(find.text(expectedNotice), findsOneWidget);
          expect(tester.takeException(), isNull);

          await tester.drag(
            find.byType(ListView).first,
            const Offset(0, -600),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        },
      );
    }
  });
}
