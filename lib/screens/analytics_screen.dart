import 'dart:async';

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:table_calendar/table_calendar.dart';
import 'package:workout_app/config/api_config.dart';
import 'package:workout_app/config/cache_groups.dart';
import 'package:workout_app/config/theme/instrument_motion.dart';
import 'package:workout_app/config/theme/instrument_theme.dart';
import 'package:workout_app/config/theme/ui_dimensions.dart';
import 'package:workout_app/l10n/app_localizations.dart';
import 'package:workout_app/models/applied_calendar_plan.dart';
import 'package:workout_app/services/api_client.dart';
import 'package:workout_app/services/instrument_haptics.dart';
import 'package:workout_app/services/service_locator.dart';
import 'package:workout_app/widgets/ambient_scaffold_shell.dart';
import 'package:workout_app/widgets/assistant_chat_host.dart';
import 'package:workout_app/widgets/error_message.dart';
import 'package:workout_app/widgets/instrument_modal.dart';
import 'package:workout_app/widgets/instrument_refresh_indicator.dart';
import 'package:workout_app/widgets/instrument_surface.dart';
import 'package:workout_app/widgets/loading_indicator.dart';
import 'package:workout_app/widgets/offline_snapshot_pill.dart';
import 'package:workout_app/widgets/primary_app_bar.dart';

/// Analysis Mode screen implementing Chart-First Surface, collapsed Date Range bar,
/// reactive Data Point Picker chips, and Honest Discrete `fl_chart` charts.
class AnalyticsScreen extends ConsumerStatefulWidget {
  const AnalyticsScreen({super.key});

  @override
  ConsumerState<AnalyticsScreen> createState() => _AnalyticsScreenState();
}

class _AnalyticsScreenState extends ConsumerState<AnalyticsScreen> {
  DateTime _focusedDay = DateTime.now();
  DateTime? _rangeStart;
  DateTime? _rangeEnd;
  RangeSelectionMode _rangeSelectionMode = RangeSelectionMode.toggledOn;
  bool _datePickerExpanded = false;

  final List<String> _metrics = const [
    'volume',
    'effort',
    'kpsh',
    'reps',
    '1rm',
  ];
  String _metricX = 'volume';
  String _metricY = 'volume';

  StreamSubscription<SwrSnapshot<dynamic>>? _planSub;
  StreamSubscription<SwrSnapshot<Map<String, dynamic>>>? _metricsSub;
  Completer<void>? _planCompleter;
  int _planRequestToken = 0;
  int _metricsRequestToken = 0;

  bool _loadingPlan = true;
  bool _loading = false;
  bool _isOfflineFallback = false;
  DateTime? _savedAt;
  String? _error;
  int? _planId;
  String? _planName;

  Map<String, dynamic>? _data;
  String? _dataFilterKey;

  @override
  void initState() {
    super.initState();
    _loadActivePlan();
  }

  @override
  void dispose() {
    _planRequestToken++;
    _metricsRequestToken++;
    final prevPlanCompleter = _planCompleter;
    _planCompleter = null;
    if (prevPlanCompleter != null && !prevPlanCompleter.isCompleted) {
      prevPlanCompleter.complete();
    }
    final prevPlanSub = _planSub;
    _planSub = null;
    if (prevPlanSub != null) {
      unawaited(prevPlanSub.cancel());
    }
    final prevMetricsSub = _metricsSub;
    _metricsSub = null;
    if (prevMetricsSub != null) {
      unawaited(prevMetricsSub.cancel());
    }
    super.dispose();
  }

  String _metricsFilterKey() {
    return '$_planId|$_metricX|$_metricY|'
        '${_rangeStart?.toIso8601String() ?? ''}|'
        '${_rangeEnd?.toIso8601String() ?? ''}';
  }

  void _cancelMetricsSub() {
    _metricsRequestToken++;
    final prevSub = _metricsSub;
    _metricsSub = null;
    if (prevSub != null) {
      unawaited(prevSub.cancel());
    }
  }

  Future<void> _loadActivePlan({bool forceMetricsFetch = false}) {
    final prevSub = _planSub;
    _planSub = null;
    if (prevSub != null) {
      unawaited(prevSub.cancel());
    }
    final prevCompleter = _planCompleter;
    _planCompleter = null;
    if (prevCompleter != null && !prevCompleter.isCompleted) {
      prevCompleter.complete();
    }

    final token = ++_planRequestToken;
    final completer = Completer<void>();
    _planCompleter = completer;
    void finish() {
      if (!completer.isCompleted) {
        completer.complete();
      }
      if (identical(_planCompleter, completer)) {
        _planCompleter = null;
      }
    }

    setState(() {
      if (_planId == null) {
        _loadingPlan = true;
        _error = null;
      }
    });

    var fetchedForLoad = false;
    final apiClient = ref.read(apiClientProvider);
    _planSub = apiClient
        .getSWRWithMeta(
          ApiConfig.getActivePlanEndpoint,
          context: 'PlanService.getActivePlanSWR',
          ttlSeconds: 60,
          groups: const [CacheGroups.plansActive],
          skipNetworkIfFresh: false,
          timeout: const Duration(seconds: 30),
        )
        .listen(
          (snapshot) {
            if (!mounted || token != _planRequestToken) return;
            final raw = snapshot.data;
            final ap = raw is Map<String, dynamic>
                ? AppliedCalendarPlan.fromJson(raw)
                : null;
            final prevPlanId = _planId;
            final nextPlanId = ap?.id;
            setState(() {
              _planId = nextPlanId;
              _planName = ap?.calendarPlan.name;
              _loadingPlan = false;
              _error = null;
              if (nextPlanId == null) {
                _data = null;
                _dataFilterKey = null;
                _loading = false;
                _isOfflineFallback = false;
                _savedAt = null;
              }
            });
            if (nextPlanId == null) {
              _cancelMetricsSub();
            } else if (nextPlanId != prevPlanId ||
                (forceMetricsFetch && !fetchedForLoad)) {
              fetchedForLoad = true;
              unawaited(_fetch());
            }
          },
          onError: (Object _) {
            if (!mounted || token != _planRequestToken) {
              finish();
              return;
            }
            setState(() {
              _loadingPlan = false;
              if (_planId == null) {
                _error = AppLocalizations.of(context).errorLoadingActivePlan;
              }
            });
            finish();
          },
          onDone: () {
            if (mounted && token == _planRequestToken && _loadingPlan) {
              setState(() => _loadingPlan = false);
            }
            finish();
          },
        );

    return completer.future;
  }

  Future<Map<String, dynamic>> _buildChatContext() async {
    final nowIso = DateTime.now().toUtc().toIso8601String();
    return <String, dynamic>{
      'v': 1,
      'app': 'WorkoutApp',
      'screen': 'analytics',
      'role': 'athlete',
      'metric_x': _metricX,
      'metric_y': _metricY,
      'date_from': _rangeStart?.toIso8601String(),
      'date_to': _rangeEnd?.toIso8601String(),
      'timestamp': nowIso,
      'entities': <String, dynamic>{
        'active_plan': _planId != null
            ? {'id': _planId, 'name': _planName}
            : null,
      },
    };
  }

  Future<void> _fetch() async {
    if (_planId == null) {
      setState(() {
        _loading = false;
        _error = AppLocalizations.of(context).activePlanNotFound;
      });
      return;
    }

    final prevSub = _metricsSub;
    _metricsSub = null;
    if (prevSub != null) {
      unawaited(prevSub.cancel());
    }
    if (!mounted) return;

    final token = ++_metricsRequestToken;
    final filterKey = _metricsFilterKey();
    final sameFilter = _dataFilterKey == filterKey;

    setState(() {
      _loading = true;
      _error = null;
      if (!sameFilter) {
        _data = null;
        _dataFilterKey = null;
        _isOfflineFallback = false;
        _savedAt = null;
      }
    });

    final svc = ref.read(analyticsServiceProvider);
    _metricsSub = svc
        .fetchMetricsSWRWithMeta(
          planId: _planId!,
          metricX: _metricX,
          metricY: _metricY,
          dateFrom: _rangeStart,
          dateTo: _rangeEnd,
        )
        .listen(
          (snapshot) {
            if (!mounted || token != _metricsRequestToken) return;
            setState(() {
              _data = snapshot.data;
              _dataFilterKey = filterKey;
              _loading = false;
              _error = null;
              _isOfflineFallback = snapshot.isOfflineFallback;
              _savedAt = snapshot.savedAt;
            });
          },
          onError: (Object _) {
            if (!mounted || token != _metricsRequestToken) return;
            setState(() {
              _loading = false;
              if (_data == null) {
                _error = AppLocalizations.of(context).errorLoadingData;
              }
            });
          },
          onDone: () {
            if (!mounted || token != _metricsRequestToken) return;
            if (_loading) {
              setState(() => _loading = false);
            }
          },
        );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final locale = Localizations.localeOf(context).languageCode;
    final df = DateFormat('dd.MM.yyyy', locale);

    return AssistantChatHost(
      contextBuilder: _buildChatContext,
      builder: (context, openChat) {
        return AmbientScaffoldShell(
          appBar: PrimaryAppBar(
            title: l10n.analyticsPlanTitle(_planName ?? ''),
            onTitleTap: openChat,
          ),
          body: InstrumentRefreshIndicator(
            onRefresh: () => _loadActivePlan(forceMetricsFetch: true),
            child: _buildBody(l10n, locale, df),
          ),
        );
      },
    );
  }

  Widget _buildBody(AppLocalizations l10n, String locale, DateFormat df) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final dimensions = UiDimensions.of(context);

    if (_loadingPlan && _planId == null) {
      return Padding(
        padding: EdgeInsets.only(
          top: AmbientScaffoldShell.topContentInset(context),
          bottom: AmbientScaffoldShell.bottomContentInset(context),
        ),
        child: const LoadingIndicator(),
      );
    }

    if (_error != null && _planId == null) {
      return Padding(
        padding: EdgeInsets.only(
          top: AmbientScaffoldShell.topContentInset(context),
          bottom: AmbientScaffoldShell.bottomContentInset(context),
        ),
        child: ErrorMessage(message: _error!, onRetry: _loadActivePlan),
      );
    }

    final rangeLabel = (_rangeStart != null && _rangeEnd != null)
        ? '${df.format(_rangeStart!)} — ${df.format(_rangeEnd!)}'
        : (_rangeStart != null
              ? '${df.format(_rangeStart!)} — …'
              : l10n.allSessionsLabel);

    final isTrendMode = _metricX == _metricY;

    return CustomScrollView(
      physics: InstrumentRefreshIndicator.scrollPhysics,
      slivers: [
        SliverPadding(
          padding: EdgeInsets.fromLTRB(
            dimensions.pagePadding,
            AmbientScaffoldShell.topContentInset(context),
            dimensions.pagePadding,
            AmbientScaffoldShell.bottomContentInset(context),
          ),
          sliver: SliverList.list(
            children: [
          if (_isOfflineFallback) ...[
            Align(
              alignment: Alignment.centerLeft,
              child: OfflineSnapshotPill(
                savedAt: _savedAt,
                onRetry: _fetch,
                busy: _loading,
              ),
            ),
            SizedBox(height: dimensions.rowGap),
          ],
          InstrumentSurface(
            tier: GlassTier.card,
            padding: EdgeInsets.all(dimensions.cardPadding),
            borderRadius: const BorderRadius.all(Radius.circular(18)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: colors.surfaceContainerHigh.withValues(
                          alpha: 0.55,
                        ),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(
                        Icons.date_range_outlined,
                        color: colors.primary,
                        size: 18,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            AppLocalizations.of(context).analyticsDateRangeEyebrow,
                            style: InstrumentTheme.microLabel(context),
                          ),
                          const SizedBox(height: 1),
                          Text(
                            rangeLabel,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: InstrumentTheme.tabular(
                              theme.textTheme.bodyMedium?.copyWith(
                                    fontWeight: FontWeight.w700,
                                  ) ??
                                  const TextStyle(fontWeight: FontWeight.w700),
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (_rangeStart != null || _rangeEnd != null)
                      SizedBox(
                        width: 48,
                        height: 48,
                        child: IconButton(
                          tooltip: l10n.resetDatesTooltip,
                          style: IconButton.styleFrom(
                            minimumSize: const Size(48, 48),
                            tapTargetSize: MaterialTapTargetSize.padded,
                          ),
                          onPressed: () {
                            setState(() {
                              _rangeStart = null;
                              _rangeEnd = null;
                            });
                            _fetch();
                          },
                          icon: const Icon(Icons.close, size: 18),
                        ),
                      ),
                    SizedBox(
                      width: 48,
                      height: 48,
                      child: IconButton(
                        tooltip: _datePickerExpanded
                            ? l10n.collapseCalendarTooltip
                            : l10n.selectDateRangeTooltip,
                        style: IconButton.styleFrom(
                          minimumSize: const Size(48, 48),
                          tapTargetSize: MaterialTapTargetSize.padded,
                        ),
                        onPressed: () => setState(
                          () => _datePickerExpanded = !_datePickerExpanded,
                        ),
                        icon: AnimatedRotation(
                          duration: InstrumentMotion.effectiveDuration(
                            context,
                            InstrumentMotion.snappyDuration,
                          ),
                          curve: InstrumentMotion.snappyClampedCurve,
                          turns: _datePickerExpanded ? 0.5 : 0,
                          child: const Icon(Icons.keyboard_arrow_down_rounded),
                        ),
                      ),
                    ),
                  ],
                ),
                Builder(
                  builder: (context) {
                    final calendarChild = _datePickerExpanded
                        ? Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: TableCalendar<dynamic>(
                              firstDay: DateTime.utc(2020, 1, 1),
                              lastDay: DateTime.utc(2100, 12, 31),
                              focusedDay: _focusedDay,
                              calendarFormat: CalendarFormat.month,
                              availableCalendarFormats: {
                                CalendarFormat.month: l10n.calendarMonthLabel,
                              },
                              headerStyle: const HeaderStyle(
                                formatButtonVisible: false,
                                titleCentered: true,
                              ),
                              locale: locale,
                              rangeSelectionMode: _rangeSelectionMode,
                              rangeStartDay: _rangeStart,
                              rangeEndDay: _rangeEnd,
                              onRangeSelected: (start, end, focusedDay) {
                                setState(() {
                                  _focusedDay = focusedDay;
                                  _rangeStart = start;
                                  _rangeEnd = end;
                                  _rangeSelectionMode =
                                      RangeSelectionMode.toggledOn;
                                });
                                if (start != null && end != null) {
                                  _fetch();
                                }
                              },
                              onPageChanged: (fd) => _focusedDay = fd,
                            ),
                          )
                        : const SizedBox.shrink();
                    if (MediaQuery.disableAnimationsOf(context)) {
                      return calendarChild;
                    }
                    return AnimatedSize(
                      duration: InstrumentMotion.routeDuration,
                      curve: InstrumentMotion.routeCurve,
                      alignment: Alignment.topCenter,
                      child: calendarChild,
                    );
                  },
                ),
              ],
            ),
          ),
          SizedBox(height: dimensions.sectionGap),
          InstrumentSurface(
            tier: GlassTier.hero,
            padding: EdgeInsets.all(dimensions.cardPadding),
            borderRadius: const BorderRadius.all(Radius.circular(20)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        isTrendMode
                            ? l10n.primaryMetricTrendHeader
                            : '${l10n.axisY} vs ${l10n.axisX}',
                        style: InstrumentTheme.microLabel(context),
                      ),
                    ),
                    SizedBox(
                      width: 48,
                      height: 48,
                      child: IconButton(
                        tooltip: l10n.showChart,
                        style: IconButton.styleFrom(
                          minimumSize: const Size(48, 48),
                          tapTargetSize: MaterialTapTargetSize.padded,
                        ),
                        onPressed: _loading ? null : _fetch,
                        icon: Icon(
                          Icons.refresh_rounded,
                          size: 20,
                          color: colors.primary,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final m in _metrics)
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: _buildMetricPillChip(
                            label: _metricLabel(m),
                            selected: _metricY == m,
                            onSelected: () {
                              setState(() {
                                if (isTrendMode) {
                                  _metricX = m;
                                }
                                _metricY = m;
                              });
                              _fetch();
                            },
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  l10n.analyticsAxisTimelineSuffix(l10n.axisX),
                  style: InstrumentTheme.microLabel(context),
                ),
                const SizedBox(height: 6),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: _buildMetricPillChip(
                          label: l10n.trendLabel,
                          selected: _metricX == _metricY,
                          onSelected: () {
                            setState(() => _metricX = _metricY);
                            _fetch();
                          },
                        ),
                      ),
                      for (final m in _metrics)
                        if (m != _metricY)
                          Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: _buildMetricPillChip(
                              label: _metricLabel(m),
                              selected: _metricX == m,
                              onSelected: () {
                                setState(() => _metricX = m);
                                _fetch();
                              },
                            ),
                          ),
                    ],
                  ),
                ),
                SizedBox(height: dimensions.sectionGap),
                if (_loading && _data == null)
                  const SizedBox(height: 280, child: LoadingIndicator())
                else if (_error != null && _data == null)
                  ErrorMessage(message: _error!, onRetry: _fetch)
                else if (_data == null)
                  SizedBox(
                    height: 220,
                    child: Center(
                      child: Text(
                        l10n.selectRangeAndMetrics,
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ),
                  )
                else
                  Container(
                    height: 340,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: colors.surfaceContainerLowest.withValues(
                        alpha: 0.35,
                      ),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: _buildChartArea(),
                  ),
              ],
            ),
          ),
            ],
          ),
        ),
      ],
    );
  }

  /// Borderless obsidian/ice styled metric pill selector.
  Widget _buildMetricPillChip({
    required String label,
    required bool selected,
    required VoidCallback onSelected,
  }) {
    return InstrumentSelectablePill(
      label: label,
      selected: selected,
      bordered: false,
      onTap: onSelected,
    );
  }

  String _metricLabel(String m) {
    final l10n = AppLocalizations.of(context);
    switch (m) {
      case 'volume':
        return l10n.metricVolumeKg;
      case 'effort':
        return l10n.metricEffortRpe;
      case 'kpsh':
        return l10n.metricKpsh;
      case 'reps':
        return l10n.metricReps;
      case '1rm':
        return l10n.metricOneRm;
      default:
        return m;
    }
  }

  Widget _buildChartArea() {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final locale = Localizations.localeOf(context).languageCode;
    if (_data == null) {
      return Center(child: Text(l10n.selectRangeAndMetrics));
    }
    final items = List<Map<String, dynamic>>.from(_data!["items"] ?? const []);
    final oneRm = List<Map<String, dynamic>>.from(_data!["one_rm"] ?? const []);
    final mx = _metricX;
    final my = _metricY;

    final axisStyle = InstrumentTheme.tabular(
      theme.textTheme.labelSmall?.copyWith(
            fontSize: 11,
            color: scheme.onSurfaceVariant,
          ) ??
          TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
    );

    if (mx == my) {
      final is1rm = mx == '1rm';
      final points = <FlSpot>[];
      final List<DateTime> dates = [];
      final Map<String, double> dayValues = {};

      if (is1rm) {
        for (final e in oneRm) {
          final dstr = e['date'] as String?;
          final v = (e['value'] as num?)?.toDouble();
          if (dstr == null || v == null || !v.isFinite) continue;
          dayValues[dstr] = v;
        }
      } else {
        for (final it in items) {
          final dstr = it['date'] as String?;
          if (dstr == null) continue;
          final val = (it['values']?[mx] as num?)?.toDouble();
          if (val == null || !val.isFinite) continue;
          dayValues[dstr] = val;
        }
      }

      final sorted = dayValues.entries.toList()
        ..sort((a, b) => a.key.compareTo(b.key));
      for (var i = 0; i < sorted.length; i++) {
        dates.add(DateTime.parse(sorted[i].key));
        points.add(FlSpot(i.toDouble(), sorted[i].value));
      }
      if (points.isEmpty) {
        return Center(child: Text(l10n.noDataForSelectedMetrics));
      }
      return LineChart(
        LineChartData(
          gridData: FlGridData(
            show: true,
            drawVerticalLine: false,
            getDrawingHorizontalLine: (_) => FlLine(
              color: scheme.outlineVariant.withValues(alpha: 0.3),
              strokeWidth: 1,
            ),
          ),
          borderData: FlBorderData(show: false),
          titlesData: FlTitlesData(
            bottomTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 24,
                interval: 1,
                getTitlesWidget: (value, meta) {
                  final idx = value.toInt();
                  if (idx < 0 || idx >= dates.length) return const SizedBox();
                  final step = dates.length > 6 ? (dates.length / 6).ceil() : 1;
                  if (idx % step != 0) return const SizedBox();
                  final d = dates[idx];
                  return SideTitleWidget(
                    meta: meta,
                    child: Text(
                      DateFormat('dd.MM', locale).format(d),
                      style: axisStyle,
                    ),
                  );
                },
              ),
            ),
            leftTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 46,
                getTitlesWidget: (value, meta) => SideTitleWidget(
                  meta: meta,
                  child: Text(value.toStringAsFixed(0), style: axisStyle),
                ),
              ),
            ),
            topTitles: const AxisTitles(
              sideTitles: SideTitles(showTitles: false),
            ),
            rightTitles: const AxisTitles(
              sideTitles: SideTitles(showTitles: false),
            ),
          ),
          lineTouchData: LineTouchData(
            touchCallback: (FlTouchEvent event, LineTouchResponse? response) {
              final spots = response?.lineBarSpots;
              if (spots == null || spots.isEmpty || event is FlPanEndEvent || event is FlTapUpEvent || event is FlPointerExitEvent) {
                InstrumentHaptics.instance.clearChartSpot();
                return;
              }
              final spot = spots.first;
              double yMin = points.first.y;
              double yMax = points.first.y;
              for (final p in points) {
                if (p.y < yMin) yMin = p.y;
                if (p.y > yMax) yMax = p.y;
              }
              final span = yMax - yMin;
              final norm = span > 0 ? ((spot.y - yMin) / span).clamp(0.0, 1.0) : 0.5;
              InstrumentHaptics.instance.chartSpotCrossed(
                spotKey: 'analytics:${spot.barIndex}:${spot.spotIndex}',
                normalizedValue: norm,
              );
            },
            touchTooltipData: LineTouchTooltipData(
              getTooltipColor: (_) => scheme.inverseSurface,
              getTooltipItems: (touchedSpots) {
                return touchedSpots.map((spot) {
                  final idx = spot.x.toInt();
                  final dateLabel = (idx >= 0 && idx < dates.length)
                      ? DateFormat('dd.MM', locale).format(dates[idx])
                      : '';
                  return LineTooltipItem(
                    '$dateLabel: ${spot.y.toStringAsFixed(1)}',
                    InstrumentTheme.tabular(
                      TextStyle(
                        color: scheme.onInverseSurface,
                        fontWeight: FontWeight.w500,
                        fontSize: 12,
                      ),
                    ),
                  );
                }).toList();
              },
            ),
          ),
          lineBarsData: [
            LineChartBarData(
              spots: points,
              isCurved: false,
              barWidth: 2.5,
              color: scheme.primary,
              dotData: FlDotData(
                show: true,
                getDotPainter: (_, _, _, _) => FlDotCirclePainter(
                  radius: 4.0,
                  color: scheme.primary,
                  strokeColor: scheme.surfaceContainerLowest,
                  strokeWidth: 1.5,
                ),
              ),
              belowBarData: BarAreaData(
                show: true,
                color: scheme.primary.withValues(alpha: 0.08),
              ),
            ),
          ],
        ),
      );
    }

    final scatters = <ScatterSpot>[];
    for (final it in items) {
      final vx = (it['values']?[mx] as num?)?.toDouble();
      double? vy;
      if (my == '1rm') {
        final dstr = it['date'] as String?;
        if (dstr != null) {
          final match = oneRm.firstWhere(
            (e) => e['date'] == dstr,
            orElse: () => const {},
          );
          vy = (match['value'] as num?)?.toDouble();
        }
      } else {
        vy = (it['values']?[my] as num?)?.toDouble();
      }
      if (vx != null && vy != null && vx.isFinite && vy.isFinite) {
        scatters.add(
          ScatterSpot(
            vx,
            vy,
            dotPainter: FlDotCirclePainter(
              color: scheme.primary,
              strokeColor: scheme.surfaceContainerLowest,
              strokeWidth: 1.5,
              radius: 4.5,
            ),
          ),
        );
      }
    }
    if (scatters.isEmpty) {
      return Center(child: Text(l10n.noDataForSelectedMetrics));
    }

    return ScatterChart(
      ScatterChartData(
        scatterSpots: scatters,
        gridData: FlGridData(
          show: true,
          drawVerticalLine: false,
          getDrawingHorizontalLine: (_) => FlLine(
            color: scheme.outlineVariant.withValues(alpha: 0.3),
            strokeWidth: 1,
          ),
        ),
        borderData: FlBorderData(show: false),
        titlesData: FlTitlesData(
          bottomTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 30,
              getTitlesWidget: (value, meta) => SideTitleWidget(
                meta: meta,
                child: Text(value.toStringAsFixed(1), style: axisStyle),
              ),
            ),
          ),
          leftTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 44,
              getTitlesWidget: (value, meta) => SideTitleWidget(
                meta: meta,
                child: Text(value.toStringAsFixed(1), style: axisStyle),
              ),
            ),
          ),
          topTitles: const AxisTitles(
            sideTitles: SideTitles(showTitles: false),
          ),
          rightTitles: const AxisTitles(
            sideTitles: SideTitles(showTitles: false),
          ),
        ),
      ),
    );
  }
}
