import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:workout_app/services/api_client.dart';
import 'package:workout_app/services/local_cache_store.dart';

void main() {
  late SharedPreferences prefs;
  late LocalCacheStore cacheStore;

  const baseUrlA = 'https://api-a.example.com';
  const baseUrlB = 'https://api-b.example.com';

  String cacheKeyFor({
    required String baseUrl,
    required String userId,
    required String path,
  }) {
    final ns = '${Uri.encodeComponent(baseUrl)}:${Uri.encodeComponent(userId)}';
    return 'cache:v1:$ns:GET:${Uri.encodeComponent(path)}';
  }

  Future<void> seedRawEntry({
    required String baseUrl,
    required String userId,
    required String path,
    required dynamic data,
    required int savedAtEpochSeconds,
    required int ttlSeconds,
  }) async {
    final key = cacheKeyFor(baseUrl: baseUrl, userId: userId, path: path);
    await prefs.setString(
      key,
      jsonEncode({
        'v': 1,
        'savedAt': savedAtEpochSeconds,
        'ttlSeconds': ttlSeconds,
        'data': data,
      }),
    );
  }

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    cacheStore = LocalCacheStore.forTesting(prefs, maxEntries: 180);
  });

  group('ApiClient.getSWRWithMeta', () {
    test('yields stale cached data immediately then emits fresh refresh', () async {
      final oldSavedAt =
          DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000 - 3600;
      await seedRawEntry(
        baseUrl: baseUrlA,
        userId: 'user-1',
        path: '/api/v1/profile',
        data: {'name': 'Old Name'},
        savedAtEpochSeconds: oldSavedAt,
        ttlSeconds: 60,
      );

      var networkCalls = 0;
      final client = ApiClient(
        httpClient: MockClient((request) async {
          networkCalls++;
          return http.Response(jsonEncode({'name': 'Fresh Name'}), 200);
        }),
        cacheStore: cacheStore,
        userIdProvider: () => 'user-1',
        baseUrlProvider: () => baseUrlA,
      );

      final snapshots = await client
          .getSWRWithMeta('/api/v1/profile', ttlSeconds: 60)
          .toList();

      expect(networkCalls, 1);
      expect(snapshots, hasLength(2));

      expect(snapshots[0].data, {'name': 'Old Name'});
      expect(snapshots[0].fromCache, isTrue);
      expect(snapshots[0].isExpired, isTrue);
      expect(snapshots[0].isOfflineFallback, isFalse);
      expect(
        snapshots[0].savedAt,
        DateTime.fromMillisecondsSinceEpoch(oldSavedAt * 1000, isUtc: true),
      );
      expect(snapshots[0].lastError, isNull);

      expect(snapshots[1].data, {'name': 'Fresh Name'});
      expect(snapshots[1].fromCache, isFalse);
      expect(snapshots[1].isExpired, isFalse);
      expect(snapshots[1].isOfflineFallback, isFalse);
      expect(snapshots[1].savedAt, isNotNull);
      expect(snapshots[1].lastError, isNull);
    });

    test('emits fresh snapshot when expired cache matches network payload', () async {
      final oldSavedAt =
          DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000 - 3600;
      await seedRawEntry(
        baseUrl: baseUrlA,
        userId: 'user-1',
        path: '/api/v1/profile',
        data: {'name': 'Same Name'},
        savedAtEpochSeconds: oldSavedAt,
        ttlSeconds: 60,
      );

      final client = ApiClient(
        httpClient: MockClient((request) async {
          return http.Response(jsonEncode({'name': 'Same Name'}), 200);
        }),
        cacheStore: cacheStore,
        userIdProvider: () => 'user-1',
        baseUrlProvider: () => baseUrlA,
      );

      final snapshots = await client
          .getSWRWithMeta('/api/v1/profile', ttlSeconds: 60)
          .toList();

      expect(snapshots, hasLength(2));
      expect(snapshots[0].fromCache, isTrue);
      expect(snapshots[0].isExpired, isTrue);
      expect(snapshots[1].fromCache, isFalse);
      expect(snapshots[1].isExpired, isFalse);
      expect(snapshots[1].isOfflineFallback, isFalse);
    });

    test(
      'offline fallback emits cached snapshot with isOfflineFallback, lastError, and preserved savedAt',
      () async {
        final savedAtEpoch =
            DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000 - 120;
        final expectedSavedAt = DateTime.fromMillisecondsSinceEpoch(
          savedAtEpoch * 1000,
          isUtc: true,
        );
        await seedRawEntry(
          baseUrl: baseUrlA,
          userId: 'user-1',
          path: '/api/v1/plans/active',
          data: {'id': 42, 'name': 'Strength Block'},
          savedAtEpochSeconds: savedAtEpoch,
          ttlSeconds: 60,
        );

        final client = ApiClient(
          httpClient: MockClient((request) async {
            throw const SocketException('No internet connection');
          }),
          cacheStore: cacheStore,
          userIdProvider: () => 'user-1',
          baseUrlProvider: () => baseUrlA,
        );

        final snapshots = await client
            .getSWRWithMeta('/api/v1/plans/active', ttlSeconds: 60)
            .toList();

        expect(snapshots, hasLength(2));
        expect(snapshots[0].fromCache, isTrue);
        expect(snapshots[0].isOfflineFallback, isFalse);
        expect(snapshots[0].savedAt, expectedSavedAt);

        expect(snapshots[1].data, {'id': 42, 'name': 'Strength Block'});
        expect(snapshots[1].fromCache, isTrue);
        expect(snapshots[1].isExpired, isTrue);
        expect(snapshots[1].isOfflineFallback, isTrue);
        expect(snapshots[1].savedAt, expectedSavedAt);
        expect(snapshots[1].lastError, isA<SocketException>());
      },
    );

    test('cold cache with network failure rethrows', () async {
      final client = ApiClient(
        httpClient: MockClient((request) async {
          throw const SocketException('Offline');
        }),
        cacheStore: cacheStore,
        userIdProvider: () => 'user-1',
        baseUrlProvider: () => baseUrlA,
      );

      expect(
        () => client
            .getSWRWithMeta('/api/v1/plans/active', ttlSeconds: 60)
            .toList(),
        throwsA(isA<SocketException>()),
      );
    });

    test('skipNetworkIfFresh skips HTTP call when cache entry is fresh', () async {
      final nowEpoch = DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000;
      await seedRawEntry(
        baseUrl: baseUrlA,
        userId: 'user-1',
        path: '/api/v1/rpe-table',
        data: {'rows': [1, 2, 3]},
        savedAtEpochSeconds: nowEpoch,
        ttlSeconds: 3600,
      );

      var networkCalls = 0;
      final client = ApiClient(
        httpClient: MockClient((request) async {
          networkCalls++;
          return http.Response(jsonEncode({'rows': [9]}), 200);
        }),
        cacheStore: cacheStore,
        userIdProvider: () => 'user-1',
        baseUrlProvider: () => baseUrlA,
      );

      final snapshots = await client
          .getSWRWithMeta(
            '/api/v1/rpe-table',
            ttlSeconds: 3600,
            skipNetworkIfFresh: true,
          )
          .toList();

      expect(networkCalls, 0);
      expect(snapshots, hasLength(1));
      expect(snapshots[0].data, {'rows': [1, 2, 3]});
      expect(snapshots[0].fromCache, isTrue);
      expect(snapshots[0].isExpired, isFalse);
      expect(snapshots[0].isOfflineFallback, isFalse);
    });

    test('forwards pinned flag to LocalCacheStore via getSWRWithMeta and setCachedGet', () async {
      final smallStore = LocalCacheStore.forTesting(prefs, maxEntries: 2);
      final client = ApiClient(
        httpClient: MockClient((request) async {
          return http.Response(
            jsonEncode({'path': request.url.path}),
            200,
          );
        }),
        cacheStore: smallStore,
        userIdProvider: () => 'user-1',
        baseUrlProvider: () => baseUrlA,
      );

      await client
          .getSWRWithMeta('/api/v1/pinned', ttlSeconds: 300, pinned: true)
          .toList();
      await client
          .getSWRWithMeta('/api/v1/unpinned-1', ttlSeconds: 300, pinned: false)
          .toList();
      await client
          .getSWRWithMeta('/api/v1/unpinned-2', ttlSeconds: 300, pinned: false)
          .toList();

      expect(await client.getCachedGet('/api/v1/pinned'), {'path': '/api/v1/pinned'});
      expect(await client.getCachedGet('/api/v1/unpinned-1'), isNull);
      expect(
        await client.getCachedGet('/api/v1/unpinned-2'),
        {'path': '/api/v1/unpinned-2'},
      );

      // Verify setCachedGet also forwards pinned: true.
      final prefs2 = await SharedPreferences.getInstance();
      await prefs2.clear();
      final smallStore2 = LocalCacheStore.forTesting(prefs2, maxEntries: 2);
      final client2 = ApiClient(
        httpClient: MockClient((request) async => http.Response('{}', 200)),
        cacheStore: smallStore2,
        userIdProvider: () => 'user-1',
        baseUrlProvider: () => baseUrlA,
      );

      await client2.setCachedGet(
        '/api/v1/profile',
        {'id': 'u1'},
        ttlSeconds: 300,
        pinned: true,
      );
      await client2.setCachedGet('/api/v1/temp-1', {'n': 1}, ttlSeconds: 300);
      await client2.setCachedGet('/api/v1/temp-2', {'n': 2}, ttlSeconds: 300);

      expect(await client2.getCachedGet('/api/v1/profile'), {'id': 'u1'});
      expect(await client2.getCachedGet('/api/v1/temp-1'), isNull);
      expect(await client2.getCachedGet('/api/v1/temp-2'), {'n': 2});
    });

    test('isolates cache entries per user and per environment base URL', () async {
      var activeUser = 'user-A';
      var activeBaseUrl = baseUrlA;

      final client = ApiClient(
        httpClient: MockClient((request) async {
          return http.Response(
            jsonEncode({'user': activeUser, 'host': request.url.host}),
            200,
          );
        }),
        cacheStore: cacheStore,
        userIdProvider: () => activeUser,
        baseUrlProvider: () => activeBaseUrl,
      );

      // Seed user A on env A.
      await client.getSWRWithMeta('/api/v1/profile', ttlSeconds: 300).toList();

      // Switch to user B on env A: must NOT see user A's cache.
      activeUser = 'user-B';
      final userBSnapshots = await client
          .getSWRWithMeta('/api/v1/profile', ttlSeconds: 300)
          .toList();
      expect(userBSnapshots, hasLength(1));
      expect(userBSnapshots[0].fromCache, isFalse);
      expect(userBSnapshots[0].data, {
        'user': 'user-B',
        'host': 'api-a.example.com',
      });

      // Switch back to user A on env B: must NOT see env A's cache.
      activeUser = 'user-A';
      activeBaseUrl = baseUrlB;
      final envBSnapshots = await client
          .getSWRWithMeta('/api/v1/profile', ttlSeconds: 300)
          .toList();
      expect(envBSnapshots, hasLength(1));
      expect(envBSnapshots[0].fromCache, isFalse);
      expect(envBSnapshots[0].data, {
        'user': 'user-A',
        'host': 'api-b.example.com',
      });
    });
  });

  group('ApiClient.getSWR wrapper', () {
    test('yields cached data then fresh data and hides offline fallback duplicate', () async {
      final oldSavedAt =
          DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000 - 600;
      await seedRawEntry(
        baseUrl: baseUrlA,
        userId: 'user-1',
        path: '/api/v1/workouts',
        data: [
          {'id': 1},
        ],
        savedAtEpochSeconds: oldSavedAt,
        ttlSeconds: 60,
      );

      var failNext = false;
      final client = ApiClient(
        httpClient: MockClient((request) async {
          if (failNext) {
            throw const SocketException('Offline');
          }
          return http.Response(
            jsonEncode([
              {'id': 1},
              {'id': 2},
            ]),
            200,
          );
        }),
        cacheStore: cacheStore,
        userIdProvider: () => 'user-1',
        baseUrlProvider: () => baseUrlA,
      );

      final onlineEvents = await client
          .getSWR('/api/v1/workouts', ttlSeconds: 60)
          .toList();
      expect(onlineEvents, [
        [
          {'id': 1},
        ],
        [
          {'id': 1},
          {'id': 2},
        ],
      ]);

      failNext = true;
      final offlineEvents = await client
          .getSWR('/api/v1/workouts', ttlSeconds: 60)
          .toList();
      expect(offlineEvents, [
        [
          {'id': 1},
          {'id': 2},
        ],
      ]);
    });

    test('rethrows on cold cache network error', () async {
      final client = ApiClient(
        httpClient: MockClient((request) async {
          throw const SocketException('Offline');
        }),
        cacheStore: cacheStore,
        userIdProvider: () => 'user-1',
        baseUrlProvider: () => baseUrlA,
      );

      expect(
        () => client.getSWR('/api/v1/workouts', ttlSeconds: 60).toList(),
        throwsA(isA<SocketException>()),
      );
    });
  });
}
