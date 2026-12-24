import 'dart:async';
import 'dart:collection';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:workout_app/config/api_config.dart';
import 'package:workout_app/config/cache_groups.dart';
import 'package:workout_app/models/calendar_plan.dart';
import 'package:workout_app/services/api_client.dart';
import 'package:workout_app/services/service_locator.dart';

class PlanCatalogPage {
  final List<CalendarPlan> items;
  final int total;
  final Map<String, Map<String, int>> facets;

  const PlanCatalogPage({
    this.items = const [],
    this.total = 0,
    this.facets = const {},
  });

  factory PlanCatalogPage.fromJson(Map<String, dynamic> json) =>
      PlanCatalogPage(
        items: (json['items'] as List)
            .map((p) => CalendarPlan.fromJson(Map<String, dynamic>.from(p)))
            .toList(),
        total: json['total'] as int,
        facets: (json['facets'] as Map<String, dynamic>).map(
          (key, values) => MapEntry(key, {
            for (final value in values as List)
              value['value'].toString(): value['count'] as int,
          }),
        ),
      );
}

class _MemoryCatalogEntry {
  final PlanCatalogPage page;
  final DateTime savedAt;

  const _MemoryCatalogEntry({required this.page, required this.savedAt});
}

class PlanCatalogState {
  final String query;
  final Map<String, Set<String>> filters;
  final PlanCatalogPage page;
  final bool loading;
  final bool loadingMore;
  final Object? error;
  final bool isOfflineFallback;
  final DateTime? savedAt;
  final bool isFromCache;

  const PlanCatalogState({
    this.query = '',
    this.filters = const {},
    this.page = const PlanCatalogPage(),
    this.loading = false,
    this.loadingMore = false,
    this.error,
    this.isOfflineFallback = false,
    this.savedAt,
    this.isFromCache = false,
  });

  int get filterCount =>
      filters.values.fold(0, (sum, values) => sum + values.length);
  bool get hasMore => page.items.length < page.total;
}

class PlanCatalogController extends StateNotifier<PlanCatalogState> {
  static const int _maxSearchCacheEntries = 15;

  final ApiClient api;
  final LinkedHashMap<String, _MemoryCatalogEntry> _searchCache =
      LinkedHashMap<String, _MemoryCatalogEntry>();
  Timer? _debounce;
  StreamSubscription<SwrSnapshot<dynamic>>? _swrSub;
  Completer<void>? _activeSwrCompleter;
  int _generation = 0;
  bool _disposed = false;

  PlanCatalogController(
    this.api, {
    String query = '',
    Map<String, Set<String>> filters = const {},
  }) : super(PlanCatalogState(query: query, filters: filters)) {
    refresh();
  }

  PlanCatalogState get snapshot => state;

  void _cancelActiveSwr() {
    final sub = _swrSub;
    _swrSub = null;
    if (sub != null) {
      unawaited(sub.cancel());
    }
    final completer = _activeSwrCompleter;
    _activeSwrCompleter = null;
    if (completer != null && !completer.isCompleted) {
      completer.complete();
    }
  }

  String _memoryCacheKey(
    String trimmedQuery,
    Map<String, Set<String>> filters,
  ) {
    final keys = filters.keys.toList()..sort();
    final parts = <String>['q=$trimmedQuery'];
    for (final key in keys) {
      final values = filters[key]!.toList()..sort();
      if (values.isNotEmpty) {
        parts.add('$key=${values.join(',')}');
      }
    }
    return parts.join('&');
  }

  _MemoryCatalogEntry? _getMemoryEntry(String key) {
    final entry = _searchCache.remove(key);
    if (entry != null) {
      _searchCache[key] = entry;
    }
    return entry;
  }

  void _putMemoryEntry(String key, PlanCatalogPage page, DateTime savedAt) {
    _searchCache.remove(key);
    while (_searchCache.length >= _maxSearchCacheEntries) {
      _searchCache.remove(_searchCache.keys.first);
    }
    _searchCache[key] = _MemoryCatalogEntry(page: page, savedAt: savedAt);
  }

  void setQuery(String query) {
    _debounce?.cancel();
    _cancelActiveSwr();
    final generation = ++_generation;
    state = PlanCatalogState(
      query: query,
      filters: state.filters,
      page: state.page,
      loading: true,
    );
    _debounce = Timer(
      const Duration(milliseconds: 300),
      () => _fetch(generation),
    );
  }

  Future<void> setFilters(Map<String, Set<String>> filters) {
    state = PlanCatalogState(
      query: state.query,
      page: state.page,
      filters: {
        for (final entry in filters.entries)
          if (entry.value.isNotEmpty) entry.key: Set.unmodifiable(entry.value),
      },
    );
    return refresh();
  }

  Future<void> refresh() {
    _debounce?.cancel();
    final generation = ++_generation;
    final hasItems = state.page.items.isNotEmpty;
    state = PlanCatalogState(
      query: state.query,
      filters: state.filters,
      page: state.page,
      loading: true,
      isOfflineFallback: hasItems && state.isOfflineFallback,
      savedAt: hasItems ? state.savedAt : null,
      isFromCache: hasItems && state.isFromCache,
    );
    return _fetch(generation);
  }

  Future<void> loadMore() async {
    if (state.loading || state.loadingMore || !state.hasMore) return;
    state = PlanCatalogState(
      query: state.query,
      filters: state.filters,
      page: state.page,
      loadingMore: true,
      isOfflineFallback: state.isOfflineFallback,
      savedAt: state.savedAt,
      isFromCache: state.isFromCache,
    );
    await _fetch(_generation, append: true);
  }

  Future<void> _fetch(int generation, {bool append = false}) {
    final previous = state;
    final trimmedQuery = previous.query.trim();
    final isUnfiltered = trimmedQuery.isEmpty && previous.filters.isEmpty;
    final endpoint = ApiConfig.buildEndpoint('/plans/calendar-plans/catalog');
    final queryParams = <String, dynamic>{
      if (trimmedQuery.isNotEmpty) 'q': trimmedQuery,
      for (final entry in previous.filters.entries)
        entry.key: entry.value.toList()..sort(),
      'offset': append ? previous.page.items.length : 0,
      'limit': 30,
    };

    if (append) {
      return _fetchDirect(
        generation,
        previous: previous,
        endpoint: endpoint,
        queryParams: queryParams,
        append: true,
      );
    }

    _cancelActiveSwr();

    if (trimmedQuery.isNotEmpty) {
      final memKey = _memoryCacheKey(trimmedQuery, previous.filters);
      final memoryHit = _getMemoryEntry(memKey);
      if (memoryHit != null) {
        state = PlanCatalogState(
          query: previous.query,
          filters: previous.filters,
          page: memoryHit.page,
          isFromCache: true,
          savedAt: memoryHit.savedAt,
        );
      }
      return _fetchDirect(
        generation,
        previous: previous,
        endpoint: endpoint,
        queryParams: queryParams,
        append: false,
        memoryKey: memKey,
        memoryHit: memoryHit,
      );
    }

    final completer = Completer<void>();
    _activeSwrCompleter = completer;

    void finish() {
      if (identical(_activeSwrCompleter, completer)) {
        _activeSwrCompleter = null;
      }
      if (!completer.isCompleted) {
        completer.complete();
      }
    }

    _swrSub = api
        .getSWRWithMeta(
          endpoint,
          queryParams: queryParams,
          context: 'plan_catalog',
          ttlSeconds: isUnfiltered ? 600 : 300,
          groups: const [CacheGroups.plansCatalog],
          emitExpired: true,
          pinned: isUnfiltered,
        )
        .listen(
          (swrSnapshot) {
            if (_disposed || generation != _generation) return;
            try {
              final page = PlanCatalogPage.fromJson(
                Map<String, dynamic>.from(swrSnapshot.data as Map),
              );
              state = PlanCatalogState(
                query: previous.query,
                filters: previous.filters,
                page: page,
                isFromCache: swrSnapshot.fromCache,
                isOfflineFallback: swrSnapshot.isOfflineFallback,
                savedAt: swrSnapshot.savedAt,
              );
            } catch (error) {
              if (swrSnapshot.fromCache && !swrSnapshot.isOfflineFallback) {
                return;
              }
              state = PlanCatalogState(
                query: previous.query,
                filters: previous.filters,
                page: const PlanCatalogPage(),
                error: error,
              );
            }
          },
          onError: (Object error) {
            finish();
            if (_disposed || generation != _generation) return;
            state = PlanCatalogState(
              query: previous.query,
              filters: previous.filters,
              page: const PlanCatalogPage(),
              error: error,
            );
          },
          onDone: finish,
        );

    return completer.future;
  }

  Future<void> _fetchDirect(
    int generation, {
    required PlanCatalogState previous,
    required String endpoint,
    required Map<String, dynamic> queryParams,
    required bool append,
    String? memoryKey,
    _MemoryCatalogEntry? memoryHit,
  }) async {
    try {
      final json = await api.get(
        endpoint,
        queryParams: queryParams,
        context: 'plan_catalog',
      );
      if (_disposed || generation != _generation) return;
      final page = PlanCatalogPage.fromJson(Map<String, dynamic>.from(json));
      final now = DateTime.now().toUtc();
      if (memoryKey != null) {
        _putMemoryEntry(memoryKey, page, now);
      }
      state = PlanCatalogState(
        query: previous.query,
        filters: previous.filters,
        page: PlanCatalogPage(
          items: append ? [...previous.page.items, ...page.items] : page.items,
          total: page.total,
          facets: page.facets,
        ),
        savedAt: now,
      );
    } catch (error) {
      if (_disposed || generation != _generation) return;
      if (!append && memoryHit != null) {
        state = PlanCatalogState(
          query: previous.query,
          filters: previous.filters,
          page: memoryHit.page,
          isFromCache: true,
          isOfflineFallback: true,
          savedAt: memoryHit.savedAt,
        );
        return;
      }
      state = PlanCatalogState(
        query: previous.query,
        filters: previous.filters,
        page: append ? previous.page : const PlanCatalogPage(),
        error: error,
        isOfflineFallback: append && previous.isOfflineFallback,
        savedAt: append ? previous.savedAt : null,
        isFromCache: append && previous.isFromCache,
      );
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _debounce?.cancel();
    _cancelActiveSwr();
    super.dispose();
  }
}

final planCatalogProvider =
    StateNotifierProvider.autoDispose<PlanCatalogController, PlanCatalogState>(
      (ref) => PlanCatalogController(ref.watch(apiClientProvider)),
    );
