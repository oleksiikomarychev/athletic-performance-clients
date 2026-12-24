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
import 'package:workout_app/providers/providers.dart';
import 'package:workout_app/screens/session_history_screen.dart';
import 'package:workout_app/services/api_client.dart';
import 'package:workout_app/services/local_cache_store.dart';
import 'package:workout_app/widgets/error_message.dart';
import 'package:workout_app/widgets/offline_snapshot_pill.dart';

void main() {
  const baseUrl = 'https://api.example.com';
  const userId = 'user-42';

  late SharedPreferences prefs;
  late LocalCacheStore cacheStore;

  String cacheKeyFor(String endpoint) {
    final clean = endpoint.startsWith('/') ? endpoint : '/$endpoint';
    final uri = Uri.parse('$baseUrl$clean');
    final ns = '${Uri.encodeComponent(baseUrl)}:${Uri.encodeComponent(userId)}';
    return 'cache:v1:$ns:GET:${Uri.encodeComponent(uri.path)}';
  }

  Map<String, dynamic> sessionJson({
    required int id,
    required int workoutId,
    required String startedAt,
    String? finishedAt,
    String status = 'completed',
    int durationSeconds = 3600,
  }) {
    return {
      'id': id,
      'workout_id': workoutId,
      'started_at': startedAt,
      if (finishedAt != null) 'finished_at': finishedAt,
      'status': status,
      'duration_seconds': durationSeconds,
      'progress': {
        'completed': {
          '1': [1, 2, 3],
        },
      },
    };
  }

  Future<void> seedEndpoint({
    required String endpoint,
    required List<Map<String, dynamic>> sessions,
    int ttlSeconds = 900,
    int ageSeconds = 1200,
    List<String> groups = const [],
  }) async {
    final nowEpoch = DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000;
    final savedAt = nowEpoch - ageSeconds;
    final ns = '${Uri.encodeComponent(baseUrl)}:${Uri.encodeComponent(userId)}';
    await cacheStore.setEntry(
      cacheKeyFor(endpoint),
      sessions,
      ttlSeconds: ttlSeconds,
      groups: groups.map((g) => 'cache_group:v1:$ns:$g').toList(),
    );
    // Rewrite savedAt so we can test expired/offline snapshots deterministically.
    final key = cacheKeyFor(endpoint);
    final raw = prefs.getString(key)!;
    final decoded = jsonDecode(raw) as Map<String, dynamic>;
    decoded['savedAt'] = savedAt;
    await prefs.setString(key, jsonEncode(decoded));
  }

  Widget buildApp({
    required ApiClient apiClient,
    double textScale = 1.0,
    double? viewportWidth,
  }) {
    Widget home = const SessionHistoryScreen();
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
    'renders cached completed sessions offline with OfflineSnapshotPill and a single request',
    (tester) async {
      final allEndpoint = ApiConfig.getAllSessionsHistoryEndpoint();
      await seedEndpoint(
        endpoint: allEndpoint,
        groups: const [CacheGroups.workoutsHistoryAll, CacheGroups.sessionsAll],
        sessions: [
          sessionJson(
            id: 101,
            workoutId: 7,
            startedAt: '2026-12-20T10:00:00Z',
            finishedAt: '2026-12-20T11:00:00Z',
          ),
          sessionJson(
            id: 102,
            workoutId: 7,
            startedAt: '2026-12-22T10:00:00Z',
            finishedAt: '2026-12-22T11:00:00Z',
          ),
          sessionJson(
            id: 103,
            workoutId: 7,
            startedAt: '2026-12-23T10:00:00Z',
            status: 'active',
          ),
        ],
      );

      var networkCalls = 0;
      final client = ApiClient(
        httpClient: MockClient((request) async {
          networkCalls++;
          throw const SocketException('No internet');
        }),
        cacheStore: cacheStore,
        userIdProvider: () => userId,
        baseUrlProvider: () => baseUrl,
      );

      await tester.pumpWidget(buildApp(apiClient: client));
      await tester.pumpAndSettle();

      expect(networkCalls, 1);
      final errWidgets = find.byType(ErrorMessage).evaluate();
      expect(
        find.byType(ErrorMessage),
        findsNothing,
        reason: errWidgets.isEmpty
            ? ''
            : (errWidgets.first.widget as ErrorMessage).message,
      );
      expect(find.byType(OfflineSnapshotPill), findsOneWidget);
      expect(find.text('SESSION #102'), findsOneWidget);
      expect(find.text('SESSION #101'), findsOneWidget);
      expect(find.text('SESSION #103'), findsNothing);

      final y102 = tester.getTopLeft(find.text('SESSION #102')).dy;
      final y101 = tester.getTopLeft(find.text('SESSION #101')).dy;
      expect(y102, lessThan(y101));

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

  testWidgets('renders filtered workout sessions offline from cache', (
    tester,
  ) async {
    final workoutEndpoint = ApiConfig.getSessionHistoryEndpoint('42');
    await seedEndpoint(
      endpoint: workoutEndpoint,
      ttlSeconds: 600,
      groups: [
        CacheGroups.workoutsHistory,
        CacheGroups.workoutsHistoryById(42),
        CacheGroups.sessionsByWorkout(42),
      ],
      sessions: [
        sessionJson(
          id: 201,
          workoutId: 42,
          startedAt: '2026-12-21T08:00:00Z',
          finishedAt: '2026-12-21T09:00:00Z',
        ),
      ],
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

    await tester.enterText(find.byType(TextField), '42');
    await tester.tap(find.byIcon(Icons.search));
    await tester.pumpAndSettle();

    expect(find.text('SESSION #201'), findsOneWidget);
    expect(find.byType(OfflineSnapshotPill), findsOneWidget);
    expect(find.byType(ErrorMessage), findsNothing);
  });

  testWidgets('hides OfflineSnapshotPill after retry succeeds online', (
    tester,
  ) async {
    final allEndpoint = ApiConfig.getAllSessionsHistoryEndpoint();
    await seedEndpoint(
      endpoint: allEndpoint,
      groups: const [CacheGroups.workoutsHistoryAll, CacheGroups.sessionsAll],
      sessions: [
        sessionJson(
          id: 101,
          workoutId: 7,
          startedAt: '2026-12-20T10:00:00Z',
          finishedAt: '2026-12-20T11:00:00Z',
        ),
      ],
    );

    var online = false;
    final client = ApiClient(
      httpClient: MockClient((request) async {
        if (!online) {
          throw const SocketException('Offline');
        }
        return http.Response(
          jsonEncode([
            sessionJson(
              id: 105,
              workoutId: 7,
              startedAt: '2026-12-24T10:00:00Z',
              finishedAt: '2026-12-24T11:00:00Z',
            ),
          ]),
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
    expect(find.text('SESSION #101'), findsOneWidget);

    online = true;
    await tester.tap(
      find.descendant(
        of: find.byType(OfflineSnapshotPill),
        matching: find.byType(IconButton),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(OfflineSnapshotPill), findsNothing);
    expect(find.text('SESSION #105'), findsOneWidget);
  });

  testWidgets('shows ErrorMessage on cold cache offline', (tester) async {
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
    'has zero overflow at 320px width and 2.0x textScale with OfflineSnapshotPill visible',
    (tester) async {
      final allEndpoint = ApiConfig.getAllSessionsHistoryEndpoint();
      await seedEndpoint(
        endpoint: allEndpoint,
        groups: const [CacheGroups.workoutsHistoryAll, CacheGroups.sessionsAll],
        sessions: [
          sessionJson(
            id: 301,
            workoutId: 9,
            startedAt: '2026-12-24T09:05:00Z',
            finishedAt: '2026-12-24T10:05:00Z',
          ),
        ],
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
      expect(find.text('SESSION #301'), findsOneWidget);
    },
  );
}
