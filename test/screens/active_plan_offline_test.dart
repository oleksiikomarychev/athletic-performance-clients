import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:workout_app/config/api_config.dart';
import 'package:workout_app/config/cache_groups.dart';
import 'package:workout_app/config/theme/app_theme.dart';
import 'package:workout_app/l10n/app_localizations.dart';
import 'package:workout_app/models/applied_calendar_plan.dart';
import 'package:workout_app/models/calendar_plan.dart';
import 'package:workout_app/providers/plan_providers.dart';
import 'package:workout_app/screens/active_plan_screen.dart';
import 'package:workout_app/services/api_client.dart';
import 'package:workout_app/services/local_cache_store.dart';
import 'package:workout_app/services/plan_service.dart';
import 'package:workout_app/services/service_locator.dart';
import 'package:workout_app/services/workout_service.dart';
import 'package:workout_app/widgets/offline_snapshot_pill.dart';

void main() {
  const baseUrl = 'https://api-test.example.com';
  const userId = 'user-1';
  const appliedPlanId = 7;

  late SharedPreferences prefs;
  late LocalCacheStore cacheStore;

  Map<String, dynamic> analyticsPayload({
    double setsCount = 12,
    double volumeSum = 60,
    double intensityAvg = 78,
    double effortAvg = 8.0,
  }) {
    final now = DateTime.now().toUtc();
    return {
      'items': [
        {
          'workout_id': 101,
          'order_index': 0,
          'date': now.toIso8601String(),
          'metrics': {
            'sets_count': setsCount,
            'volume_sum': volumeSum,
            'intensity_avg': intensityAvg,
            'effort_avg': effortAvg,
          },
          'actual_metrics': {
            'sets_count': setsCount,
            'volume_sum': volumeSum,
            'intensity_avg': intensityAvg,
            'effort_avg': effortAvg,
          },
        },
      ],
      'totals': {
        'sets_count': setsCount,
        'volume_sum': volumeSum,
        'intensity_avg': intensityAvg,
        'effort_avg': effortAvg,
      },
    };
  }

  List<Map<String, dynamic>> workoutsPayload() {
    final today = DateTime.now().toUtc();
    return [
      {
        'id': 202,
        'name': 'Day 2 Bench',
        'applied_plan_id': appliedPlanId,
        'plan_order_index': 1,
        'scheduled_for': today.toIso8601String(),
        'status': 'planned',
        'exercise_instances': const [],
      },
      {
        'id': 201,
        'name': 'Day 1 Squat',
        'applied_plan_id': appliedPlanId,
        'plan_order_index': 0,
        'scheduled_for': today.toIso8601String(),
        'status': 'planned',
        'exercise_instances': const [],
      },
    ];
  }

  AppliedCalendarPlan sampleAppliedPlan() {
    final now = DateTime.now();
    return AppliedCalendarPlan(
      id: appliedPlanId,
      calendarPlanId: 11,
      isActive: true,
      startDate: now.subtract(const Duration(days: 7)),
      endDate: now.add(const Duration(days: 28)),
      calendarPlan: CalendarPlan(
        id: 11,
        name: 'Offline Strength Block',
        schedule: const {},
        durationWeeks: 5,
        isActive: true,
        intendedFrequencyPerWeek: 4,
      ),
      userMaxes: const [],
      nextWorkout: null,
      status: 'active',
      plannedSessionsTotal: 20,
      actualSessionsCompleted: 4,
      adherencePct: 80.0,
    );
  }

  ApiClient buildClient({
    required Future<http.Response> Function(http.Request request) handler,
  }) {
    return ApiClient(
      httpClient: MockClient(handler),
      cacheStore: cacheStore,
      userIdProvider: () => userId,
      baseUrlProvider: () => baseUrl,
    );
  }

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    cacheStore = LocalCacheStore.forTesting(prefs, maxEntries: 180);
  });

  group('PlanService.getAppliedPlanAnalyticsSWR', () {
    test(
      'returns cached analytics with offline metadata and hides duplicate in wrapper',
      () async {
        final endpoint = ApiConfig.appliedPlanAnalyticsEndpoint(
          appliedPlanId.toString(),
        );
        String? capturedPath;
        String? capturedGroupBy;

        final offlineClient = buildClient(
          handler: (request) async {
            capturedPath = request.url.path;
            capturedGroupBy = request.url.queryParameters['group_by'];
            throw const SocketException('No internet');
          },
        );

        await offlineClient.setCachedGet(
          endpoint,
          analyticsPayload(setsCount: 16, effortAvg: 8.5),
          queryParams: const {'group_by': 'order'},
          ttlSeconds: 300,
          groups: const [CacheGroups.plansActiveAnalytics],
        );

        final svc = PlanService(apiClient: offlineClient);

        final metaSnapshots = await svc
            .getAppliedPlanAnalyticsSWRWithMeta(
              appliedPlanId,
              groupBy: 'order',
            )
            .toList();

        expect(capturedPath, contains('/plans/applied-plans/7/analytics'));
        expect(capturedGroupBy, 'order');
        expect(metaSnapshots, hasLength(2));
        expect(metaSnapshots[0].fromCache, isTrue);
        expect(metaSnapshots[0].isOfflineFallback, isFalse);
        expect(metaSnapshots[0].data?.totals['sets_count'], 16);

        expect(metaSnapshots[1].fromCache, isTrue);
        expect(metaSnapshots[1].isOfflineFallback, isTrue);
        expect(metaSnapshots[1].savedAt, isNotNull);
        expect(metaSnapshots[1].lastError, isA<SocketException>());
        expect(metaSnapshots[1].data?.totals['effort_avg'], 8.5);

        final plainSnapshots = await svc
            .getAppliedPlanAnalyticsSWR(appliedPlanId, groupBy: 'order')
            .toList();
        expect(plainSnapshots, hasLength(1));
        expect(plainSnapshots[0]?.totals['sets_count'], 16);

        // Group invalidation removes cached analytics entry.
        await offlineClient.invalidateCacheGroups(const [
          CacheGroups.plansActiveAnalytics,
        ]);
        final afterInvalidation = await offlineClient.getCachedGet(
          endpoint,
          queryParams: const {'group_by': 'order'},
        );
        expect(afterInvalidation, isNull);
      },
    );
  });

  group('activePlanWorkoutsProvider SWR', () {
    test('streams cached workouts sorted by planOrderIndex offline', () async {
      final offlineClient = buildClient(
        handler: (request) async {
          throw const SocketException('Offline');
        },
      );
      await offlineClient.setCachedGet(
        '${ApiConfig.workoutsEndpoint}?applied_plan_id=$appliedPlanId',
        workoutsPayload(),
        ttlSeconds: 60,
        groups: [
          CacheGroups.workoutsActivePlan,
          CacheGroups.workoutsActivePlanById(appliedPlanId),
        ],
      );

      final container = ProviderContainer(
        overrides: [
          activeAppliedPlanSWRProvider.overrideWith(
            (ref) => Stream.value(sampleAppliedPlan()),
          ),
          apiClientProvider.overrideWithValue(offlineClient),
          workoutServiceProvider.overrideWithValue(
            WorkoutService(apiClient: offlineClient),
          ),
        ],
      );
      addTearDown(container.dispose);

      // Ensure activeAppliedPlanSWRProvider resolves before reading dependent provider.
      await container.read(activeAppliedPlanSWRProvider.future);
      final workouts = await container.read(activePlanWorkoutsProvider.future);

      expect(workouts.map((w) => w.name).toList(), [
        'Day 1 Squat',
        'Day 2 Bench',
      ]);
    });
  });

  group('ActivePlanScreen offline fallback', () {
    testWidgets(
      'renders cached workouts/analytics with OfflineSnapshotPill and clears on retry',
      (tester) async {
        var failNetwork = true;
        final client = buildClient(
          handler: (request) async {
            if (failNetwork) {
              throw const SocketException('Offline');
            }
            if (request.url.path.endsWith('/analytics')) {
              return http.Response(
                jsonEncode(analyticsPayload(setsCount: 24, effortAvg: 7.5)),
                200,
              );
            }
            if (request.url.path.contains('/workouts')) {
              return http.Response(jsonEncode(workoutsPayload()), 200);
            }
            return http.Response('{}', 200);
          },
        );

        await client.setCachedGet(
          ApiConfig.appliedPlanAnalyticsEndpoint(appliedPlanId.toString()),
          analyticsPayload(setsCount: 16, effortAvg: 8.5),
          queryParams: const {'group_by': 'order'},
          ttlSeconds: 300,
          groups: const [CacheGroups.plansActiveAnalytics],
        );
        await client.setCachedGet(
          '${ApiConfig.workoutsEndpoint}?applied_plan_id=$appliedPlanId',
          workoutsPayload(),
          ttlSeconds: 60,
          groups: [
            CacheGroups.workoutsActivePlan,
            CacheGroups.workoutsActivePlanById(appliedPlanId),
          ],
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              activeAppliedPlanSWRProvider.overrideWith(
                (ref) => Stream.value(sampleAppliedPlan()),
              ),
              apiClientProvider.overrideWithValue(client),
              workoutServiceProvider.overrideWithValue(
                WorkoutService(apiClient: client),
              ),
            ],
            child: MaterialApp(
              locale: const Locale('en'),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              theme: AppTheme.darkTheme(),
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(disableAnimations: true),
                child: child!,
              ),
              home: const ActivePlanScreen(),
            ),
          ),
        );

        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        await tester.pump(const Duration(milliseconds: 200));

        expect(find.text('Offline Strength Block'), findsOneWidget);
        expect(find.text('Day 1 Squat'), findsOneWidget);
        expect(find.byType(OfflineSnapshotPill), findsOneWidget);
        expect(find.byTooltip('Retry'), findsOneWidget);

        // Come back online and tap retry on the pill.
        failNetwork = false;
        await tester.tap(find.byTooltip('Retry'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        await tester.pump(const Duration(milliseconds: 200));

        expect(find.byType(OfflineSnapshotPill), findsNothing);
        expect(find.text('Offline Strength Block'), findsOneWidget);
        expect(find.text('Day 1 Squat'), findsOneWidget);
      },
    );
  });
}
