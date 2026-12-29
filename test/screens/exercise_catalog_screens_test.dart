import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:workout_app/config/theme/app_theme.dart';
import 'package:workout_app/l10n/app_localizations.dart';
import 'package:workout_app/models/exercise_definition.dart';
import 'package:workout_app/models/muscle_info.dart';
import 'package:workout_app/providers/exercise_pagination_provider.dart';
import 'package:workout_app/providers/target_data_providers.dart';
import 'package:workout_app/screens/exercise_detail_screen.dart';
import 'package:workout_app/screens/exercise_list_screen.dart';
import 'package:workout_app/screens/exercise_selection_screen.dart';
import 'package:workout_app/services/api_client.dart';
import 'package:workout_app/services/exercise_service.dart';

// 1x1 transparent PNG so Image.network completes cleanly without HTTP errors.
final _kTransparentPng = <int>[
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
  0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
  0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4,
  0x89, 0x00, 0x00, 0x00, 0x0A, 0x49, 0x44, 0x41,
  0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
  0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00,
  0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE,
  0x42, 0x60, 0x82,
];

class _MockImageHttpOverrides extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) {
    return _MockHttpClient();
  }
}

class _MockHttpClient extends Fake implements HttpClient {
  @override
  bool autoUncompress = true;

  @override
  Future<HttpClientRequest> getUrl(Uri url) async => _MockHttpClientRequest(url);
}

class _MockHttpClientRequest extends Fake implements HttpClientRequest {
  final Uri url;
  _MockHttpClientRequest(this.url);

  @override
  HttpHeaders get headers => _MockHttpHeaders();

  @override
  Future<HttpClientResponse> close() async => _MockHttpClientResponse();
}

class _MockHttpHeaders extends Fake implements HttpHeaders {
  @override
  void add(String name, Object value, {bool preserveHeaderCase = false}) {}
}

class _MockHttpClientResponse extends Fake implements HttpClientResponse {
  @override
  int get statusCode => 200;

  @override
  int get contentLength => _kTransparentPng.length;

  @override
  HttpClientResponseCompressionState get compressionState =>
      HttpClientResponseCompressionState.notCompressed;

  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int> event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) {
    return Stream<List<int>>.value(_kTransparentPng).listen(
      onData,
      onError: onError,
      onDone: onDone,
      cancelOnError: cancelOnError,
    );
  }
}

class _CatalogQueryCall {
  final String method;
  final String? search;
  final List<String>? muscleGroups;
  final List<String>? catalogTiers;
  final bool includeInstructions;
  final int? limit;
  final int? offset;

  const _CatalogQueryCall({
    required this.method,
    this.search,
    this.muscleGroups,
    this.catalogTiers,
    this.includeInstructions = false,
    this.limit,
    this.offset,
  });
}

class _RecordingExerciseService extends Fake implements ExerciseService {
  final List<MuscleInfo> muscles;
  final Map<int, ExerciseDefinition> byId;
  final List<ExerciseDefinition> definitions;

  final List<_CatalogQueryCall> queryCalls = [];
  final List<int> detailLookupCalls = [];

  _RecordingExerciseService({
    this.muscles = const [
      MuscleInfo(key: 'quads', label: 'Quadriceps', group: 'Legs'),
      MuscleInfo(key: 'pecs', label: 'Pectoralis', group: 'Chest'),
    ],
    this.definitions = const [],
    Map<int, ExerciseDefinition>? byId,
  }) : byId = byId ??
            {
              for (final d in definitions)
                if (d.id != null) d.id!: d,
            };

  List<ExerciseDefinition> _filter({
    String? search,
    List<String>? muscleGroups,
    List<String>? catalogTiers,
  }) {
    return definitions.where((ex) {
      if (catalogTiers != null && catalogTiers.isNotEmpty) {
        final tier = (ex.catalogTier ?? 'extended').toLowerCase();
        if (!catalogTiers.map((t) => t.toLowerCase()).contains(tier)) {
          return false;
        }
      }
      if (muscleGroups != null && muscleGroups.isNotEmpty) {
        final mg = (ex.muscleGroup ?? '').toLowerCase();
        if (!muscleGroups.map((m) => m.toLowerCase()).contains(mg)) {
          return false;
        }
      }
      if (search != null && search.trim().isNotEmpty) {
        final q = search.trim().toLowerCase();
        final matchesName = ex.name.toLowerCase().contains(q);
        final matchesUk =
            ex.nameI18n?['uk']?.toLowerCase().contains(q) ?? false;
        if (!matchesName && !matchesUk) return false;
      }
      return true;
    }).toList();
  }

  @override
  Future<List<MuscleInfo>> getMuscles() async => muscles;

  @override
  Stream<SwrSnapshot<List<MuscleInfo>>> getMusclesSWRWithMeta({
    bool emitExpired = true,
    bool skipNetworkIfFresh = false,
  }) => Stream.value(
    SwrSnapshot<List<MuscleInfo>>(
      data: muscles,
      fromCache: false,
      isExpired: false,
      isOfflineFallback: false,
    ),
  );

  @override
  Future<List<ExerciseDefinition>> getExerciseDefinitions({
    int? limit,
    int? offset,
    String? search,
    List<String>? muscleGroups,
    List<String>? equipment,
    List<String>? equipmentDetails,
    List<String>? movementTypes,
    List<String>? regions,
    List<String>? catalogTiers,
    bool includeInstructions = false,
  }) async {
    queryCalls.add(
      _CatalogQueryCall(
        method: 'get',
        search: search,
        muscleGroups: muscleGroups,
        catalogTiers: catalogTiers,
        includeInstructions: includeInstructions,
        limit: limit,
        offset: offset,
      ),
    );
    return _filter(
      search: search,
      muscleGroups: muscleGroups,
      catalogTiers: catalogTiers,
    );
  }

  @override
  Stream<SwrSnapshot<List<ExerciseDefinition>>> getExerciseDefinitionsSWRWithMeta({
    int? limit,
    int? offset,
    String? search,
    List<String>? muscleGroups,
    List<String>? equipment,
    List<String>? equipmentDetails,
    List<String>? movementTypes,
    List<String>? regions,
    List<String>? catalogTiers,
    bool includeInstructions = false,
    bool emitExpired = true,
    bool skipNetworkIfFresh = false,
  }) {
    queryCalls.add(
      _CatalogQueryCall(
        method: 'swr',
        search: search,
        muscleGroups: muscleGroups,
        catalogTiers: catalogTiers,
        includeInstructions: includeInstructions,
        limit: limit,
        offset: offset,
      ),
    );
    final items = _filter(
      search: search,
      muscleGroups: muscleGroups,
      catalogTiers: catalogTiers,
    );
    return Stream.value(
      SwrSnapshot<List<ExerciseDefinition>>(
        data: items,
        fromCache: false,
        isExpired: false,
        isOfflineFallback: false,
      ),
    );
  }

  @override
  Future<ExerciseDefinition> getExerciseDefinition(int id) async {
    detailLookupCalls.add(id);
    final ex = byId[id];
    if (ex == null) throw Exception('Not found: $id');
    return ex;
  }

  @override
  Stream<SwrSnapshot<ExerciseDefinition>> getExerciseDefinitionSWRWithMeta(
    int id, {
    bool emitExpired = true,
    bool skipNetworkIfFresh = false,
  }) {
    detailLookupCalls.add(id);
    final ex = byId[id];
    if (ex == null) {
      return Stream.error(Exception('Not found: $id'));
    }
    return Stream.value(
      SwrSnapshot<ExerciseDefinition>(
        data: ex,
        fromCache: false,
        isExpired: false,
        isOfflineFallback: false,
      ),
    );
  }
}

class _EmptyExercisesNotifier extends ExercisesNotifier {
  _EmptyExercisesNotifier(super.service);

  @override
  Future<void> loadExercises() async {
    state = const AsyncValue.data(<ExerciseDefinition>[]);
  }
}

Widget _wrapApp(
  Widget home, {
  required _RecordingExerciseService service,
  Locale locale = const Locale('en'),
  double textScale = 1.0,
  bool disableAnimations = true,
  List<Override> extraOverrides = const [],
}) {
  return ProviderScope(
    overrides: [
      exerciseServiceProvider.overrideWithValue(service),
      exercisesNotifierProvider.overrideWith(
        (ref) => _EmptyExercisesNotifier(service),
      ),
      ...extraOverrides,
    ],
    child: MaterialApp(
      theme: AppTheme.darkTheme(),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: locale,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          disableAnimations: disableAnimations,
          textScaler: TextScaler.linear(textScale),
        ),
        child: child!,
      ),
      home: home,
    ),
  );
}

const _sampleDefinitions = <ExerciseDefinition>[
  ExerciseDefinition(
    id: 1,
    name: 'Barbell Squat',
    nameI18n: {'en': 'Barbell Squat', 'uk': 'Присідання зі штангою'},
    muscleGroup: 'Legs',
    equipment: 'Barbell',
    equipmentDetail: 'Olympic Barbell',
    catalogTier: 'core',
  ),
  ExerciseDefinition(
    id: 2,
    name: 'Zercher Squat',
    nameI18n: {'en': 'Zercher Squat', 'uk': 'Присідання Зерчера'},
    muscleGroup: 'Legs',
    equipment: 'Barbell',
    catalogTier: 'extended',
    rootExerciseId: 1,
  ),
  ExerciseDefinition(
    id: 3,
    name: 'Treadmill Run',
    nameI18n: {'en': 'Treadmill Run', 'uk': 'Біг на доріжці'},
    muscleGroup: 'Cardio',
    equipment: 'Treadmill',
    catalogTier: 'core',
  ),
];

void main() {
  setUpAll(() {
    HttpOverrides.global = _MockImageHttpOverrides();
  });

  tearDownAll(() {
    HttpOverrides.global = null;
  });

  group('ExerciseListScreen & ExerciseSelectionScreen catalog behaviors', () {
    testWidgets(
      'ExerciseListScreen renders strictly single-language uk name without English subtitle',
      (tester) async {
        final svc = _RecordingExerciseService(definitions: _sampleDefinitions);

        await tester.pumpWidget(
          _wrapApp(
            const ExerciseListScreen(),
            service: svc,
            locale: const Locale('uk'),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Присідання зі штангою'), findsOneWidget);
        expect(find.text('Barbell Squat'), findsNothing);
        expect(find.text('Біг на доріжці'), findsOneWidget);
        expect(find.text('Treadmill Run'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'ExerciseSelectionScreen renders strictly single-language uk name without English subtitle',
      (tester) async {
        final svc = _RecordingExerciseService(definitions: _sampleDefinitions);

        await tester.pumpWidget(
          _wrapApp(
            const ExerciseSelectionScreen(),
            service: svc,
            locale: const Locale('uk'),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Присідання зі штангою'), findsOneWidget);
        expect(find.text('Barbell Squat'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'ExerciseListScreen Core/All toggle and debounced (250ms) cross-catalog search drop catalog_tier',
      (tester) async {
        final svc = _RecordingExerciseService(definitions: _sampleDefinitions);

        await tester.pumpWidget(
          _wrapApp(
            const ExerciseListScreen(),
            service: svc,
          ),
        );
        await tester.pumpAndSettle();

        // Initial load defaults to core tier.
        expect(svc.queryCalls, hasLength(1));
        expect(svc.queryCalls.first.catalogTiers, ['core']);
        expect(find.text('Barbell Squat'), findsOneWidget);
        expect(find.text('Zercher Squat'), findsNothing);

        // Toggle to All scope -> catalogTiers becomes null.
        await tester.tap(find.text('All').first);
        await tester.pumpAndSettle();
        expect(svc.queryCalls, hasLength(2));
        expect(svc.queryCalls.last.catalogTiers, isNull);
        expect(find.text('Zercher Squat'), findsOneWidget);

        // Toggle back to Core scope.
        await tester.tap(find.text('Core'));
        await tester.pumpAndSettle();
        expect(svc.queryCalls, hasLength(3));
        expect(svc.queryCalls.last.catalogTiers, ['core']);
        expect(find.text('Zercher Squat'), findsNothing);

        // Enter search query while on Core scope -> debounced 250ms, drops catalog_tier.
        await tester.enterText(find.byType(TextField), 'zercher');
        await tester.pump(const Duration(milliseconds: 100));
        expect(svc.queryCalls, hasLength(3), reason: 'Should debounce for 250ms');

        await tester.pump(const Duration(milliseconds: 200));
        await tester.pumpAndSettle();
        expect(svc.queryCalls, hasLength(4));
        expect(svc.queryCalls.last.search, 'zercher');
        expect(svc.queryCalls.last.catalogTiers, isNull);
        expect(find.text('Searching entire catalog'), findsOneWidget);
        expect(find.text('Zercher Squat'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'ExerciseSelectionScreen Core/All toggle and debounced (250ms) cross-catalog search drop catalog_tier',
      (tester) async {
        final svc = _RecordingExerciseService(definitions: _sampleDefinitions);

        await tester.pumpWidget(
          _wrapApp(
            const ExerciseSelectionScreen(),
            service: svc,
          ),
        );
        await tester.pumpAndSettle();

        expect(svc.queryCalls, hasLength(1));
        expect(svc.queryCalls.first.catalogTiers, ['core']);

        await tester.tap(find.text('All').first);
        await tester.pumpAndSettle();
        expect(svc.queryCalls.last.catalogTiers, isNull);
        expect(find.text('Zercher Squat'), findsOneWidget);

        await tester.tap(find.text('Core'));
        await tester.pumpAndSettle();
        expect(svc.queryCalls.last.catalogTiers, ['core']);

        await tester.enterText(find.byType(TextField), 'zercher');
        await tester.pump(const Duration(milliseconds: 120));
        expect(svc.queryCalls, hasLength(3));

        await tester.pump(const Duration(milliseconds: 180));
        await tester.pumpAndSettle();
        expect(svc.queryCalls, hasLength(4));
        expect(svc.queryCalls.last.search, 'zercher');
        expect(svc.queryCalls.last.catalogTiers, isNull);
        expect(find.text('Zercher Squat'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Cardio pill is always present when /muscles omits Cardio and filters muscle_group=Cardio',
      (tester) async {
        // Server muscles deliberately omit "Cardio".
        const nonCardioMuscles = [
          MuscleInfo(key: 'quads', label: 'Quadriceps', group: 'Legs'),
          MuscleInfo(key: 'pecs', label: 'Pectoralis', group: 'Chest'),
        ];

        for (final screen in <Widget>[
          const ExerciseListScreen(key: ValueKey('list-cardio')),
          const ExerciseSelectionScreen(key: ValueKey('select-cardio')),
        ]) {
          final svc = _RecordingExerciseService(
            muscles: nonCardioMuscles,
            definitions: _sampleDefinitions,
          );
          await tester.pumpWidget(_wrapApp(screen, service: svc));
          await tester.pumpAndSettle();

          final cardioPill = find.text('Cardio');
          expect(cardioPill, findsOneWidget);

          await tester.tap(cardioPill);
          await tester.pumpAndSettle();

          expect(svc.queryCalls.last.muscleGroups, ['Cardio']);
          expect(find.text('Treadmill Run'), findsOneWidget);
          expect(find.text('Barbell Squat'), findsNothing);
          expect(tester.takeException(), isNull);
        }
      },
    );
  });

  group('ExerciseDetailScreen catalog metadata, media & parent lookup', () {
    const detailedExercise = ExerciseDefinition(
      id: 99,
      name: 'Pause Barbell Squat',
      nameI18n: {'en': 'Pause Barbell Squat', 'uk': 'Присідання з паузою'},
      muscleGroup: 'Legs',
      equipment: 'Barbell',
      equipmentDetail: 'Competition Power Bar',
      catalogTier: 'extended',
      movementType: 'compound',
      region: 'lower',
      rootExerciseId: 500,
      imageUrl: 'https://cdn.example.com/squat/preview.png',
      gifUrl: 'https://cdn.example.com/squat/anim.gif',
      attribution: 'CC-BY-SA 4.0 Open Exercise DB',
      instructions: {
        'en': 'Pause for two full seconds at the bottom.',
        'uk': 'Затримайтесь на дві секунди в нижній точці.',
      },
      instructionSteps: {
        'en': ['Brace tightly', 'Hold at depth'],
        'uk': ['Напружте кор', 'Утримайте паузу внизу'],
      },
      targetMuscles: ['Quadriceps'],
      synergistMuscles: ['Glutes'],
    );

    const parentExercise = ExerciseDefinition(
      id: 500,
      name: 'Back Squat Base',
      nameI18n: {'en': 'Back Squat Base', 'uk': 'Базові присідання'},
      muscleGroup: 'Legs',
      equipment: 'Barbell',
      catalogTier: 'core',
    );

    testWidgets(
      'displays attribution, equipment_detail, catalog_tier, instructions, and numbered instruction_steps',
      (tester) async {
        final svc = _RecordingExerciseService(
          byId: {99: detailedExercise, 500: parentExercise},
        );

        await tester.pumpWidget(
          _wrapApp(
            const ExerciseDetailScreen(
              exerciseId: 99,
              initialExercise: detailedExercise,
            ),
            service: svc,
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Pause Barbell Squat'), findsOneWidget);
        expect(find.text('CC-BY-SA 4.0 Open Exercise DB'), findsOneWidget);

        final scrollable = find.byType(Scrollable).first;
        await tester.scrollUntilVisible(
          find.text('Competition Power Bar'),
          150,
          scrollable: scrollable,
        );
        expect(find.text('Competition Power Bar'), findsOneWidget);

        await tester.scrollUntilVisible(
          find.text('Extended'),
          150,
          scrollable: scrollable,
        );
        expect(find.text('Extended'), findsOneWidget);

        await tester.scrollUntilVisible(
          find.text('Pause for two full seconds at the bottom.'),
          150,
          scrollable: scrollable,
        );
        expect(
          find.text('Pause for two full seconds at the bottom.'),
          findsOneWidget,
        );

        await tester.scrollUntilVisible(
          find.text('Hold at depth'),
          150,
          scrollable: scrollable,
        );
        expect(find.text('1.'), findsOneWidget);
        expect(find.text('Brace tightly'), findsOneWidget);
        expect(find.text('2.'), findsOneWidget);
        expect(find.text('Hold at depth'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'disableAnimations keeps static preview by default and Key(exercise_media_toggle) switches GIF state',
      (tester) async {
        // Test both image+gif and gif-only with disableAnimations: true.
        final svc = _RecordingExerciseService(
          byId: {99: detailedExercise},
        );

        await tester.pumpWidget(
          _wrapApp(
            const ExerciseDetailScreen(
              exerciseId: 99,
              initialExercise: detailedExercise,
            ),
            service: svc,
            disableAnimations: true,
          ),
        );
        await tester.pumpAndSettle();

        String? renderedImageUrl() {
          final img = tester.widget<Image>(find.byType(Image).first);
          final provider = img.image as NetworkImage;
          return provider.url;
        }

        // Starts on static preview image.
        expect(renderedImageUrl(), 'https://cdn.example.com/squat/preview.png');
        expect(find.text('Play GIF'), findsOneWidget);

        // Toggle to GIF animation.
        await tester.tap(find.byKey(const Key('exercise_media_toggle')));
        await tester.pumpAndSettle();
        expect(renderedImageUrl(), 'https://cdn.example.com/squat/anim.gif');
        expect(find.text('Show preview'), findsOneWidget);

        // Toggle back to static preview.
        await tester.tap(find.byKey(const Key('exercise_media_toggle')));
        await tester.pumpAndSettle();
        expect(renderedImageUrl(), 'https://cdn.example.com/squat/preview.png');
        expect(find.text('Play GIF'), findsOneWidget);

        // Now verify GIF-only exercise does NOT auto-play GIF when disableAnimations is true.
        const gifOnly = ExerciseDefinition(
          id: 100,
          name: 'GIF Only Move',
          muscleGroup: 'Legs',
          gifUrl: 'https://cdn.example.com/move/anim.gif',
        );
        await tester.pumpWidget(
          _wrapApp(
            const ExerciseDetailScreen(
              key: ValueKey('gif-only-detail'),
              exerciseId: 100,
              initialExercise: gifOnly,
            ),
            service: _RecordingExerciseService(byId: {100: gifOnly}),
            disableAnimations: true,
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(Image), findsNothing);
        expect(find.byKey(const Key('exercise_media_toggle')), findsOneWidget);
        await tester.tap(find.byKey(const Key('exercise_media_toggle')));
        await tester.pumpAndSettle();
        expect(find.byType(Image), findsOneWidget);
        expect(renderedImageUrl(), 'https://cdn.example.com/move/anim.gif');
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'resolves rootExerciseId parent via exerciseDefinitionByIdProvider when absent from memory',
      (tester) async {
        final svc = _RecordingExerciseService(
          // Neither paginatedExercisesProvider nor exercisesNotifierProvider has id 500.
          definitions: const [],
          byId: {99: detailedExercise, 500: parentExercise},
        );

        await tester.pumpWidget(
          _wrapApp(
            const ExerciseDetailScreen(
              exerciseId: 99,
              initialExercise: detailedExercise,
            ),
            service: svc,
          ),
        );
        await tester.pumpAndSettle();

        expect(svc.detailLookupCalls, contains(500));
        await tester.scrollUntilVisible(
          find.text('Back Squat Base'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('Base Movement'), findsOneWidget);
        expect(find.text('Back Squat Base'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('Responsive 320px @ 2.0x textScale zero overflow', () {
    testWidgets(
      'ExerciseListScreen, ExerciseSelectionScreen, and ExerciseDetailScreen render without overflow',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(320, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        const detailed = ExerciseDefinition(
          id: 99,
          name: 'Pause Barbell Squat With Long Descriptive Name',
          nameI18n: {
            'en': 'Pause Barbell Squat With Long Descriptive Name',
            'uk': 'Присідання зі штангою з паузою та довгою назвою',
          },
          muscleGroup: 'Legs',
          equipment: 'Barbell',
          equipmentDetail: 'Competition Power Bar 20kg',
          catalogTier: 'extended',
          rootExerciseId: 500,
          imageUrl: 'https://cdn.example.com/squat/preview.png',
          gifUrl: 'https://cdn.example.com/squat/anim.gif',
          attribution: 'CC-BY-SA 4.0 Open Exercise DB Attribution Line',
          instructions: {'en': 'Pause briefly in the bottom position with braced torso.'},
          instructionSteps: {'en': ['Step one description', 'Step two description']},
          targetMuscles: ['Quadriceps', 'Gluteus Maximus'],
          synergistMuscles: ['Hamstrings', 'Erector Spinae'],
        );
        const parent = ExerciseDefinition(
          id: 500,
          name: 'Back Squat Base',
          muscleGroup: 'Legs',
          equipment: 'Barbell',
          catalogTier: 'core',
        );

        final svc = _RecordingExerciseService(
          definitions: const [detailed, parent, ..._sampleDefinitions],
          byId: const {99: detailed, 500: parent},
        );

        for (final screen in <Widget>[
          const ExerciseListScreen(key: ValueKey('r-list')),
          const ExerciseSelectionScreen(key: ValueKey('r-select')),
          const ExerciseDetailScreen(
            key: ValueKey('r-detail'),
            exerciseId: 99,
            initialExercise: detailed,
          ),
        ]) {
          await tester.pumpWidget(
            _wrapApp(
              screen,
              service: svc,
              textScale: 2.0,
              disableAnimations: true,
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: 'Overflow on $screen');
        }
      },
    );
  });
}
