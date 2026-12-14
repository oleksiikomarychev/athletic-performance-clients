import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:workout_app/config/theme/instrument_theme.dart';
import 'package:workout_app/config/theme/ui_dimensions.dart';
import 'package:workout_app/l10n/app_localizations.dart';
import 'package:workout_app/models/exercise_instance.dart';
import 'package:workout_app/models/exercise_set_dto.dart';
import 'package:workout_app/models/workout.dart';
import 'package:workout_app/models/workout_session.dart';
import 'package:workout_app/providers/ambient_environment_provider.dart';
import 'package:workout_app/services/service_locator.dart';
import 'package:workout_app/widgets/ambient_scaffold_shell.dart';
import 'package:workout_app/widgets/assistant_chat_host.dart';
import 'package:workout_app/widgets/instrument_modal.dart';
import 'package:workout_app/widgets/instrument_surface.dart';
import 'package:workout_app/widgets/primary_app_bar.dart';

/// Formats a workout session duration in seconds into a compact human-readable
/// string (e.g. `0s`, `45s`, `12m 5s`, `1h 2m`).
String formatSessionDuration(int? seconds) {
  if (seconds == null || seconds <= 0) return '0s';
  if (seconds < 60) return '${seconds}s';
  if (seconds < 3600) {
    final minutes = seconds ~/ 60;
    final remainingSeconds = seconds % 60;
    return remainingSeconds == 0
        ? '${minutes}m'
        : '${minutes}m ${remainingSeconds}s';
  }
  final hours = seconds ~/ 3600;
  final minutes = (seconds % 3600) ~/ 60;
  return minutes == 0 ? '${hours}h' : '${hours}h ${minutes}m';
}

class SessionLogScreen extends ConsumerStatefulWidget {
  final WorkoutSession session;
  const SessionLogScreen({super.key, required this.session});

  @override
  ConsumerState<SessionLogScreen> createState() => _SessionLogScreenState();
}

class _SessionLogScreenState extends ConsumerState<SessionLogScreen> {
  Workout? _workout;
  bool _loading = true;
  String? _loadError;
  final Map<int, Set<int>> _completedByInstance = {};

  String _fmtDate(DateTime? dt) {
    if (dt == null) return '-';
    return DateFormat('yyyy-MM-dd HH:mm').format(dt.toLocal());
  }

  @override
  void initState() {
    super.initState();
    _parseProgress(widget.session.progress);
    _loadWorkout();
  }

  void _parseProgress(Map<String, dynamic> progress) {
    _completedByInstance.clear();
    final completed = progress['completed'];
    if (completed is Map) {
      completed.forEach((k, v) {
        final instId = int.tryParse(k.toString());
        if (instId == null) return;
        final setIds = <int>{};
        if (v is List) {
          for (final x in v) {
            final sid = x is int ? x : int.tryParse(x.toString());
            if (sid != null) setIds.add(sid);
          }
        }
        _completedByInstance[instId] = setIds;
      });
    }
  }

  Future<void> _loadWorkout() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final svc = ref.read(workoutServiceProvider);
      final w = await svc.getWorkoutWithDetails(widget.session.workoutId);

      final instances = w.exerciseInstances;
      final ids = instances.map((e) => e.exerciseListId).toSet().toList();
      if (ids.isNotEmpty) {
        final exSvc = ref.read(exerciseServiceProvider);
        final defs = await exSvc.getExercisesByIds(ids);
        final defMap = {for (final d in defs) d.id: d};
        final withNames = instances
            .map(
              (inst) => inst.copyWith(
                exerciseDefinition: defMap[inst.exerciseListId],
              ),
            )
            .toList();
        if (!mounted) return;
        setState(() {
          _workout = w.copyWith(exerciseInstances: withNames);
          _loadError = null;
        });
        return;
      }
      if (!mounted) return;
      setState(() {
        _workout = w;
        _loadError = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadError = e.toString();
      });
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = widget.session;
    final env = ref.watch(activeTrainingEnvironmentProvider(null));
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final instrument = InstrumentTheme.of(context);
    final dims = UiDimensions.of(context);
    final hairline =
        (theme.brightness == Brightness.dark
                ? instrument.hairlineBorder
                : scheme.outlineVariant)
            .withValues(alpha: 0.65);

    return AssistantChatHost(
      builder: (context, openChat) {
        final l10n = AppLocalizations.of(context);
        final workoutName = _workout?.name.trim();
        final appBarTitle = (workoutName != null && workoutName.isNotEmpty)
            ? workoutName
            : l10n.sessionNumberTitle('${session.id ?? '-'}');

        return AmbientScaffoldShell(
          environment: env,
          appBar: PrimaryAppBar(
            title: appBarTitle,
            onTitleTap: openChat,
          ),
          body: ListView(
            padding: EdgeInsets.fromLTRB(
              dims.pagePadding,
              AmbientScaffoldShell.topContentInset(context),
              dims.pagePadding,
              AmbientScaffoldShell.bottomContentInset(context),
            ),
            children: [
              InstrumentSurface(
                tier: GlassTier.card,
                padding: EdgeInsets.all(dims.cardPadding),
                borderRadius: const BorderRadius.all(Radius.circular(18)),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _InfoRow(
                      label: l10n.statusUpperLabel,
                      value: session.status.toUpperCase(),
                    ),
                    Container(height: 1, color: hairline),
                    _InfoRow(
                      label: l10n.startedUpperLabel,
                      value: _fmtDate(session.startedAt),
                    ),
                    Container(height: 1, color: hairline),
                    _InfoRow(
                      label: l10n.finishedUpperLabel,
                      value: _fmtDate(session.finishedAt),
                    ),
                    Container(height: 1, color: hairline),
                    _InfoRow(
                      label: l10n.durationUpperLabel,
                      value: formatSessionDuration(session.durationSeconds),
                    ),
                  ],
                ),
              ),
              SizedBox(height: dims.sectionGap),
              Text(
                l10n.sessionLogExercisesSetsEyebrow,
                style: InstrumentTheme.microLabel(context),
              ),
              const SizedBox(height: 8),
              if (_loading)
                const Center(
                  child: Padding(
                    padding: EdgeInsets.all(16),
                    child: CircularProgressIndicator(),
                  ),
                )
              else if (_loadError != null)
                _buildLoadErrorCard(context, l10n, _loadError!)
              else if (_workout == null || _workout!.exerciseInstances.isEmpty)
                InstrumentSurface(
                  tier: GlassTier.card,
                  padding: EdgeInsets.all(dims.cardPadding),
                  borderRadius: const BorderRadius.all(Radius.circular(18)),
                  child: Text(
                    l10n.noExerciseDataForWorkout,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                )
              else
                ..._workout!.exerciseInstances.map(_buildInstanceCard),
            ],
          ),
        );
      },
    );
  }

  Widget _buildLoadErrorCard(
    BuildContext context,
    AppLocalizations l10n,
    String error,
  ) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final instrument = InstrumentTheme.of(context);
    final dims = UiDimensions.of(context);

    return InstrumentSurface(
      tier: GlassTier.card,
      accentColor: instrument.peakEffortColor,
      padding: EdgeInsets.all(dims.cardPadding),
      borderRadius: const BorderRadius.all(Radius.circular(18)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                Icons.error_outline_rounded,
                color: instrument.peakEffortColor,
                size: 20,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  l10n.failedToLoadExercises(error),
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: scheme.onSurface,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          InstrumentActionButton(
            key: const ValueKey('session_log_retry_button'),
            label: l10n.retry,
            icon: Icons.refresh_rounded,
            variant: InstrumentActionVariant.secondary,
            onPressed: _loadWorkout,
          ),
        ],
      ),
    );
  }

  Widget _buildInstanceCard(ExerciseInstance instance) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final name =
        instance.exerciseDefinition?.name ??
        'Exercise #${instance.id ?? instance.exerciseListId}';
    final completed = _completedByInstance[instance.id ?? -1] ?? const <int>{};
    final sets = instance.sets;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: InstrumentSurface(
        tier: GlassTier.card,
        padding: EdgeInsets.all(UiDimensions.of(context).cardPadding),
        borderRadius: const BorderRadius.all(Radius.circular(18)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Icon(
                    Icons.fitness_center,
                    color: colors.primary,
                    size: 18,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    name,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                if (sets.isNotEmpty) ...[
                  const SizedBox(width: 8),
                  Text(
                    '${sets.length} SET${sets.length == 1 ? '' : 'S'}',
                    style: InstrumentTheme.tabular(
                      InstrumentTheme.microLabel(context),
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 8),
            if (sets.isEmpty)
              Text(
                AppLocalizations.of(context).coachAthletePlanNoSets,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              )
            else
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final s in sets)
                    _SetChip(set: s, completed: completed.contains(s.id)),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  final String label;
  final String value;
  const _InfoRow({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final labelWidget = Text(
      label,
      style: InstrumentTheme.microLabel(context),
    );
    final valueStyle = InstrumentTheme.tabular(
      theme.textTheme.bodyMedium?.copyWith(
            fontWeight: FontWeight.w600,
          ) ??
          const TextStyle(fontWeight: FontWeight.w600),
    );

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isScaledOrNarrow =
              constraints.maxWidth < 280 ||
              MediaQuery.textScalerOf(context).scale(14) >= 21;
          if (isScaledOrNarrow) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                labelWidget,
                const SizedBox(height: 2),
                Text(value, style: valueStyle),
              ],
            );
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Flexible(
                flex: 2,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: labelWidget,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                flex: 3,
                child: Text(
                  value,
                  textAlign: TextAlign.end,
                  style: valueStyle,
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _SetChip extends StatelessWidget {
  final ExerciseSetDto set;
  final bool completed;
  const _SetChip({required this.set, required this.completed});

  @override
  Widget build(BuildContext context) {
    final text = _formatSet(set);
    final scheme = Theme.of(context).colorScheme;
    final instrument = InstrumentTheme.of(context);
    final bg = completed
        ? Color.alphaBlend(
            instrument.successColor.withValues(alpha: 0.14),
            scheme.surfaceContainerLow,
          )
        : scheme.surfaceContainerHighest.withValues(alpha: 0.45);
    final icon = completed ? Icons.check_circle : Icons.radio_button_unchecked;
    final iconColor = completed
        ? instrument.successColor
        : scheme.onSurfaceVariant;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16, color: iconColor),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              text,
              style: InstrumentTheme.tabular(
                (Theme.of(context).textTheme.bodySmall ?? const TextStyle())
                    .copyWith(
                  fontWeight: FontWeight.w700,
                  color: scheme.onSurface,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  String _formatSet(ExerciseSetDto s) {
    final reps = s.reps;
    final weight = s.weight;
    final rpe = s.rpe;
    final parts = <String>[];
    parts.add('${reps}×${_trimDouble(weight)}kg');
    if (rpe != null) parts.add('RPE ${_trimDouble(rpe)}');
    return parts.join(' · ');
  }

  String _trimDouble(double v) {
    return (v % 1 == 0) ? v.toStringAsFixed(0) : v.toStringAsFixed(1);
  }
}
