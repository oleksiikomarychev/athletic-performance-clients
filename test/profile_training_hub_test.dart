import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:workout_app/config/theme/app_theme.dart';
import 'package:workout_app/l10n/app_localizations.dart';
import 'package:workout_app/models/exercise_definition.dart';
import 'package:workout_app/models/muscle_info.dart';
import 'package:workout_app/models/user_profile.dart';
import 'package:workout_app/models/workout_session.dart';
import 'package:workout_app/providers/exercise_pagination_provider.dart';
import 'package:workout_app/providers/plan_providers.dart';
import 'package:workout_app/providers/providers.dart';
import 'package:workout_app/providers/target_data_providers.dart' as target_dp;
import 'package:workout_app/screens/analytics_screen.dart';
import 'package:workout_app/screens/exercise_detail_screen.dart';
import 'package:workout_app/screens/exercise_list_screen.dart';
import 'package:workout_app/screens/nutrition_plan_active.dart';
import 'package:workout_app/screens/nutrition_plans_list.dart';
import 'package:workout_app/screens/session_history_screen.dart';
import 'package:workout_app/screens/user_max_screen.dart';
import 'package:workout_app/screens/user_profile_screen.dart';
import 'package:workout_app/services/analytics_service.dart';
import 'package:workout_app/services/api_client.dart';
import 'package:workout_app/services/exercise_service.dart';
import 'package:workout_app/services/service_locator.dart' as sl;

class _FakeApiClient extends Fake implements ApiClient {
  @override
  Future<dynamic> get(
    String endpoint, {
    Map<String, dynamic>? queryParams,
    String? context,
    Duration timeout = const Duration(seconds: 30),
  }) async {
    return null;
  }

  @override
  Stream<SwrSnapshot<dynamic>> getSWRWithMeta(
    String endpoint, {
    Map<String, dynamic>? queryParams,
    String? context,
    required int ttlSeconds,
    List<String> groups = const [],
    bool emitExpired = true,
    bool skipNetworkIfFresh = false,
    bool pinned = false,
    Duration timeout = const Duration(seconds: 30),
  }) => Stream.value(
    const SwrSnapshot<dynamic>(
      data: null,
      fromCache: false,
      isExpired: false,
      isOfflineFallback: false,
    ),
  );
}

class _FakeAnalyticsService extends AnalyticsService {
  _FakeAnalyticsService(super.apiClient);

  @override
  Future<Map<String, dynamic>> fetchMetrics({
    required int planId,
    required String metricX,
    required String metricY,
    DateTime? dateFrom,
    DateTime? dateTo,
  }) async => const {'items': <dynamic>[]};
}

class _FakeExerciseService extends Fake implements ExerciseService {
  final List<ExerciseDefinition> definitions;

  _FakeExerciseService([this.definitions = const []]);

  @override
  Future<List<ExerciseDefinition>> getExerciseDefinitions({
    int? limit,
    int? offset,
    String? search,
    List<String>? muscleGroups,
    List<String>? equipment,
    List<String>? equipmentDetails,
    List<String>? movementTypes,
    List<String>? regions,
    List<String>? catalogTiers,
    bool includeInstructions = false,
  }) async => definitions;

  @override
  Future<List<MuscleInfo>> getMuscles() async => const [];

  @override
  Stream<SwrSnapshot<List<MuscleInfo>>> getMusclesSWRWithMeta({
    bool emitExpired = true,
    bool skipNetworkIfFresh = false,
  }) => Stream.value(
    const SwrSnapshot<List<MuscleInfo>>(
      data: <MuscleInfo>[],
      fromCache: false,
      isExpired: false,
      isOfflineFallback: false,
    ),
  );
}

class _StubPaginatedNotifier extends PaginatedExercisesNotifier {
  _StubPaginatedNotifier(super.service);

  @override
  Future<void> refresh({ExerciseCatalogFilter? filter}) async {
    state = PaginatedExercisesState(
      exercises: const [],
      isLoading: false,
      hasMore: false,
      activeFilter: filter ?? state.activeFilter,
    );
  }
}

UserProfile _sampleProfile() {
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
  );
}

List<Override> _profileOverrides() {
  final fakeApiClient = _FakeApiClient();
  final fakeExerciseService = _FakeExerciseService(const [
    ExerciseDefinition(
      id: 101,
      name: 'Barbell Squat',
      muscleGroup: 'Legs',
      equipment: 'Barbell',
    ),
  ]);

  final profile = _sampleProfile();
  return [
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
    userProfileProvider.overrideWith((ref) => Stream.value(profile)),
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
    completedSessionsProvider.overrideWith((ref) => Stream.value(const [])),
    completedSessionsProviderFamily(
      null,
    ).overrideWith((ref) => Stream.value(const <WorkoutSession>[])),
    activeAppliedPlanProvider.overrideWith((ref) => null),
    sl.apiClientProvider.overrideWithValue(fakeApiClient),
    sl.analyticsServiceProvider.overrideWithValue(
      _FakeAnalyticsService(fakeApiClient),
    ),
    sl.exerciseServiceProvider.overrideWithValue(fakeExerciseService),
    target_dp.exerciseServiceProvider.overrideWithValue(fakeExerciseService),
    target_dp.paginatedExercisesProvider.overrideWith(
      (ref) => _StubPaginatedNotifier(fakeExerciseService),
    ),
  ];
}

Widget _buildTestApp(
  Widget home, {
  List<Override> overrides = const [],
}) {
  return ProviderScope(
    overrides: overrides,
    child: MaterialApp(
      theme: AppTheme.darkTheme(),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('en'),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          disableAnimations: true,
          textScaler: const TextScaler.linear(2.0),
        ),
        child: child!,
      ),
      home: home,
    ),
  );
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('UserProfileScreen Training Hub', () {
    final destinations = <(String keyName, Type targetType)>[
      ('profile_user_maxes_row', UserMaxScreen),
      ('profile_exercises_row', ExerciseListScreen),
      ('profile_session_history_row', SessionHistoryScreen),
      ('profile_analytics_row', AnalyticsScreen),
      ('profile_nutrition_diary_row', NutritionPlansList),
      ('profile_nutrition_active_row', NutritionPlanActive),
    ];

    testWidgets(
      'renders all 6 Training Hub rows with >=48dp height and zero overflow at 320px @ 2.0x',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(320, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          _buildTestApp(
            const UserProfileScreen(),
            overrides: _profileOverrides(),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        final scrollableFinder = find.byType(Scrollable).first;
        await tester.scrollUntilVisible(
          find.text('TRAINING HUB'),
          150,
          scrollable: scrollableFinder,
        );
        await tester.pumpAndSettle();
        expect(find.text('TRAINING HUB'), findsOneWidget);
        expect(find.text('Tools & History'), findsOneWidget);

        for (final (keyName, _) in destinations) {
          final rowFinder = find.byKey(ValueKey(keyName));
          await tester.scrollUntilVisible(
            rowFinder,
            150,
            scrollable: scrollableFinder,
          );
          await tester.pumpAndSettle();

          expect(rowFinder, findsOneWidget, reason: 'Missing $keyName');
          expect(
            tester.getSize(rowFinder).height,
            greaterThanOrEqualTo(48),
            reason: '$keyName must be >= 48dp tall',
          );
        }

        expect(tester.takeException(), isNull);
      },
    );

    for (final (keyName, targetType) in destinations) {
      testWidgets(
        'tapping $keyName pushes $targetType',
        (tester) async {
          await tester.binding.setSurfaceSize(const Size(320, 800));
          addTearDown(() => tester.binding.setSurfaceSize(null));

          await tester.pumpWidget(
            _buildTestApp(
              const UserProfileScreen(),
              overrides: _profileOverrides(),
            ),
          );
          await tester.pumpAndSettle();

          final rowFinder = find.byKey(ValueKey(keyName));
          await tester.scrollUntilVisible(
            rowFinder,
            150,
            scrollable: find.byType(Scrollable).first,
          );
          await Scrollable.ensureVisible(
            tester.element(rowFinder),
            alignment: 0.5,
          );
          await tester.pumpAndSettle();

          await tester.tap(rowFinder);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 200));

          expect(find.byType(targetType), findsOneWidget);
          expect(tester.takeException(), isNull);
        },
      );
    }

    testWidgets(
      'ExerciseDetailScreen resolves relocated exercisesNotifierProvider cleanly',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(320, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final fakeService = _FakeExerciseService(const [
          ExerciseDefinition(
            id: 101,
            name: 'Barbell Squat',
            muscleGroup: 'Legs',
            equipment: 'Barbell',
          ),
        ]);

        await tester.pumpWidget(
          _buildTestApp(
            const ExerciseDetailScreen(exerciseId: 101),
            overrides: [
              sl.exerciseServiceProvider.overrideWithValue(fakeService),
              exercisesNotifierProvider.overrideWith(
                (ref) => ExercisesNotifier(fakeService),
              ),
            ],
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.text('Barbell Squat'), findsOneWidget);
      },
    );
  });
}
