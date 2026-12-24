import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:workout_app/config/theme/instrument_theme.dart';
import 'package:workout_app/config/theme/ui_dimensions.dart';
import 'package:workout_app/l10n/app_localizations.dart';
import 'package:workout_app/models/crm_analytics.dart';
import 'package:workout_app/providers/ambient_environment_provider.dart';
import 'package:workout_app/providers/interface_maker_provider.dart';
import 'package:workout_app/screens/subscriptions/paywall_screen.dart';
import 'package:workout_app/services/base_api_service.dart';
import 'package:workout_app/services/service_locator.dart' as sl;
import 'package:workout_app/services/subscriptions_service.dart';
import 'package:workout_app/services/user_analytics_service.dart';
import 'package:workout_app/widgets/ambient_scaffold_shell.dart';
import 'package:workout_app/widgets/assistant_chat_host.dart';
import 'package:workout_app/widgets/instrument_metric_matrix.dart';
import 'package:workout_app/widgets/instrument_refresh_indicator.dart';
import 'package:workout_app/widgets/instrument_surface.dart';
import 'package:workout_app/widgets/plan_analytics_chart.dart';
import 'package:workout_app/widgets/primary_app_bar.dart';

final athleteDetailedAnalyticsProvider =
    FutureProvider.family<AthleteDetailedAnalyticsModel, String>((
      ref,
      athleteId,
    ) async {
      final svc = ref.watch(sl.crmAnalyticsServiceProvider);
      return svc.getAthleteAnalytics(athleteId: athleteId);
    });

final athleteDetailDisplayNameProvider =
    FutureProvider.family<String, String>((ref, athleteId) async {
      final profileService = ref.watch(sl.profileServiceProvider);
      try {
        final profile = await profileService.fetchProfileById(athleteId);
        final displayName = profile.displayName;
        if (displayName != null && displayName.trim().isNotEmpty) {
          return displayName;
        }
      } catch (_) {}
      return athleteId;
    });

class AthleteDetailScreen extends ConsumerWidget {
  final String athleteId;

  const AthleteDetailScreen({super.key, required this.athleteId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.listen<AsyncValue<AthleteDetailedAnalyticsModel>>(
      athleteDetailedAnalyticsProvider(athleteId),
      (previous, next) {
        next.whenOrNull(
          error: (error, _) {
            if (ApiException.extractErrorCode(error) == 'COACH_PRO_REQUIRED') {
              UserAnalyticsService.instance.trackCoachSlotFrozenViewed(
                athleteId: athleteId,
              );
            }
          },
        );
      },
    );
    final asyncData = ref.watch(athleteDetailedAnalyticsProvider(athleteId));
    final displayNameAsync = ref.watch(
      athleteDetailDisplayNameProvider(athleteId),
    );
    final env = ref.watch(activeTrainingEnvironmentProvider(null));
    final instrument = InstrumentTheme.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final dims = UiDimensions.of(context);
    final hairline =
        (theme.brightness == Brightness.dark
                ? instrument.hairlineBorder
                : scheme.outlineVariant)
            .withValues(alpha: 0.65);
    final df = DateFormat('dd.MM.yyyy');

    final headerTitle = displayNameAsync.when(
      data: (name) => name,
      loading: () => 'Athlete',
      error: (_, __) => 'Athlete',
    );

    Future<Map<String, dynamic>> buildChatContext() async {
      final details = asyncData.valueOrNull;
      return <String, dynamic>{
        'v': 1,
        'app': 'WorkoutApp',
        'screen': 'athlete_detail',
        'role': 'coach',
        'timestamp': DateTime.now().toUtc().toIso8601String(),
        'selection': <String, dynamic>{
          'athlete_id': athleteId,
          'athlete_name': headerTitle,
        },
        if (details != null)
          'entities': <String, dynamic>{
            'analytics': {
              'sessions_count': details.sessionsCount,
              'total_volume': details.totalVolume,
              'sessions_per_week': details.sessionsPerWeek,
              'plan_adherence': details.planAdherence,
              'avg_intensity': details.avgIntensity,
              'avg_effort': details.avgEffort,
              'active_plan_name': details.activePlanName,
            },
          },
      };
    }

    return AssistantChatHost(
      initialMessage:
          'Opening assistant from AthleteDetailScreen. Use v1 context to analyze athlete metrics and trends.',
      contextBuilder: buildChatContext,
      builder: (context, openChat) {
        final l10n = AppLocalizations.of(context);
        return AmbientScaffoldShell(
          environment: env,
          appBar: PrimaryAppBar(
            title: headerTitle,
            showBack: true,
            onTitleTap: openChat,
            actions: [
              IconButton(
                icon: const Icon(Icons.refresh),
                tooltip: l10n.refresh,
                onPressed: () {
                  ref.invalidate(athleteDetailedAnalyticsProvider(athleteId));
                },
              ),
            ],
          ),
          body: asyncData.when(
            skipLoadingOnRefresh: true,
            skipLoadingOnReload: true,
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (error, _) {
              final isCoachProRequired =
                  ApiException.extractErrorCode(error) == 'COACH_PRO_REQUIRED';
              if (isCoachProRequired) {
                return Center(
                  child: Padding(
                    padding: EdgeInsets.all(dims.pagePadding),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.lock_outline_rounded,
                          size: 40,
                          color: scheme.primary,
                        ),
                        const SizedBox(height: 12),
                        Text(
                          'CoachPro Required',
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'This athlete slot is in read-only freeze because you have more than 3 active athletes on the Free plan. Renew CoachPro or end extra links to restore CRM access.',
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 16),
                        FilledButton(
                          onPressed: () async {
                            final upgraded = await PaywallScreen.show(
                              context,
                              initialTier: PaywallTier.coachPro,
                              trigger: 'soft_freeze',
                              reasonMessage:
                                  'Renew CoachPro to unlock all active athletes beyond the 3 free slots.',
                            );
                            if (upgraded) {
                              ref.invalidate(
                                athleteDetailedAnalyticsProvider(athleteId),
                              );
                            }
                          },
                          child: const Text('Upgrade to CoachPro'),
                        ),
                      ],
                    ),
                  ),
                );
              }
              return Center(
                child: Padding(
                  padding: EdgeInsets.all(dims.pagePadding),
                  child: Text(
                    l10n.genericErrorWithDetails(error.toString()),
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              );
            },
            data: (details) {
              final cardName = displayNameAsync.when(
                data: (name) => name,
                loading: () => athleteId,
                error: (_, __) => athleteId,
              );
              final adherencePct = details.planAdherence != null
                  ? '${(details.planAdherence! * 100).round()}%'
                  : '—';
              final lastWorkoutText = details.lastWorkoutAt != null
                  ? df.format(details.lastWorkoutAt!.toLocal())
                  : '—';

              return InstrumentRefreshIndicator(
                onRefresh: () async {
                  ref.invalidate(athleteDetailedAnalyticsProvider(athleteId));
                  try {
                    await ref.read(
                      athleteDetailedAnalyticsProvider(athleteId).future,
                    );
                  } catch (_) {}
                },
                child: ListView(
                  physics: InstrumentRefreshIndicator.scrollPhysics,
                  padding: EdgeInsets.fromLTRB(
                    dims.pagePadding,
                    AmbientScaffoldShell.topContentInset(context),
                    dims.pagePadding,
                    AmbientScaffoldShell.bottomContentInset(context),
                  ),
                  children: [
                    InstrumentSurface(
                      tier: GlassTier.hero,
                      accentColor: instrument.workingAura,
                      borderRadius: BorderRadius.circular(22),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Padding(
                            padding: EdgeInsets.fromLTRB(
                              dims.cardPadding,
                              dims.cardPadding,
                              dims.cardPadding,
                              12,
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  (details.activePlanName ??
                                          l10n.coachAthleteTelemetryEyebrow)
                                      .toUpperCase(),
                                  style: InstrumentTheme.microLabel(
                                    context,
                                    color: instrument.workingAura,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  cardName,
                                  style: theme.textTheme.titleLarge?.copyWith(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                if (details.daysSinceLastWorkout != null) ...[
                                  const SizedBox(height: 4),
                                  Text(
                                    l10n.coachLastWorkoutAgo(
                                      lastWorkoutText,
                                      details.daysSinceLastWorkout.toString(),
                                    ),
                                    style: InstrumentTheme.tabular(
                                      (theme.textTheme.bodySmall ??
                                              const TextStyle())
                                          .copyWith(
                                            color: scheme.onSurfaceVariant,
                                          ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                          SizedBox(
                            height: 210,
                            child: _TrendChart(details: details),
                          ),
                          Container(height: 1, color: hairline),
                          Padding(
                            padding: EdgeInsets.all(dims.cardPadding),
                            child: InstrumentMetricMatrix(
                              cells: [
                                InstrumentMetricCellData(
                                  slot: MetricSlot.setsCount,
                                  label: l10n.sessionsUpperLabel,
                                  value: '${details.sessionsCount}',
                                ),
                                InstrumentMetricCellData(
                                  slot: MetricSlot.tonnage,
                                  label: l10n.volumeUpperLabel,
                                  value:
                                      details.totalVolume?.toStringAsFixed(1) ??
                                      '—',
                                  valueColor: instrument.workingAura,
                                ),
                                InstrumentMetricCellData(
                                  slot: MetricSlot.frequencyPerWeek,
                                  label: l10n.sessPerWeekUpperLabel,
                                  value:
                                      details.sessionsPerWeek?.toStringAsFixed(
                                        1,
                                      ) ??
                                      '—',
                                ),
                                InstrumentMetricCellData(
                                  slot: MetricSlot.density,
                                  label: l10n.planPercentUpperLabel,
                                  value: adherencePct,
                                  valueColor: (details.planAdherence ?? 0) >= 0.8
                                      ? instrument.successColor
                                      : null,
                                ),
                              ],
                            ),
                          ),
                          Container(height: 1, color: hairline),
                          Padding(
                            padding: EdgeInsets.all(dims.cardPadding),
                            child: InstrumentMetricMatrix(
                              cells: [
                                InstrumentMetricCellData(
                                  slot: MetricSlot.peakIntensity,
                                  label: l10n.intensityUpperLabel,
                                  value:
                                      details.avgIntensity?.toStringAsFixed(1) ??
                                      '—',
                                ),
                                InstrumentMetricCellData(
                                  slot: MetricSlot.avgRpe,
                                  label: l10n.avgRpeUpperLabel,
                                  value:
                                      details.avgEffort?.toStringAsFixed(1) ??
                                      '—',
                                  valueColor: instrument.colorForRpe(
                                    details.avgEffort,
                                    scheme,
                                  ),
                                ),
                                InstrumentMetricCellData(
                                  slot: MetricSlot.durationWeeks,
                                  label: l10n.lastDayUpperLabel,
                                  value: lastWorkoutText,
                                ),
                                InstrumentMetricCellData(
                                  slot: MetricSlot.kpsh,
                                  label: l10n.daysGapUpperLabel,
                                  value: details.daysSinceLastWorkout != null
                                      ? '${details.daysSinceLastWorkout}d'
                                      : '—',
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (details.effortDistribution != null &&
                        details.effortDistribution!.isNotEmpty) ...[
                      const SizedBox(height: 14),
                      InstrumentSurface(
                        tier: GlassTier.card,
                        borderRadius: BorderRadius.circular(22),
                        padding: EdgeInsets.all(dims.cardPadding),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              l10n.coachEffortSpectrumEyebrow,
                              style: InstrumentTheme.microLabel(context),
                            ),
                            const SizedBox(height: 10),
                            SizedBox(
                              height: 140,
                              child: _RpeMiniChart(
                                distribution: details.effortDistribution,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    if (details.trend.isNotEmpty) ...[
                      const SizedBox(height: 14),
                      InstrumentSurface(
                        tier: GlassTier.card,
                        enableTilt: false,
                        borderRadius: BorderRadius.circular(22),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Padding(
                              padding: EdgeInsets.fromLTRB(
                                dims.cardPadding,
                                dims.cardPadding,
                                dims.cardPadding,
                                10,
                              ),
                              child: Text(
                                l10n.coachWeeklyBreakdownEyebrow,
                                style: InstrumentTheme.microLabel(context),
                              ),
                            ),
                            for (var i = 0; i < details.trend.length; i++) ...[
                              Container(height: 1, color: hairline),
                              Padding(
                                padding: EdgeInsets.symmetric(
                                  horizontal: dims.cardPadding,
                                  vertical: 12,
                                ),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            df.format(
                                              details.trend[i].periodStart,
                                            ),
                                            style: InstrumentTheme.tabular(
                                              (theme.textTheme.titleSmall ??
                                                      const TextStyle())
                                                  .copyWith(
                                                    fontWeight: FontWeight.w600,
                                                  ),
                                            ),
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            l10n.coachSessionsCountLabel(
                                              details.trend[i].sessionsCount
                                                  .toString(),
                                            ),
                                            style: InstrumentTheme.tabular(
                                              (theme.textTheme.bodySmall ??
                                                      const TextStyle())
                                                  .copyWith(
                                                    color:
                                                        scheme.onSurfaceVariant,
                                                  ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Text(
                                      l10n.coachVolumeShortLabel(
                                        details.trend[i].totalVolume
                                            .toStringAsFixed(1),
                                      ),
                                      style: InstrumentTheme.tabular(
                                        (theme.textTheme.labelLarge ??
                                                const TextStyle())
                                            .copyWith(
                                              color: instrument.workingAura,
                                              fontWeight: FontWeight.w700,
                                            ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              );
            },
          ),
        );
      },
    );
  }
}

class _TrendChart extends StatelessWidget {
  final AthleteDetailedAnalyticsModel details;

  const _TrendChart({required this.details});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    if (details.trend.isEmpty) {
      return Center(
        child: Text(
          l10n.coachNoTrendData,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      );
    }

    final df = DateFormat('dd.MM');
    final points = <PlanAnalyticsPoint>[];
    for (var i = 0; i < details.trend.length; i++) {
      final t = details.trend[i];
      points.add(
        PlanAnalyticsPoint(
          order: i,
          label: df.format(t.periodStart),
          values: {
            'total_volume': t.totalVolume,
            'sessions_count': t.sessionsCount.toDouble(),
          },
        ),
      );
    }

    return PlanAnalyticsChart(
      points: points,
      metricX: 'total_volume',
      metricY: 'total_volume',
      bottomLabelModulo: 2,
      emptyText: l10n.coachNoTrendData,
    );
  }
}

class _RpeMiniChart extends StatelessWidget {
  final Map<String, double>? distribution;

  const _RpeMiniChart({required this.distribution});

  @override
  Widget build(BuildContext context) {
    final data = distribution;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final instrument = InstrumentTheme.of(context);
    if (data == null || data.isEmpty) {
      return Text(
        AppLocalizations.of(context).coachNoRpeData,
        style: theme.textTheme.bodySmall?.copyWith(
          color: scheme.onSurfaceVariant,
        ),
      );
    }

    final entries =
        data.entries
            .map((e) => MapEntry(int.tryParse(e.key) ?? 0, e.value))
            .where((e) => e.key > 0)
            .toList()
          ..sort((a, b) => a.key.compareTo(b.key));

    final barGroups = <BarChartGroupData>[];
    for (var i = 0; i < entries.length; i++) {
      final rpe = entries[i].key.toDouble();
      barGroups.add(
        BarChartGroupData(
          x: entries[i].key,
          barRods: [
            BarChartRodData(
              toY: entries[i].value * 100,
              color: instrument.colorForRpe(rpe, scheme),
              width: 8,
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(4),
              ),
            ),
          ],
        ),
      );
    }

    return BarChart(
      BarChartData(
        barTouchData: BarTouchData(enabled: false),
        titlesData: FlTitlesData(
          leftTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 36,
              interval: 25,
              getTitlesWidget: (value, meta) => Text(
                '${value.toInt()}%',
                style: InstrumentTheme.tabular(
                  TextStyle(fontSize: 10, color: scheme.onSurfaceVariant),
                ),
              ),
            ),
          ),
          rightTitles: const AxisTitles(
            sideTitles: SideTitles(showTitles: false),
          ),
          topTitles: const AxisTitles(
            sideTitles: SideTitles(showTitles: false),
          ),
          bottomTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 22,
              getTitlesWidget: (value, meta) => Text(
                value.toInt().toString(),
                style: InstrumentTheme.tabular(
                  TextStyle(fontSize: 10, color: scheme.onSurfaceVariant),
                ),
              ),
            ),
          ),
        ),
        gridData: FlGridData(show: false),
        borderData: FlBorderData(show: false),
        barGroups: barGroups,
      ),
    );
  }
}
