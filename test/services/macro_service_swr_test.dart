import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:workout_app/config/api_config.dart';
import 'package:workout_app/config/cache_groups.dart';
import 'package:workout_app/models/macro.dart';
import 'package:workout_app/providers/macro_providers.dart';
import 'package:workout_app/services/api_client.dart';
import 'package:workout_app/services/local_cache_store.dart';
import 'package:workout_app/services/macro_service.dart';

class _ControlledMacroService extends MacroService {
  final Stream<SwrSnapshot<List<PlanMacro>>> Function(int calendarPlanId) onList;

  _ControlledMacroService({required super.apiClient, required this.onList});

  @override
  Stream<SwrSnapshot<List<PlanMacro>>> listMacrosSWRWithMeta(
    int calendarPlanId, {
    int ttlSeconds = 600,
  }) =>
      onList(calendarPlanId);
}

void main() {
  late SharedPreferences prefs;
  late LocalCacheStore cacheStore;

  const baseUrl = 'https://api.example.com';
  const userId = 'user-42';

  String cacheKeyFor(String requestId) {
    final ns = '${Uri.encodeComponent(baseUrl)}:${Uri.encodeComponent(userId)}';
    return 'cache:v1:$ns:GET:${Uri.encodeComponent(requestId)}';
  }

  Map<String, dynamic> macroJson(
    int id,
    int calendarPlanId,
    String name, {
    bool isActive = true,
    int priority = 100,
  }) {
    return {
      'id': id,
      'calendar_plan_id': calendarPlanId,
      'name': name,
      'is_active': isActive,
      'priority': priority,
      'rule': {
        'trigger': {'metric': 'rpe'},
        'condition': {'op': '>='},
        'action': {'type': 'deload'},
        'duration': {'scope': 'Next_N_Workouts', 'count': 1},
      },
    };
  }

  ApiClient createClient(http.Client httpClient) {
    return ApiClient(
      httpClient: httpClient,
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

  group('MacroService SWR', () {
    test('listMacrosSWRWithMeta serves cached macros offline with metadata', () async {
      final onlineService = MacroService(
        apiClient: createClient(
          MockClient((request) async {
            expect(request.url.path, '/${ApiConfig.listMacrosEndpoint('10')}');
            return http.Response(
              jsonEncode([
                macroJson(1, 10, 'Deload on RPE 9.5'),
                macroJson(2, 10, 'Volume Bump', isActive: false, priority: 200),
              ]),
              200,
            );
          }),
        ),
      );

      final warm = await onlineService.listMacrosSWRWithMeta(10).toList();
      expect(warm, hasLength(1));
      expect(warm.single.fromCache, isFalse);
      expect(warm.single.isOfflineFallback, isFalse);
      expect(warm.single.data.map((m) => m.name), [
        'Deload on RPE 9.5',
        'Volume Bump',
      ]);

      final offlineService = MacroService(
        apiClient: createClient(
          MockClient((_) async => throw const SocketException('offline')),
        ),
      );

      final snapshots = await offlineService.listMacrosSWRWithMeta(10).toList();
      expect(snapshots, hasLength(2));
      expect(snapshots[0].fromCache, isTrue);
      expect(snapshots[0].isOfflineFallback, isFalse);
      expect(snapshots[0].savedAt, isNotNull);
      expect(snapshots[0].data.map((m) => m.name), [
        'Deload on RPE 9.5',
        'Volume Bump',
      ]);

      expect(snapshots[1].fromCache, isTrue);
      expect(snapshots[1].isOfflineFallback, isTrue);
      expect(snapshots[1].savedAt, isNotNull);
      expect(snapshots[1].lastError, isA<SocketException>());
      expect(snapshots[1].data.map((m) => m.name), [
        'Deload on RPE 9.5',
        'Volume Bump',
      ]);

      // listMacrosSWR suppresses offline fallback emission.
      final values = await offlineService.listMacrosSWR(10).toList();
      expect(values, hasLength(1));
      expect(values.single.map((m) => m.name), [
        'Deload on RPE 9.5',
        'Volume Bump',
      ]);
    });

    test('parses wrapped map responses consistently for listMacros and SWR', () async {
      final service = MacroService(
        apiClient: createClient(
          MockClient((request) async {
            return http.Response(
              jsonEncode({
                'items': [macroJson(7, 15, 'Wrapped Rule')],
              }),
              200,
            );
          }),
        ),
      );

      final direct = await service.listMacros(15);
      expect(direct.single.name, 'Wrapped Rule');

      final swr = await service.listMacrosSWR(15).toList();
      expect(swr.last.single.name, 'Wrapped Rule');
    });

    test('create, update, and delete invalidate only the target plan macros group', () async {
      final client = createClient(
        MockClient((request) async {
          if (request.method == 'GET') {
            if (request.url.path == '/${ApiConfig.listMacrosEndpoint('10')}') {
              return http.Response(
                jsonEncode([macroJson(1, 10, 'Plan 10 Rule')]),
                200,
              );
            }
            if (request.url.path == '/${ApiConfig.listMacrosEndpoint('20')}') {
              return http.Response(
                jsonEncode([macroJson(2, 20, 'Plan 20 Rule')]),
                200,
              );
            }
          }
          if (request.method == 'POST') {
            return http.Response(
              jsonEncode(macroJson(3, 10, 'Created Rule')),
              201,
            );
          }
          if (request.method == 'PUT') {
            return http.Response(
              jsonEncode(macroJson(1, 10, 'Updated Rule')),
              200,
            );
          }
          if (request.method == 'DELETE') {
            return http.Response('', 204);
          }
          return http.Response('unexpected', 500);
        }),
      );
      final service = MacroService(apiClient: client);
      final key10 = cacheKeyFor('/${ApiConfig.listMacrosEndpoint('10')}');
      final key20 = cacheKeyFor('/${ApiConfig.listMacrosEndpoint('20')}');

      Future<void> warmBoth() async {
        await service.listMacrosSWR(10).drain<void>();
        await service.listMacrosSWR(20).drain<void>();
        expect(prefs.getString(key10), isNotNull);
        expect(prefs.getString(key20), isNotNull);
      }

      await warmBoth();
      await service.createMacro(
        calendarPlanId: 10,
        name: 'Created Rule',
        rule: MacroRule.empty(),
      );
      expect(prefs.getString(key10), isNull);
      expect(prefs.getString(key20), isNotNull);

      await warmBoth();
      await service.updateMacro(
        calendarPlanId: 10,
        macroId: 1,
        name: 'Updated Rule',
      );
      expect(prefs.getString(key10), isNull);
      expect(prefs.getString(key20), isNotNull);

      await warmBoth();
      await service.deleteMacro(calendarPlanId: 10, macroId: 1);
      expect(prefs.getString(key10), isNull);
      expect(prefs.getString(key20), isNotNull);
    });

    test('applyMacros invalidates active plan groups and optional planMacros', () async {
      final client = createClient(
        MockClient((request) async {
          expect(request.method, 'POST');
          expect(request.url.path, '/${ApiConfig.applyMacrosEndpoint('99')}');
          return http.Response(jsonEncode({'ok': true}), 200);
        }),
      );
      final service = MacroService(apiClient: client);

      await client.setCachedGet(
        'api/v1/plans/active',
        {'id': 99},
        ttlSeconds: 600,
        groups: const [CacheGroups.plansActive],
      );
      await client.setCachedGet(
        'api/v1/plans/active/workouts',
        [],
        ttlSeconds: 600,
        groups: const [CacheGroups.plansActiveWorkouts],
      );
      await client.setCachedGet(
        ApiConfig.listMacrosEndpoint('10'),
        [macroJson(1, 10, 'Rule 10')],
        ttlSeconds: 600,
        groups: [CacheGroups.planMacros(10)],
      );

      final activeKey = cacheKeyFor('/api/v1/plans/active');
      final workoutsKey = cacheKeyFor('/api/v1/plans/active/workouts');
      final macrosKey = cacheKeyFor('/${ApiConfig.listMacrosEndpoint('10')}');

      await service.applyMacros(appliedPlanId: 99, previewId: 'pv-1');
      expect(prefs.getString(activeKey), isNull);
      expect(prefs.getString(workoutsKey), isNull);
      expect(prefs.getString(macrosKey), isNotNull);

      await client.setCachedGet(
        'api/v1/plans/active',
        {'id': 99},
        ttlSeconds: 600,
        groups: const [CacheGroups.plansActive],
      );
      await client.setCachedGet(
        'api/v1/plans/active/workouts',
        [],
        ttlSeconds: 600,
        groups: const [CacheGroups.plansActiveWorkouts],
      );
      await service.applyMacros(
        appliedPlanId: 99,
        previewId: 'pv-2',
        calendarPlanId: 10,
      );
      expect(prefs.getString(activeKey), isNull);
      expect(prefs.getString(workoutsKey), isNull);
      expect(prefs.getString(macrosKey), isNull);
    });
  });

  group('MacrosNotifier SWR hydration', () {
    test('exposes cached macros offline with isOfflineFallback and savedAt', () async {
      final onlineService = MacroService(
        apiClient: createClient(
          MockClient((_) async {
            return http.Response(
              jsonEncode([macroJson(1, 10, 'Cached Rule')]),
              200,
            );
          }),
        ),
      );
      await onlineService.listMacrosSWR(10).drain<void>();

      final offlineService = MacroService(
        apiClient: createClient(
          MockClient((_) async => throw const SocketException('offline')),
        ),
      );
      final notifier = MacrosNotifier(service: offlineService, calendarPlanId: 10);

      await notifier.load();
      expect(notifier.state.items.map((m) => m.name), ['Cached Rule']);
      expect(notifier.state.isOfflineFallback, isTrue);
      expect(notifier.state.savedAt, isNotNull);
      expect(notifier.state.loading, isFalse);
      expect(notifier.state.error, isNull);
    });

    test('ignores stale stream emissions from superseded load calls', () async {
      final first = StreamController<SwrSnapshot<List<PlanMacro>>>();
      final second = StreamController<SwrSnapshot<List<PlanMacro>>>();
      var callCount = 0;

      final service = _ControlledMacroService(
        apiClient: createClient(
          MockClient((_) async => http.Response('[]', 200)),
        ),
        onList: (_) => (++callCount == 1 ? first : second).stream,
      );
      final notifier = MacrosNotifier(service: service, calendarPlanId: 10);

      final load1 = notifier.load();
      final load2 = notifier.load();

      second.add(
        SwrSnapshot<List<PlanMacro>>(
          data: [PlanMacro.fromJson(macroJson(2, 10, 'Fresh Rule'))],
          fromCache: false,
          isExpired: false,
          isOfflineFallback: false,
          savedAt: DateTime.utc(2026, 12, 24, 16, 0),
        ),
      );
      await second.close();
      await load2;

      first.add(
        SwrSnapshot<List<PlanMacro>>(
          data: [PlanMacro.fromJson(macroJson(1, 10, 'Stale Rule'))],
          fromCache: true,
          isExpired: true,
          isOfflineFallback: true,
          savedAt: DateTime.utc(2026, 12, 23, 12, 0),
        ),
      );
      await first.close();
      await load1;

      expect(notifier.state.items.map((m) => m.name), ['Fresh Rule']);
      expect(notifier.state.isOfflineFallback, isFalse);
      expect(notifier.state.savedAt, DateTime.utc(2026, 12, 24, 16, 0));
    });
  });
}
