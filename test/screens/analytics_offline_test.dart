import 'dart:convert';
import 'dart:io';

import 'package:fl_chart/fl_chart.dart';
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
import 'package:workout_app/screens/analytics_screen.dart';
import 'package:workout_app/services/api_client.dart';
import 'package:workout_app/services/local_cache_store.dart';
import 'package:workout_app/services/service_locator.dart';
import 'package:workout_app/widgets/error_message.dart';
import 'package:workout_app/widgets/instrument_modal.dart';
import 'package:workout_app/widgets/offline_snapshot_pill.dart';

void main() {
  const baseUrl = 'https://api.example.com';
  const userId = 'user-99';

  late SharedPreferences prefs;
  late LocalCacheStore cacheStore;

  String namespace() =>
      '${Uri.encodeComponent(baseUrl)}:${Uri.encodeComponent(userId)}';

  String cacheKeyFor(
    String endpoint, {
    Map<String, String>? queryParams,
  }) {
    final clean = endpoint.startsWith('/') ? endpoint : '/$endpoint';
    final uri = Uri.parse('$baseUrl$clean');
    final parts = <String>[];
    if (queryParams != null && queryParams.isNotEmpty) {
      final keys = queryParams.keys.toList()..sort();
      for (final k in keys) {
        parts.add(
          '${Uri.encodeQueryComponent(k)}=${Uri.encodeQueryComponent(queryParams[k]!)}',
        );
      }
    }
    final canonical = parts.join('&');
    final requestId = canonical.isEmpty ? uri.path : '${uri.path}?$canonical';
    return 'cache:v1:${namespace()}:GET:${Uri.encodeComponent(requestId)}';
  }

  Map<String, dynamic> activePlanJson({
    int id = 11,
    String name = 'Hypertrophy Block',
  }) {
    return {
      'id': id,
      'calendar_plan_id': 77,
      'is_active': true,
      'start_date': '2026-12-01T00:00:00Z',
      'end_date': '2027-01-12T00:00:00Z',
      'calendar_plan': {
        'id': 77,
        'name': name,
        'schedule': <String, dynamic>{},
        'duration_weeks': 6,
        'is_active': true,
      },
      'user_maxes': <dynamic>[],
    };
  }

  Map<String, dynamic> metricsJson({
    required String metric,
    required List<Map<String, dynamic>> points,
  }) {
    return {
      'items': [
        for (final p in points)
          {
            'date': p['date'],
            'values': {metric: p['value']},
          },
      ],
      'one_rm': <Map<String, dynamic>>[],
    };
  }

  Future<void> seedEntry({
    required String key,
    required dynamic data,
    required int ttlSeconds,
    required int ageSeconds,
    required List<String> groups,
  }) async {
    final nowEpoch = DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000;
    final savedAt = nowEpoch - ageSeconds;
    await cacheStore.setEntry(
      key,
      data,
      ttlSeconds: ttlSeconds,
      groups: groups.map((g) => 'cache_group:v1:${namespace()}:$g').toList(),
    );
    final raw = prefs.getString(key)!;
    final decoded = jsonDecode(raw) as Map<String, dynamic>;
    decoded['savedAt'] = savedAt;
    await prefs.setString(key, jsonEncode(decoded));
  }

  Future<void> seedActivePlan({int id = 11, int ageSeconds = 120}) async {
    await seedEntry(
      key: cacheKeyFor(ApiConfig.getActivePlanEndpoint),
      data: activePlanJson(id: id),
      ttlSeconds: 60,
      ageSeconds: ageSeconds,
      groups: const [CacheGroups.plansActive],
    );
  }

  Future<void> seedMetrics({
    required int planId,
    required String metricX,
    required String metricY,
    required Map<String, dynamic> payload,
    int ageSeconds = 900,
  }) async {
    await seedEntry(
      key: cacheKeyFor(
        ApiConfig.workoutMetricsEndpoint,
        queryParams: {
          'plan_id': planId.toString(),
          'metric_x': metricX,
          'metric_y': metricY,
        },
      ),
      data: payload,
      ttlSeconds: 600,
      ageSeconds: ageSeconds,
      groups: const [CacheGroups.analytics],
    );
  }

  Widget buildApp({
    required ApiClient apiClient,
    double textScale = 1.0,
    double? viewportWidth,
  }) {
    Widget home = const AnalyticsScreen();
    if (viewportWidth != null) {
      home = Center(
        child: SizedBox(width: viewportWidth, child: home),
      );
    }
    return ProviderScope(
      overrides: [apiClientProvider.overrideWithValue(apiClient)],
      child: MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: AppTheme.darkTheme(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(textScale),
            disableAnimations: true,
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

  testWidgets(
    'renders cached metrics offline with OfflineSnapshotPill and discrete dots including 0.0',
    (tester) async {
      await seedActivePlan(id: 11);
      await seedMetrics(
        planId: 11,
        metricX: 'volume',
        metricY: 'volume',
        payload: metricsJson(
          metric: 'volume',
          points: const [
            {'date': '2026-12-10', 'value': 0.0},
            {'date': '2026-12-15', 'value': 1200.0},
            {'date': '2026-12-20', 'value': 1500.0},
          ],
        ),
      );

      final client = ApiClient(
        httpClient: MockClient((request) async {
          throw const SocketException('No internet');
        }),
        cacheStore: cacheStore,
        userIdProvider: () => userId,
        baseUrlProvider: () => baseUrl,
      );

      await tester.pumpWidget(buildApp(apiClient: client));
      await tester.pumpAndSettle();

      expect(find.byType(ErrorMessage), findsNothing);
      expect(find.byType(OfflineSnapshotPill), findsOneWidget);
      expect(find.byType(LineChart), findsOneWidget);

      final chart = tester.widget<LineChart>(find.byType(LineChart));
      final bar = chart.data.lineBarsData.single;
      expect(bar.dotData.show, isTrue);
      expect(bar.spots.map((s) => s.y).toList(), [0.0, 1200.0, 1500.0]);

      final retryButton = find.descendant(
        of: find.byType(OfflineSnapshotPill),
        matching: find.byType(IconButton),
      );
      expect(retryButton, findsOneWidget);
      final retrySize = tester.getSize(retryButton);
      expect(retrySize.width, greaterThanOrEqualTo(48));
      expect(retrySize.height, greaterThanOrEqualTo(48));
    },
  );

  testWidgets('hides OfflineSnapshotPill after retry recovers online', (
    tester,
  ) async {
    await seedActivePlan(id: 11);
    await seedMetrics(
      planId: 11,
      metricX: 'volume',
      metricY: 'volume',
      payload: metricsJson(
        metric: 'volume',
        points: const [
          {'date': '2026-12-10', 'value': 1000.0},
          {'date': '2026-12-12', 'value': 1100.0},
        ],
      ),
    );

    var online = false;
    final client = ApiClient(
      httpClient: MockClient((request) async {
        if (!online) {
          throw const SocketException('Offline');
        }
        if (request.url.path == ApiConfig.getActivePlanEndpoint) {
          return http.Response(jsonEncode(activePlanJson(id: 11)), 200);
        }
        return http.Response(
          jsonEncode(
            metricsJson(
              metric: 'volume',
              points: const [
                {'date': '2026-12-10', 'value': 1000.0},
                {'date': '2026-12-12', 'value': 1450.0},
                {'date': '2026-12-14', 'value': 1600.0},
              ],
            ),
          ),
          200,
        );
      }),
      cacheStore: cacheStore,
      userIdProvider: () => userId,
      baseUrlProvider: () => baseUrl,
    );

    await tester.pumpWidget(buildApp(apiClient: client));
    await tester.pumpAndSettle();

    expect(find.byType(OfflineSnapshotPill), findsOneWidget);
    final initialChart = tester.widget<LineChart>(find.byType(LineChart));
    expect(initialChart.data.lineBarsData.single.spots.map((s) => s.y).toList(), [
      1000.0,
      1100.0,
    ]);

    online = true;
    await tester.tap(
      find.descendant(
        of: find.byType(OfflineSnapshotPill),
        matching: find.byType(IconButton),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(OfflineSnapshotPill), findsNothing);
    expect(find.byType(ErrorMessage), findsNothing);
    final recoveredChart = tester.widget<LineChart>(find.byType(LineChart));
    expect(
      recoveredChart.data.lineBarsData.single.spots.map((s) => s.y).toList(),
      [1000.0, 1450.0, 1600.0],
    );
  });

  testWidgets('shows ErrorMessage on cold active-plan cache offline', (
    tester,
  ) async {
    final client = ApiClient(
      httpClient: MockClient((request) async {
        throw const SocketException('Offline');
      }),
      cacheStore: cacheStore,
      userIdProvider: () => userId,
      baseUrlProvider: () => baseUrl,
    );

    await tester.pumpWidget(buildApp(apiClient: client));
    await tester.pumpAndSettle();

    expect(find.byType(ErrorMessage), findsOneWidget);
    expect(find.byType(OfflineSnapshotPill), findsNothing);
  });

  testWidgets(
    'shows ErrorMessage and hides OfflineSnapshotPill on cold metrics cache offline',
    (tester) async {
      await seedActivePlan(id: 11);

      final client = ApiClient(
        httpClient: MockClient((request) async {
          throw const SocketException('Offline');
        }),
        cacheStore: cacheStore,
        userIdProvider: () => userId,
        baseUrlProvider: () => baseUrl,
      );

      await tester.pumpWidget(buildApp(apiClient: client));
      await tester.pumpAndSettle();

      expect(find.byType(ErrorMessage), findsOneWidget);
      expect(find.byType(OfflineSnapshotPill), findsNothing);
      expect(find.byType(LineChart), findsNothing);
    },
  );

  testWidgets(
    'switches between cached and uncached metric filters offline without showing stale data',
    (tester) async {
      await seedActivePlan(id: 11);
      await seedMetrics(
        planId: 11,
        metricX: 'volume',
        metricY: 'volume',
        payload: metricsJson(
          metric: 'volume',
          points: const [
            {'date': '2026-12-10', 'value': 900.0},
          ],
        ),
      );
      await seedMetrics(
        planId: 11,
        metricX: 'effort',
        metricY: 'effort',
        payload: metricsJson(
          metric: 'effort',
          points: const [
            {'date': '2026-12-10', 'value': 8.5},
          ],
        ),
      );

      final client = ApiClient(
        httpClient: MockClient((request) async {
          throw const SocketException('Offline');
        }),
        cacheStore: cacheStore,
        userIdProvider: () => userId,
        baseUrlProvider: () => baseUrl,
      );

      await tester.pumpWidget(buildApp(apiClient: client));
      await tester.pumpAndSettle();

      expect(find.byType(OfflineSnapshotPill), findsOneWidget);
      expect(
        tester
            .widget<LineChart>(find.byType(LineChart))
            .data
            .lineBarsData
            .single
            .spots
            .map((s) => s.y)
            .toList(),
        [900.0],
      );

      // Switch to cached "effort" filter.
      final l10n = AppLocalizations.of(
        tester.element(find.byType(AnalyticsScreen)),
      );
      await tester.tap(
        find.widgetWithText(InstrumentSelectablePill, l10n.metricEffortRpe)
            .first,
      );
      await tester.pumpAndSettle();

      expect(find.byType(OfflineSnapshotPill), findsOneWidget);
      expect(find.byType(ErrorMessage), findsNothing);
      expect(
        tester
            .widget<LineChart>(find.byType(LineChart))
            .data
            .lineBarsData
            .single
            .spots
            .map((s) => s.y)
            .toList(),
        [8.5],
      );

      // Switch to uncached "kpsh" filter — must show ErrorMessage, not stale 8.5.
      await tester.tap(
        find.widgetWithText(InstrumentSelectablePill, l10n.metricKpsh).first,
      );
      await tester.pumpAndSettle();

      expect(find.byType(ErrorMessage), findsOneWidget);
      expect(find.byType(OfflineSnapshotPill), findsNothing);
      expect(find.byType(LineChart), findsNothing);
    },
  );

  testWidgets(
    'has zero overflow at 320px width and 2.0x textScale with OfflineSnapshotPill visible',
    (tester) async {
      await seedActivePlan(id: 11);
      await seedMetrics(
        planId: 11,
        metricX: 'volume',
        metricY: 'volume',
        payload: metricsJson(
          metric: 'volume',
          points: const [
            {'date': '2026-12-10', 'value': 1000.0},
            {'date': '2026-12-15', 'value': 1250.0},
          ],
        ),
      );

      final client = ApiClient(
        httpClient: MockClient((request) async {
          throw const SocketException('Offline');
        }),
        cacheStore: cacheStore,
        userIdProvider: () => userId,
        baseUrlProvider: () => baseUrl,
      );

      await tester.pumpWidget(
        buildApp(apiClient: client, viewportWidth: 320, textScale: 2.0),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.byType(OfflineSnapshotPill), findsOneWidget);
      expect(find.byType(LineChart), findsOneWidget);
    },
  );
}
