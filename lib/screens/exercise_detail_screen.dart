import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:workout_app/config/theme/instrument_theme.dart';
import 'package:workout_app/l10n/app_localizations.dart';
import 'package:workout_app/widgets/ambient_scaffold_shell.dart';
import 'package:workout_app/widgets/assistant_chat_host.dart';
import 'package:workout_app/widgets/empty_state.dart';
import 'package:workout_app/widgets/error_message.dart';
import 'package:workout_app/widgets/exercise_media_viewer.dart';
import 'package:workout_app/widgets/instrument_surface.dart';
import 'package:workout_app/widgets/loading_indicator.dart';
import 'package:workout_app/widgets/offline_snapshot_pill.dart';
import 'package:workout_app/widgets/primary_app_bar.dart';

import '../models/exercise_definition.dart';
import 'package:workout_app/providers/exercise_pagination_provider.dart'
    show exercisesNotifierProvider;
import 'package:workout_app/providers/target_data_providers.dart';

class ExerciseDetailScreen extends ConsumerStatefulWidget {
  final int exerciseId;
  final ExerciseDefinition? initialExercise;

  const ExerciseDetailScreen({
    super.key,
    required this.exerciseId,
    this.initialExercise,
  });

  @override
  ConsumerState<ExerciseDetailScreen> createState() =>
      _ExerciseDetailScreenState();
}

class _ExerciseDetailScreenState extends ConsumerState<ExerciseDetailScreen> {
  ExerciseDefinition? _exercise;
  bool _isLoading = false;
  bool _isRefreshing = false;
  Object? _error;
  bool _isOfflineFallback = false;
  DateTime? _savedAt;
  int _loadToken = 0;

  @override
  void initState() {
    super.initState();
    _exercise = widget.initialExercise;
    _isLoading = _exercise == null;
    _loadExercise();
  }

  Future<void> _loadExercise({bool isRetry = false}) async {
    final token = ++_loadToken;
    if (mounted) {
      setState(() {
        if (isRetry) {
          _isRefreshing = true;
        }
        if (_exercise == null) {
          _isLoading = true;
        }
        _error = null;
      });
    }

    try {
      final svc = ref.read(exerciseServiceProvider);
      await for (final snapshot in svc.getExerciseDefinitionSWRWithMeta(
        widget.exerciseId,
      )) {
        if (!mounted || token != _loadToken) return;
        setState(() {
          _exercise = snapshot.data;
          _isLoading = false;
          _error = null;
          _isOfflineFallback = snapshot.isOfflineFallback;
          _savedAt = snapshot.savedAt;
        });
      }
    } catch (e) {
      if (!mounted || token != _loadToken) return;
      setState(() {
        if (_exercise != null) {
          _isOfflineFallback = true;
          _isLoading = false;
        } else {
          _error = e;
          _isLoading = false;
        }
      });
    } finally {
      if (mounted && token == _loadToken) {
        setState(() {
          _isRefreshing = false;
        });
      }
    }
  }

  String _catalogTierLabel(AppLocalizations l10n, ExerciseDefinition exercise) {
    if (exercise.isCoreTier) return l10n.exerciseTierCore;
    if (exercise.isCustomTier) return l10n.exerciseTierCustom;
    return l10n.exerciseTierExtended;
  }

  @override
  Widget build(BuildContext context) {
    final paginatedExercises = ref.watch(paginatedExercisesProvider).exercises;
    final cachedListExercises =
        ref.watch(exercisesNotifierProvider).valueOrNull ??
        const <ExerciseDefinition>[];
    final exercises = paginatedExercises.isNotEmpty
        ? paginatedExercises
        : cachedListExercises;

    ExerciseDefinition? current = _exercise;
    if (current == null && cachedListExercises.isNotEmpty) {
      for (final ex in cachedListExercises) {
        if (ex.id == widget.exerciseId) {
          current = ex;
          break;
        }
      }
    }

    final int? parentId = current?.rootExerciseId;
    final ExerciseDefinition? inMemoryParent = parentId == null
        ? null
        : exercises.cast<ExerciseDefinition?>().firstWhere(
            (x) => x?.id == parentId,
            orElse: () => null,
          );
    final AsyncValue<ExerciseDefinition?>? parentAsync =
        (parentId != null && inMemoryParent == null)
            ? ref.watch(exerciseDefinitionByIdProvider(parentId))
            : null;
    final ExerciseDefinition? parent =
        inMemoryParent ?? parentAsync?.valueOrNull;
    final bool isLoadingParent =
        parent == null && (parentAsync?.isLoading ?? false);

    return AssistantChatHost(
      contextBuilder: () async => {
        'screen': 'exercise_detail',
        'entities': {'exercise_id': widget.exerciseId},
      },
      builder: (context, openChat) {
        final l10n = AppLocalizations.of(context);
        final locale = Localizations.localeOf(context);
        final topInset = AmbientScaffoldShell.topContentInset(context);
        final bottomInset = AmbientScaffoldShell.bottomContentInset(context);

        Widget body;
        if (_isLoading && current == null) {
          body = Padding(
            padding: EdgeInsets.only(top: topInset, bottom: bottomInset),
            child: const LoadingIndicator(),
          );
        } else if (_error != null && current == null) {
          body = Padding(
            padding: EdgeInsets.only(top: topInset, bottom: bottomInset),
            child: ErrorMessage(
              message: l10n.failedToLoadExercise('$_error'),
              onRetry: () => _loadExercise(isRetry: true),
            ),
          );
        } else if (current == null) {
          body = Padding(
            padding: EdgeInsets.only(top: topInset, bottom: bottomInset),
            child: EmptyState(
              icon: Icons.fitness_center_rounded,
              title: l10n.exerciseNotFoundTitle,
              description: l10n.exerciseDetailNotFoundDescription,
            ),
          );
        } else {
          final ExerciseDefinition resolved = current;
          final bool hasMedia =
              (resolved.imageUrl?.trim().isNotEmpty == true) ||
              (resolved.gifUrl?.trim().isNotEmpty == true);
          final String? instructions = resolved.localizedInstructions(locale);
          final List<String> steps = resolved.localizedSteps(locale);

          final variants =
              exercises
                  .where(
                    (e) =>
                        e.rootExerciseId != null &&
                        e.rootExerciseId == resolved.id,
                  )
                  .toList()
                ..sort(
                  (a, b) => a
                      .localizedName(locale)
                      .compareTo(b.localizedName(locale)),
                );

          final siblings = parent == null
              ? <ExerciseDefinition>[]
              : (exercises
                    .where(
                      (e) =>
                          e.rootExerciseId != null &&
                          e.rootExerciseId == parent.id &&
                          e.id != resolved.id,
                    )
                    .toList()
                  ..sort(
                    (a, b) => a
                        .localizedName(locale)
                        .compareTo(b.localizedName(locale)),
                  ));

          final theme = Theme.of(context);
          final instrument = InstrumentTheme.of(context);

          body = ListView(
            padding: EdgeInsets.fromLTRB(
              16,
              topInset + 8,
              16,
              bottomInset + 24,
            ),
            children: [
              if (_isOfflineFallback)
                Align(
                  alignment: Alignment.centerLeft,
                  child: OfflineSnapshotPill(
                    savedAt: _savedAt,
                    busy: _isRefreshing,
                    onRetry: () => _loadExercise(isRetry: true),
                    margin: const EdgeInsets.only(bottom: 12),
                  ),
                ),
              InstrumentSurface(
                tier: GlassTier.card,
                accentColor: instrument.workingAura,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            l10n.exerciseDetailSpecEyebrow,
                            style: InstrumentTheme.microLabel(
                              context,
                              color: instrument.workingAura,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            resolved.localizedName(locale),
                            style: theme.textTheme.headlineSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (hasMedia) ...[
                      Container(height: 1, color: instrument.hairlineBorder),
                      Padding(
                        padding: const EdgeInsets.all(16),
                        child: ExerciseMediaViewer(
                          imageUrl: resolved.imageUrl,
                          gifUrl: resolved.gifUrl,
                          attribution: resolved.attribution,
                        ),
                      ),
                    ],
                    Container(height: 1, color: instrument.hairlineBorder),
                    _SpecLineRow(
                      label: l10n.muscleGroupHeader,
                      value: resolved.muscleGroup ?? '—',
                    ),
                    Container(height: 1, color: instrument.hairlineBorder),
                    _SpecLineRow(
                      label: l10n.equipmentHeader,
                      value: resolved.displayEquipment ?? '—',
                    ),
                    Container(height: 1, color: instrument.hairlineBorder),
                    _SpecLineRow(
                      label: l10n.exerciseCatalogTierHeader,
                      value: _catalogTierLabel(l10n, resolved),
                    ),
                    Container(height: 1, color: instrument.hairlineBorder),
                    _SpecLineRow(
                      label: l10n.movementTypeHeader,
                      value: resolved.movementType ?? '—',
                    ),
                    Container(height: 1, color: instrument.hairlineBorder),
                    _SpecLineRow(
                      label: l10n.regionHeader,
                      value: resolved.region ?? '—',
                    ),
                    Container(height: 1, color: instrument.hairlineBorder),
                    Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _MetaTagsStrip(
                            label: l10n.targetMusclesHeader,
                            values: resolved.targetMuscles ?? const <String>[],
                            accentColor: instrument.workingAura,
                          ),
                          const SizedBox(height: 12),
                          _MetaTagsStrip(
                            label: l10n.synergistMusclesHeader,
                            values:
                                resolved.synergistMuscles ?? const <String>[],
                            accentColor: instrument.deloadAura,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              if (instructions != null || steps.isNotEmpty) ...[
                const SizedBox(height: 14),
                _InstructionsModule(
                  instructions: instructions,
                  steps: steps,
                ),
              ],
              if (parent != null) ...[
                const SizedBox(height: 14),
                _RelatedExercisesModule(
                  eyebrow: l10n.parentExerciseEyebrow,
                  title: l10n.baseMovementTitle,
                  items: [parent],
                ),
              ] else if (isLoadingParent) ...[
                const SizedBox(height: 14),
                InstrumentSurface(
                  tier: GlassTier.card,
                  enableTilt: false,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 14,
                    ),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: instrument.workingAura,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            l10n.exerciseDetailLoadingParent,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
              if (variants.isNotEmpty) ...[
                const SizedBox(height: 14),
                _RelatedExercisesModule(
                  eyebrow: l10n.variantsCountEyebrow(variants.length),
                  title: l10n.directVariantsTitle,
                  items: variants,
                ),
              ],
              if (siblings.isNotEmpty) ...[
                const SizedBox(height: 14),
                _RelatedExercisesModule(
                  eyebrow: l10n.otherVariantsCountEyebrow(siblings.length),
                  title: l10n.relatedSiblingsTitle,
                  items: siblings,
                ),
              ],
            ],
          );
        }

        return AmbientScaffoldShell(
          appBar: PrimaryAppBar(
            title: l10n.exerciseTitle,
            onTitleTap: openChat,
            showBack: true,
          ),
          body: body,
        );
      },
    );
  }
}

class _InstructionsModule extends StatelessWidget {
  final String? instructions;
  final List<String> steps;

  const _InstructionsModule({
    required this.instructions,
    required this.steps,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context);
    final instrument = InstrumentTheme.of(context);

    return InstrumentSurface(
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
                  l10n.exerciseDetailInstructionsEyebrow,
                  style: InstrumentTheme.microLabel(context),
                ),
                const SizedBox(height: 4),
                Text(
                  l10n.exerciseDetailInstructionsTitle,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
          if (instructions != null) ...[
            Container(height: 1, color: instrument.hairlineBorder),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(instructions!, style: theme.textTheme.bodyMedium),
            ),
          ],
          if (steps.isNotEmpty) ...[
            Container(height: 1, color: instrument.hairlineBorder),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    l10n.exerciseDetailStepsTitle,
                    style: InstrumentTheme.microLabel(context),
                  ),
                  const SizedBox(height: 10),
                  for (int i = 0; i < steps.length; i++) ...[
                    if (i > 0) const SizedBox(height: 8),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        ConstrainedBox(
                          constraints: const BoxConstraints(minWidth: 24),
                          child: Text(
                            '${i + 1}.',
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: instrument.workingAura,
                              fontWeight: FontWeight.w700,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            steps[i],
                            style: theme.textTheme.bodyMedium,
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _RelatedExercisesModule extends StatelessWidget {
  final String eyebrow;
  final String title;
  final List<ExerciseDefinition> items;

  const _RelatedExercisesModule({
    required this.eyebrow,
    required this.title,
    required this.items,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final instrument = InstrumentTheme.of(context);
    final l10n = AppLocalizations.of(context);
    final locale = Localizations.localeOf(context);

    return InstrumentSurface(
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
                  eyebrow,
                  style: InstrumentTheme.microLabel(context).copyWith(
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  title,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
          Container(height: 1, color: instrument.hairlineBorder),
          for (int i = 0; i < items.length; i++) ...[
            if (i > 0) Container(height: 1, color: instrument.hairlineBorder),
            InkWell(
              onTap: items[i].id == null
                  ? null
                  : () {
                      Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => ExerciseDetailScreen(
                            exerciseId: items[i].id!,
                            initialExercise: items[i],
                          ),
                        ),
                      );
                    },
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 56),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.fitness_center_rounded,
                        size: 18,
                        color: instrument.workingAura,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              items[i].localizedName(locale),
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '${items[i].muscleGroup ?? l10n.noMuscleGroup} · ${items[i].displayEquipment ?? l10n.noEquipment}',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Icon(
                        Icons.chevron_right_rounded,
                        color: scheme.onSurfaceVariant,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _SpecLineRow extends StatelessWidget {
  final String label;
  final String value;

  const _SpecLineRow({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 12,
        runSpacing: 4,
        children: [
          Text(label, style: InstrumentTheme.microLabel(context)),
          Text(
            value,
            style: theme.textTheme.bodyMedium?.copyWith(
              fontWeight: FontWeight.w500,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

class _MetaTagsStrip extends StatelessWidget {
  final String label;
  final List<String> values;
  final Color accentColor;

  const _MetaTagsStrip({
    required this.label,
    required this.values,
    required this.accentColor,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (values.isEmpty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: InstrumentTheme.microLabel(context)),
          const SizedBox(height: 4),
          Text(
            '—',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      );
    }

    final sorted = values.toList()..sort();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: InstrumentTheme.microLabel(context)),
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final item in sorted)
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: accentColor.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  item,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: accentColor,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}
