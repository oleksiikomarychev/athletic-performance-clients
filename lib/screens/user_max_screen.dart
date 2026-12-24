import 'package:flutter/material.dart';
import 'package:workout_app/config/theme/instrument_theme.dart';
import 'package:workout_app/config/theme/ui_dimensions.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:workout_app/l10n/app_localizations.dart';
import 'package:workout_app/widgets/primary_app_bar.dart';
import 'package:workout_app/widgets/assistant_chat_host.dart';
import 'package:workout_app/widgets/instrument_modal.dart';
import 'package:workout_app/widgets/instrument_refresh_indicator.dart';
import 'package:workout_app/widgets/instrument_surface.dart';
import 'package:workout_app/widgets/loading_indicator.dart';
import 'package:workout_app/widgets/error_message.dart';
import 'package:workout_app/widgets/empty_state.dart';

import '../config/api_config.dart';
import '../models/user_max.dart';
import '../services/api_client.dart';
import '../services/instrument_haptics.dart';
import 'user_max_widget.dart';

class UserMaxScreen extends ConsumerStatefulWidget {
  const UserMaxScreen({super.key});

  @override
  ConsumerState<UserMaxScreen> createState() => _UserMaxScreenState();
}

class _UserMaxScreenState extends ConsumerState<UserMaxScreen> {
  final ApiClient _apiClient = ApiClient.create();
  late Future<List<UserMax>> _futureMaxes;
  List<UserMax> _lastMaxes = const [];
  bool _hasLoadedMaxes = false;

  @override
  void initState() {
    super.initState();
    _futureMaxes = _fetchUserMaxes();
  }

  Future<List<UserMax>> _fetchUserMaxes() async {
    final response = await _apiClient.get(
      ApiConfig.getUserMaxesEndpoint(),
      context: 'UserMaxScreen',
    );

    if (response is List) {
      final maxes = response
          .map(
            (item) => UserMax.fromJson(
              item is Map<String, dynamic>
                  ? item
                  : Map<String, dynamic>.from(item as Map),
            ),
          )
          .toList();
      _lastMaxes = maxes;
      _hasLoadedMaxes = true;
      return maxes;
    }

    throw const FormatException('Unexpected response when fetching user maxes');
  }

  Future<Map<String, dynamic>> _fetchWeakMuscleAnalysis({
    bool useLlm = true,
  }) async {
    final endpoint = ApiConfig.getWeakMuscleAnalysisEndpoint(useLlm: false);
    final response = await _apiClient.get(
      endpoint,
      queryParams: {'use_llm': useLlm.toString()},
      context: 'UserMaxScreen.analysis',
    );
    if (response is Map<String, dynamic>) return response;
    if (response is Map) return Map<String, dynamic>.from(response);
    throw const FormatException('Unexpected response for weak muscle analysis');
  }

  Future<Map<String, dynamic>> _buildChatContext() async {
    final nowIso = DateTime.now().toUtc().toIso8601String();
    return <String, dynamic>{
      'v': 1,
      'app': 'WorkoutApp',
      'screen': 'user_max',
      'role': 'athlete',
      'timestamp': nowIso,
      'entities': <String, dynamic>{},
    };
  }

  Future<void> _showWeakMuscleAnalysis() async {
    try {
      final data = await _fetchWeakMuscleAnalysis(useLlm: true);
      if (!mounted) return;

      await showInstrumentBottomSheet<void>(
        context: context,
        eyebrow: AppLocalizations.of(context).userMaxAnalysisEyebrow,
        title: AppLocalizations.of(context).userMaxWeakMusclesTitle,
        heightFactor: 0.78,
        headerActions: data['llm_enabled'] == true
            ? [
                Tooltip(
                  message: AppLocalizations.of(context).userMaxLlmEnriched,
                  child: const Padding(
                    padding: EdgeInsets.only(right: 8),
                    child: Icon(Icons.smart_toy_outlined),
                  ),
                ),
              ]
            : null,
        builder: (ctx) {
          final weak = (data['weak_muscles'] as List?) ?? const [];
          final muscleStrength =
              (data['muscle_strength'] as Map?)?.cast<String, dynamic>() ??
              const {};
          final trends =
              (data['trend'] as Map?)?.cast<String, dynamic>() ?? const {};
          final anomalies = (data['anomalies'] as List?) ?? const [];
          return ListView(
            padding: const EdgeInsets.symmetric(
              horizontal: 16.0,
              vertical: 12.0,
            ),
            children: [
                  Text(
                    AppLocalizations.of(context).userMaxTopWeakMuscles,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 8),
                  if (weak.isEmpty)
                    Text(AppLocalizations.of(context).noData)
                  else
                    ...weak.map((w) {
                      final m = w as Map;
                      final muscle = m['muscle']?.toString() ?? '-';
                      final z = m['z']?.toString() ?? '-';
                      final score = m['score']?.toString() ?? '-';
                      final pr = m['priority']?.toString();
                      final reason = m['priority_reason']?.toString();
                      return ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(muscle),
                        subtitle: Text(
                          'z=$z, score=$score${pr != null ? ', priority=$pr' : ''}${reason != null && reason.isNotEmpty ? '\n$reason' : ''}',
                        ),
                      );
                    }),
                  const Divider(height: 24),
                  Text(
                    AppLocalizations.of(context).userMaxStrengthByMuscle,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 8),
                  if (muscleStrength.isEmpty)
                    Text(AppLocalizations.of(context).noData)
                  else
                    ...(muscleStrength.entries.toList()
                          ..sort((a, b) => (a.key).compareTo(b.key)))
                        .map(
                          (e) => Padding(
                            padding: const EdgeInsets.symmetric(vertical: 2.0),
                            child: Row(
                              children: [
                                Expanded(child: Text(e.key)),
                                Text(e.value.toString()),
                              ],
                            ),
                          ),
                        ),
                  const Divider(height: 24),
                  Text(
                    AppLocalizations.of(context).userMaxTrends,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 8),
                  if (trends.isEmpty)
                    Text(AppLocalizations.of(context).noData)
                  else
                    ...trends.entries.map((e) {
                      final v = (e.value as Map).cast<String, dynamic>();
                      final ra = v['recent_avg'];
                      final pa = v['prev_avg'];
                      final d = v['delta'];
                      return ListTile(
                        contentPadding: EdgeInsets.zero,
                        dense: true,
                        title: Text(e.key),
                        subtitle: Text(
                          'recent=${ra ?? '-'}, prev=${pa ?? '-'}, Δ=${d ?? '-'}',
                        ),
                      );
                    }),
                  const Divider(height: 24),
                  Text(
                    AppLocalizations.of(context).userMaxAnomalies,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    anomalies.isEmpty
                        ? AppLocalizations.of(context).userMaxNoneDetected
                        : anomalies.join(', '),
                  ),
            ],
          );
        },
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            AppLocalizations.of(context).userMaxAnalysisError(e.toString()),
          ),
        ),
      );
    }
  }

  Future<void> _refresh() async {
    setState(() {
      _futureMaxes = _fetchUserMaxes();
    });
    await _futureMaxes;
  }

  String _exerciseTitle(UserMax max) {
    if (max.exerciseName.isNotEmpty) return max.exerciseName;
    if (max.name.isNotEmpty) return max.name;
    return AppLocalizations.of(context).userMaxExerciseFallback(
      max.exerciseId.toString(),
    );
  }

  Future<void> _deleteUserMax(UserMax max) async {
    final l10n = AppLocalizations.of(context);
    final confirmed = await showInstrumentDialog<bool>(
      context: context,
      eyebrow: '1RM',
      title: l10n.userMaxDeleteTitle,
      message: l10n.userMaxDeleteBody(
        _exerciseTitle(max),
        max.repMax.toString(),
        max.maxWeight.toString(),
      ),
      accentColor: InstrumentTheme.of(context).peakEffortColor,
      actionsBuilder: (dialogContext) => [
        InstrumentActionButton(
          label: l10n.cancel,
          variant: InstrumentActionVariant.secondary,
          onPressed: () => Navigator.pop(dialogContext, false),
        ),
        InstrumentActionButton(
          label: l10n.delete,
          variant: InstrumentActionVariant.destructive,
          onPressed: () => Navigator.pop(dialogContext, true),
        ),
      ],
    );

    if (confirmed != true) return;

    try {
      await _apiClient.delete(
        ApiConfig.deleteUserMaxEndpoint(max.id.toString()),
        context: 'UserMaxScreen.delete',
      );
      if (mounted) {
        InstrumentHaptics.instance.itemDeleted();
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(l10n.userMaxDeleted)));
        await _refresh();
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.userMaxDeleteError(e.toString()))),
        );
      }
    }
  }

  Widget _buildAttemptRow(UserMax max, {required bool highlight}) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final instrument = InstrumentTheme.of(context);

    return Container(
      margin: const EdgeInsets.only(top: 6),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: highlight
            ? instrument.successColor.withValues(alpha: 0.14)
            : colors.surfaceContainerHighest.withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      AppLocalizations.of(context).unitKgValue(max.maxWeight.toString()),
                      style: InstrumentTheme.tabular(
                        (theme.textTheme.bodyMedium ?? const TextStyle())
                            .copyWith(
                          fontWeight:
                              highlight ? FontWeight.w800 : FontWeight.w600,
                        ),
                      ),
                    ),
                    if (highlight) ...[
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 1,
                        ),
                        decoration: BoxDecoration(
                          color: instrument.successColor.withValues(
                            alpha: 0.16,
                          ),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          AppLocalizations.of(context).userMaxTopBadge,
                          style: InstrumentTheme.microLabel(
                            context,
                            color: instrument.successColor,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  '${AppLocalizations.of(context).userMaxRepsLabel}: ${max.repMax}',
                  style: InstrumentTheme.tabular(
                    theme.textTheme.bodySmall ?? const TextStyle(fontSize: 12),
                  ),
                ),
              ],
            ),
          ),
          SizedBox(
            width: 48,
            height: 48,
            child: IconButton(
              tooltip: AppLocalizations.of(context).userMaxDeleteTooltip,
              style: IconButton.styleFrom(
                minimumSize: const Size(48, 48),
                tapTargetSize: MaterialTapTargetSize.padded,
              ),
              icon: Icon(Icons.delete_outline, color: colors.error, size: 20),
              onPressed: () => _deleteUserMax(max),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildGroupedList(List<UserMax> data) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final dimensions = UiDimensions.of(context);
    final Map<int, List<UserMax>> grouped = {};
    for (final max in data) {
      grouped.putIfAbsent(max.exerciseId, () => []).add(max);
    }

    final entries = grouped.entries.toList()
      ..sort((a, b) {
        final nameA = _exerciseTitle(a.value.first);
        final nameB = _exerciseTitle(b.value.first);
        return nameA.toLowerCase().compareTo(nameB.toLowerCase());
      });

    return ListView.separated(
      physics: InstrumentRefreshIndicator.scrollPhysics,
      padding: EdgeInsets.all(dimensions.pagePadding),
      itemCount: entries.length,
      separatorBuilder: (_, __) => SizedBox(height: dimensions.rowGap),
      itemBuilder: (context, index) {
        final entry = entries[index];
        final items = [...entry.value]
          ..sort((a, b) => b.maxWeight.compareTo(a.maxWeight));
        final top = items.first;

        return InstrumentSurface(
          tier: GlassTier.card,
          padding: EdgeInsets.all(dimensions.cardPadding),
          borderRadius: const BorderRadius.all(Radius.circular(20)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Text(
                      _exerciseTitle(top),
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        AppLocalizations.of(context).unitKgValue(top.maxWeight.toString()),
                        style: InstrumentTheme.tabular(
                          (theme.textTheme.titleMedium ?? const TextStyle())
                              .copyWith(
                            fontWeight: FontWeight.w800,
                            color: colors.primary,
                          ),
                        ),
                      ),
                      Text(
                        AppLocalizations.of(
                          context,
                        ).userMaxBestRepsEyebrow(top.repMax.toString()),
                        style: InstrumentTheme.tabular(
                          InstrumentTheme.microLabel(context),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 6),
              ...items.map(
                (max) => _buildAttemptRow(max, highlight: max.id == top.id),
              ),
            ],
          ),
        );
      },
    );
  }

  bool _hasNewPersonalRecord(List<UserMax> previous, List<UserMax> updated) {
    final prevBestByExercise = <int, int>{};
    for (final max in previous) {
      final currentBest = prevBestByExercise[max.exerciseId];
      if (currentBest == null || max.maxWeight > currentBest) {
        prevBestByExercise[max.exerciseId] = max.maxWeight;
      }
    }
    for (final max in updated) {
      final prevBest = prevBestByExercise[max.exerciseId];
      if (prevBest == null || max.maxWeight > prevBest) {
        return true;
      }
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    return AssistantChatHost(
      contextBuilder: _buildChatContext,
      builder: (context, openChat) {
        final l10n = AppLocalizations.of(context);
        return Scaffold(
          appBar: PrimaryAppBar(
            title: l10n.userMaxesTitle,
            onTitleTap: openChat,
            actions: [
              SizedBox(
                width: 48,
                height: 48,
                child: IconButton(
                  tooltip: l10n.userMaxWeakMusclesTitle,
                  style: IconButton.styleFrom(
                    minimumSize: const Size(48, 48),
                    tapTargetSize: MaterialTapTargetSize.padded,
                  ),
                  icon: const Icon(Icons.analytics_outlined),
                  onPressed: _showWeakMuscleAnalysis,
                ),
              ),
            ],
          ),
          body: InstrumentRefreshIndicator(
            onRefresh: _refresh,
            child: FutureBuilder<List<UserMax>>(
              future: _futureMaxes,
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  if (_hasLoadedMaxes) {
                    return _lastMaxes.isEmpty
                        ? EmptyState(
                            icon: Icons.fitness_center,
                            title: l10n.noMaxesSavedTitle,
                            description: l10n.addFirstMaxWeightDescription,
                          )
                        : _buildGroupedList(_lastMaxes);
                  }
                  return const LoadingIndicator();
                }

                if (snapshot.hasError) {
                  return ErrorMessage(
                    message: l10n.failedToLoadData('${snapshot.error}'),
                    onRetry: _refresh,
                  );
                }

                final data = snapshot.data ?? [];
                if (data.isEmpty) {
                  return EmptyState(
                    icon: Icons.fitness_center,
                    title: l10n.noMaxesSavedTitle,
                    description: l10n.addFirstMaxWeightDescription,
                  );
                }

                return _buildGroupedList(data);
              },
            ),
          ),
          floatingActionButton: FloatingActionButton(
            onPressed: () async {
              final hadLoaded = _hasLoadedMaxes;
              final previousMaxes = List<UserMax>.from(_lastMaxes);
              final created = await UserMaxWidget.showAsBottomSheet(context);
              if (created == true) {
                await _refresh();
                if (hadLoaded &&
                    _hasNewPersonalRecord(previousMaxes, _lastMaxes)) {
                  InstrumentHaptics.instance.personalRecordStruck();
                }
              }
            },
            child: const Icon(Icons.add),
          ),
        );
      },
    );
  }

  @override
  void dispose() {
    _apiClient.dispose();
    super.dispose();
  }
}
