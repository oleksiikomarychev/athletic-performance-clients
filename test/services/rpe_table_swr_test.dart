import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:workout_app/config/api_config.dart';
import 'package:workout_app/config/cache_groups.dart';
import 'package:workout_app/services/api_client.dart';
import 'package:workout_app/services/local_cache_store.dart';

void main() {
  late SharedPreferences prefs;
  late LocalCacheStore cacheStore;

  const baseUrl = 'https://api.example.com';
  const rpeTtlSeconds = 604800;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    cacheStore = LocalCacheStore.forTesting(prefs, maxEntries: 3);
  });

  group('RPE table SWR caching contract', () {
    test('caches pinned under CacheGroups.rpeTable with 7-day TTL and survives LRU eviction', () async {
      final table = {
        '70': {'5': 7, '6': 8},
        '80': {'3': 8, '4': 9},
      };

      final client = ApiClient(
        httpClient: MockClient((request) async {
          if (request.url.path.endsWith('/rpe/table')) {
            return http.Response(jsonEncode(table), 200);
          }
          return http.Response(jsonEncode({'path': request.url.path}), 200);
        }),
        cacheStore: cacheStore,
        userIdProvider: () => 'user-1',
        baseUrlProvider: () => baseUrl,
      );

      final initial = await client
          .getSWR(
            ApiConfig.rpeTableEndpoint,
            context: 'RPE',
            ttlSeconds: rpeTtlSeconds,
            pinned: true,
            groups: const [CacheGroups.rpeTable],
            emitExpired: true,
          )
          .toList();

      expect(initial, [table]);

      // Write more unpinned entries than maxEntries (3) to trigger LRU eviction.
      for (var i = 0; i < 5; i++) {
        await client
            .getSWR(
              '/api/v1/ephemeral/$i',
              ttlSeconds: 60,
              pinned: false,
            )
            .toList();
      }

      // Now go offline and confirm the pinned RPE table is still served cleanly.
      final offlineClient = ApiClient(
        httpClient: MockClient((_) async {
          throw const SocketException('No internet');
        }),
        cacheStore: cacheStore,
        userIdProvider: () => 'user-1',
        baseUrlProvider: () => baseUrl,
      );

      final offlineValues = await offlineClient
          .getSWR(
            ApiConfig.rpeTableEndpoint,
            context: 'RPE',
            ttlSeconds: rpeTtlSeconds,
            pinned: true,
            groups: const [CacheGroups.rpeTable],
            emitExpired: true,
          )
          .toList();

      expect(offlineValues, [table]);

      // Confirm CacheGroups.rpeTable invalidation removes it.
      await offlineClient.invalidateCacheGroups(const [CacheGroups.rpeTable]);
      await expectLater(
        offlineClient
            .getSWR(
              ApiConfig.rpeTableEndpoint,
              context: 'RPE',
              ttlSeconds: rpeTtlSeconds,
              pinned: true,
              groups: const [CacheGroups.rpeTable],
              emitExpired: true,
            )
            .toList(),
        throwsA(anything),
      );
    });

    test('yields cached RPE table immediately then emits updated table on refresh', () async {
      final cachedTable = {
        '70': {'5': 7},
      };
      final freshTable = {
        '70': {'5': 7, '6': 8},
      };

      final seedClient = ApiClient(
        httpClient: MockClient((_) async {
          return http.Response(jsonEncode(cachedTable), 200);
        }),
        cacheStore: cacheStore,
        userIdProvider: () => 'user-1',
        baseUrlProvider: () => baseUrl,
      );

      await seedClient
          .getSWR(
            ApiConfig.rpeTableEndpoint,
            context: 'RPE',
            ttlSeconds: rpeTtlSeconds,
            pinned: true,
            groups: const [CacheGroups.rpeTable],
            emitExpired: true,
          )
          .toList();

      final refreshClient = ApiClient(
        httpClient: MockClient((_) async {
          return http.Response(jsonEncode(freshTable), 200);
        }),
        cacheStore: cacheStore,
        userIdProvider: () => 'user-1',
        baseUrlProvider: () => baseUrl,
      );

      final emissions = await refreshClient
          .getSWR(
            ApiConfig.rpeTableEndpoint,
            context: 'RPE',
            ttlSeconds: rpeTtlSeconds,
            pinned: true,
            groups: const [CacheGroups.rpeTable],
            emitExpired: true,
          )
          .toList();

      expect(emissions, [cachedTable, freshTable]);
    });
  });
}
