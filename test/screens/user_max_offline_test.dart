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
import 'package:workout_app/screens/user_max_screen.dart';
import 'package:workout_app/screens/user_max_widget.dart';
import 'package:workout_app/services/api_client.dart';
import 'package:workout_app/services/local_cache_store.dart';
import 'package:workout_app/services/service_locator.dart';
import 'package:workout_app/widgets/error_message.dart';
import 'package:workout_app/widgets/offline_snapshot_pill.dart';

void main() {
  const baseUrl = 'https://api.example.com';
  const userId = 'user-42';

  late SharedPreferences prefs;
  late LocalCacheStore cacheStore;

  String cacheKeyFor(
    String endpoint, {
    Map<String, String>? queryParams,
  }) {
    final clean = endpoint.startsWith('/') ? endpoint : '/$endpoint';
    final uri = Uri.parse('$baseUrl$clean');
    final ns = '${Uri.encodeComponent(baseUrl)}:${Uri.encodeComponent(userId)}';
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
    return 'cache:v1:$ns:GET:${Uri.encodeComponent(requestId)}';
  }

  Future<void> seedEndpoint({
    required String endpoint,
    Map<String, String>? queryParams,
    required dynamic data,
    int ttlSeconds = 900,
    int ageSeconds = 1200,
    List<String> groups = const [],
  }) async {
    final nowEpoch = DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000;
    final savedAt = nowEpoch - ageSeconds;
    final ns = '${Uri.encodeComponent(baseUrl)}:${Uri.encodeComponent(userId)}';
    final key = cacheKeyFor(endpoint, queryParams: queryParams);
    await cacheStore.setEntry(
      key,
      data,
      ttlSeconds: ttlSeconds,
      groups: groups.map((g) => 'cache_group:v1:$ns:$g').toList(),
    );
    final raw = prefs.getString(key)!;
    final decoded = jsonDecode(raw) as Map<String, dynamic>;
    decoded['savedAt'] = savedAt;
    await prefs.setString(key, jsonEncode(decoded));
  }

  Map<String, dynamic> userMaxJson({
    required int id,
    required int exerciseId,
    required String exerciseName,
    required int maxWeight,
    required int repMax,
  }) {
    return {
      'id': id,
      'name': exerciseName,
      'exercise_id': exerciseId,
      'exercise_name': exerciseName,
      'max_weight': maxWeight,
      'rep_max': repMax,
    };
  }

  Map<String, dynamic> analysisJson({
    required String muscle,
    required double score,
    bool llmEnabled = false,
  }) {
    return {
      'llm_enabled': llmEnabled,
      'weak_muscles': [
        {
          'muscle': muscle,
          'z': -1.25,
          'score': score,
          'priority': 'high',
          'priority_reason': 'Behind target ratio',
        },
      ],
      'muscle_strength': {muscle: score},
      'trend': {
        muscle: {'recent_avg': 80, 'prev_avg': 82, 'delta': -2},
      },
      'anomalies': <String>[],
    };
  }

  Widget buildApp({
    required ApiClient apiClient,
    Widget? home,
    double textScale = 1.0,
    double? viewportWidth,
  }) {
    Widget child = home ?? const UserMaxScreen();
    if (viewportWidth != null) {
      child = Center(
        child: SizedBox(width: viewportWidth, child: child),
      );
    }
    return ProviderScope(
      overrides: [apiClientProvider.overrideWithValue(apiClient)],
      child: MaterialApp(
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
        home: child,
      ),
    );
  }

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    cacheStore = LocalCacheStore.forTesting(prefs, maxEntries: 180);
  });

  testWidgets(
    'renders cached user maxes offline with OfflineSnapshotPill and retries online',
    (tester) async {
      final endpoint = ApiConfig.getUserMaxesEndpoint();
      await seedEndpoint(
        endpoint: endpoint,
        groups: const [CacheGroups.userMaxes],
        data: [
          userMaxJson(
            id: 1,
            exerciseId: 10,
            exerciseName: 'Back Squat',
            maxWeight: 180,
            repMax: 1,
          ),
          userMaxJson(
            id: 2,
            exerciseId: 20,
            exerciseName: 'Bench Press',
            maxWeight: 120,
            repMax: 1,
          ),
        ],
      );

      var online = false;
      var networkCalls = 0;
      final client = ApiClient(
        httpClient: MockClient((request) async {
          networkCalls++;
          if (!online) {
            throw const SocketException('No internet');
          }
          return http.Response(
            jsonEncode([
              userMaxJson(
                id: 3,
                exerciseId: 10,
                exerciseName: 'Back Squat',
                maxWeight: 190,
                repMax: 1,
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

      expect(networkCalls, 1);
      expect(find.byType(ErrorMessage), findsNothing);
      expect(find.byType(OfflineSnapshotPill), findsOneWidget);
      expect(find.text('Back Squat'), findsOneWidget);
      expect(find.text('Bench Press'), findsOneWidget);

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

      expect(find.byType(OfflineSnapshotPill), findsNothing);
      expect(find.text('Back Squat'), findsOneWidget);
      expect(find.text('Bench Press'), findsNothing);
      expect(find.text('190 kg'), findsWidgets);
    },
  );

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
    'weak-muscle analysis sheet renders cached snapshot offline with OfflineSnapshotPill',
    (tester) async {
      final maxesEndpoint = ApiConfig.getUserMaxesEndpoint();
      final analysisEndpoint = ApiConfig.getWeakMuscleAnalysisEndpoint(
        useLlm: false,
      );

      await seedEndpoint(
        endpoint: maxesEndpoint,
        groups: const [CacheGroups.userMaxes],
        data: [
          userMaxJson(
            id: 1,
            exerciseId: 10,
            exerciseName: 'Back Squat',
            maxWeight: 180,
            repMax: 1,
          ),
        ],
      );
      await seedEndpoint(
        endpoint: analysisEndpoint,
        queryParams: const {'use_llm': 'true'},
        groups: const [CacheGroups.userMaxAnalysis],
        data: analysisJson(muscle: 'hamstrings', score: 0.62, llmEnabled: true),
      );

      var online = false;
      final client = ApiClient(
        httpClient: MockClient((request) async {
          if (!online) {
            throw const SocketException('Offline');
          }
          return http.Response(
            jsonEncode(
              analysisJson(muscle: 'rear_delts', score: 0.71, llmEnabled: true),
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

      await tester.tap(find.byIcon(Icons.analytics_outlined));
      await tester.pumpAndSettle();

      expect(find.text('hamstrings'), findsWidgets);
      expect(find.byType(OfflineSnapshotPill), findsNWidgets(2));

      online = true;
      final sheetRetryButton = find.descendant(
        of: find.byType(BottomSheet),
        matching: find.descendant(
          of: find.byType(OfflineSnapshotPill),
          matching: find.byType(IconButton),
        ),
      );
      await tester.tap(sheetRetryButton);
      await tester.pumpAndSettle();

      expect(find.text('rear_delts'), findsWidgets);
      expect(
        find.descendant(
          of: find.byType(BottomSheet),
          matching: find.byType(OfflineSnapshotPill),
        ),
        findsNothing,
      );
    },
  );

  testWidgets(
    'deleting a user max invalidates userMaxes and userMaxAnalysis cache groups',
    (tester) async {
      final maxesEndpoint = ApiConfig.getUserMaxesEndpoint();
      final analysisEndpoint = ApiConfig.getWeakMuscleAnalysisEndpoint(
        useLlm: false,
      );

      await seedEndpoint(
        endpoint: maxesEndpoint,
        groups: const [CacheGroups.userMaxes],
        ageSeconds: 10,
        data: [
          userMaxJson(
            id: 7,
            exerciseId: 10,
            exerciseName: 'Deadlift',
            maxWeight: 220,
            repMax: 1,
          ),
        ],
      );
      await seedEndpoint(
        endpoint: analysisEndpoint,
        queryParams: const {'use_llm': 'true'},
        groups: const [CacheGroups.userMaxAnalysis],
        ageSeconds: 10,
        data: analysisJson(muscle: 'glutes', score: 0.55),
      );

      var deleteCalled = false;
      var items = [
        userMaxJson(
          id: 7,
          exerciseId: 10,
          exerciseName: 'Deadlift',
          maxWeight: 220,
          repMax: 1,
        ),
      ];

      final client = ApiClient(
        httpClient: MockClient((request) async {
          if (request.method == 'DELETE') {
            deleteCalled = true;
            items = [];
            return http.Response('', 204);
          }
          return http.Response(jsonEncode(items), 200);
        }),
        cacheStore: cacheStore,
        userIdProvider: () => userId,
        baseUrlProvider: () => baseUrl,
      );

      await tester.pumpWidget(buildApp(apiClient: client));
      await tester.pumpAndSettle();

      expect(find.text('Deadlift'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.delete_outline));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();

      expect(deleteCalled, isTrue);
      // After delete, analysis cache MUST have been invalidated even though
      // we never reopened the analysis sheet.
      final analysisEntry = await client.getCachedGet(
        analysisEndpoint,
        queryParams: const {'use_llm': 'true'},
      );
      expect(analysisEntry, isNull);

      // User maxes list was refreshed to empty list.
      expect(find.text('Deadlift'), findsNothing);
    },
  );

  testWidgets(
    'saving a user max in UserMaxWidget invalidates userMaxes and userMaxAnalysis cache groups',
    (tester) async {
      final maxesEndpoint = ApiConfig.getUserMaxesEndpoint();
      final analysisEndpoint = ApiConfig.getWeakMuscleAnalysisEndpoint(
        useLlm: false,
      );

      await seedEndpoint(
        endpoint: maxesEndpoint,
        groups: const [CacheGroups.userMaxes],
        ageSeconds: 10,
        data: [
          userMaxJson(
            id: 1,
            exerciseId: 10,
            exerciseName: 'Back Squat',
            maxWeight: 180,
            repMax: 1,
          ),
        ],
      );
      await seedEndpoint(
        endpoint: analysisEndpoint,
        queryParams: const {'use_llm': 'true'},
        groups: const [CacheGroups.userMaxAnalysis],
        ageSeconds: 10,
        data: analysisJson(muscle: 'quads', score: 0.70),
      );

      var postCalled = false;
      final client = ApiClient(
        httpClient: MockClient((request) async {
          if (request.method == 'POST' && request.url.path.endsWith('/user-max')) {
            postCalled = true;
            return http.Response(
              jsonEncode(
                userMaxJson(
                  id: 99,
                  exerciseId: 55,
                  exerciseName: 'Overhead Press',
                  maxWeight: 85,
                  repMax: 1,
                ),
              ),
              201,
            );
          }
          if (request.url.path.contains('exercises')) {
            return http.Response(
              jsonEncode([
                {
                  'id': 55,
                  'name': 'Overhead Press',
                  'muscle_group': 'Shoulders',
                  'equipment': 'Barbell',
                },
              ]),
              200,
            );
          }
          return http.Response(jsonEncode([]), 200);
        }),
        cacheStore: cacheStore,
        userIdProvider: () => userId,
        baseUrlProvider: () => baseUrl,
      );

      await tester.pumpWidget(
        buildApp(
          apiClient: client,
          home: const Scaffold(
            body: Padding(
              padding: EdgeInsets.all(16),
              child: UserMaxWidget(embeddedInSheet: true),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Open exercise selection screen and pick Overhead Press.
      await tester.tap(find.byIcon(Icons.search_rounded));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Overhead Press'));
      await tester.pumpAndSettle();

      // Enter weight and submit.
      final fields = find.byType(TextFormField);
      await tester.enterText(fields.at(1), '85');
      await tester.tap(find.text('Save max'));
      await tester.pumpAndSettle();

      expect(postCalled, isTrue);
      expect(await client.getCachedGet(maxesEndpoint), isNull);
      expect(
        await client.getCachedGet(
          analysisEndpoint,
          queryParams: const {'use_llm': 'true'},
        ),
        isNull,
      );
    },
  );

  testWidgets(
    'has zero overflow at 320px width and 2.0x textScale with OfflineSnapshotPill visible',
    (tester) async {
      final endpoint = ApiConfig.getUserMaxesEndpoint();
      await seedEndpoint(
        endpoint: endpoint,
        groups: const [CacheGroups.userMaxes],
        data: [
          userMaxJson(
            id: 1,
            exerciseId: 10,
            exerciseName: 'Romanian Deadlift',
            maxWeight: 160,
            repMax: 3,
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
      expect(find.text('Romanian Deadlift'), findsOneWidget);
    },
  );
}
