import 'package:flutter/material.dart';
import 'package:workout_app/config/theme/instrument_theme.dart';
import 'package:workout_app/config/theme/ui_dimensions.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:workout_app/l10n/app_localizations.dart';
import 'package:workout_app/widgets/primary_app_bar.dart';
import 'package:workout_app/widgets/ambient_scaffold_shell.dart';
import 'package:workout_app/widgets/assistant_chat_host.dart';
import 'package:workout_app/widgets/empty_state.dart';
import 'package:workout_app/widgets/error_message.dart';
import 'package:workout_app/widgets/instrument_modal.dart';
import 'package:workout_app/widgets/instrument_refresh_indicator.dart';
import 'package:workout_app/widgets/instrument_surface.dart';
import 'package:workout_app/widgets/loading_indicator.dart';
import 'package:workout_app/widgets/offline_snapshot_pill.dart';

import '../config/api_config.dart';
import '../config/cache_groups.dart';
import '../models/user_max.dart';
import '../services/api_client.dart';
import '../services/instrument_haptics.dart';
import '../services/service_locator.dart';
import 'user_max_widget.dart';

List<UserMax> _parseUserMaxList(dynamic response) {
  if (response is List) {
    return response
        .map(
          (item) => UserMax.fromJson(
            item is Map<String, dynamic>
                ? item
                : Map<String, dynamic>.from(item as Map),
          ),
        )
        .toList();
  }
  throw const FormatException('Unexpected response when fetching user maxes');
}

Map<String, dynamic> _parseAnalysisMap(dynamic response) {
  if (response is Map<String, dynamic>) return response;
  if (response is Map) return Map<String, dynamic>.from(response);
  throw const FormatException('Unexpected response for weak muscle analysis');
}

class UserMaxScreen extends ConsumerStatefulWidget {
  const UserMaxScreen({super.key});

  @override
  ConsumerState<UserMaxScreen> createState() => _UserMaxScreenState();
}

class _UserMaxScreenState extends ConsumerState<UserMaxScreen> {
  List<UserMax> _lastMaxes = const [];
  bool _hasLoadedMaxes = false;
  bool _isLoading = true;
  bool _isRefreshing = false;
  Object? _error;
  bool _isOfflineFallback = false;
  DateTime? _savedAt;
  int _loadToken = 0;

  @override
  void initState() {
    super.initState();
    _loadUserMaxes();
  }

  Future<void> _loadUserMaxes({bool isRetry = false}) async {
    final token = ++_loadToken;
    if (mounted) {
      setState(() {
        if (isRetry) {
          _isRefreshing = true;
        }
        if (!_hasLoadedMaxes) {
          _isLoading = true;
        }
        _error = null;
      });
    }

    try {
      final apiClient = ref.read(apiClientProvider);
      await for (final snapshot in apiClient.getSWRWithMeta(
        ApiConfig.getUserMaxesEndpoint(),
        context: 'UserMaxScreen',
        ttlSeconds: 900,
        groups: const [CacheGroups.userMaxes],
        emitExpired: true,
      )) {
        if (!mounted || token != _loadToken) return;
        final maxes = _parseUserMaxList(snapshot.data);
        setState(() {
          _lastMaxes = maxes;
          _hasLoadedMaxes = true;
          _isLoading = false;
          _error = null;
          _isOfflineFallback = snapshot.isOfflineFallback;
          _savedAt = snapshot.savedAt;
        });
      }
    } catch (e) {
      if (!mounted || token != _loadToken) return;
      setState(() {
        if (_hasLoadedMaxes) {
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
    final apiClient = ref.read(apiClientProvider);
    await showInstrumentBottomSheet<void>(
      context: context,
      eyebrow: AppLocalizations.of(context).userMaxAnalysisEyebrow,
      title: AppLocalizations.of(context).userMaxWeakMusclesTitle,
      heightFactor: 0.78,
      builder: (ctx) => _WeakMuscleAnalysisSheet(
        apiClient: apiClient,
        useLlm: true,
      ),
    );
  }

  Future<void> _refresh() => _loadUserMaxes(isRetry: true);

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
      final apiClient = ref.read(apiClientProvider);
      await apiClient.delete(
        ApiConfig.deleteUserMaxEndpoint(max.id.toString()),
        context: 'UserMaxScreen.delete',
      );
      await apiClient.invalidateCacheGroups(const [
        CacheGroups.userMaxes,
        CacheGroups.userMaxAnalysis,
      ]);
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
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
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
                    if (highlight)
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

  Widget _buildGroupedList(
    List<UserMax> data, {
    required double topInset,
    required double bottomInset,
  }) {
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

    final showPill = _isOfflineFallback;
    final itemCount = entries.length + (showPill ? 1 : 0);

    return ListView.separated(
      physics: InstrumentRefreshIndicator.scrollPhysics,
      padding: EdgeInsets.fromLTRB(
        dimensions.pagePadding,
        topInset + dimensions.pagePadding,
        dimensions.pagePadding,
        bottomInset + dimensions.pagePadding + 72,
      ),
      itemCount: itemCount,
      separatorBuilder: (_, __) => SizedBox(height: dimensions.rowGap),
      itemBuilder: (context, index) {
        if (showPill && index == 0) {
          return Align(
            alignment: Alignment.centerLeft,
            child: OfflineSnapshotPill(
              savedAt: _savedAt,
              busy: _isRefreshing,
              onRetry: _refresh,
            ),
          );
        }
        final entry = entries[showPill ? index - 1 : index];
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
              LayoutBuilder(
                builder: (context, constraints) {
                  final textScale = MediaQuery.textScalerOf(context).scale(1.0);
                  final stackHeader =
                      textScale > 1.35 && constraints.maxWidth < 360;
                  final titleWidget = Text(
                    _exerciseTitle(top),
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  );
                  final valueWidget = Column(
                    crossAxisAlignment: stackHeader
                        ? CrossAxisAlignment.start
                        : CrossAxisAlignment.end,
                    children: [
                      Text(
                        AppLocalizations.of(
                          context,
                        ).unitKgValue(top.maxWeight.toString()),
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
                  );

                  if (stackHeader) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        titleWidget,
                        const SizedBox(height: 6),
                        valueWidget,
                      ],
                    );
                  }
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: titleWidget),
                      const SizedBox(width: 8),
                      Flexible(child: valueWidget),
                    ],
                  );
                },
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

  Widget _buildEmptyBody({
    required AppLocalizations l10n,
    required double topInset,
    required double bottomInset,
  }) {
    final dimensions = UiDimensions.of(context);
    return CustomScrollView(
      physics: InstrumentRefreshIndicator.scrollPhysics,
      slivers: [
        if (_isOfflineFallback)
          SliverPadding(
            padding: EdgeInsets.fromLTRB(
              dimensions.pagePadding,
              topInset + dimensions.pagePadding,
              dimensions.pagePadding,
              0,
            ),
            sliver: SliverToBoxAdapter(
              child: Align(
                alignment: Alignment.centerLeft,
                child: OfflineSnapshotPill(
                  savedAt: _savedAt,
                  busy: _isRefreshing,
                  onRetry: _refresh,
                ),
              ),
            ),
          ),
        SliverFillRemaining(
          hasScrollBody: false,
          child: Padding(
            padding: EdgeInsets.only(
              top: _isOfflineFallback ? 0 : topInset,
              bottom: bottomInset,
            ),
            child: EmptyState(
              icon: Icons.fitness_center,
              title: l10n.noMaxesSavedTitle,
              description: l10n.addFirstMaxWeightDescription,
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return AssistantChatHost(
      contextBuilder: _buildChatContext,
      builder: (context, openChat) {
        final l10n = AppLocalizations.of(context);
        final topInset = AmbientScaffoldShell.topContentInset(context);
        final bottomInset = AmbientScaffoldShell.bottomContentInset(context);

        Widget body;
        if (_isLoading && !_hasLoadedMaxes) {
          body = Padding(
            padding: EdgeInsets.only(top: topInset, bottom: bottomInset),
            child: const LoadingIndicator(),
          );
        } else if (_error != null && !_hasLoadedMaxes) {
          body = Padding(
            padding: EdgeInsets.only(top: topInset, bottom: bottomInset),
            child: ErrorMessage(
              message: l10n.failedToLoadData('$_error'),
              onRetry: _refresh,
            ),
          );
        } else if (_lastMaxes.isEmpty) {
          body = _buildEmptyBody(
            l10n: l10n,
            topInset: topInset,
            bottomInset: bottomInset,
          );
        } else {
          body = _buildGroupedList(
            _lastMaxes,
            topInset: topInset,
            bottomInset: bottomInset,
          );
        }

        return AmbientScaffoldShell(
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
            child: body,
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
}

class _WeakMuscleAnalysisSheet extends StatefulWidget {
  final ApiClient apiClient;
  final bool useLlm;

  const _WeakMuscleAnalysisSheet({
    required this.apiClient,
    required this.useLlm,
  });

  @override
  State<_WeakMuscleAnalysisSheet> createState() =>
      _WeakMuscleAnalysisSheetState();
}

class _WeakMuscleAnalysisSheetState extends State<_WeakMuscleAnalysisSheet> {
  Map<String, dynamic>? _data;
  bool _isLoading = true;
  bool _isRefreshing = false;
  Object? _error;
  bool _isOfflineFallback = false;
  DateTime? _savedAt;
  int _loadToken = 0;

  @override
  void initState() {
    super.initState();
    _loadAnalysis();
  }

  Future<void> _loadAnalysis({bool isRetry = false}) async {
    final token = ++_loadToken;
    if (mounted) {
      setState(() {
        if (isRetry) {
          _isRefreshing = true;
        }
        if (_data == null) {
          _isLoading = true;
        }
        _error = null;
      });
    }

    try {
      final endpoint = ApiConfig.getWeakMuscleAnalysisEndpoint(useLlm: false);
      await for (final snapshot in widget.apiClient.getSWRWithMeta(
        endpoint,
        queryParams: {'use_llm': widget.useLlm.toString()},
        context: 'UserMaxScreen.analysis',
        ttlSeconds: 900,
        groups: const [CacheGroups.userMaxAnalysis],
        emitExpired: true,
      )) {
        if (!mounted || token != _loadToken) return;
        final parsed = _parseAnalysisMap(snapshot.data);
        setState(() {
          _data = parsed;
          _isLoading = false;
          _error = null;
          _isOfflineFallback = snapshot.isOfflineFallback;
          _savedAt = snapshot.savedAt;
        });
      }
    } catch (e) {
      if (!mounted || token != _loadToken) return;
      setState(() {
        if (_data != null) {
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

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final data = _data;

    if (_isLoading && data == null) {
      return const LoadingIndicator();
    }
    if (_error != null && data == null) {
      return ErrorMessage(
        message: l10n.userMaxAnalysisError('$_error'),
        onRetry: () => _loadAnalysis(isRetry: true),
      );
    }

    final resolved = data ?? const <String, dynamic>{};
    final weak = (resolved['weak_muscles'] as List?) ?? const [];
    final muscleStrength =
        (resolved['muscle_strength'] as Map?)?.cast<String, dynamic>() ??
        const {};
    final trends =
        (resolved['trend'] as Map?)?.cast<String, dynamic>() ?? const {};
    final anomalies = (resolved['anomalies'] as List?) ?? const [];

    return ListView(
      padding: const EdgeInsets.symmetric(
        horizontal: 16.0,
        vertical: 12.0,
      ),
      children: [
        if (_isOfflineFallback)
          Align(
            alignment: Alignment.centerLeft,
            child: OfflineSnapshotPill(
              savedAt: _savedAt,
              busy: _isRefreshing,
              onRetry: () => _loadAnalysis(isRetry: true),
              margin: const EdgeInsets.only(bottom: 12),
            ),
          ),
        if (resolved['llm_enabled'] == true)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Row(
              children: [
                const Icon(Icons.smart_toy_outlined, size: 18),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    l10n.userMaxLlmEnriched,
                    style: theme.textTheme.labelMedium,
                  ),
                ),
              ],
            ),
          ),
        Text(
          l10n.userMaxTopWeakMuscles,
          style: theme.textTheme.titleMedium,
        ),
        const SizedBox(height: 8),
        if (weak.isEmpty)
          Text(l10n.noData)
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
                style: InstrumentTheme.tabular(
                  theme.textTheme.bodyMedium ?? const TextStyle(),
                ),
              ),
            );
          }),
        const Divider(height: 24),
        Text(
          l10n.userMaxStrengthByMuscle,
          style: theme.textTheme.titleMedium,
        ),
        const SizedBox(height: 8),
        if (muscleStrength.isEmpty)
          Text(l10n.noData)
        else
          ...(muscleStrength.entries.toList()
                ..sort((a, b) => (a.key).compareTo(b.key)))
              .map(
                (e) => Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2.0),
                  child: Row(
                    children: [
                      Expanded(child: Text(e.key)),
                      Text(
                        e.value.toString(),
                        style: InstrumentTheme.tabular(
                          theme.textTheme.bodyMedium ?? const TextStyle(),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
        const Divider(height: 24),
        Text(
          l10n.userMaxTrends,
          style: theme.textTheme.titleMedium,
        ),
        const SizedBox(height: 8),
        if (trends.isEmpty)
          Text(l10n.noData)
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
                style: InstrumentTheme.tabular(
                  theme.textTheme.bodySmall ?? const TextStyle(fontSize: 12),
                ),
              ),
            );
          }),
        const Divider(height: 24),
        Text(
          l10n.userMaxAnomalies,
          style: theme.textTheme.titleMedium,
        ),
        const SizedBox(height: 8),
        Text(
          anomalies.isEmpty ? l10n.userMaxNoneDetected : anomalies.join(', '),
        ),
      ],
    );
  }
}
