import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:workout_app/config/theme/instrument_theme.dart';
import 'package:workout_app/l10n/app_localizations.dart';
import 'package:workout_app/models/exercise_definition.dart';
import 'package:workout_app/providers/exercise_pagination_provider.dart';
import 'package:workout_app/providers/target_data_providers.dart';
import 'package:workout_app/screens/exercise_detail_screen.dart';
import 'package:workout_app/services/instrument_haptics.dart';
import 'package:workout_app/src/widgets/snack_utils.dart';
import 'package:workout_app/widgets/ambient_scaffold_shell.dart';
import 'package:workout_app/widgets/assistant_chat_host.dart';
import 'package:workout_app/widgets/empty_state.dart';
import 'package:workout_app/widgets/exercise_media_viewer.dart';
import 'package:workout_app/widgets/instrument_modal.dart';
import 'package:workout_app/widgets/instrument_refresh_indicator.dart';
import 'package:workout_app/widgets/instrument_surface.dart';
import 'package:workout_app/widgets/interface_maker_sheet.dart';
import 'package:workout_app/widgets/loading_indicator.dart';
import 'package:workout_app/widgets/offline_snapshot_pill.dart';
import 'package:workout_app/widgets/primary_app_bar.dart';

class ExerciseListScreen extends ConsumerStatefulWidget {
  const ExerciseListScreen({super.key});

  @override
  ConsumerState<ExerciseListScreen> createState() => _ExerciseListScreenState();
}

class _ExerciseListScreenState extends ConsumerState<ExerciseListScreen> {
  final ScrollController _scrollController = ScrollController();
  final TextEditingController _searchController = TextEditingController();
  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _equipmentController = TextEditingController();

  Timer? _searchDebounce;
  List<String> _muscleGroups = [];
  String? _selectedMuscleGroup;
  bool _includeAllTiers = false;
  bool _loadingMuscles = false;
  bool _musclesOfflineFallback = false;
  DateTime? _musclesSavedAt;
  int _musclesRequestToken = 0;
  List<ExerciseDefinition> _lastExercises = const [];
  bool _isRefreshing = false;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _loadMuscleGroups();
        ref.read(paginatedExercisesProvider.notifier).refresh(
          filter: _buildFilter(),
        );
      }
    });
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

  void _onSearchChanged(String _) {
    setState(() {});
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 250), () {
      if (!mounted) return;
      ref.read(paginatedExercisesProvider.notifier).refresh(
        filter: _buildFilter(),
      );
    });
  }

  void _clearSearch() {
    _searchDebounce?.cancel();
    _searchController.clear();
    setState(() {});
    ref.read(paginatedExercisesProvider.notifier).refresh(
      filter: _buildFilter(),
    );
  }

  void _onTierScopeChanged(bool includeAll) {
    if (_includeAllTiers == includeAll) return;
    setState(() => _includeAllTiers = includeAll);
    ref.read(paginatedExercisesProvider.notifier).refresh(
      filter: _buildFilter(),
    );
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    if (_scrollController.position.pixels >=
        _scrollController.position.maxScrollExtent - 200) {
      ref.read(paginatedExercisesProvider.notifier).loadMore();
    }
  }

  Future<void> _loadMuscleGroups() async {
    final token = ++_musclesRequestToken;
    setState(() => _loadingMuscles = true);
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
          _loadingMuscles = false;
        });
      }
    } catch (e) {
      if (mounted && token == _musclesRequestToken) {
        final l10n = AppLocalizations.of(context);
        showAppSnackBar(
          context,
          l10n.exerciseListErrorLoadingMuscleGroups(e.toString()),
          isError: true,
        );
      }
    } finally {
      if (mounted && token == _musclesRequestToken) {
        setState(() => _loadingMuscles = false);
      }
    }
  }

  Future<void> _handleRefresh() async {
    if (mounted) {
      setState(() {
        _lastExercises = ref.read(paginatedExercisesProvider).exercises;
        _isRefreshing = true;
      });
    }
    try {
      final futures = <Future<void>>[
        ref.read(paginatedExercisesProvider.notifier).refresh(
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

  void _onMuscleGroupChanged(String? group) {
    if (_selectedMuscleGroup == group) return;
    setState(() => _selectedMuscleGroup = group);
    ref.read(paginatedExercisesProvider.notifier).refresh(
      filter: _buildFilter(),
    );
  }

  Future<void> _showAddExerciseDialog() async {
    final l10n = AppLocalizations.of(context);
    _clearForm();
    String? dialogGroup = _muscleGroups.contains(_selectedMuscleGroup)
        ? _selectedMuscleGroup
        : null;

    final submitted = await showInstrumentDialog<bool>(
      context: context,
      eyebrow: l10n.catalogEntryEyebrow,
      title: l10n.exerciseListAddExerciseTitle,
      content: StatefulBuilder(
        builder: (context, setModalState) {
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _nameController,
                decoration: InstrumentTheme.inputDecoration(
                  context,
                  labelText: l10n.exerciseListNameLabel,
                ),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: dialogGroup,
                isExpanded: true,
                decoration: InstrumentTheme.inputDecoration(
                  context,
                  labelText: l10n.exerciseListMuscleGroupLabel,
                ),
                hint: _loadingMuscles
                    ? Text(l10n.exerciseListLoading)
                    : Text(l10n.exerciseListSelectGroup),
                items: _muscleGroups
                    .map(
                      (g) => DropdownMenuItem<String>(
                        value: g,
                        child: Text(g),
                      ),
                    )
                    .toList(),
                onChanged: (v) {
                  setModalState(() => dialogGroup = v);
                },
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _equipmentController,
                decoration: InstrumentTheme.inputDecoration(
                  context,
                  labelText: l10n.exerciseListEquipmentLabel,
                ),
              ),
            ],
          );
        },
      ),
      actions: [
        InstrumentActionButton(
          label: l10n.cancel,
          variant: InstrumentActionVariant.secondary,
          onPressed: () => Navigator.pop(context, false),
        ),
        InstrumentActionButton(
          label: l10n.exerciseListAddExerciseTitle,
          icon: Icons.add_rounded,
          onPressed: () {
            if (_nameController.text.trim().isEmpty) {
              showAppSnackBar(
                context,
                l10n.exerciseListEnterExerciseName,
                isError: true,
              );
              return;
            }
            if (_muscleGroups.isNotEmpty &&
                (dialogGroup == null || dialogGroup!.isEmpty)) {
              showAppSnackBar(
                context,
                l10n.exerciseListSelectMuscleGroupSnack,
                isError: true,
              );
              return;
            }
            Navigator.pop(context, true);
          },
        ),
      ],
    );

    if (submitted == true && mounted) {
      await _addExercise(dialogGroup);
    }
  }

  void _clearForm() {
    _nameController.clear();
    _equipmentController.clear();
  }

  Future<void> _addExercise(String? selectedGroup) async {
    final l10n = AppLocalizations.of(context);
    try {
      final exerciseService = ref.read(exerciseServiceProvider);
      final exercise = ExerciseDefinition(
        name: _nameController.text.trim(),
        muscleGroup: selectedGroup,
        equipment: _equipmentController.text.trim().isEmpty
            ? null
            : _equipmentController.text.trim(),
      );
      await exerciseService.createExerciseDefinition(exercise);
      if (!mounted) return;
      setState(() {
        if (selectedGroup != null && selectedGroup != _selectedMuscleGroup) {
          _selectedMuscleGroup = selectedGroup;
        }
        _includeAllTiers = true;
      });
      ref.read(paginatedExercisesProvider.notifier).refresh(
        filter: _buildFilter(),
      );
    } catch (e) {
      if (mounted) {
        showAppSnackBar(
          context,
          l10n.exerciseListErrorGeneric(e.toString()),
          isError: true,
        );
      }
    }
  }

  Future<void> _confirmAndDeleteExercise(
    ExerciseDefinition exercise,
    AppLocalizations l10n,
  ) async {
    if (exercise.id == null) return;
    final instrument = InstrumentTheme.of(context);
    final confirm = await showInstrumentDialog<bool>(
      context: context,
      eyebrow: l10n.destructiveActionEyebrow,
      title: l10n.exerciseListDeleteExerciseTitle,
      message: l10n.exerciseListDeleteExerciseBody,
      accentColor: instrument.peakEffortColor,
      actions: [
        InstrumentActionButton(
          label: l10n.cancel,
          variant: InstrumentActionVariant.secondary,
          onPressed: () => Navigator.pop(context, false),
        ),
        InstrumentActionButton(
          label: l10n.exerciseListDelete,
          variant: InstrumentActionVariant.destructive,
          onPressed: () => Navigator.pop(context, true),
        ),
      ],
    );

    if (confirm == true && mounted) {
      try {
        final exerciseService = ref.read(exerciseServiceProvider);
        await exerciseService.deleteExerciseDefinition(exercise.id!);
        if (!mounted) return;
        InstrumentHaptics.instance.itemDeleted();
        ref.read(paginatedExercisesProvider.notifier).refresh(
          filter: _buildFilter(),
        );
      } catch (e) {
        if (mounted) {
          showAppSnackBar(
            context,
            l10n.exerciseListErrorDeleting(e.toString()),
            isError: true,
          );
        }
      }
    }
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _scrollController.dispose();
    _searchController.dispose();
    _nameController.dispose();
    _equipmentController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final exercisesState = ref.watch(paginatedExercisesProvider);
    final hasSearchText = _searchController.text.trim().isNotEmpty;
    final showAllTiersHint =
        hasSearchText || exercisesState.activeFilter.hasSearch;
    final musclePills = _buildMusclePills();

    return AssistantChatHost(
      contextBuilder: () async => {
        'screen': 'exercise_list',
        'entities': {
          'selected_muscle_group': _selectedMuscleGroup,
          'exercises_count': exercisesState.exercises.length,
          'include_all_tiers': _includeAllTiers,
          'has_search': exercisesState.activeFilter.hasSearch,
        },
      },
      builder: (context, openChat) {
        final theme = Theme.of(context);
        final scheme = theme.colorScheme;
        final topInset = AmbientScaffoldShell.topContentInset(context);
        final bottomInset = AmbientScaffoldShell.bottomContentInset(context);

        return AmbientScaffoldShell(
          appBar: PrimaryAppBar(
            title: l10n.exerciseListTitle,
            onTitleTap: openChat,
            showBack: true,
            actions: [
              IconButton(
                onPressed: _showAddExerciseDialog,
                icon: const Icon(Icons.add_rounded),
                tooltip: l10n.exerciseListAddExerciseTitle,
              ),
            ],
          ),
          body: InstrumentRefreshIndicator(
            onRefresh: _handleRefresh,
            child: ListView(
              controller: _scrollController,
              physics: InstrumentRefreshIndicator.scrollPhysics,
              padding: EdgeInsets.fromLTRB(
                0,
                topInset + 8,
                0,
                bottomInset + 28,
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
                      label: l10n.allLabel,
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
                if (exercisesState.isOfflineFallback || _musclesOfflineFallback)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: OfflineSnapshotPill(
                      savedAt: exercisesState.savedAt ?? _musclesSavedAt,
                      busy: exercisesState.isLoading || _isRefreshing,
                      onRetry: _handleRefresh,
                      margin: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: _buildListBody(context, exercisesState, l10n),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildListBody(
    BuildContext context,
    PaginatedExercisesState state,
    AppLocalizations l10n,
  ) {
    final displayedExercises = (_isRefreshing && state.exercises.isEmpty)
        ? _lastExercises
        : state.exercises;

    if (displayedExercises.isEmpty && state.isLoading && !_isRefreshing) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 48),
        child: LoadingIndicator(),
      );
    }

    if (displayedExercises.isEmpty && (!state.isLoading || _isRefreshing)) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 24),
        child: EmptyState(
          icon: Icons.fitness_center_rounded,
          title: l10n.exerciseListEmpty,
          description: l10n.tryChangingFilterOrAddExercise,
          action: InstrumentActionButton(
            label: l10n.exerciseListAddExerciseTitle,
            icon: Icons.add_rounded,
            onPressed: _showAddExerciseDialog,
          ),
        ),
      );
    }

    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final instrument = InstrumentTheme.of(context);
    final countText = displayedExercises.length.toString();
    final hasSearch = state.activeFilter.hasSearch;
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
    final eyebrowText = selectedMuscleLabel != null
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
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      eyebrowText,
                      style: InstrumentTheme.microLabel(
                        context,
                        color: instrument.workingAura,
                      ).copyWith(
                        fontFeatures: const [
                          FontFeature.tabularFigures(),
                        ],
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      l10n.exerciseListTitle,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
              Container(height: 1, color: instrument.hairlineBorder),
              for (int i = 0; i < displayedExercises.length; i++) ...[
                if (i > 0)
                  Container(height: 1, color: instrument.hairlineBorder),
                _ExerciseCatalogRow(
                  exercise: displayedExercises[i],
                  l10n: l10n,
                  onTap: displayedExercises[i].id != null
                      ? () {
                          Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => ExerciseDetailScreen(
                                exerciseId: displayedExercises[i].id!,
                                initialExercise: displayedExercises[i],
                              ),
                            ),
                          );
                        }
                      : null,
                  onDelete: () =>
                      _confirmAndDeleteExercise(displayedExercises[i], l10n),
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
        if (displayedExercises.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text(
              AppLocalizations.of(
                context,
              ).exerciseListLoadedCount(displayedExercises.length.toString()),
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
      ],
    );
  }
}

class _ExerciseCatalogRow extends StatelessWidget {
  final ExerciseDefinition exercise;
  final AppLocalizations l10n;
  final VoidCallback? onTap;
  final VoidCallback onDelete;

  const _ExerciseCatalogRow({
    required this.exercise,
    required this.l10n,
    required this.onTap,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final instrument = InstrumentTheme.of(context);
    final locale = Localizations.localeOf(context);
    final displayName = exercise.localizedName(locale);
    final equipment = exercise.displayEquipment;

    final metaParts = <String>[
      if (exercise.muscleGroup != null && exercise.muscleGroup!.isNotEmpty)
        l10n.exerciseListMuscleGroupPrefix(exercise.muscleGroup!),
      if (equipment != null && equipment.isNotEmpty)
        l10n.exerciseListEquipmentPrefix(equipment),
    ];

    return InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 56),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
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
                    if (metaParts.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text(
                        metaParts.join(' · '),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                child: IconButton(
                  icon: Icon(
                    Icons.delete_outline_rounded,
                    color: instrument.peakEffortColor,
                  ),
                  tooltip: l10n.exerciseListDelete,
                  onPressed: onDelete,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
