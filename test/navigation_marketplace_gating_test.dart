import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:workout_app/config/constants/route_names.dart';
import 'package:workout_app/config/theme/app_theme.dart';
import 'package:workout_app/l10n/app_localizations.dart';
import 'package:workout_app/models/user_profile.dart';
import 'package:workout_app/models/user_summary.dart';
import 'package:workout_app/models/workout.dart';
import 'package:workout_app/providers/plan_catalog_provider.dart';
import 'package:workout_app/providers/providers.dart';
import 'package:workout_app/screens/all_users_screen.dart';
import 'package:workout_app/screens/home_screen_new.dart';
import 'package:workout_app/screens/settings/settings_home_screen.dart';
import 'package:workout_app/screens/social/social_feed_screen.dart';
import 'package:workout_app/screens/user_profile_screen.dart';
import 'package:workout_app/screens/workouts_screen.dart';
import 'package:workout_app/services/api_client.dart';
import 'package:workout_app/services/service_locator.dart' as sl;
import 'package:workout_app/services/workout_service.dart';
import 'package:workout_app/widgets/ambient_scaffold_shell.dart';
import 'package:workout_app/widgets/custom_bottom_nav_bar.dart';
import 'package:workout_app/widgets/instrument_surface.dart';
import 'package:workout_app/widgets/primary_app_bar.dart';

class _NoopApiClient extends Fake implements ApiClient {}

class _FakeWorkoutService extends Fake implements WorkoutService {
  @override
  Stream<List<Workout>> getWorkoutsByTypeSWR(
    WorkoutType workoutType, {
    int ttlSeconds = 60,
  }) => Stream.value(const <Workout>[]);
}

class _FakePlanCatalogController extends PlanCatalogController {
  _FakePlanCatalogController() : super(_NoopApiClient());

  @override
  Future<void> refresh() async {}
}

UserProfile _sampleProfile({bool coachEnabled = false}) {
  final now = DateTime.utc(2026, 4, 1);
  return UserProfile(
    userId: 'user-1',
    displayName: 'Alex Athlete',
    bio: 'Strength & conditioning',
    photoUrl: null,
    isPublic: true,
    createdAt: now,
    updatedAt: now,
    settings: const UserSettings(
      unitSystem: 'metric',
      locale: 'en',
      timezone: 'UTC',
      notificationsEnabled: true,
    ),
    coaching: coachEnabled
        ? CoachingProfile(
            enabled: true,
            tagline: 'Powerlifting coach',
            description: 'Weekly programming',
            specializations: const ['strength'],
            languages: const ['en'],
            ratePlan: const CoachingRatePlan(amountMinor: 10000),
            createdAt: now,
            updatedAt: now,
          )
        : null,
  );
}

List<UserSummary> _sampleUsers() {
  return [
    UserSummary(
      userId: 'coach-1',
      displayName: 'Coach Elena',
      photoUrl: null,
      isPublic: true,
      createdAt: DateTime.utc(2026, 3, 15),
      lastActiveAt: DateTime.utc(2026, 4, 20),
      coachingEnabled: true,
      averageRating: 4.9,
      reviewCount: 14,
      specializations: const ['strength'],
      rateAmountMinor: 12000,
    ),
  ];
}

Widget _buildTestApp(
  Widget home, {
  List<Override> overrides = const [],
  double textScale = 2.0,
  Map<String, WidgetBuilder>? routes,
}) {
  return ProviderScope(
    overrides: overrides,
    child: MaterialApp(
      theme: AppTheme.darkTheme(),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      routes: {
        RouteNames.myCoaches: (_) =>
            const Scaffold(body: Center(child: Text('MY_COACHES_DESTINATION'))),
        ...?routes,
      },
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

List<Override> _homeOverrides({bool coachEnabled = false}) {
  final profile = _sampleProfile(coachEnabled: coachEnabled);
  final users = _sampleUsers();
  return [
    userProfileProvider.overrideWith((ref) => Stream.value(profile)),
    sl.workoutServiceProvider.overrideWithValue(_FakeWorkoutService()),
    nextWorkoutProvider.overrideWith((ref) => Stream.value(null)),
    planCatalogProvider.overrideWith((ref) => _FakePlanCatalogController()),
    socialFeedProvider.overrideWith(
      (ref) async => <String, dynamic>{
        'posts': <Map<String, dynamic>>[],
        'authors': <String, dynamic>{},
      },
    ),
    filteredUsersProvider(
      const UserFilters(coach: false),
    ).overrideWith((ref) async => users),
  ];
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('HomeScreenNew debug gating & Coaches tab', () {
    testWidgets(
      'hides Debug tab when showDebugTabOverride is false and opens AllUsersScreen from Coaches tab at 320px @ 2.0x',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(320, 760));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          _buildTestApp(
            const HomeScreenNew(showDebugTabOverride: false),
            overrides: _homeOverrides(),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.byType(CustomBottomNavBar), findsOneWidget);
        expect(find.text('Debug'), findsNothing);
        expect(find.text('COACHES'), findsOneWidget);

        await tester.tap(find.text('COACHES'));
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.byType(AllUsersScreen), findsOneWidget);
        expect(find.byIcon(Icons.arrow_back), findsNothing);

        final myCoachesBtn = find.byKey(
          const ValueKey('all_users_my_coaches_button'),
        );
        expect(myCoachesBtn, findsOneWidget);
        await tester.tap(myCoachesBtn);
        await tester.pumpAndSettle();

        expect(find.text('MY_COACHES_DESTINATION'), findsOneWidget);
      },
    );

    testWidgets(
      'shows Debug tab when showDebugTabOverride is true on mobile without overflow',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(320, 760));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          _buildTestApp(
            const HomeScreenNew(showDebugTabOverride: true),
            overrides: _homeOverrides(),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.text('COACHES'), findsOneWidget);
        expect(find.text('Debug'), findsOneWidget);
      },
    );

    testWidgets(
      'gates Debug tab for coach accounts (CRM + Coaches tabs) at 320px @ 2.0x without overflow',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(320, 760));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          _buildTestApp(
            const HomeScreenNew(showDebugTabOverride: false),
            overrides: _homeOverrides(coachEnabled: true),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.text('COACHES'), findsOneWidget);
        expect(find.text('CRM'), findsOneWidget);
        expect(find.text('Debug'), findsNothing);

        await tester.pumpWidget(
          _buildTestApp(
            const HomeScreenNew(showDebugTabOverride: true),
            overrides: _homeOverrides(coachEnabled: true),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.text('COACHES'), findsOneWidget);
        expect(find.text('CRM'), findsOneWidget);
        expect(find.text('Debug'), findsOneWidget);
      },
    );
  });

  group('SettingsHomeScreen debug tools gating', () {
    testWidgets(
      'hides Amplitude Test when showDebugToolsOverride is false at 320px @ 2.0x',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(320, 760));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          _buildTestApp(const SettingsHomeScreen(showDebugToolsOverride: false)),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.byType(AmbientScaffoldShell), findsOneWidget);
        expect(find.byType(InstrumentSurface), findsWidgets);
        expect(find.text('Amplitude Test'), findsNothing);
        expect(find.text('General'), findsOneWidget);
        expect(find.text('Privacy policy & Terms'), findsOneWidget);
      },
    );

    testWidgets(
      'shows Amplitude Test when showDebugToolsOverride is true with >=48dp target at 320px @ 2.0x',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(320, 760));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          _buildTestApp(const SettingsHomeScreen(showDebugToolsOverride: true)),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        final ampFinder = find.text('Amplitude Test');
        expect(ampFinder, findsOneWidget);
        final rowInkWell = find.ancestor(
          of: ampFinder,
          matching: find.byType(InkWell),
        );
        expect(tester.getSize(rowInkWell).height, greaterThanOrEqualTo(48));
      },
    );
  });

  group('AllUsersScreen & SocialFeedScreen My Coaches actions', () {
    testWidgets(
      'AllUsersScreen hides back button at root and navigates to My Coaches',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(320, 760));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final overrides = [
          filteredUsersProvider(
            const UserFilters(coach: false),
          ).overrideWith((ref) async => _sampleUsers()),
        ];

        await tester.pumpWidget(
          _buildTestApp(const AllUsersScreen(), overrides: overrides),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.byType(PrimaryAppBar), findsOneWidget);
        expect(find.byIcon(Icons.arrow_back), findsNothing);

        final myCoachesBtn = find.byKey(
          const ValueKey('all_users_my_coaches_button'),
        );
        expect(myCoachesBtn, findsOneWidget);
        final orbSize = tester.getSize(
          find.ancestor(
            of: myCoachesBtn,
            matching: find.byType(DetachedGlassOrb),
          ),
        );
        expect(orbSize.width, greaterThanOrEqualTo(48));
        expect(orbSize.height, greaterThanOrEqualTo(48));

        await tester.tap(myCoachesBtn);
        await tester.pumpAndSettle();
        expect(find.text('MY_COACHES_DESTINATION'), findsOneWidget);
      },
    );

    testWidgets(
      'AllUsersScreen automatically shows back button when pushed onto navigator stack',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(320, 760));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final overrides = [
          filteredUsersProvider(
            const UserFilters(coach: false),
          ).overrideWith((ref) async => _sampleUsers()),
        ];

        await tester.pumpWidget(
          _buildTestApp(
            Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: ElevatedButton(
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute(builder: (_) => const AllUsersScreen()),
                    ),
                    child: const Text('OPEN_DIRECTORY'),
                  ),
                ),
              ),
            ),
            overrides: overrides,
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('OPEN_DIRECTORY'));
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.byType(AllUsersScreen), findsOneWidget);
        expect(find.byIcon(Icons.arrow_back), findsOneWidget);
      },
    );

    testWidgets(
      'SocialFeedScreen My Coaches detached orb meets >=48dp target and navigates to My Coaches at 320px @ 2.0x',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(320, 760));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          _buildTestApp(
            const SocialFeedScreen(),
            overrides: [
              socialFeedProvider.overrideWith(
                (ref) async => <String, dynamic>{
                  'posts': <Map<String, dynamic>>[],
                  'authors': <String, dynamic>{},
                },
              ),
            ],
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        final myCoachesBtn = find.byKey(
          const ValueKey('social_my_coaches_button'),
        );
        expect(myCoachesBtn, findsOneWidget);
        final orbSize = tester.getSize(
          find.ancestor(
            of: myCoachesBtn,
            matching: find.byType(DetachedGlassOrb),
          ),
        );
        expect(orbSize.width, greaterThanOrEqualTo(48));
        expect(orbSize.height, greaterThanOrEqualTo(48));

        await tester.tap(myCoachesBtn);
        await tester.pumpAndSettle();
        expect(find.text('MY_COACHES_DESTINATION'), findsOneWidget);
      },
    );
  });

  group('UserProfileScreen Coaching shortcuts module', () {
    testWidgets(
      'renders single-contour InstrumentSurface with >=48dp rows navigating to My Coaches and AllUsersScreen at 320px @ 2.0x',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(320, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final profile = _sampleProfile();
        final profileOverrides = [
          userProfileSWRMetaProvider.overrideWith(
            (ref) => Stream.value(
              SwrSnapshot<UserProfile>(
                data: profile,
                fromCache: false,
                isExpired: false,
                isOfflineFallback: false,
              ),
            ),
          ),
          userProfileProvider.overrideWith(
            (ref) => Stream.value(profile),
          ),
          profileAggregatesSWRMetaProvider.overrideWith(
            (ref) => Stream.value(
              SwrSnapshot<UserStats>(
                data: UserStats.empty(),
                fromCache: false,
                isExpired: false,
                isOfflineFallback: false,
              ),
            ),
          ),
          profileAggregatesProvider.overrideWith(
            (ref) => Stream.value(UserStats.empty()),
          ),
          profileWorkoutHistoryAnalyticsProvider.overrideWith(
            (ref) => Stream.value(null),
          ),
          completedSessionsProvider.overrideWith(
            (ref) => Stream.value(const []),
          ),
          filteredUsersProvider(
            const UserFilters(coach: false),
          ).overrideWith((ref) async => _sampleUsers()),
        ];

        await tester.pumpWidget(
          _buildTestApp(
            const UserProfileScreen(),
            overrides: profileOverrides,
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);

        final myCoachesRow = find.byKey(const ValueKey('profile_my_coaches_row'));
        final allUsersRow = find.byKey(const ValueKey('profile_all_users_row'));

        await Scrollable.ensureVisible(
          tester.element(myCoachesRow),
          alignment: 0.5,
        );
        await tester.pumpAndSettle();

        expect(myCoachesRow, findsOneWidget);
        expect(allUsersRow, findsOneWidget);
        expect(tester.getSize(myCoachesRow).height, greaterThanOrEqualTo(48));
        expect(tester.getSize(allUsersRow).height, greaterThanOrEqualTo(48));

        // Tap My Coaches row -> RouteNames.myCoaches
        await tester.tap(myCoachesRow);
        await tester.pumpAndSettle();
        expect(find.text('MY_COACHES_DESTINATION'), findsOneWidget);

        // Pop back to profile and tap All Users row -> AllUsersScreen with back button
        Navigator.of(
          tester.element(find.text('MY_COACHES_DESTINATION')),
        ).pop();
        await tester.pumpAndSettle();

        await Scrollable.ensureVisible(
          tester.element(allUsersRow),
          alignment: 0.5,
        );
        await tester.pumpAndSettle();

        await tester.tap(allUsersRow);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.byType(AllUsersScreen), findsOneWidget);
        expect(find.byIcon(Icons.arrow_back), findsOneWidget);
      },
    );
  });
}
