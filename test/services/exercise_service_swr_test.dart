import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:workout_app/config/api_config.dart';
import 'package:workout_app/config/cache_groups.dart';
import 'package:workout_app/models/exercise_definition.dart';
import 'package:workout_app/providers/exercise_pagination_provider.dart';
import 'package:workout_app/services/api_client.dart';
import 'package:workout_app/services/exercise_service.dart';
import 'package:workout_app/services/local_cache_store.dart';

void main() {
  late SharedPreferences prefs;
  late LocalCacheStore cacheStore;

  const baseUrl = 'https://api.example.com';
  const userId = 'user-42';

  String cacheKeyFor(String requestId) {
    final ns = '${Uri.encodeComponent(baseUrl)}:${Uri.encodeComponent(userId)}';
    return 'cache:v1:$ns:GET:${Uri.encodeComponent(requestId)}';
  }

  Map<String, dynamic> exerciseJson(
    int id,
    String name, {
    String muscleGroup = 'Chest',
    String equipment = 'Barbell',
  }) {
    return {
      'id': id,
      'name': name,
      'muscle_group': muscleGroup,
      'equipment': equipment,
    };
  }

  ApiClient createClient(http.Client httpClient, {LocalCacheStore? store}) {
    return ApiClient(
      httpClient: httpClient,
      cacheStore: store ?? cacheStore,
      userIdProvider: () => userId,
      baseUrlProvider: () => baseUrl,
    );
  }

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    cacheStore = LocalCacheStore.forTesting(prefs, maxEntries: 180);
  });

  group('ExerciseService SWR', () {
    test('getExerciseDefinitionsSWRWithMeta returns cached catalog offline', () async {
      final onlineService = ExerciseService(
        createClient(
          MockClient((request) async {
            expect(request.url.path, '/${ApiConfig.exerciseDefinitionsEndpoint}');
            expect(request.url.queryParameters, {'limit': '50', 'offset': '0'});
            return http.Response(
              jsonEncode([
                exerciseJson(1, 'Bench Press'),
                exerciseJson(2, 'Squat', muscleGroup: 'Legs'),
              ]),
              200,
            );
          }),
        ),
      );

      final warm = await onlineService
          .getExerciseDefinitionsSWRWithMeta(limit: 50, offset: 0)
          .toList();
      expect(warm, hasLength(1));
      expect(warm[0].fromCache, isFalse);
      expect(warm[0].data.map((e) => e.name), ['Bench Press', 'Squat']);

      final offlineService = ExerciseService(
        createClient(
          MockClient((_) async => throw const SocketException('offline')),
        ),
      );

      final snapshots = await offlineService
          .getExerciseDefinitionsSWRWithMeta(limit: 50, offset: 0)
          .toList();
      expect(snapshots, hasLength(2));
      expect(snapshots[0].fromCache, isTrue);
      expect(snapshots[0].isOfflineFallback, isFalse);
      expect(snapshots[0].data.map((e) => e.name), ['Bench Press', 'Squat']);

      expect(snapshots[1].fromCache, isTrue);
      expect(snapshots[1].isOfflineFallback, isTrue);
      expect(snapshots[1].savedAt, isNotNull);
      expect(snapshots[1].lastError, isA<SocketException>());
      expect(snapshots[1].data.map((e) => e.name), ['Bench Press', 'Squat']);
    });

    test('default unfiltered page 0 is pinned with 3600s TTL; filtered is unpinned with 600s TTL', () async {
      final smallStore = LocalCacheStore.forTesting(prefs, maxEntries: 2);
      final client = createClient(
        MockClient((request) async {
          return http.Response(
            jsonEncode([exerciseJson(1, 'Bench Press')]),
            200,
          );
        }),
        store: smallStore,
      );
      final service = ExerciseService(client);

      await service
          .getExerciseDefinitionsSWRWithMeta(limit: 50, offset: 0)
          .drain<void>();
      await service
          .getExerciseDefinitionsSWRWithMeta(
            limit: 50,
            offset: 0,
            muscleGroups: const ['Chest'],
          )
          .drain<void>();

      final defaultKey = cacheKeyFor(
        '/${ApiConfig.exerciseDefinitionsEndpoint}?limit=50&offset=0',
      );
      final filteredKey = cacheKeyFor(
        '/${ApiConfig.exerciseDefinitionsEndpoint}?limit=50&muscle_group=Chest&offset=0',
      );

      final defaultRaw = jsonDecode(prefs.getString(defaultKey)!) as Map<String, dynamic>;
      final filteredRaw = jsonDecode(prefs.getString(filteredKey)!) as Map<String, dynamic>;
      expect(defaultRaw['ttlSeconds'], 3600);
      expect(filteredRaw['ttlSeconds'], 600);

      // Push two more unpinned entries to force LRU eviction beyond maxEntries=2.
      await service
          .getExerciseDefinitionsSWRWithMeta(
            limit: 50,
            offset: 0,
            muscleGroups: const ['Back'],
          )
          .drain<void>();
      await service
          .getExerciseDefinitionsSWRWithMeta(
            limit: 50,
            offset: 0,
            muscleGroups: const ['Legs'],
          )
          .drain<void>();

      // Pinned default page 0 survives eviction while filtered Chest page is evicted.
      expect(prefs.getString(defaultKey), isNotNull);
      expect(prefs.getString(filteredKey), isNull);
    });

    test('free-text search bypasses persistent cache', () async {
      final service = ExerciseService(
        createClient(
          MockClient((request) async {
            expect(request.url.queryParameters['search'], 'bench');
            return http.Response(
              jsonEncode([exerciseJson(1, 'Bench Press')]),
              200,
            );
          }),
        ),
      );

      final snapshots = await service
          .getExerciseDefinitionsSWRWithMeta(limit: 20, offset: 0, search: 'bench')
          .toList();

      expect(snapshots, hasLength(1));
      expect(snapshots[0].fromCache, isFalse);
      expect(snapshots[0].data.single.name, 'Bench Press');

      final cacheKeys = prefs.getKeys().where((k) => k.startsWith('cache:v1:'));
      expect(cacheKeys, isEmpty);
    });

    test('getExerciseDefinitionSWRWithMeta supports offline detail read', () async {
      final onlineService = ExerciseService(
        createClient(
          MockClient((request) async {
            expect(
              request.url.path,
              '/${ApiConfig.exerciseDefinitionByIdEndpoint('7')}',
            );
            return http.Response(
              jsonEncode(exerciseJson(7, 'Overhead Press', muscleGroup: 'Shoulders')),
              200,
            );
          }),
        ),
      );

      final warm = await onlineService.getExerciseDefinitionSWR(7).toList();
      expect(warm.single.name, 'Overhead Press');

      final offlineService = ExerciseService(
        createClient(
          MockClient((_) async => throw const SocketException('offline')),
        ),
      );

      final snapshots = await offlineService
          .getExerciseDefinitionSWRWithMeta(7)
          .toList();
      expect(snapshots, hasLength(2));
      expect(snapshots[0].fromCache, isTrue);
      expect(snapshots[0].data.id, 7);
      expect(snapshots[1].isOfflineFallback, isTrue);
      expect(snapshots[1].savedAt, isNotNull);
      expect(snapshots[1].data.name, 'Overhead Press');
    });

    test('getMusclesSWR pins response with 3600s TTL and serves offline', () async {
      final onlineService = ExerciseService(
        createClient(
          MockClient((request) async {
            expect(request.url.path, '/${ApiConfig.musclesEndpoint}');
            return http.Response(
              jsonEncode([
                {'key': 'pectoralis_major', 'label': 'Pectoralis Major', 'group': 'Chest'},
                {'key': 'latissimus_dorsi', 'label': 'Latissimus Dorsi', 'group': 'Back'},
              ]),
              200,
            );
          }),
        ),
      );

      final warm = await onlineService.getMusclesSWR().toList();
      expect(warm.single.map((m) => m.group), ['Chest', 'Back']);

      final musclesKey = cacheKeyFor('/${ApiConfig.musclesEndpoint}');
      final raw = jsonDecode(prefs.getString(musclesKey)!) as Map<String, dynamic>;
      expect(raw['ttlSeconds'], 3600);

      final offlineService = ExerciseService(
        createClient(
          MockClient((_) async => throw const SocketException('offline')),
        ),
      );

      final snapshots = await offlineService.getMusclesSWRWithMeta().toList();
      expect(snapshots, hasLength(2));
      expect(snapshots[0].fromCache, isTrue);
      expect(snapshots[1].isOfflineFallback, isTrue);
      expect(snapshots[1].data.map((m) => m.group), ['Chest', 'Back']);
    });

    test('mutations invalidate exercisesCatalog and specific exerciseDetail', () async {
      final client = createClient(
        MockClient((request) async {
          if (request.method == 'GET') {
            if (request.url.path == '/${ApiConfig.exerciseDefinitionsEndpoint}') {
              return http.Response(
                jsonEncode([exerciseJson(1, 'Bench'), exerciseJson(2, 'Squat')]),
                200,
              );
            }
            if (request.url.path ==
                '/${ApiConfig.exerciseDefinitionByIdEndpoint('1')}') {
              return http.Response(jsonEncode(exerciseJson(1, 'Bench')), 200);
            }
            if (request.url.path ==
                '/${ApiConfig.exerciseDefinitionByIdEndpoint('2')}') {
              return http.Response(jsonEncode(exerciseJson(2, 'Squat')), 200);
            }
            if (request.url.path == '/${ApiConfig.musclesEndpoint}') {
              return http.Response(
                jsonEncode([
                  {'key': 'chest', 'label': 'Chest', 'group': 'Chest'},
                ]),
                200,
              );
            }
          }
          if (request.method == 'POST') {
            return http.Response(jsonEncode(exerciseJson(3, 'Deadlift')), 201);
          }
          if (request.method == 'PUT') {
            return http.Response(jsonEncode(exerciseJson(1, 'Bench v2')), 200);
          }
          if (request.method == 'DELETE') {
            return http.Response('', 204);
          }
          return http.Response('unexpected', 500);
        }),
      );
      final service = ExerciseService(client);

      final catalogKey = cacheKeyFor('/${ApiConfig.exerciseDefinitionsEndpoint}');
      final detail1Key = cacheKeyFor('/${ApiConfig.exerciseDefinitionByIdEndpoint('1')}');
      final detail2Key = cacheKeyFor('/${ApiConfig.exerciseDefinitionByIdEndpoint('2')}');
      final musclesKey = cacheKeyFor('/${ApiConfig.musclesEndpoint}');

      Future<void> warmAll() async {
        await service.getExerciseDefinitionsSWR().drain<void>();
        await service.getExerciseDefinitionSWR(1).drain<void>();
        await service.getExerciseDefinitionSWR(2).drain<void>();
        await service.getMusclesSWR().drain<void>();
      }

      // create invalidates catalog (and entries tagged with exercisesCatalog), keeps muscles.
      await warmAll();
      await service.createExerciseDefinition(
        const ExerciseDefinition(name: 'Deadlift', muscleGroup: 'Back'),
      );
      expect(prefs.getString(catalogKey), isNull);
      expect(prefs.getString(musclesKey), isNotNull);

      // update invalidates catalog + exerciseDetail(1) without touching muscles or exerciseDetail(2)-only entries.
      await warmAll();
      await client.setCachedGet(
        'api/v1/exercises/definitions/1-meta',
        {'id': 1},
        ttlSeconds: 3600,
        groups: [CacheGroups.exerciseDetail(1)],
      );
      await client.setCachedGet(
        'api/v1/exercises/definitions/2-meta',
        {'id': 2},
        ttlSeconds: 3600,
        groups: [CacheGroups.exerciseDetail(2)],
      );
      final meta1Key = cacheKeyFor('/api/v1/exercises/definitions/1-meta');
      final meta2Key = cacheKeyFor('/api/v1/exercises/definitions/2-meta');

      await service.updateExerciseDefinition(
        const ExerciseDefinition(id: 1, name: 'Bench v2', muscleGroup: 'Chest'),
      );
      expect(prefs.getString(catalogKey), isNull);
      expect(prefs.getString(detail1Key), isNull);
      expect(prefs.getString(detail2Key), isNull);
      expect(prefs.getString(meta1Key), isNull);
      expect(prefs.getString(meta2Key), isNotNull);
      expect(prefs.getString(musclesKey), isNotNull);

      // delete invalidates catalog + exerciseDetail(1) without touching muscles or exerciseDetail(2)-only entries.
      await warmAll();
      await client.setCachedGet(
        'api/v1/exercises/definitions/1-meta',
        {'id': 1},
        ttlSeconds: 3600,
        groups: [CacheGroups.exerciseDetail(1)],
      );
      final deleted = await service.deleteExerciseDefinition(1);
      expect(deleted, isTrue);
      expect(prefs.getString(catalogKey), isNull);
      expect(prefs.getString(detail1Key), isNull);
      expect(prefs.getString(meta1Key), isNull);
      expect(prefs.getString(meta2Key), isNotNull);
      expect(prefs.getString(musclesKey), isNotNull);
    });
  });

  group('PaginatedExercisesNotifier SWR hydration', () {
    test('hydrates cached page 0 offline with isOfflineFallback and savedAt', () async {
      final onlineService = ExerciseService(
        createClient(
          MockClient((_) async {
            return http.Response(
              jsonEncode([exerciseJson(1, 'Bench Press')]),
              200,
            );
          }),
        ),
      );
      await onlineService
          .getExerciseDefinitionsSWRWithMeta(limit: 50, offset: 0)
          .drain<void>();

      final offlineService = ExerciseService(
        createClient(
          MockClient((_) async => throw const SocketException('offline')),
        ),
      );
      final notifier = PaginatedExercisesNotifier(offlineService);

      await notifier.refresh();
      expect(notifier.state.exercises.map((e) => e.name), ['Bench Press']);
      expect(notifier.state.isOfflineFallback, isTrue);
      expect(notifier.state.savedAt, isNotNull);
      expect(notifier.state.isLoading, isFalse);
      expect(notifier.state.offset, 1);
      expect(notifier.state.hasMore, isFalse);
    });
  });
}
