import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:workout_app/models/exercise_definition.dart';
import 'package:workout_app/services/exercise_service.dart';
import 'package:workout_app/services/service_locator.dart';

class PaginatedExercisesState {
  final List<ExerciseDefinition> exercises;
  final bool isLoading;
  final bool hasMore;
  final int? error;
  final int limit;
  final int offset;
  final bool isOfflineFallback;
  final DateTime? savedAt;

  const PaginatedExercisesState({
    this.exercises = const [],
    this.isLoading = false,
    this.hasMore = true,
    this.error,
    this.limit = 50,
    this.offset = 0,
    this.isOfflineFallback = false,
    this.savedAt,
  });

  PaginatedExercisesState copyWith({
    List<ExerciseDefinition>? exercises,
    bool? isLoading,
    bool? hasMore,
    int? error,
    bool clearError = false,
    int? limit,
    int? offset,
    bool? isOfflineFallback,
    DateTime? savedAt,
    bool clearSavedAt = false,
  }) {
    return PaginatedExercisesState(
      exercises: exercises ?? this.exercises,
      isLoading: isLoading ?? this.isLoading,
      hasMore: hasMore ?? this.hasMore,
      error: clearError ? null : (error ?? this.error),
      limit: limit ?? this.limit,
      offset: offset ?? this.offset,
      isOfflineFallback: isOfflineFallback ?? this.isOfflineFallback,
      savedAt: clearSavedAt ? null : (savedAt ?? this.savedAt),
    );
  }
}

class PaginatedExercisesNotifier extends StateNotifier<PaginatedExercisesState> {
  final ExerciseService _service;
  int _requestToken = 0;

  PaginatedExercisesNotifier(this._service) : super(const PaginatedExercisesState());

  Future<void> loadMore({
    String? search,
    List<String>? muscleGroups,
    List<String>? equipment,
  }) async {
    if (state.isLoading || !state.hasMore) return;

    final token = ++_requestToken;
    final limit = state.limit;
    final offset = state.offset;
    final hasSearch = search != null && search.trim().isNotEmpty;

    state = state.copyWith(
      isLoading: true,
      clearError: true,
      isOfflineFallback: offset == 0 ? false : state.isOfflineFallback,
      clearSavedAt: offset == 0,
    );

    if (offset == 0 && !hasSearch) {
      bool receivedAny = false;
      try {
        await for (final snapshot in _service.getExerciseDefinitionsSWRWithMeta(
          limit: limit,
          offset: 0,
          muscleGroups: muscleGroups,
          equipment: equipment,
        )) {
          if (!mounted || token != _requestToken) return;
          receivedAny = true;
          final page = snapshot.data;
          final hasMore = page.length >= limit;
          state = state.copyWith(
            exercises: page,
            isLoading: false,
            hasMore: hasMore,
            offset: page.length,
            isOfflineFallback: snapshot.isOfflineFallback,
            savedAt: snapshot.savedAt,
            clearSavedAt: snapshot.savedAt == null,
            clearError: true,
          );
        }
        if (!mounted || token != _requestToken) return;
        if (!receivedAny) {
          state = state.copyWith(isLoading: false);
        }
      } catch (e) {
        if (!mounted || token != _requestToken) return;
        state = state.copyWith(
          isLoading: false,
          error: e.hashCode,
        );
      }
      return;
    }

    try {
      final newExercises = await _service.getExerciseDefinitions(
        limit: limit,
        offset: offset,
        search: search,
        muscleGroups: muscleGroups,
        equipment: equipment,
      );

      if (!mounted || token != _requestToken) return;
      final hasMore = newExercises.length >= limit;
      final allExercises = [...state.exercises, ...newExercises];

      state = state.copyWith(
        exercises: allExercises,
        isLoading: false,
        hasMore: hasMore,
        offset: offset + newExercises.length,
        isOfflineFallback: false,
        clearError: true,
      );
    } catch (e) {
      if (!mounted || token != _requestToken) return;
      state = state.copyWith(
        isLoading: false,
        error: e.hashCode,
      );
    }
  }

  Future<void> refresh({
    String? search,
    List<String>? muscleGroups,
    List<String>? equipment,
  }) async {
    ++_requestToken;
    state = const PaginatedExercisesState();

    await loadMore(
      search: search,
      muscleGroups: muscleGroups,
      equipment: equipment,
    );
  }

  void clear() {
    ++_requestToken;
    state = const PaginatedExercisesState();
  }
}

class ExerciseSearchState {
  final List<ExerciseDefinition> results;
  final bool isLoading;
  final String? query;
  final int? error;

  const ExerciseSearchState({
    this.results = const [],
    this.isLoading = false,
    this.query,
    this.error,
  });

  ExerciseSearchState copyWith({
    List<ExerciseDefinition>? results,
    bool? isLoading,
    String? query,
    int? error,
  }) {
    return ExerciseSearchState(
      results: results ?? this.results,
      isLoading: isLoading ?? this.isLoading,
      query: query ?? this.query,
      error: error ?? this.error,
    );
  }
}

class ExerciseSearchNotifier extends StateNotifier<ExerciseSearchState> {
  final ExerciseService _service;

  ExerciseSearchNotifier(this._service) : super(const ExerciseSearchState());

  Future<void> search(String query) async {
    if (query.trim().isEmpty) {
      state = const ExerciseSearchState();
      return;
    }

    state = state.copyWith(isLoading: true, query: query, error: null);

    try {
      final results = await _service.getExerciseDefinitions(
        limit: 20,
        search: query,
      );

      state = state.copyWith(
        results: results,
        isLoading: false,
      );
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        error: e.hashCode,
      );
    }
  }

  void clear() {
    state = const ExerciseSearchState();
  }
}

class ExercisesNotifier
    extends StateNotifier<AsyncValue<List<ExerciseDefinition>>> {
  final ExerciseService _exerciseService;

  ExercisesNotifier(this._exerciseService) : super(const AsyncValue.loading()) {
    loadExercises();
  }

  Future<void> loadExercises() async {
    state = const AsyncValue.loading();
    try {
      final exercises = await _exerciseService.getExerciseDefinitions();
      state = AsyncValue.data(exercises);
    } catch (e, stackTrace) {
      state = AsyncValue.error(e, stackTrace);
      rethrow;
    }
  }
}

final exercisesNotifierProvider =
    StateNotifierProvider<
      ExercisesNotifier,
      AsyncValue<List<ExerciseDefinition>>
    >((ref) {
      final exerciseService = ref.watch(exerciseServiceProvider);
      return ExercisesNotifier(exerciseService);
    });
