import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:workout_app/config/api_config.dart';
import 'package:workout_app/config/theme/app_theme.dart';
import 'package:workout_app/l10n/app_localizations.dart';
import 'package:workout_app/providers/plan_providers.dart';
import 'package:workout_app/screens/nutrition_plan_active.dart';
import 'package:workout_app/screens/nutrition_plan_create.dart';
import 'package:workout_app/screens/nutrition_plans_list.dart';
import 'package:workout_app/services/api_client.dart';
import 'package:workout_app/src/api/nutrition_api.dart';
import 'package:workout_app/widgets/ambient_scaffold_shell.dart';
import 'package:workout_app/widgets/assistant_chat_host.dart';
import 'package:workout_app/widgets/instrument_metric_matrix.dart';
import 'package:workout_app/widgets/instrument_modal.dart';
import 'package:workout_app/widgets/instrument_surface.dart';

class _FakeUnifiedNutritionApiClient extends Fake implements ApiClient {
  Map<String, dynamic>? overviewResponse;
  Map<String, dynamic>? targetResponse;
  final List<String> getEndpoints = [];
  Map<String, dynamic>? lastGetQueryParams;
  String? lastPutEndpoint;
  Map<String, dynamic>? lastPutBody;

  _FakeUnifiedNutritionApiClient({
    this.overviewResponse,
    this.targetResponse,
  });

  @override
  Future<dynamic> get(
    String endpoint, {
    Map<String, dynamic>? queryParams,
    String? context,
    Duration timeout = const Duration(seconds: ApiConfig.receiveTimeout),
  }) async {
    getEndpoints.add(endpoint);
    lastGetQueryParams = queryParams;
    if (endpoint.endsWith('/overview')) {
      return overviewResponse;
    }
    if (endpoint.endsWith('/target')) {
      return targetResponse;
    }
    if (endpoint.endsWith('/food') ||
        endpoint.endsWith('/supplement') ||
        endpoint.endsWith('/medication') ||
        endpoint.endsWith('/session')) {
      return const [];
    }
    return null;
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
  Future<dynamic> put(
    String endpoint,
    Map<String, dynamic> data, {
    Map<String, dynamic>? queryParams,
    String? context,
    Duration timeout = const Duration(seconds: ApiConfig.receiveTimeout),
  }) async {
    lastPutEndpoint = endpoint;
    lastPutBody = Map<String, dynamic>.from(data);
    final updatedTarget = <String, dynamic>{
      'id': 7,
      'user_id': 'firebase-uid-test',
      ...lastPutBody!,
      'updated_at': '2026-12-13T12:00:00',
    };
    targetResponse = updatedTarget;
    if (overviewResponse != null) {
      final actual = Map<String, dynamic>.from(
        overviewResponse!['actual_totals'] as Map,
      );
      overviewResponse = {
        ...overviewResponse!,
        'target': updatedTarget,
        'remaining': {
          'calories':
              (updatedTarget['daily_calories'] as num) -
              (actual['calories'] as num),
          'proteins_g':
              (updatedTarget['daily_proteins_g'] as num) -
              (actual['proteins_g'] as num),
          'fats_g':
              (updatedTarget['daily_fats_g'] as num) -
              (actual['fats_g'] as num),
          'carbs_g':
              (updatedTarget['daily_carbs_g'] as num) -
              (actual['carbs_g'] as num),
          'entries_count': 0,
        },
      };
    }
    return updatedTarget;
  }
}

Widget _wrapNarrowApp(
  Widget home, {
  List<Override> overrides = const [],
  double textScale = 2.0,
}) {
  return ProviderScope(
    overrides: overrides,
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

Map<String, dynamic> _sampleOverview() => {
  'date': '2026-12-13',
  'target': {
    'id': 1,
    'user_id': 'firebase-uid-test',
    'daily_calories': 2400.0,
    'daily_proteins_g': 180.0,
    'daily_fats_g': 70.0,
    'daily_carbs_g': 260.0,
    'source_plan_id': 10,
    'notes': 'Lean bulk target',
    'updated_at': '2026-12-13T08:00:00',
  },
  'actual_totals': {
    'calories': 800.0,
    'proteins_g': 60.0,
    'fats_g': 20.0,
    'carbs_g': 95.0,
    'entries_count': 2,
  },
  'remaining': {
    'calories': 1600.0,
    'proteins_g': 120.0,
    'fats_g': 50.0,
    'carbs_g': 165.0,
    'entries_count': 0,
  },
  'sessions': [],
};

void main() {
  tearDown(() {
    NutritionApi.resetApiClientForTesting();
  });

  group('Unified Nutrition API & Overview UI @ 320px 2.0x', () {
    test('NutritionApi target and overview endpoints build expected paths', () async {
      final fakeClient = _FakeUnifiedNutritionApiClient(
        overviewResponse: _sampleOverview(),
        targetResponse: _sampleOverview()['target'] as Map<String, dynamic>,
      );
      NutritionApi.setApiClientForTesting(fakeClient);

      final target = await NutritionApi.getNutritionTarget();
      expect(target?['daily_calories'], 2400.0);
      expect(
        fakeClient.getEndpoints,
        contains('api/v1/workouts/supplements/target'),
      );

      final overview = await NutritionApi.getNutritionOverview(
        date: '2026-12-13',
      );
      expect(overview?['date'], '2026-12-13');
      expect(
        fakeClient.getEndpoints,
        contains('api/v1/workouts/supplements/overview'),
      );
      expect(fakeClient.lastGetQueryParams, {'date': '2026-12-13'});

      final saved = await NutritionApi.upsertNutritionTarget(
        dailyCalories: 2600,
        dailyProteinsG: 190,
        dailyFatsG: 75,
        dailyCarbsG: 290,
        sourcePlanId: 10,
        notes: 'Updated',
      );
      expect(fakeClient.lastPutEndpoint, 'api/v1/workouts/supplements/target');
      expect(saved['daily_calories'], 2600);
    });

    testWidgets(
      'NutritionPlanActive renders unified target, actual, remaining and updates target via InstrumentDialog at 320px @ 2.0x',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(320, 760));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final fakeClient = _FakeUnifiedNutritionApiClient(
          overviewResponse: _sampleOverview(),
        );
        NutritionApi.setApiClientForTesting(fakeClient);

        await tester.pumpWidget(
          _wrapNarrowApp(
            const NutritionPlanActive(),
            overrides: [
              activeAppliedPlanSWRProvider.overrideWith(
                (ref) => Stream.value(null),
              ),
            ],
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(AssistantChatHost), findsOneWidget);
        expect(find.byType(AmbientScaffoldShell), findsOneWidget);
        expect(find.byType(InstrumentSurface), findsWidgets);
        expect(find.byType(InstrumentMetricMatrix), findsNWidgets(3));
        expect(find.byType(Card), findsNothing);
        expect(find.text('2400'), findsOneWidget);
        expect(find.text('180g'), findsOneWidget);
        expect(find.text('800'), findsOneWidget);
        expect(find.text('60g'), findsOneWidget);
        expect(find.text('1600'), findsOneWidget);
        expect(find.text('120g'), findsOneWidget);
        expect(tester.takeException(), isNull);

        // Verify >= 48dp touch targets on action buttons
        final editButtonFinder = find.byKey(
          const ValueKey('nutrition_edit_target_button'),
        );
        await Scrollable.ensureVisible(
          tester.element(editButtonFinder),
          alignment: 0.5,
        );
        await tester.pumpAndSettle();
        expect(tester.getSize(editButtonFinder).height, greaterThanOrEqualTo(48));
        expect(
          tester.getSize(find.byKey(const ValueKey('nutrition_log_entry_button'))).height,
          greaterThanOrEqualTo(48),
        );
        expect(
          tester.getSize(find.byKey(const ValueKey('nutrition_open_diary_button'))).height,
          greaterThanOrEqualTo(48),
        );

        // Tap Edit Target -> InstrumentDialog -> save updated target
        await tester.tap(editButtonFinder);
        await tester.pumpAndSettle();

        expect(find.byType(InstrumentDialog), findsOneWidget);
        expect(find.byType(AlertDialog), findsNothing);

        await tester.enterText(
          find.byKey(const ValueKey('nutrition_target_calories_field')),
          '2700',
        );
        await tester.tap(
          find.byKey(const ValueKey('nutrition_save_target_button')),
        );
        await tester.pumpAndSettle();

        expect(fakeClient.lastPutEndpoint, 'api/v1/workouts/supplements/target');
        expect(fakeClient.lastPutBody?['daily_calories'], 2700.0);
        expect(find.byType(InstrumentDialog), findsNothing);
        expect(find.text('2700'), findsOneWidget);
        expect(find.text('1900'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'NutritionPlanActive navigates to NutritionPlanCreate and NutritionPlansList',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(320, 760));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final fakeClient = _FakeUnifiedNutritionApiClient(
          overviewResponse: _sampleOverview(),
        );
        NutritionApi.setApiClientForTesting(fakeClient);

        await tester.pumpWidget(
          _wrapNarrowApp(
            const NutritionPlanActive(),
            overrides: [
              activeAppliedPlanSWRProvider.overrideWith(
                (ref) => Stream.value(null),
              ),
            ],
          ),
        );
        await tester.pumpAndSettle();

        // Navigate to Log Entry (NutritionPlanCreate)
        final logFinder = find.byKey(
          const ValueKey('nutrition_log_entry_button'),
        );
        await Scrollable.ensureVisible(
          tester.element(logFinder),
          alignment: 0.5,
        );
        await tester.pumpAndSettle();
        await tester.tap(logFinder);
        await tester.pumpAndSettle();
        expect(find.byType(NutritionPlanCreate), findsOneWidget);
        expect(tester.takeException(), isNull);

        // Pop back to NutritionPlanActive
        Navigator.of(tester.element(find.byType(NutritionPlanCreate))).pop();
        await tester.pumpAndSettle();
        expect(find.byType(NutritionPlanActive), findsOneWidget);

        // Navigate to Diary (NutritionPlansList)
        final diaryFinder = find.byKey(
          const ValueKey('nutrition_open_diary_button'),
        );
        await Scrollable.ensureVisible(
          tester.element(diaryFinder),
          alignment: 0.5,
        );
        await tester.pumpAndSettle();
        await tester.tap(diaryFinder);
        await tester.pumpAndSettle();
        expect(find.byType(NutritionPlansList), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
