import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:workout_app/config/api_config.dart';
import 'package:workout_app/config/theme/app_theme.dart';
import 'package:workout_app/l10n/app_localizations.dart';
import 'package:workout_app/screens/nutrition_plan_create.dart';
import 'package:workout_app/screens/nutrition_plan_detail.dart';
import 'package:workout_app/screens/nutrition_plans_list.dart';
import 'package:workout_app/services/api_client.dart';
import 'package:workout_app/src/api/nutrition_api.dart';
import 'package:workout_app/widgets/ambient_scaffold_shell.dart';
import 'package:workout_app/widgets/assistant_chat_host.dart';
import 'package:workout_app/widgets/instrument_surface.dart';

class _RecordingNutritionApiClient extends Fake implements ApiClient {
  final List<Map<String, dynamic>> foods;
  final List<Map<String, dynamic>> sessions;

  final List<String> getEndpoints = [];
  String? lastPostEndpoint;
  Map<String, dynamic>? lastPostBody;
  String? lastPutEndpoint;
  Map<String, dynamic>? lastPutBody;

  _RecordingNutritionApiClient({
    this.foods = const [],
    this.sessions = const [],
  });

  @override
  Future<dynamic> get(
    String endpoint, {
    Map<String, dynamic>? queryParams,
    String? context,
    Duration timeout = const Duration(seconds: ApiConfig.receiveTimeout),
  }) async {
    getEndpoints.add(endpoint);
    if (endpoint.endsWith('/food')) return foods;
    if (endpoint.endsWith('/supplement')) return const [];
    if (endpoint.endsWith('/medication')) return const [];
    if (endpoint.contains('/session/user/')) return sessions;
    if (endpoint.endsWith('/session')) return sessions;
    return const [];
  }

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
  }) async* {
    final data = await get(
      endpoint,
      queryParams: queryParams,
      context: context,
      timeout: timeout,
    );
    yield SwrSnapshot<dynamic>(
      data: data,
      fromCache: false,
      isExpired: false,
      isOfflineFallback: false,
    );
  }

  @override
  Future<void> invalidateCacheGroups(Iterable<String> groups) async {}

  @override
  Future<dynamic> post(
    String endpoint,
    dynamic data, {
    Map<String, dynamic>? queryParams,
    String? context,
    Duration timeout = const Duration(seconds: ApiConfig.receiveTimeout),
  }) async {
    lastPostEndpoint = endpoint;
    lastPostBody = Map<String, dynamic>.from(data as Map);
    return {
      'id': 101,
      'user_id': 'firebase-uid-actor-a',
      ...lastPostBody!,
    };
  }

  @override
  Future<dynamic> put(
    String endpoint,
    Map<String, dynamic> data, {
    Map<String, dynamic>? queryParams,
    String? context,
    Duration timeout = const Duration(seconds: ApiConfig.receiveTimeout),
  }) async {
    lastPutEndpoint = endpoint;
    lastPutBody = Map<String, dynamic>.from(data);
    return {
      'id': 101,
      'user_id': 'firebase-uid-actor-a',
      ...lastPutBody!,
    };
  }
}

Widget _wrapNarrowApp(Widget home, {double textScale = 2.0}) {
  return ProviderScope(
    child: MaterialApp(
      theme: AppTheme.darkTheme(),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          disableAnimations: true,
          textScaler: TextScaler.linear(textScale),
        ),
        child: child!,
      ),
      home: home,
    ),
  );
}

void main() {
  tearDown(() {
    NutritionApi.resetApiClientForTesting();
  });

  group('Nutrition Session UX & String Principal Boundary @ 320px 2.0x', () {
    testWidgets(
      'NutritionPlanCreate hides raw ID inputs and submits without hardcoded user_id: 1',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(320, 640));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final fakeClient = _RecordingNutritionApiClient(
          foods: const [
            {
              'id': 1,
              'name': 'Rolled Oats',
              'unit': 'g',
              'dosage': 100.0,
              'calories': 389.0,
              'proteins': 16.9,
              'fats': 6.9,
              'carbs': 66.3,
              'weight_g': 100.0,
            },
          ],
        );
        NutritionApi.setApiClientForTesting(fakeClient);

        await tester.pumpWidget(
          _wrapNarrowApp(
            const NutritionPlanCreate(initialPlan: {'workout_id': 42}),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(AssistantChatHost), findsOneWidget);
        expect(find.byType(AmbientScaffoldShell), findsOneWidget);
        expect(find.byType(Card), findsNothing);
        expect(find.byType(Divider), findsNothing);
        // Zero raw ID TextFormFields (no User ID, Session ID, Workout ID inputs)
        expect(find.byType(TextFormField), findsNothing);
        expect(find.text('#42'), findsOneWidget);
        expect(tester.takeException(), isNull);

        // Add food entry from catalog
        await tester.scrollUntilVisible(
          find.text('Rolled Oats'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Rolled Oats'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        // Confirm add in InstrumentDialog
        await tester.tap(find.byIcon(Icons.add_rounded));
        await tester.pumpAndSettle();

        // Save via top-bar check action
        await tester.tap(find.byIcon(Icons.check_rounded).first);
        await tester.pumpAndSettle();

        expect(fakeClient.lastPostEndpoint, 'api/v1/workouts/supplements/session');
        expect(fakeClient.lastPutEndpoint, isNull);
        expect(fakeClient.lastPostBody, isNotNull);
        expect(fakeClient.lastPostBody!.containsKey('user_id'), isFalse);
        expect(fakeClient.lastPostBody!['workout_id'], 42);
        expect(
          (fakeClient.lastPostBody!['session_id'] as String).isNotEmpty,
          isTrue,
        );
        final entries = fakeClient.lastPostBody!['entries'] as List<dynamic>;
        expect(entries, hasLength(1));
        expect((entries.first as Map)['name'], 'Rolled Oats');
        expect(tester.takeException(), isNull);

        // Drain showAppSnackBar 3s auto-dismiss timer before test teardown
        await tester.pump(const Duration(seconds: 4));
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      'NutritionPlanCreate updates existing session without sending spoofed user_id',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(320, 640));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final fakeClient = _RecordingNutritionApiClient();
        NutritionApi.setApiClientForTesting(fakeClient);

        await tester.pumpWidget(
          _wrapNarrowApp(
            const NutritionPlanCreate(
              initialPlan: {
                'session_id': 'sess-edit-9',
                'user_id': 'firebase-uid-athlete-1',
                'workout_id': 77,
                'date': '2026-11-15T10:00:00',
                'entries': [
                  {
                    'name': 'Creatine',
                    'type': 'supplement',
                    'dosage': 5.0,
                    'unit': 'g',
                  },
                ],
              },
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(TextFormField), findsNothing);
        await tester.tap(find.byIcon(Icons.check_rounded).first);
        await tester.pumpAndSettle();

        expect(
          fakeClient.lastPutEndpoint,
          'api/v1/workouts/supplements/session/sess-edit-9',
        );
        expect(fakeClient.lastPostEndpoint, isNull);
        expect(fakeClient.lastPutBody!.containsKey('user_id'), isFalse);
        expect(fakeClient.lastPutBody!['workout_id'], 77);
        expect(tester.takeException(), isNull);

        // Drain showAppSnackBar 3s auto-dismiss timer before test teardown
        await tester.pump(const Duration(seconds: 4));
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      'NutritionPlansList and NutritionPlanDetail render string Firebase UID sessions without overflow',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(320, 640));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        const uid = 'firebase-uid-athlete-98f3a1c2';
        final fakeClient = _RecordingNutritionApiClient(
          sessions: const [
            {
              'id': 1,
              'user_id': uid,
              'session_id': 'sess-string-uid-1',
              'date': '2026-11-15T08:00:00',
              'workout_id': 42,
              'entries': [
                {
                  'name': 'Rolled Oats',
                  'type': 'food',
                  'dosage': 100.0,
                  'unit': 'g',
                  'calories': 389.0,
                  'proteins': 16.9,
                  'fats': 6.9,
                  'carbs': 66.3,
                },
              ],
            },
          ],
        );
        NutritionApi.setApiClientForTesting(fakeClient);

        await tester.pumpWidget(_wrapNarrowApp(const NutritionPlansList()));
        await tester.pumpAndSettle();

        expect(find.byType(InstrumentSurface), findsWidgets);
        expect(find.byType(Card), findsNothing);
        expect(find.textContaining('sess-string-uid-1'), findsOneWidget);
        expect(find.textContaining(uid), findsNothing);
        expect(tester.takeException(), isNull);

        // Open detail screen for the string-UID session
        await tester.tap(find.textContaining('sess-string-uid-1'));
        await tester.pumpAndSettle();

        expect(find.byType(NutritionPlanDetail), findsOneWidget);
        expect(find.text('389'), findsOneWidget);
        expect(find.text('16.9g'), findsOneWidget);
        expect(find.textContaining(uid), findsNothing);
        await tester.scrollUntilVisible(
          find.text('Rolled Oats'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        expect(find.text('Rolled Oats'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    test('NutritionApi.getSessionsByUserId targets string user endpoint', () async {
      final fakeClient = _RecordingNutritionApiClient(
        sessions: const [
          {
            'id': 2,
            'user_id': 'firebase-uid-xyz',
            'session_id': 'sess-2',
            'date': '2026-11-16T09:00:00',
            'entries': [],
          },
        ],
      );
      NutritionApi.setApiClientForTesting(fakeClient);

      final result = await NutritionApi.getSessionsByUserId('firebase-uid-xyz');
      expect(
        fakeClient.getEndpoints,
        contains('api/v1/workouts/supplements/session/user/firebase-uid-xyz'),
      );
      expect(result, hasLength(1));
      expect(result.first['user_id'], 'firebase-uid-xyz');
    });
  });
}
