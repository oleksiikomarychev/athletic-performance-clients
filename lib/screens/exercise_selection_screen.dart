import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:workout_app/config/theme/instrument_theme.dart';
import 'package:workout_app/l10n/app_localizations.dart';
import 'package:workout_app/models/exercise_definition.dart';
import 'package:workout_app/providers/exercise_pagination_provider.dart';
import 'package:workout_app/providers/target_data_providers.dart';
import 'package:workout_app/src/widgets/snack_utils.dart';
import 'package:workout_app/widgets/ambient_scaffold_shell.dart';
import 'package:workout_app/widgets/assistant_chat_host.dart';
import 'package:workout_app/widgets/empty_state.dart';
import 'package:workout_app/widgets/exercise_media_viewer.dart';
import 'package:workout_app/widgets/instrument_surface.dart';
import 'package:workout_app/widgets/interface_maker_sheet.dart';
import 'package:workout_app/widgets/loading_indicator.dart';
import 'package:workout_app/widgets/offline_snapshot_pill.dart';
import 'package:workout_app/widgets/primary_app_bar.dart';

class ExerciseSelectionScreen extends ConsumerStatefulWidget {
  const ExerciseSelectionScreen({super.key});

  @override
  ConsumerState<ExerciseSelectionScreen> createState() =>
      _ExerciseSelectionScreenState();
}

class _ExerciseSelectionScreenState
    extends ConsumerState<ExerciseSelectionScreen> {
  final ScrollController _scrollController = ScrollController();
  final TextEditingController _searchController = TextEditingController();

  Timer? _searchDebounce;
  List<String> _muscleGroups = [];
  String? _selectedMuscleGroup;
  bool _includeAllTiers = false;
  bool _musclesOfflineFallback = false;
  DateTime? _musclesSavedAt;
  int _musclesRequestToken = 0;
  bool _isRefreshing = false;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _loadMuscleGroups();
        ref.read(exerciseSelectionProvider.notifier).refresh(
          filter: _buildFilter(),
        );
      }
    });
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _scrollController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    if (_scrollController.position.pixels >=
        _scrollController.position.maxScrollExtent - 200) {
      ref.read(exerciseSelectionProvider.notifier).loadMore();
    }
  }

  ExerciseCatalogFilter _buildFilter() {
    final trimmed = _searchController.text.trim();
    return ExerciseCatalogFilter(
      search: trimmed.isEmpty ? null : trimmed,
      muscleGroups: _selectedMuscleGroup != null
          ? [_selectedMuscleGroup!]
          : null,
      includeAllTiers: _includeAllTiers,
    );
  }

  List<String> _buildMusclePills() {
    return [
      'Cardio',
      ..._muscleGroups.where((g) => g.toLowerCase() != 'cardio'),
    ];
  }

  Future<void> _loadMuscleGroups() async {
    final token = ++_musclesRequestToken;
    try {
      final svc = ref.read(exerciseServiceProvider);
      await for (final snapshot in svc.getMusclesSWRWithMeta()) {
        if (!mounted || token != _musclesRequestToken) return;
        final groups =
            snapshot.data.map((m) => m.group).toSet().toList()..sort();
        setState(() {
          _muscleGroups = groups.cast<String>();
          if (_selectedMuscleGroup != null &&
              _selectedMuscleGroup!.toLowerCase() != 'cardio' &&
              !_muscleGroups.contains(_selectedMuscleGroup)) {
            _selectedMuscleGroup = null;
          }
          _musclesOfflineFallback = snapshot.isOfflineFallback;
          _musclesSavedAt = snapshot.savedAt;
        });
      }
    } catch (e) {
      if (!mounted || token != _musclesRequestToken) return;
      if (_muscleGroups.isEmpty) {
        final l10n = AppLocalizations.of(context);
        showAppSnackBar(
          context,
          l10n.exerciseLoadError(e.toString()),
          isError: true,
        );
      }
    }
  }

  void _onSearchChanged(String _) {
    setState(() {});
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 250), () {
      if (!mounted) return;
      ref.read(exerciseSelectionProvider.notifier).refresh(
        filter: _buildFilter(),
      );
    });
  }

  void _clearSearch() {
    _searchDebounce?.cancel();
    _searchController.clear();
    setState(() {});
    ref.read(exerciseSelectionProvider.notifier).refresh(
      filter: _buildFilter(),
    );
  }

  void _onTierScopeChanged(bool includeAll) {
    if (_includeAllTiers == includeAll) return;
    setState(() => _includeAllTiers = includeAll);
    ref.read(exerciseSelectionProvider.notifier).refresh(
      filter: _buildFilter(),
    );
  }

  void _onMuscleGroupChanged(String? group) {
    if (_selectedMuscleGroup == group) return;
    setState(() => _selectedMuscleGroup = group);
    ref.read(exerciseSelectionProvider.notifier).refresh(
      filter: _buildFilter(),
    );
  }

  Future<void> _handleRetry() async {
    if (mounted) {
      setState(() => _isRefreshing = true);
    }
    try {
      final futures = <Future<void>>[
        ref.read(exerciseSelectionProvider.notifier).refresh(
          filter: _buildFilter(),
        ),
      ];
      if (_muscleGroups.isEmpty || _musclesOfflineFallback) {
        futures.add(_loadMuscleGroups());
      }
      await Future.wait(futures);
    } finally {
      if (mounted) {
        setState(() => _isRefreshing = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final selectionState = ref.watch(exerciseSelectionProvider);
    final hasSearchText = _searchController.text.trim().isNotEmpty;
    final showAllTiersHint =
        hasSearchText || selectionState.activeFilter.hasSearch;
    final musclePills = _buildMusclePills();

    return AssistantChatHost(
      contextBuilder: () async => {
        'screen': 'exercise_selection',
        'entities': {
          'filtered_count': selectionState.exercises.length,
          'selected_muscle_group': _selectedMuscleGroup,
          'include_all_tiers': _includeAllTiers,
          'has_search': selectionState.activeFilter.hasSearch,
        },
      },
      builder: (context, openChat) {
        final theme = Theme.of(context);
        final scheme = theme.colorScheme;
        final instrument = InstrumentTheme.of(context);
        final topInset = AmbientScaffoldShell.topContentInset(context);
        final bottomInset = AmbientScaffoldShell.bottomContentInset(context);
        final l10n = AppLocalizations.of(context);

        return AmbientScaffoldShell(
          appBar: PrimaryAppBar(
            title: l10n.exerciseSelectTitle,
            onTitleTap: openChat,
            showBack: true,
          ),
          body: ListView(
            controller: _scrollController,
            padding: EdgeInsets.fromLTRB(
              0,
              topInset + 8,
              0,
              bottomInset + 24,
            ),
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: TextField(
                  controller: _searchController,
                  onChanged: _onSearchChanged,
                  textInputAction: TextInputAction.search,
                  decoration: InstrumentTheme.inputDecoration(
                    context,
                    labelText: l10n.exerciseSearchLabel,
                    hintText: l10n.exerciseListSearchHint,
                    prefixIcon: const Icon(Icons.search_rounded),
                    suffixIcon: _searchController.text.isNotEmpty
                        ? ConstrainedBox(
                            constraints: const BoxConstraints(
                              minWidth: 48,
                              minHeight: 48,
                            ),
                            child: IconButton(
                              icon: const Icon(Icons.close_rounded),
                              tooltip: l10n.exerciseSearchClearTooltip,
                              onPressed: _clearSearch,
                            ),
                          )
                        : null,
                  ),
                ),
              ),
              if (showAllTiersHint)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
                  child: Text(
                    l10n.exerciseSearchAllTiersHint,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              const SizedBox(height: 10),
              CanvasPillStrip(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                items: [
                  CanvasPillItem(
                    label: l10n.exerciseScopeCore,
                    selected: !_includeAllTiers,
                    onTap: () => _onTierScopeChanged(false),
                  ),
                  CanvasPillItem(
                    label: l10n.exerciseScopeAll,
                    selected: _includeAllTiers,
                    onTap: () => _onTierScopeChanged(true),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              CanvasPillStrip(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                items: [
                  CanvasPillItem(
                    label: l10n.filterAll,
                    selected: _selectedMuscleGroup == null,
                    onTap: () => _onMuscleGroupChanged(null),
                  ),
                  for (final group in musclePills)
                    CanvasPillItem(
                      label: group.toLowerCase() == 'cardio'
                          ? l10n.exerciseMuscleCardio
                          : group,
                      selected: _selectedMuscleGroup == group,
                      onTap: () => _onMuscleGroupChanged(group),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              if (selectionState.isOfflineFallback || _musclesOfflineFallback)
                Align(
                  alignment: Alignment.centerLeft,
                  child: OfflineSnapshotPill(
                    savedAt: selectionState.savedAt ?? _musclesSavedAt,
                    busy: selectionState.isLoading || _isRefreshing,
                    onRetry: _handleRetry,
                    margin: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: _buildResultsBody(
                  context,
                  selectionState,
                  l10n,
                  scheme,
                  instrument,
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildResultsBody(
    BuildContext context,
    PaginatedExercisesState state,
    AppLocalizations l10n,
    ColorScheme scheme,
    InstrumentTheme instrument,
  ) {
    final exercises = state.exercises;

    if (exercises.isEmpty && state.isLoading && !_isRefreshing) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 48),
        child: LoadingIndicator(),
      );
    }

    if (exercises.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 24),
        child: EmptyState(
          icon: Icons.search_off_rounded,
          title: l10n.exerciseEmptyTitle,
          description: l10n.exerciseEmptyDescription,
        ),
      );
    }

    final hasSearch = state.activeFilter.hasSearch;
    final countText = exercises.length.toString();
    final eyebrowBase = hasSearch
        ? l10n.exerciseSelectionDirectorySearchCount(countText)
        : _includeAllTiers
            ? l10n.exerciseSelectionDirectoryAllCount(countText)
            : l10n.exerciseSelectionDirectoryCoreCount(countText);
    final selectedMuscleLabel = _selectedMuscleGroup == null
        ? null
        : (_selectedMuscleGroup!.toLowerCase() == 'cardio'
              ? l10n.exerciseMuscleCardio
              : _selectedMuscleGroup!);
    final eyebrow = selectedMuscleLabel != null
        ? '$eyebrowBase · $selectedMuscleLabel'
        : eyebrowBase;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InstrumentSurface(
          tier: GlassTier.card,
          enableTilt: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
                child: Text(
                  eyebrow,
                  style: InstrumentTheme.microLabel(context).copyWith(
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              Container(
                height: 1,
                color: instrument.hairlineBorder,
              ),
              for (int i = 0; i < exercises.length; i++) ...[
                if (i > 0)
                  Container(
                    height: 1,
                    color: instrument.hairlineBorder,
                  ),
                _SelectableExerciseRow(
                  exercise: exercises[i],
                  subtitleColor: scheme.onSurfaceVariant,
                  onTap: () => Navigator.of(context).pop(exercises[i]),
                ),
              ],
            ],
          ),
        ),
        if (state.isLoading && !_isRefreshing)
          const Padding(
            padding: EdgeInsets.all(16),
            child: LoadingIndicator(),
          ),
      ],
    );
  }
}

class _SelectableExerciseRow extends StatelessWidget {
  final ExerciseDefinition exercise;
  final Color subtitleColor;
  final VoidCallback onTap;

  const _SelectableExerciseRow({
    required this.exercise,
    required this.subtitleColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context);
    final locale = Localizations.localeOf(context);
    final displayName = exercise.localizedName(locale);
    final equipment = exercise.displayEquipment;

    final meta = <String>[
      if (exercise.muscleGroup != null && exercise.muscleGroup!.isNotEmpty)
        l10n.exerciseMuscleGroupMeta(exercise.muscleGroup!),
      if (equipment != null && equipment.isNotEmpty)
        l10n.exerciseEquipmentMeta(equipment),
    ];

    return InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 56),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            children: [
              ExerciseMediaThumb(imageUrl: exercise.imageUrl),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      displayName,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (meta.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text(
                        meta.join(' · '),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: subtitleColor,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: subtitleColor),
            ],
          ),
        ),
      ),
    );
  }
}
