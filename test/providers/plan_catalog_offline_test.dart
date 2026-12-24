import 'dart:async';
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
import 'package:workout_app/providers/plan_catalog_provider.dart';
import 'package:workout_app/screens/calendar_plans_screen.dart';
import 'package:workout_app/services/api_client.dart';
import 'package:workout_app/services/local_cache_store.dart';
import 'package:workout_app/services/service_locator.dart';
import 'package:workout_app/widgets/offline_snapshot_pill.dart';

Map<String, dynamic> _catalogPayload(
  int id, {
  String? name,
  int total = 1,
}) => {
  'items': [
    {
      'id': id,
      'name': name ?? 'Plan $id',
      'duration_weeks': 8,
      'primary_goal': 'strength',
      'intended_experience_level': 'intermediate',
      'intended_frequency_per_week': 4,
    },
  ],
  'total': total,
  'offset': 0,
  'limit': 30,
  'facets': {
    'goals': [
      {'value': 'strength', 'count': total},
    ],
  },
};

Future<void> _flushMicrotasks([int ticks = 8]) async {
  for (var i = 0; i < ticks; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

class _SwrCall {
  final String endpoint;
  final Map<String, dynamic>? queryParams;
  final int ttlSeconds;
  final List<String> groups;
  final bool emitExpired;
  final bool pinned;

  _SwrCall({
    required this.endpoint,
    required this.queryParams,
    required this.ttlSeconds,
    required this.groups,
    required this.emitExpired,
    required this.pinned,
  });
}

class _SpySwrApiClient extends ApiClient {
  final swrCalls = <_SwrCall>[];
  final directGetCalls = <Map<String, dynamic>?>[];
  final List<StreamController<SwrSnapshot<dynamic>>> controllers = [];
  bool failDirectGet = false;
  Map<String, dynamic> Function(Map<String, dynamic>? queryParams)?
  directGetResponder;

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
    Duration timeout = const Duration(seconds: ApiConfig.receiveTimeout),
  }) {
    swrCalls.add(
      _SwrCall(
        endpoint: endpoint,
        queryParams: queryParams,
        ttlSeconds: ttlSeconds,
        groups: groups,
        emitExpired: emitExpired,
        pinned: pinned,
      ),
    );
    final controller = StreamController<SwrSnapshot<dynamic>>();
    controllers.add(controller);
    return controller.stream;
  }

  @override
  Future<dynamic> get(
    String endpoint, {
    Map<String, dynamic>? queryParams,
    String? context,
    Duration timeout = const Duration(seconds: ApiConfig.receiveTimeout),
  }) async {
    directGetCalls.add(queryParams);
    if (failDirectGet) {
      throw const SocketException('Offline');
    }
    return directGetResponder != null
        ? directGetResponder!(queryParams)
        : _catalogPayload(99);
  }
}

void main() {
  const baseUrl = 'https://api.example.com';
  const userId = 'user-offline-1';

  late SharedPreferences prefs;
  late LocalCacheStore cacheStore;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    cacheStore = LocalCacheStore.forTesting(prefs, maxEntries: 180);
  });

  group('PlanCatalogController offline SWR', () {
    test(
      'default catalog renders cached items immediately offline with isOfflineFallback and savedAt',
      () async {
        var online = true;
        final client = ApiClient(
          httpClient: MockClient((request) async {
            if (!online) {
              throw const SocketException('No internet');
            }
            return http.Response(
              jsonEncode(_catalogPayload(1, name: 'Cached Strength')),
              200,
            );
          }),
          cacheStore: cacheStore,
          userIdProvider: () => userId,
          baseUrlProvider: () => baseUrl,
        );

        // Seed cache while online.
        final seedController = PlanCatalogController(client);
        await _flushMicrotasks();
        expect(seedController.snapshot.page.items.single.id, 1);
        expect(seedController.snapshot.isOfflineFallback, isFalse);
        expect(seedController.snapshot.isFromCache, isFalse);
        final persistedKeys = prefs
            .getKeys()
            .where((k) => k.startsWith('cache:v1:'))
            .toList();
        expect(persistedKeys, isNotEmpty);
        seedController.dispose();

        // Go offline and recreate controller.
        online = false;
        final offlineController = PlanCatalogController(client);
        await _flushMicrotasks();

        expect(offlineController.snapshot.loading, isFalse);
        expect(offlineController.snapshot.error, isNull);
        expect(offlineController.snapshot.page.items.single.id, 1);
        expect(
          offlineController.snapshot.page.items.single.name,
          'Cached Strength',
        );
        expect(offlineController.snapshot.isFromCache, isTrue);
        expect(offlineController.snapshot.isOfflineFallback, isTrue);
        expect(offlineController.snapshot.savedAt, isNotNull);

        offlineController.dispose();
      },
    );

    test(
      'passes pinned=true only for unfiltered page 0 and pinned=false for filtered queries',
      () async {
        final spy = _SpySwrApiClient();
        final controller = PlanCatalogController(spy);

        expect(spy.swrCalls, hasLength(1));
        expect(spy.swrCalls[0].pinned, isTrue);
        expect(spy.swrCalls[0].ttlSeconds, 600);
        expect(spy.swrCalls[0].emitExpired, isTrue);
        expect(spy.swrCalls[0].groups, [CacheGroups.plansCatalog]);

        // Filtered query (q == '', filters non-empty)
        unawaited(
          controller.setFilters({
            'goals': {'strength'},
          }),
        );
        expect(spy.swrCalls, hasLength(2));
        expect(spy.swrCalls[1].pinned, isFalse);
        expect(spy.swrCalls[1].ttlSeconds, 300);
        expect(spy.swrCalls[1].emitExpired, isTrue);
        expect(spy.swrCalls[1].groups, [CacheGroups.plansCatalog]);

        controller.dispose();
        for (final c in spy.controllers) {
          await c.close();
        }
      },
    );

    test(
      'cold cache + offline sets error with empty items and isOfflineFallback=false',
      () async {
        final client = ApiClient(
          httpClient: MockClient((request) async {
            throw const SocketException('Offline');
          }),
          cacheStore: cacheStore,
          userIdProvider: () => userId,
          baseUrlProvider: () => baseUrl,
        );

        final controller = PlanCatalogController(client);
        await _flushMicrotasks();

        expect(controller.snapshot.loading, isFalse);
        expect(controller.snapshot.page.items, isEmpty);
        expect(controller.snapshot.error, isNotNull);
        expect(controller.snapshot.isOfflineFallback, isFalse);
        expect(controller.snapshot.savedAt, isNull);

        controller.dispose();
      },
    );

    test(
      'background refresh clears isOfflineFallback and updates items',
      () async {
        final spy = _SpySwrApiClient();
        final controller = PlanCatalogController(spy);
        final cachedTime = DateTime.utc(2026, 12, 24, 10, 30);

        final stream = spy.controllers.single;
        stream.add(
          SwrSnapshot<dynamic>(
            data: _catalogPayload(1, name: 'Stale Plan'),
            fromCache: true,
            isExpired: true,
            isOfflineFallback: false,
            savedAt: cachedTime,
          ),
        );
        await _flushMicrotasks();

        expect(controller.snapshot.loading, isFalse);
        expect(controller.snapshot.page.items.single.name, 'Stale Plan');
        expect(controller.snapshot.isFromCache, isTrue);
        expect(controller.snapshot.isOfflineFallback, isFalse);
        expect(controller.snapshot.savedAt, cachedTime);

        stream.add(
          SwrSnapshot<dynamic>(
            data: _catalogPayload(1, name: 'Stale Plan'),
            fromCache: true,
            isExpired: true,
            isOfflineFallback: true,
            savedAt: cachedTime,
            lastError: const SocketException('Offline'),
          ),
        );
        await _flushMicrotasks();

        expect(controller.snapshot.isOfflineFallback, isTrue);
        expect(controller.snapshot.error, isNull);

        // Retry succeeds with fresh data.
        unawaited(controller.refresh());
        final retryStream = spy.controllers.last;
        retryStream.add(
          SwrSnapshot<dynamic>(
            data: _catalogPayload(2, name: 'Fresh Plan'),
            fromCache: false,
            isExpired: false,
            isOfflineFallback: false,
            savedAt: DateTime.utc(2026, 12, 24, 11, 0),
          ),
        );
        await retryStream.close();
        await _flushMicrotasks();

        expect(controller.snapshot.loading, isFalse);
        expect(controller.snapshot.isOfflineFallback, isFalse);
        expect(controller.snapshot.isFromCache, isFalse);
        expect(controller.snapshot.error, isNull);
        expect(controller.snapshot.page.items.single.id, 2);
        expect(controller.snapshot.page.items.single.name, 'Fresh Plan');

        controller.dispose();
        await stream.close();
      },
    );

    test(
      'free-text search uses bounded in-memory LRU (max 15) and never persists to SharedPreferences',
      () async {
        var online = true;
        final client = ApiClient(
          httpClient: MockClient((request) async {
            if (!online) {
              throw const SocketException('Offline');
            }
            final q = request.url.queryParameters['q'] ?? '';
            final id = q.isEmpty ? 0 : int.parse(q.replaceFirst('query_', ''));
            return http.Response(
              jsonEncode(_catalogPayload(id, name: 'Result $id')),
              200,
            );
          }),
          cacheStore: cacheStore,
          userIdProvider: () => userId,
          baseUrlProvider: () => baseUrl,
        );

        final controller = PlanCatalogController(client);
        await _flushMicrotasks();

        final initialCacheKeys = prefs
            .getKeys()
            .where((k) => k.startsWith('cache:v1:'))
            .toSet();
        expect(initialCacheKeys, hasLength(1));

        // Populate 16 distinct free-text queries (exceeding LRU limit of 15).
        for (var i = 1; i <= 16; i++) {
          controller.setQuery('query_$i');
          await controller.refresh();
          await _flushMicrotasks(4);
          expect(controller.snapshot.page.items.single.id, i);
        }

        // Touch query_2? No, check pure FIFO eviction of query_1 first.
        final afterSearchCacheKeys = prefs
            .getKeys()
            .where((k) => k.startsWith('cache:v1:'))
            .toSet();
        expect(afterSearchCacheKeys, equals(initialCacheKeys));
        expect(
          afterSearchCacheKeys.any((k) => k.contains('query_')),
          isFalse,
        );

        // Now go offline.
        online = false;

        // query_1 was evicted (capacity 15) -> cold miss error.
        controller.setQuery('query_1');
        await controller.refresh();
        await _flushMicrotasks(4);
        expect(controller.snapshot.error, isNotNull);
        expect(controller.snapshot.page.items, isEmpty);
        expect(controller.snapshot.isOfflineFallback, isFalse);

        // query_2 is still in LRU -> renders immediately with isOfflineFallback.
        controller.setQuery('query_2');
        await controller.refresh();
        await _flushMicrotasks(4);
        expect(controller.snapshot.error, isNull);
        expect(controller.snapshot.page.items.single.id, 2);
        expect(controller.snapshot.isFromCache, isTrue);
        expect(controller.snapshot.isOfflineFallback, isTrue);
        expect(controller.snapshot.savedAt, isNotNull);

        // query_16 is still in LRU -> renders immediately with isOfflineFallback.
        controller.setQuery('query_16');
        await controller.refresh();
        await _flushMicrotasks(4);
        expect(controller.snapshot.error, isNull);
        expect(controller.snapshot.page.items.single.id, 16);
        expect(controller.snapshot.isFromCache, isTrue);
        expect(controller.snapshot.isOfflineFallback, isTrue);
        expect(controller.snapshot.savedAt, isNotNull);

        controller.dispose();
      },
    );
  });

  group('CalendarPlansScreen offline UI', () {
    testWidgets(
      'renders OfflineSnapshotPill with zero overflow at 320px width and 2.0 textScale',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(320, 700));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final spy = _SpySwrApiClient();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [apiClientProvider.overrideWithValue(spy)],
            child: MaterialApp(
              theme: AppTheme.darkTheme(),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(
                  textScaler: const TextScaler.linear(2.0),
                  disableAnimations: true,
                ),
                child: child!,
              ),
              home: const CalendarPlansScreen(),
            ),
          ),
        );

        spy.controllers.single.add(
          SwrSnapshot<dynamic>(
            data: _catalogPayload(1, name: 'Offline Strength Plan'),
            fromCache: true,
            isExpired: true,
            isOfflineFallback: true,
            savedAt: DateTime.utc(2026, 12, 24, 9, 15),
            lastError: const SocketException('Offline'),
          ),
        );
        await tester.pump();
        await tester.pumpAndSettle();

        expect(find.byType(OfflineSnapshotPill), findsOneWidget);
        expect(find.text('Offline Strength Plan'), findsOneWidget);
        expect(tester.takeException(), isNull);

        for (final c in spy.controllers) {
          await c.close();
        }
      },
    );
  });
}
