import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:workout_app/config/theme/instrument_theme.dart';
import 'package:workout_app/config/theme/ui_dimensions.dart';
import 'package:workout_app/l10n/app_localizations.dart';
import 'package:workout_app/models/user_stats.dart';
import 'package:workout_app/models/workout_session.dart';
import 'package:workout_app/providers/interface_maker_provider.dart';
import 'package:workout_app/widgets/activity_heatmap.dart';
import 'package:workout_app/widgets/instrument_metric_matrix.dart';
import 'package:workout_app/widgets/instrument_surface.dart';

class ProfileStatsRow extends StatelessWidget {
  final UserStats stats;
  final EdgeInsetsGeometry? padding;

  const ProfileStatsRow({
    super.key,
    required this.stats,
    this.padding,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final instrument = InstrumentTheme.of(context);
    final dims = UiDimensions.of(context);

    return Padding(
      padding: padding ?? EdgeInsets.symmetric(horizontal: dims.pagePadding),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: InstrumentSurface(
            tier: GlassTier.card,
            borderRadius: BorderRadius.circular(20),
            padding: EdgeInsets.all(dims.cardPadding),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'PROFILE TELEMETRY',
                  style: InstrumentTheme.microLabel(context),
                ),
                const SizedBox(height: 10),
                InstrumentMetricMatrix(
                  cells: [
                    InstrumentMetricCellData(
                      slot: MetricSlot.setsCount,
                      label: l10n.statsTotalWorkouts.toUpperCase(),
                      value: '${stats.totalWorkouts}',
                      valueColor: instrument.workingAura,
                    ),
                    InstrumentMetricCellData(
                      slot: MetricSlot.tonnage,
                      label: l10n.statsVolumeKg.toUpperCase(),
                      value: stats.totalVolume.toStringAsFixed(0),
                    ),
                    InstrumentMetricCellData(
                      slot: MetricSlot.frequencyPerWeek,
                      label: l10n.statsActiveDays.toUpperCase(),
                      value: '${stats.activeDays}',
                      valueColor: instrument.successColor,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class ProfileActivitySection extends StatelessWidget {
  final UserStats stats;
  final EdgeInsetsGeometry? padding;

  const ProfileActivitySection({
    super.key,
    required this.stats,
    this.padding,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final dims = UiDimensions.of(context);

    return Padding(
      padding: padding ?? EdgeInsets.symmetric(horizontal: dims.pagePadding),
      child: InstrumentSurface(
        tier: GlassTier.card,
        borderRadius: BorderRadius.circular(22),
        padding: EdgeInsets.all(dims.cardPadding),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              l10n.activityTitle,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
                color: scheme.onSurface,
              ),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 12,
              runSpacing: 4,
              alignment: WrapAlignment.spaceBetween,
              children: [
                Text(
                  l10n.lastWeeks(stats.weeks),
                  style: InstrumentTheme.tabular(
                    (theme.textTheme.bodySmall ?? const TextStyle()).copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
                Text(
                  l10n.maxKgPerDay(stats.maxDayVolume.toStringAsFixed(0)),
                  style: InstrumentTheme.tabular(
                    (theme.textTheme.bodySmall ?? const TextStyle()).copyWith(
                      color: scheme.onSurfaceVariant,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            ActivityHeatmap(
              activityMap: stats.activityMap,
              maxVolume: stats.maxDayVolume,
              weeks: stats.weeks,
            ),
          ],
        ),
      ),
    );
  }
}

class ProfileCompletedWorkoutsSection extends StatelessWidget {
  final List<WorkoutSession> sessions;
  final EdgeInsetsGeometry? padding;
  final void Function(WorkoutSession session)? onSessionTap;

  const ProfileCompletedWorkoutsSection({
    super.key,
    required this.sessions,
    this.padding,
    this.onSessionTap,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final instrument = InstrumentTheme.of(context);
    final dims = UiDimensions.of(context);

    return Padding(
      padding: padding ?? EdgeInsets.symmetric(horizontal: dims.pagePadding),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.calendar_today,
                color: instrument.workingAura,
                size: 20,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  l10n.completedWorkoutsTitle,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: scheme.onSurface,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (sessions.isEmpty)
            InstrumentSurface(
              tier: GlassTier.card,
              borderRadius: BorderRadius.circular(18),
              padding: EdgeInsets.all(dims.cardPadding),
              child: Text(
                l10n.noCompletedWorkoutsYet,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            )
          else
            Column(
              children: sessions
                  .map((s) => _WorkoutCard(session: s, onTap: onSessionTap))
                  .toList(),
            ),
        ],
      ),
    );
  }
}

class _WorkoutCard extends StatelessWidget {
  final WorkoutSession session;
  final void Function(WorkoutSession session)? onTap;

  const _WorkoutCard({required this.session, this.onTap});

  @override
  Widget build(BuildContext context) {
    final dateFormat = DateFormat('MMM dd');
    final workoutCode = 'WO${session.workoutId}';
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final instrument = InstrumentTheme.of(context);

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: InstrumentSurface(
        tier: GlassTier.card,
        borderRadius: BorderRadius.circular(18),
        onTap: onTap != null ? () => onTap!(session) : null,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 52),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            child: Row(
              children: [
                Text(
                  workoutCode,
                  style: InstrumentTheme.tabular(
                    InstrumentTheme.microLabel(
                      context,
                      color: instrument.workingAura,
                    ),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Text(
                    dateFormat.format(session.startedAt),
                    style: InstrumentTheme.tabular(
                      (theme.textTheme.bodyMedium ?? const TextStyle())
                          .copyWith(
                            color: scheme.onSurface,
                            fontWeight: FontWeight.w600,
                          ),
                    ),
                  ),
                ),
                Icon(
                  Icons.check_circle,
                  color: instrument.successColor,
                  size: 20,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
