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
import 'package:workout_app/screens/nutrition_plan_active.dart';
import 'package:workout_app/screens/nutrition_plan_detail.dart';
import 'package:workout_app/screens/nutrition_plans_list.dart';
import 'package:workout_app/services/api_client.dart';
import 'package:workout_app/services/local_cache_store.dart';
import 'package:workout_app/src/api/nutrition_api.dart';
import 'package:workout_app/widgets/offline_snapshot_pill.dart';

void main() {
  const baseUrl = 'https://api.example.com';
  const userId = 'user-nutrition-42';

  late SharedPreferences prefs;
  late LocalCacheStore cacheStore;

  String cacheNamespace() =>
      '${Uri.encodeComponent(baseUrl)}:${Uri.encodeComponent(userId)}';

  String cacheKeyFor(String endpoint) {
    final clean = endpoint.startsWith('/') ? endpoint : '/$endpoint';
    final uri = Uri.parse('$baseUrl$clean');
    return 'cache:v1:${cacheNamespace()}:GET:${Uri.encodeComponent(uri.path)}';
  }

  Future<void> seedEndpoint({
    required String endpoint,
    required dynamic data,
    required int ttlSeconds,
    required List<String> groups,
    int ageSeconds = 1200,
  }) async {
    final nowEpoch = DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000;
    final savedAt = nowEpoch - ageSeconds;
    final key = cacheKeyFor(endpoint);
    await cacheStore.setEntry(
      key,
      data,
      ttlSeconds: ttlSeconds,
      groups: groups.map((g) => 'cache_group:v1:${cacheNamespace()}:$g').toList(),
    );
    final raw = prefs.getString(key)!;
    final decoded = jsonDecode(raw) as Map<String, dynamic>;
    decoded['savedAt'] = savedAt;
    await prefs.setString(key, jsonEncode(decoded));
  }

  ApiClient buildApiClient(http.Client httpClient) {
    return ApiClient(
      httpClient: httpClient,
      cacheStore: cacheStore,
      userIdProvider: () => userId,
      baseUrlProvider: () => baseUrl,
    );
  }

  Map<String, dynamic> sampleSession({
    String sessionId = 'sess-1',
    String date = '2026-12-20T09:00:00Z',
    String entryName = 'Rolled Oats',
    double calories = 380,
  }) {
    return {
      'id': 1,
      'user_id': userId,
      'session_id': sessionId,
      'date': date,
      'workout_id': 42,
      'entries': [
        {
          'name': entryName,
          'type': 'food',
          'dosage': 100.0,
          'unit': 'g',
          'calories': calories,
          'proteins': 14.0,
          'fats': 7.0,
          'carbs': 64.0,
        },
      ],
    };
  }

  Map<String, dynamic> sampleOverview({double targetKcal = 2400}) {
    return {
      'date': '2026-12-20',
      'target': {
        'id': 1,
        'user_id': userId,
        'daily_calories': targetKcal,
        'daily_proteins_g': 180.0,
        'daily_fats_g': 70.0,
        'daily_carbs_g': 260.0,
        'notes': 'Offline target note',
      },
      'actual_totals': {
        'calories': 900.0,
        'proteins_g': 70.0,
        'fats_g': 25.0,
        'carbs_g': 98.0,
        'entries_count': 2,
      },
      'remaining': {
        'calories': targetKcal - 900.0,
        'proteins_g': 110.0,
        'fats_g': 45.0,
        'carbs_g': 162.0,
        'entries_count': 0,
      },
      'sessions': const [],
    };
  }

  Widget wrapApp(
    Widget home, {
    List<Override> overrides = const [],
    double textScale = 1.0,
  }) {
    return ProviderScope(
      overrides: overrides,
      child: MaterialApp(
        locale: const Locale('en'),
        theme: AppTheme.darkTheme(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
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

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    cacheStore = LocalCacheStore.forTesting(prefs, maxEntries: 180);
  });

  tearDown(() {
    NutritionApi.resetApiClientForTesting();
  });

  group('NutritionApi SWR offline reads & cache invalidation', () {
    test('getAllSessionsSWRWithMeta emits cached list then offline fallback', () async {
      final endpoint = ApiConfig.getAllSessionsEndpoint();
      await seedEndpoint(
        endpoint: endpoint,
        data: [sampleSession(sessionId: 'sess-cached')],
        ttlSeconds: 600,
        groups: const [CacheGroups.nutritionSessions],
      );

      var requests = 0;
      NutritionApi.setApiClientForTesting(
        buildApiClient(
          MockClient((_) async {
            requests++;
            throw const SocketException('offline');
          }),
        ),
      );

      final snapshots = await NutritionApi.getAllSessionsSWRWithMeta().toList();
      expect(requests, 1);
      expect(snapshots, hasLength(2));
      expect(snapshots[0].fromCache, isTrue);
      expect(snapshots[0].isOfflineFallback, isFalse);
      expect(snapshots[0].data.first['session_id'], 'sess-cached');
      expect(snapshots[1].fromCache, isTrue);
      expect(snapshots[1].isOfflineFallback, isTrue);
      expect(snapshots[1].savedAt, isNotNull);
      expect(snapshots[1].lastError, isA<SocketException>());
    });

    test('getSessionSWRWithMeta emits cached session then offline fallback', () async {
      final endpoint = ApiConfig.getSessionEndpoint('sess-7');
      await seedEndpoint(
        endpoint: endpoint,
        data: sampleSession(sessionId: 'sess-7', entryName: 'Whey Isolate'),
        ttlSeconds: 900,
        groups: [
          CacheGroups.nutritionSessions,
          CacheGroups.nutritionSession('sess-7'),
        ],
      );

      var requests = 0;
      NutritionApi.setApiClientForTesting(
        buildApiClient(
          MockClient((_) async {
            requests++;
            throw const SocketException('offline');
          }),
        ),
      );

      final snapshots =
          await NutritionApi.getSessionSWRWithMeta('sess-7').toList();
      expect(requests, 1);
      expect(snapshots, hasLength(2));
      expect(snapshots[0].data?['session_id'], 'sess-7');
      expect(snapshots[1].isOfflineFallback, isTrue);
      expect(snapshots[1].savedAt, isNotNull);
      expect(snapshots[1].lastError, isA<SocketException>());
    });

    test('getNutritionOverviewSWRWithMeta emits cached overview then offline fallback', () async {
      final endpoint = ApiConfig.buildEndpoint('/workouts/supplements/overview');
      await seedEndpoint(
        endpoint: endpoint,
        data: sampleOverview(targetKcal: 2550),
        ttlSeconds: 300,
        groups: const [CacheGroups.nutritionOverview],
      );

      var requests = 0;
      NutritionApi.setApiClientForTesting(
        buildApiClient(
          MockClient((_) async {
            requests++;
            throw const SocketException('offline');
          }),
        ),
      );

      final snapshots =
          await NutritionApi.getNutritionOverviewSWRWithMeta().toList();
      expect(requests, 1);
      expect(snapshots, hasLength(2));
      expect(snapshots[0].data?['target']?['daily_calories'], 2550.0);
      expect(snapshots[1].isOfflineFallback, isTrue);
      expect(snapshots[1].savedAt, isNotNull);
      expect(snapshots[1].lastError, isA<SocketException>());
    });

    test('session mutations invalidate sessions, session(id), and overview groups', () async {
      final allEndpoint = ApiConfig.getAllSessionsEndpoint();
      final detailEndpoint = ApiConfig.getSessionEndpoint('sess-m');
      final otherDetailEndpoint = ApiConfig.getSessionEndpoint('sess-other');
      final overviewEndpoint =
          ApiConfig.buildEndpoint('/workouts/supplements/overview');

      Future<void> seedAll() async {
        await seedEndpoint(
          endpoint: allEndpoint,
          data: [sampleSession(sessionId: 'sess-m')],
          ttlSeconds: 600,
          groups: const [CacheGroups.nutritionSessions],
          ageSeconds: 0,
        );
        await seedEndpoint(
          endpoint: detailEndpoint,
          data: sampleSession(sessionId: 'sess-m'),
          ttlSeconds: 900,
          groups: [
            CacheGroups.nutritionSessions,
            CacheGroups.nutritionSession('sess-m'),
          ],
          ageSeconds: 0,
        );
        await seedEndpoint(
          endpoint: otherDetailEndpoint,
          data: sampleSession(sessionId: 'sess-other'),
          ttlSeconds: 900,
          groups: [
            CacheGroups.nutritionSessions,
            CacheGroups.nutritionSession('sess-other'),
          ],
          ageSeconds: 0,
        );
        await seedEndpoint(
          endpoint: overviewEndpoint,
          data: sampleOverview(),
          ttlSeconds: 300,
          groups: const [CacheGroups.nutritionOverview],
          ageSeconds: 0,
        );
      }

      NutritionApi.setApiClientForTesting(
        buildApiClient(
          MockClient((request) async {
            if (request.method == 'DELETE') {
              return http.Response(jsonEncode({'deleted': true}), 200);
            }
            return http.Response(
              jsonEncode({'session_id': 'sess-m', 'entries': const []}),
              200,
            );
          }),
        ),
      );

      // createSession
      await seedAll();
      await NutritionApi.createSession(
        sessionId: 'sess-m',
        entries: const [],
        date: '2026-12-20',
      );
      expect(await cacheStore.getEntry(cacheKeyFor(allEndpoint)), isNull);
      expect(await cacheStore.getEntry(cacheKeyFor(detailEndpoint)), isNull);
      expect(await cacheStore.getEntry(cacheKeyFor(overviewEndpoint)), isNull);

      // updateSession
      await seedAll();
      await NutritionApi.updateSession(
        'sess-m',
        entries: const [],
        date: '2026-12-20',
      );
      expect(await cacheStore.getEntry(cacheKeyFor(allEndpoint)), isNull);
      expect(await cacheStore.getEntry(cacheKeyFor(detailEndpoint)), isNull);
      expect(await cacheStore.getEntry(cacheKeyFor(overviewEndpoint)), isNull);

      // deleteSession
      await seedAll();
      final deleted = await NutritionApi.deleteSession('sess-m');
      expect(deleted, isTrue);
      expect(await cacheStore.getEntry(cacheKeyFor(allEndpoint)), isNull);
      expect(await cacheStore.getEntry(cacheKeyFor(detailEndpoint)), isNull);
      expect(await cacheStore.getEntry(cacheKeyFor(overviewEndpoint)), isNull);
    });

    test('upsertNutritionTarget invalidates overview without clearing sessions', () async {
      final allEndpoint = ApiConfig.getAllSessionsEndpoint();
      final overviewEndpoint =
          ApiConfig.buildEndpoint('/workouts/supplements/overview');
      await seedEndpoint(
        endpoint: allEndpoint,
        data: [sampleSession(sessionId: 'sess-keep')],
        ttlSeconds: 600,
        groups: const [CacheGroups.nutritionSessions],
        ageSeconds: 0,
      );
      await seedEndpoint(
        endpoint: overviewEndpoint,
        data: sampleOverview(),
        ttlSeconds: 300,
        groups: const [CacheGroups.nutritionOverview],
        ageSeconds: 0,
      );

      NutritionApi.setApiClientForTesting(
        buildApiClient(
          MockClient(
            (_) async => http.Response(
              jsonEncode({'daily_calories': 2700.0}),
              200,
            ),
          ),
        ),
      );

      await NutritionApi.upsertNutritionTarget(
        dailyCalories: 2700,
        dailyProteinsG: 190,
        dailyFatsG: 75,
        dailyCarbsG: 300,
      );
      expect(await cacheStore.getEntry(cacheKeyFor(overviewEndpoint)), isNull);
      expect(await cacheStore.getEntry(cacheKeyFor(allEndpoint)), isNotNull);
    });

    test('catalog mutations invalidate sessions and overview groups', () async {
      final allEndpoint = ApiConfig.getAllSessionsEndpoint();
      final overviewEndpoint =
          ApiConfig.buildEndpoint('/workouts/supplements/overview');

      Future<void> seedBoth() async {
        await seedEndpoint(
          endpoint: allEndpoint,
          data: [sampleSession()],
          ttlSeconds: 600,
          groups: const [CacheGroups.nutritionSessions],
          ageSeconds: 0,
        );
        await seedEndpoint(
          endpoint: overviewEndpoint,
          data: sampleOverview(),
          ttlSeconds: 300,
          groups: const [CacheGroups.nutritionOverview],
          ageSeconds: 0,
        );
      }

      NutritionApi.setApiClientForTesting(
        buildApiClient(
          MockClient((request) async {
            if (request.method == 'DELETE') {
              return http.Response(jsonEncode({'deleted': true}), 200);
            }
            return http.Response(jsonEncode({'id': 5}), 200);
          }),
        ),
      );

      await seedBoth();
      await NutritionApi.createFood(
        name: 'Rice',
        unit: 'g',
        dosage: 100,
        weightG: 100,
      );
      expect(await cacheStore.getEntry(cacheKeyFor(allEndpoint)), isNull);
      expect(await cacheStore.getEntry(cacheKeyFor(overviewEndpoint)), isNull);

      await seedBoth();
      await NutritionApi.updateSupplement(
        5,
        name: 'Creatine',
        unit: 'g',
        dosage: 5,
      );
      expect(await cacheStore.getEntry(cacheKeyFor(allEndpoint)), isNull);
      expect(await cacheStore.getEntry(cacheKeyFor(overviewEndpoint)), isNull);

      await seedBoth();
      await NutritionApi.deleteMedication(5);
      expect(await cacheStore.getEntry(cacheKeyFor(allEndpoint)), isNull);
      expect(await cacheStore.getEntry(cacheKeyFor(overviewEndpoint)), isNull);
    });
  });

  group('Nutrition screens OfflineSnapshotPill rendering', () {
    testWidgets(
      'NutritionPlansList renders cached sessions offline with OfflineSnapshotPill and clears on retry @ 320px 2.0x',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(320, 760));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final endpoint = ApiConfig.getAllSessionsEndpoint();
        await seedEndpoint(
          endpoint: endpoint,
          data: [sampleSession(sessionId: 'sess-offline-list')],
          ttlSeconds: 600,
          groups: const [CacheGroups.nutritionSessions],
        );

        var online = false;
        NutritionApi.setApiClientForTesting(
          buildApiClient(
            MockClient((_) async {
              if (!online) throw const SocketException('offline');
              return http.Response(
                jsonEncode([sampleSession(sessionId: 'sess-online-list')]),
                200,
              );
            }),
          ),
        );

        await tester.pumpWidget(
          wrapApp(const NutritionPlansList(), textScale: 2.0),
        );
        await tester.pumpAndSettle();

        expect(find.byType(OfflineSnapshotPill), findsOneWidget);
        expect(find.textContaining('sess-offline-list'), findsOneWidget);
        expect(tester.takeException(), isNull);

        online = true;
        await tester.tap(
          find.descendant(
            of: find.byType(OfflineSnapshotPill),
            matching: find.byIcon(Icons.refresh_rounded),
          ),
        );
        await tester.pump();
        await tester.pumpAndSettle();

        expect(find.byType(OfflineSnapshotPill), findsNothing);
        expect(find.textContaining('sess-online-list'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'NutritionPlanDetail keeps initial data visible and renders OfflineSnapshotPill offline',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(320, 760));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final initial = sampleSession(
          sessionId: 'sess-detail-9',
          entryName: 'Greek Yogurt',
          calories: 210,
        );
        await seedEndpoint(
          endpoint: ApiConfig.getSessionEndpoint('sess-detail-9'),
          data: initial,
          ttlSeconds: 900,
          groups: [
            CacheGroups.nutritionSessions,
            CacheGroups.nutritionSession('sess-detail-9'),
          ],
        );

        var online = false;
        NutritionApi.setApiClientForTesting(
          buildApiClient(
            MockClient((_) async {
              if (!online) throw const SocketException('offline');
              return http.Response(
                jsonEncode(
                  sampleSession(
                    sessionId: 'sess-detail-9',
                    entryName: 'Updated Salmon',
                    calories: 450,
                  ),
                ),
                200,
              );
            }),
          ),
        );

        await tester.pumpWidget(
          wrapApp(NutritionPlanDetail(sessionData: initial), textScale: 2.0),
        );
        await tester.pumpAndSettle();

        expect(find.byType(OfflineSnapshotPill), findsOneWidget);
        expect(find.text('210'), findsOneWidget);
        expect(tester.takeException(), isNull);

        online = true;
        await tester.tap(
          find.descendant(
            of: find.byType(OfflineSnapshotPill),
            matching: find.byIcon(Icons.refresh_rounded),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        await tester.pumpAndSettle();

        expect(find.byType(OfflineSnapshotPill), findsNothing);
        expect(find.text('450'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'NutritionPlanActive renders cached overview offline with OfflineSnapshotPill and single HTTP request @ 320px 2.0x',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(320, 760));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final endpoint =
            ApiConfig.buildEndpoint('/workouts/supplements/overview');
        await seedEndpoint(
          endpoint: endpoint,
          data: sampleOverview(targetKcal: 2600),
          ttlSeconds: 300,
          groups: const [CacheGroups.nutritionOverview],
        );

        var overviewRequests = 0;
        var online = false;
        NutritionApi.setApiClientForTesting(
          buildApiClient(
            MockClient((request) async {
              if (request.url.path.endsWith('/overview')) {
                overviewRequests++;
              }
              if (!online) throw const SocketException('offline');
              return http.Response(
                jsonEncode(sampleOverview(targetKcal: 2800)),
                200,
              );
            }),
          ),
        );

        await tester.pumpWidget(
          wrapApp(
            const NutritionPlanActive(),
            textScale: 2.0,
            overrides: [
              activeAppliedPlanSWRProvider.overrideWith(
                (ref) => Stream<AppliedCalendarPlan?>.value(null),
              ),
            ],
          ),
        );
        await tester.pumpAndSettle();

        expect(overviewRequests, 1);
        expect(find.byType(OfflineSnapshotPill), findsOneWidget);
        expect(find.text('2600'), findsOneWidget);
        expect(tester.takeException(), isNull);

        online = true;
        await tester.tap(
          find.descendant(
            of: find.byType(OfflineSnapshotPill),
            matching: find.byIcon(Icons.refresh_rounded),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        await tester.pumpAndSettle();

        expect(find.byType(OfflineSnapshotPill), findsNothing);
        expect(find.text('2800'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'NutritionPlanActive preserves calendarPlan.nutritionPlan fallback when overview fails cold',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(320, 760));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        NutritionApi.setApiClientForTesting(
          buildApiClient(
            MockClient((_) async => throw const SocketException('offline')),
          ),
        );

        final activePlan = AppliedCalendarPlan(
          id: 1,
          calendarPlanId: 10,
          isActive: true,
          startDate: DateTime(2026, 11, 1),
          endDate: DateTime(2026, 12, 1),
          calendarPlan: CalendarPlan(
            id: 10,
            name: 'Hypertrophy Block',
            schedule: const {},
            durationWeeks: 4,
            nutritionPlan: const {
              'kcal': 2850,
              'protein': 190,
              'fat': 75,
              'carbs': 340,
            },
          ),
          userMaxes: const [],
          nextWorkout: null,
        );

        await tester.pumpWidget(
          wrapApp(
            const NutritionPlanActive(),
            textScale: 2.0,
            overrides: [
              activeAppliedPlanSWRProvider.overrideWith(
                (ref) => Stream<AppliedCalendarPlan?>.value(activePlan),
              ),
            ],
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Hypertrophy Block'), findsOneWidget);
        expect(find.text('2850'), findsOneWidget);
        expect(find.text('190g'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
