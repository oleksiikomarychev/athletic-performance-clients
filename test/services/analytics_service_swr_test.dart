import 'dart:convert';
import 'dart:io';

import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:workout_app/config/api_config.dart';
import 'package:workout_app/config/cache_groups.dart';
import 'package:workout_app/services/analytics_service.dart';
import 'package:workout_app/services/api_client.dart';
import 'package:workout_app/services/local_cache_store.dart';

void main() {
  late SharedPreferences prefs;
  late LocalCacheStore cacheStore;

  const baseUrl = 'https://api.example.com';
  const userId = 'user-42';

  ApiClient createClient(http.Client httpClient) {
    return ApiClient(
      httpClient: httpClient,
      cacheStore: cacheStore,
      userIdProvider: () => userId,
      baseUrlProvider: () => baseUrl,
    );
  }

  Map<String, dynamic> profileAggregatesJson({
    int totalWorkouts = 12,
    double totalVolume = 15400.5,
  }) {
    return {
      'generated_at': '2026-12-24T12:00:00Z',
      'weeks': 48,
      'total_workouts': totalWorkouts,
      'total_volume': totalVolume,
      'active_days': 10,
      'max_day_volume': 2400.0,
      'activity_map': {
        '2026-12-20': {'session_count': 1, 'volume': 1800.0},
      },
      'completed_sessions': <dynamic>[],
    };
  }

  Map<String, dynamic> workoutHistoryJson({int workoutId = 7}) {
    return {
      'items': [
        {
          'workout_id': workoutId,
          'order_index': 1,
          'date': '2026-12-20T10:00:00Z',
          'metrics': {'tonnage_sum': 2500.0},
          'actual_metrics': {'tonnage_sum': 2450.0},
        },
      ],
      'totals': {'tonnage_sum': 2500.0},
      'meta': {'layers': ['all']},
    };
  }

  Map<String, dynamic> metricsJson({double value = 125.0}) {
    return {
      'items': [
        {'x': '2026-12-20', 'y': value},
      ],
      'one_rm': [
        {'date': '2026-12-20', 'value': 140.0},
      ],
    };
  }

  setUp(() async {
    dotenv.testLoad(fileInput: 'LOCAL_API_BASE_URL=$baseUrl');
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    cacheStore = LocalCacheStore.forTesting(prefs, maxEntries: 180);
  });

  group('AnalyticsService.getProfileAggregatesSWR', () {
    test(
      'returns cached snapshot with isOfflineFallback metadata when offline',
      () async {
        final onlineService = AnalyticsService(
          createClient(
            MockClient((request) async {
              expect(request.url.path, '/${ApiConfig.profileAggregatesEndpoint}');
              expect(request.url.queryParameters['weeks'], '48');
              expect(request.url.queryParameters['limit'], '20');
              expect(request.url.queryParameters.containsKey('user_id'), isFalse);
              return http.Response(
                jsonEncode(profileAggregatesJson(totalWorkouts: 18)),
                200,
              );
            }),
          ),
        );

        final warm = await onlineService.getProfileAggregatesSWRWithMeta().toList();
        expect(warm, hasLength(1));
        expect(warm[0].fromCache, isFalse);
        expect(warm[0].isOfflineFallback, isFalse);
        expect(warm[0].data['total_workouts'], 18);

        final offlineService = AnalyticsService(
          createClient(
            MockClient((_) async => throw const SocketException('offline')),
          ),
        );

        final snapshots =
            await offlineService.getProfileAggregatesSWRWithMeta().toList();
        expect(snapshots, hasLength(2));
        expect(snapshots[0].fromCache, isTrue);
        expect(snapshots[0].isOfflineFallback, isFalse);
        expect(snapshots[0].data['total_workouts'], 18);

        expect(snapshots[1].fromCache, isTrue);
        expect(snapshots[1].isOfflineFallback, isTrue);
        expect(snapshots[1].savedAt, isNotNull);
        expect(snapshots[1].lastError, isA<SocketException>());
        expect(snapshots[1].data['total_workouts'], 18);

        final plainEmissions =
            await offlineService.getProfileAggregatesSWR().toList();
        expect(plainEmissions, hasLength(1));
        expect(plainEmissions[0]['total_workouts'], 18);
      },
    );

    test(
      'assigns CacheGroups.profileAggregates when userId is null/empty and CacheGroups.publicProfile(userId) when provided',
      () async {
        var ownHits = 0;
        var publicHits = 0;
        final client = createClient(
          MockClient((request) async {
            final uid = request.url.queryParameters['user_id'];
            if (uid == 'coach-99') {
              publicHits++;
              return http.Response(
                jsonEncode(profileAggregatesJson(totalWorkouts: 100 + publicHits)),
                200,
              );
            }
            ownHits++;
            return http.Response(
              jsonEncode(profileAggregatesJson(totalWorkouts: ownHits)),
              200,
            );
          }),
        );
        final service = AnalyticsService(client);

        // Warm both own and public caches
        await service.getProfileAggregatesSWRWithMeta().drain<void>();
        await service
            .getProfileAggregatesSWRWithMeta(userId: 'coach-99')
            .drain<void>();
        expect(ownHits, 1);
        expect(publicHits, 1);

        // Invalidating profileAggregates removes only own entry (not public)
        await client.invalidateCacheGroups(const [CacheGroups.profileAggregates]);

        final ownAfterAggInvalidate = await service
            .getProfileAggregatesSWRWithMeta(skipNetworkIfFresh: true)
            .toList();
        expect(ownAfterAggInvalidate, hasLength(1));
        expect(ownAfterAggInvalidate[0].fromCache, isFalse);
        expect(ownHits, 2);

        final publicAfterAggInvalidate = await service
            .getProfileAggregatesSWRWithMeta(
              userId: 'coach-99',
              skipNetworkIfFresh: true,
            )
            .toList();
        expect(publicAfterAggInvalidate, hasLength(1));
        expect(publicAfterAggInvalidate[0].fromCache, isTrue);
        expect(publicHits, 1);

        // Invalidating publicProfile('coach-99') removes only public entry (not own)
        await client.invalidateCacheGroups([CacheGroups.publicProfile('coach-99')]);

        final ownAfterPublicInvalidate = await service
            .getProfileAggregatesSWRWithMeta(skipNetworkIfFresh: true)
            .toList();
        expect(ownAfterPublicInvalidate, hasLength(1));
        expect(ownAfterPublicInvalidate[0].fromCache, isTrue);
        expect(ownHits, 2);

        final publicAfterPublicInvalidate = await service
            .getProfileAggregatesSWRWithMeta(
              userId: 'coach-99',
              skipNetworkIfFresh: true,
            )
            .toList();
        expect(publicAfterPublicInvalidate, hasLength(1));
        expect(publicAfterPublicInvalidate[0].fromCache, isFalse);
        expect(publicHits, 2);
      },
    );

    test('cold-cache offline rethrows SocketException', () async {
      final offlineService = AnalyticsService(
        createClient(
          MockClient((_) async => throw const SocketException('offline')),
        ),
      );
      await expectLater(
        offlineService.getProfileAggregatesSWRWithMeta().toList(),
        throwsA(isA<SocketException>()),
      );
    });
  });

  group('AnalyticsService.getWorkoutHistoryAnalyticsSWR', () {
    test(
      'returns parsed cached snapshot with isOfflineFallback metadata and uses CacheGroups.analytics',
      () async {
        var hits = 0;
        final onlineClient = createClient(
          MockClient((request) async {
            hits++;
            expect(
              request.url.path,
              '/${ApiConfig.workoutsAnalyticsHistoryEndpoint}',
            );
            expect(request.url.queryParameters['days'], '365');
            expect(request.url.queryParameters['include_meta'], 'true');
            expect(request.url.queryParameters['top_layers_limit'], '50');
            expect(request.url.queryParametersAll['layers'], ['muscle:chest']);
            return http.Response(
              jsonEncode(workoutHistoryJson(workoutId: 10 + hits)),
              200,
            );
          }),
        );
        final onlineService = AnalyticsService(onlineClient);

        final warm = await onlineService
            .getWorkoutHistoryAnalyticsSWRWithMeta(
              days: 365,
              layers: const ['muscle:chest'],
            )
            .toList();
        expect(warm, hasLength(1));
        expect(warm[0].fromCache, isFalse);
        expect(warm[0].isOfflineFallback, isFalse);
        expect(warm[0].data?.items.single.workoutId, 11);

        final offlineService = AnalyticsService(
          createClient(
            MockClient((_) async => throw const SocketException('offline')),
          ),
        );

        final snapshots = await offlineService
            .getWorkoutHistoryAnalyticsSWRWithMeta(
              days: 365,
              layers: const ['muscle:chest'],
            )
            .toList();
        expect(snapshots, hasLength(2));
        expect(snapshots[0].fromCache, isTrue);
        expect(snapshots[0].isOfflineFallback, isFalse);
        expect(snapshots[1].fromCache, isTrue);
        expect(snapshots[1].isOfflineFallback, isTrue);
        expect(snapshots[1].savedAt, isNotNull);
        expect(snapshots[1].lastError, isA<SocketException>());
        expect(snapshots[1].data?.items.single.workoutId, 11);

        final plainEmissions = await offlineService
            .getWorkoutHistoryAnalyticsSWR(
              days: 365,
              layers: const ['muscle:chest'],
            )
            .toList();
        expect(plainEmissions, hasLength(1));
        expect(plainEmissions[0]?.items.single.workoutId, 11);

        // Invalidate CacheGroups.analytics clears cached entry
        await onlineClient.invalidateCacheGroups(const [CacheGroups.analytics]);
        final refetched = await onlineService
            .getWorkoutHistoryAnalyticsSWRWithMeta(
              days: 365,
              layers: const ['muscle:chest'],
              skipNetworkIfFresh: true,
            )
            .toList();
        expect(refetched, hasLength(1));
        expect(refetched[0].fromCache, isFalse);
        expect(refetched[0].data?.items.single.workoutId, 12);
        expect(hits, 2);
      },
    );

    test('cold-cache offline rethrows SocketException', () async {
      final offlineService = AnalyticsService(
        createClient(
          MockClient((_) async => throw const SocketException('offline')),
        ),
      );
      await expectLater(
        offlineService.getWorkoutHistoryAnalyticsSWRWithMeta().toList(),
        throwsA(isA<SocketException>()),
      );
    });
  });

  group('AnalyticsService.fetchMetricsSWR', () {
    test(
      'forwards queryParams, exposes offline fallback metadata, and uses CacheGroups.analytics',
      () async {
        final dateFrom = DateTime.utc(2026, 1, 1);
        final dateTo = DateTime.utc(2026, 12, 31);
        var hits = 0;

        final onlineClient = createClient(
          MockClient((request) async {
            hits++;
            expect(request.url.path, '/${ApiConfig.workoutMetricsEndpoint}');
            expect(request.url.queryParameters['plan_id'], '5');
            expect(request.url.queryParameters['metric_x'], 'date');
            expect(request.url.queryParameters['metric_y'], 'tonnage');
            expect(
              request.url.queryParameters['date_from'],
              dateFrom.toIso8601String(),
            );
            expect(
              request.url.queryParameters['date_to'],
              dateTo.toIso8601String(),
            );
            return http.Response(
              jsonEncode(metricsJson(value: 100.0 + hits)),
              200,
            );
          }),
        );
        final onlineService = AnalyticsService(onlineClient);

        final warm = await onlineService
            .fetchMetricsSWRWithMeta(
              planId: 5,
              metricX: 'date',
              metricY: 'tonnage',
              dateFrom: dateFrom,
              dateTo: dateTo,
            )
            .toList();
        expect(warm, hasLength(1));
        expect(warm[0].fromCache, isFalse);
        expect(warm[0].isOfflineFallback, isFalse);
        expect((warm[0].data['items'] as List).single['y'], 101.0);

        final offlineService = AnalyticsService(
          createClient(
            MockClient((_) async => throw const SocketException('offline')),
          ),
        );

        final snapshots = await offlineService
            .fetchMetricsSWRWithMeta(
              planId: 5,
              metricX: 'date',
              metricY: 'tonnage',
              dateFrom: dateFrom,
              dateTo: dateTo,
            )
            .toList();
        expect(snapshots, hasLength(2));
        expect(snapshots[0].fromCache, isTrue);
        expect(snapshots[0].isOfflineFallback, isFalse);
        expect(snapshots[1].fromCache, isTrue);
        expect(snapshots[1].isOfflineFallback, isTrue);
        expect(snapshots[1].savedAt, isNotNull);
        expect(snapshots[1].lastError, isA<SocketException>());
        expect((snapshots[1].data['items'] as List).single['y'], 101.0);

        final plainEmissions = await offlineService
            .fetchMetricsSWR(
              planId: 5,
              metricX: 'date',
              metricY: 'tonnage',
              dateFrom: dateFrom,
              dateTo: dateTo,
            )
            .toList();
        expect(plainEmissions, hasLength(1));
        expect((plainEmissions[0]['items'] as List).single['y'], 101.0);

        // Invalidate CacheGroups.analytics clears cached entry
        await onlineClient.invalidateCacheGroups(const [CacheGroups.analytics]);
        final refetched = await onlineService
            .fetchMetricsSWRWithMeta(
              planId: 5,
              metricX: 'date',
              metricY: 'tonnage',
              dateFrom: dateFrom,
              dateTo: dateTo,
              skipNetworkIfFresh: true,
            )
            .toList();
        expect(refetched, hasLength(1));
        expect(refetched[0].fromCache, isFalse);
        expect((refetched[0].data['items'] as List).single['y'], 102.0);
        expect(hits, 2);
      },
    );

    test('cold-cache offline rethrows SocketException', () async {
      final offlineService = AnalyticsService(
        createClient(
          MockClient((_) async => throw const SocketException('offline')),
        ),
      );
      await expectLater(
        offlineService
            .fetchMetricsSWRWithMeta(
              planId: 5,
              metricX: 'date',
              metricY: 'tonnage',
            )
            .toList(),
        throwsA(isA<SocketException>()),
      );
    });
  });
}
