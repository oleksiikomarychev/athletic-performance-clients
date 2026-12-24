import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:workout_app/config/api_config.dart';
import 'package:workout_app/config/cache_groups.dart';
import 'package:workout_app/config/theme/app_theme.dart';
import 'package:workout_app/l10n/app_localizations.dart';
import 'package:workout_app/screens/coaching/my_coaches_screen.dart';
import 'package:workout_app/services/api_client.dart';
import 'package:workout_app/services/crm_relationships_service.dart';
import 'package:workout_app/services/local_cache_store.dart';
import 'package:workout_app/services/service_locator.dart' as sl;
import 'package:workout_app/widgets/offline_snapshot_pill.dart';

void main() {
  const baseUrl = 'https://api.example.com';
  const userId = 'athlete-42';

  late SharedPreferences prefs;
  late LocalCacheStore cacheStore;

  String namespace() =>
      '${Uri.encodeComponent(baseUrl)}:${Uri.encodeComponent(userId)}';

  String normalizePath(String endpoint) =>
      endpoint.startsWith('/') ? endpoint : '/$endpoint';

  String cacheKeyFor(
    String endpoint, {
    Map<String, String>? queryParams,
  }) {
    final clean = normalizePath(endpoint);
    final uri = Uri.parse('$baseUrl$clean');
    String requestId = uri.path;
    if (queryParams != null && queryParams.isNotEmpty) {
      final keys = queryParams.keys.toList()..sort();
      final canonical = keys
          .map(
            (k) =>
                '${Uri.encodeQueryComponent(k)}=${Uri.encodeQueryComponent(queryParams[k]!)}',
          )
          .join('&');
      requestId = '${uri.path}?$canonical';
    }
    return 'cache:v1:${namespace()}:GET:${Uri.encodeComponent(requestId)}';
  }

  Future<void> seedMyCoaches({
    required List<Map<String, dynamic>> data,
    int ttlSeconds = 300,
    int ageSeconds = 600,
    String? status,
  }) async {
    final nowEpoch = DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000;
    final savedAt = nowEpoch - ageSeconds;
    final query = <String, String>{
      'limit': '100',
      'offset': '0',
      if (status != null) 'status': status,
    };
    final key = cacheKeyFor(ApiConfig.crmMyCoachesEndpoint, queryParams: query);
    await cacheStore.setEntry(
      key,
      data,
      ttlSeconds: ttlSeconds,
      groups: ['cache_group:v1:${namespace()}:${CacheGroups.myCoaches}'],
    );
    final raw = prefs.getString(key)!;
    final decoded = jsonDecode(raw) as Map<String, dynamic>;
    decoded['savedAt'] = savedAt;
    await prefs.setString(key, jsonEncode(decoded));
  }

  Map<String, dynamic> linkJson({
    required int id,
    required String coachId,
    String athleteId = userId,
    String status = 'active',
    String? note,
    String? channelId,
  }) {
    return {
      'id': id,
      'coach_id': coachId,
      'athlete_id': athleteId,
      'status': status,
      'settlement_mode': 'off_platform',
      'channel_id': channelId,
      'note': note,
      'created_at': '2026-05-01T10:00:00Z',
      'updated_at': '2026-05-01T10:00:00Z',
    };
  }

  Widget buildApp({
    required ApiClient apiClient,
    double textScale = 1.0,
    ProviderContainer? container,
  }) {
    final app = MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      theme: AppTheme.darkTheme(),
      builder: (context, inner) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(textScale),
          disableAnimations: true,
        ),
        child: inner!,
      ),
      home: const MyCoachesScreen(),
    );

    if (container != null) {
      return UncontrolledProviderScope(container: container, child: app);
    }

    return ProviderScope(
      overrides: [
        sl.apiClientProvider.overrideWithValue(apiClient),
        coachDisplayNameProvider('coach-1')
            .overrideWith((ref) async => 'Coach Elena'),
        coachDisplayNameProvider('coach-2')
            .overrideWith((ref) async => 'Coach Marcus'),
        coachSubscriptionStatusProvider(1)
            .overrideWith((ref) async => const {'active': true}),
        coachSubscriptionStatusProvider(2)
            .overrideWith((ref) async => const {'active': false}),
      ],
      child: app,
    );
  }

  setUpAll(() {
    dotenv.testLoad(fileInput: '');
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    cacheStore = LocalCacheStore.forTesting(prefs, maxEntries: 180);
  });

  group('MyCoachesScreen offline SWR', () {
    testWidgets(
      'renders cached coaches offline with OfflineSnapshotPill, single fetch, and clears on retry',
      (tester) async {
        await seedMyCoaches(
          data: [
            linkJson(
              id: 1,
              coachId: 'coach-1',
              status: 'active',
              channelId: 'ch-1',
              note: 'Peak cycle',
            ),
          ],
        );

        var online = false;
        var myCoachesCalls = 0;
        final client = ApiClient(
          httpClient: MockClient((request) async {
            if (request.url.path == normalizePath(ApiConfig.crmMyCoachesEndpoint)) {
              myCoachesCalls++;
              if (!online) {
                throw const SocketException('No internet');
              }
              return http.Response(
                jsonEncode([
                  linkJson(
                    id: 2,
                    coachId: 'coach-2',
                    status: 'pending',
                    note: 'New request',
                  ),
                ]),
                200,
              );
            }
            return http.Response('{}', 200);
          }),
          cacheStore: cacheStore,
          userIdProvider: () => userId,
          baseUrlProvider: () => baseUrl,
        );

        await tester.pumpWidget(buildApp(apiClient: client));
        await tester.pumpAndSettle();

        expect(myCoachesCalls, 1);
        expect(find.byType(OfflineSnapshotPill), findsOneWidget);
        expect(find.text('Coach Elena'), findsOneWidget);
        expect(find.text('Coach Marcus'), findsNothing);

        final retryButton = find.descendant(
          of: find.byType(OfflineSnapshotPill),
          matching: find.byType(IconButton),
        );
        expect(retryButton, findsOneWidget);
        final retrySize = tester.getSize(retryButton);
        expect(retrySize.width, greaterThanOrEqualTo(48));
        expect(retrySize.height, greaterThanOrEqualTo(48));

        online = true;
        await tester.tap(retryButton);
        await tester.pumpAndSettle();

        expect(myCoachesCalls, 2);
        expect(find.byType(OfflineSnapshotPill), findsNothing);
        expect(find.text('Coach Marcus'), findsOneWidget);
        expect(find.text('Coach Elena'), findsNothing);
      },
    );

    testWidgets(
      'empty cached list offline still shows OfflineSnapshotPill and recovers on retry',
      (tester) async {
        await seedMyCoaches(data: const []);

        var online = false;
        var myCoachesCalls = 0;
        final client = ApiClient(
          httpClient: MockClient((request) async {
            if (request.url.path == normalizePath(ApiConfig.crmMyCoachesEndpoint)) {
              myCoachesCalls++;
              if (!online) {
                throw const SocketException('Offline');
              }
              return http.Response(
                jsonEncode([
                  linkJson(id: 2, coachId: 'coach-2', status: 'pending'),
                ]),
                200,
              );
            }
            return http.Response('{}', 200);
          }),
          cacheStore: cacheStore,
          userIdProvider: () => userId,
          baseUrlProvider: () => baseUrl,
        );

        await tester.pumpWidget(buildApp(apiClient: client));
        await tester.pumpAndSettle();

        expect(myCoachesCalls, 1);
        expect(find.byType(OfflineSnapshotPill), findsOneWidget);

        online = true;
        final retryButton = find.descendant(
          of: find.byType(OfflineSnapshotPill),
          matching: find.byType(IconButton),
        );
        await tester.tap(retryButton);
        await tester.pumpAndSettle();

        expect(myCoachesCalls, 2);
        expect(find.byType(OfflineSnapshotPill), findsNothing);
        expect(find.text('Coach Marcus'), findsOneWidget);
      },
    );
  });

  group('myCoachesSWRMetaProvider & myCoachesProvider', () {
    test('shares single HTTP request when both providers are read', () async {
      var myCoachesCalls = 0;
      final client = ApiClient(
        httpClient: MockClient((request) async {
          if (request.url.path == normalizePath(ApiConfig.crmMyCoachesEndpoint)) {
            myCoachesCalls++;
            return http.Response(
              jsonEncode([
                linkJson(id: 1, coachId: 'coach-1', status: 'active'),
              ]),
              200,
            );
          }
          return http.Response('{}', 200);
        }),
        cacheStore: cacheStore,
        userIdProvider: () => userId,
        baseUrlProvider: () => baseUrl,
      );

      final container = ProviderContainer(
        overrides: [sl.apiClientProvider.overrideWithValue(client)],
      );
      addTearDown(container.dispose);

      final subMeta = container.listen(myCoachesSWRMetaProvider, (_, __) {});
      final subLinks = container.listen(myCoachesProvider, (_, __) {});
      addTearDown(subMeta.close);
      addTearDown(subLinks.close);

      final links = await container.read(myCoachesProvider.future);
      final meta = container.read(myCoachesSWRMetaProvider).requireValue;

      expect(myCoachesCalls, 1);
      expect(links, hasLength(1));
      expect(meta.data, hasLength(1));
      expect(links.first.coachId, 'coach-1');
    });
  });

  group('CrmRelationshipsService SWR & invalidation', () {
    test(
      'getMyCoachesSWRWithMeta emits offline fallback while getMyCoachesSWR skips it',
      () async {
        await seedMyCoaches(
          data: [linkJson(id: 1, coachId: 'coach-1', status: 'active')],
        );

        final client = ApiClient(
          httpClient: MockClient((request) async {
            throw const SocketException('Offline');
          }),
          cacheStore: cacheStore,
          userIdProvider: () => userId,
          baseUrlProvider: () => baseUrl,
        );
        final svc = CrmRelationshipsService(client);

        final metaSnapshots = await svc.getMyCoachesSWRWithMeta().toList();
        expect(metaSnapshots, hasLength(2));
        expect(metaSnapshots[0].fromCache, isTrue);
        expect(metaSnapshots[0].isOfflineFallback, isFalse);
        expect(metaSnapshots[1].fromCache, isTrue);
        expect(metaSnapshots[1].isOfflineFallback, isTrue);

        final plainValues = await svc.getMyCoachesSWR().toList();
        expect(plainValues, hasLength(1));
        expect(plainValues.first.first.coachId, 'coach-1');
      },
    );

    test(
      'requestCoaching invalidates CacheGroups.myCoaches',
      () async {
        await seedMyCoaches(
          data: [linkJson(id: 1, coachId: 'coach-1', status: 'active')],
          ttlSeconds: 300,
          ageSeconds: 10,
        );
        final key = cacheKeyFor(
          ApiConfig.crmMyCoachesEndpoint,
          queryParams: const {'limit': '100', 'offset': '0'},
        );
        expect(await cacheStore.getEntry(key), isNotNull);

        final client = ApiClient(
          httpClient: MockClient((request) async {
            if (request.method == 'POST' &&
                request.url.path == normalizePath(ApiConfig.crmRelationshipsEndpoint)) {
              return http.Response(
                jsonEncode(
                  linkJson(id: 2, coachId: 'coach-2', status: 'pending'),
                ),
                201,
              );
            }
            return http.Response('{}', 200);
          }),
          cacheStore: cacheStore,
          userIdProvider: () => userId,
          baseUrlProvider: () => baseUrl,
        );
        final svc = CrmRelationshipsService(client);

        final created = await svc.requestCoaching(
          coachId: 'coach-2',
          note: 'Interested',
        );
        expect(created.id, 2);
        expect(await cacheStore.getEntry(key), isNull);
      },
    );

    test(
      'updateStatus invalidates CacheGroups.myCoaches',
      () async {
        await seedMyCoaches(
          data: [linkJson(id: 1, coachId: 'coach-1', status: 'active')],
          ttlSeconds: 300,
          ageSeconds: 10,
        );
        final key = cacheKeyFor(
          ApiConfig.crmMyCoachesEndpoint,
          queryParams: const {'limit': '100', 'offset': '0'},
        );
        expect(await cacheStore.getEntry(key), isNotNull);

        final client = ApiClient(
          httpClient: MockClient((request) async {
            if (request.method == 'PATCH' &&
                request.url.path == normalizePath(ApiConfig.crmRelationshipStatusEndpoint('1'))) {
              return http.Response(
                jsonEncode(
                  linkJson(id: 1, coachId: 'coach-1', status: 'ended'),
                ),
                200,
              );
            }
            return http.Response('{}', 200);
          }),
          cacheStore: cacheStore,
          userIdProvider: () => userId,
          baseUrlProvider: () => baseUrl,
        );
        final svc = CrmRelationshipsService(client);

        final updated = await svc.updateStatus(id: 1, status: 'ended');
        expect(updated.status, 'ended');
        expect(await cacheStore.getEntry(key), isNull);
      },
    );
  });
}
