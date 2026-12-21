import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart' hide TextDirection;
import 'package:workout_app/config/theme/instrument_theme.dart';
import 'package:workout_app/l10n/app_localizations.dart';
import 'package:workout_app/models/user_stats.dart';
import 'package:workout_app/services/instrument_haptics.dart';
import 'package:workout_app/widgets/activity_heatmap_colors.dart';

DateFormat _safeDateFormat(String pattern, String? locale) {
  if (locale == null || locale.isEmpty) {
    return DateFormat(pattern);
  }
  try {
    return DateFormat(pattern, locale);
  } catch (_) {
    return DateFormat(pattern);
  }
}

/// Precomputed flat typed-buffer representation of the activity heatmap.
///
/// Built once in O(weeks + |activityMap|) so painting and hit-testing are
/// strictly O(1) per day with zero map/linear lookups or DateFormat calls
/// during [CustomPainter.paint].
class ActivityHeatmapData {
  final DateTime startWeekStart;
  final int weeks;
  final int totalDays;
  final double maxVolume;
  final Float32List volumes;
  final Uint16List sessionCounts;
  final Uint8List colorLevels;
  final List<String> weekMonthLabels;
  final int activeDaysCount;

  const ActivityHeatmapData._({
    required this.startWeekStart,
    required this.weeks,
    required this.totalDays,
    required this.maxVolume,
    required this.volumes,
    required this.sessionCounts,
    required this.colorLevels,
    required this.weekMonthLabels,
    required this.activeDaysCount,
  });

  /// Quantizes [volume] against [maxVolume] into palette level `0..4`,
  /// matching [ActivityHeatmapColors.forVolume].
  static int levelForVolume(double volume, double maxVolume) {
    if (volume <= 0 || maxVolume <= 0) return 0;
    final intensity = volume / maxVolume;
    if (intensity <= 0.25) return 1;
    if (intensity <= 0.50) return 2;
    if (intensity <= 0.75) return 3;
    return 4;
  }

  /// Builds flat typed buffers from [activityMap] in O(weeks + |activityMap|).
  factory ActivityHeatmapData.fromActivityMap({
    required Map<DateTime, DayActivity> activityMap,
    required double maxVolume,
    required int weeks,
    DateTime? referenceDate,
    String? locale,
  }) {
    final now = referenceDate ?? DateTime.now();
    final endDate = DateTime(now.year, now.month, now.day);
    final safeWeeks = weeks < 0 ? 0 : weeks;
    final endWeekStart = DateTime(
      endDate.year,
      endDate.month,
      endDate.day - (endDate.weekday - 1),
    );

    if (safeWeeks == 0) {
      return ActivityHeatmapData._(
        startWeekStart: endWeekStart,
        weeks: 0,
        totalDays: 0,
        maxVolume: maxVolume,
        volumes: Float32List(0),
        sessionCounts: Uint16List(0),
        colorLevels: Uint8List(0),
        weekMonthLabels: const <String>[],
        activeDaysCount: 0,
      );
    }

    final startWeekStart = DateTime(
      endWeekStart.year,
      endWeekStart.month,
      endWeekStart.day - (safeWeeks - 1) * 7,
    );
    final totalDays = safeWeeks * 7;
    final volumes = Float32List(totalDays);
    final sessionCounts = Uint16List(totalDays);
    final colorLevels = Uint8List(totalDays);

    // Use UTC midnight for DST-safe calendar-day offset arithmetic.
    final startUtc = DateTime.utc(
      startWeekStart.year,
      startWeekStart.month,
      startWeekStart.day,
    );

    var activeDays = 0;
    for (final entry in activityMap.entries) {
      final d = entry.key;
      final offset = DateTime.utc(d.year, d.month, d.day)
          .difference(startUtc)
          .inDays;
      if (offset < 0 || offset >= totalDays) continue;

      final wasActive = sessionCounts[offset] > 0 || volumes[offset] > 0;
      final addVolume = entry.value.volume > 0 ? entry.value.volume : 0.0;
      final addSessions =
          entry.value.sessionCount > 0 ? entry.value.sessionCount : 0;

      final newVolume = volumes[offset] + addVolume;
      final newSessions = (sessionCounts[offset] + addSessions).clamp(0, 65535);
      volumes[offset] = newVolume;
      sessionCounts[offset] = newSessions;
      colorLevels[offset] = levelForVolume(newVolume, maxVolume);

      final isActive = newSessions > 0 || newVolume > 0;
      if (!wasActive && isActive) {
        activeDays++;
      }
    }

    final monthFormat = _safeDateFormat('MMM', locale);
    final weekMonthLabels = List<String>.filled(safeWeeks, '');
    for (var w = 0; w < safeWeeks; w++) {
      final weekBase = w * 7;
      for (var d = 0; d < 7; d++) {
        final date = DateTime(
          startWeekStart.year,
          startWeekStart.month,
          startWeekStart.day + weekBase + d,
        );
        if (date.day == 1) {
          weekMonthLabels[w] = monthFormat.format(date);
          break;
        }
      }
    }

    return ActivityHeatmapData._(
      startWeekStart: startWeekStart,
      weeks: safeWeeks,
      totalDays: totalDays,
      maxVolume: maxVolume,
      volumes: volumes,
      sessionCounts: sessionCounts,
      colorLevels: colorLevels,
      weekMonthLabels: weekMonthLabels,
      activeDaysCount: activeDays,
    );
  }

  /// O(1) index for a `(weekIndex, dayOfWeek)` grid coordinate.
  int dayIndex(int weekIndex, int dayOfWeek) => weekIndex * 7 + dayOfWeek;

  /// O(1) index lookup for a calendar [date], or `null` if outside the range.
  int? dayIndexForDate(DateTime date) {
    if (totalDays == 0) return null;
    final startUtc = DateTime.utc(
      startWeekStart.year,
      startWeekStart.month,
      startWeekStart.day,
    );
    final offset = DateTime.utc(date.year, date.month, date.day)
        .difference(startUtc)
        .inDays;
    if (offset < 0 || offset >= totalDays) return null;
    return offset;
  }

  /// O(1) calendar date for a flat [dayIndex].
  DateTime dateForIndex(int dayIndex) {
    return DateTime(
      startWeekStart.year,
      startWeekStart.month,
      startWeekStart.day + dayIndex,
    );
  }

  /// Whether the day at [dayIndex] has recorded sessions or volume.
  bool hasActivity(int dayIndex) {
    return sessionCounts[dayIndex] > 0 || volumes[dayIndex] > 0;
  }
}

/// High-performance `CustomPainter` for [ActivityHeatmap] with horizontal
/// viewport culling and reused [Paint] / [TextPainter] instances.
class ActivityHeatmapPainter extends CustomPainter {
  final ActivityHeatmapData data;
  final List<Color> palette;
  final TextStyle labelStyle;
  final Color highlightColor;
  final double viewportWidth;
  final ScrollController? scrollController;
  final double? scrollOffsetOverride;
  final int? selectedDayIndex;
  final int? hoveredDayIndex;
  final double cellSize;
  final double cellSpacing;
  final double gridTop;
  final double cellRadius;

  final List<Paint> _levelPaints;
  final Paint _highlightPaint;
  final Paint _hoverPaint;
  final TextPainter _labelPainter;

  ActivityHeatmapPainter({
    required this.data,
    required this.palette,
    required this.labelStyle,
    required this.highlightColor,
    required this.viewportWidth,
    this.scrollController,
    this.scrollOffsetOverride,
    this.selectedDayIndex,
    this.hoveredDayIndex,
    this.cellSize = ActivityHeatmap.kCellSize,
    this.cellSpacing = ActivityHeatmap.kCellSpacing,
    this.gridTop = ActivityHeatmap.kGridTop,
    this.cellRadius = ActivityHeatmap.kCellRadius,
  })  : _levelPaints = List<Paint>.generate(
          palette.length,
          (i) => Paint()
            ..color = palette[i]
            ..style = PaintingStyle.fill,
          growable: false,
        ),
        _highlightPaint = Paint()
          ..color = highlightColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5,
        _hoverPaint = Paint()
          ..color = highlightColor.withValues(alpha: 0.55)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.0,
        _labelPainter = TextPainter(
          textDirection: TextDirection.ltr,
          maxLines: 1,
        ),
        super(repaint: scrollController);

  @override
  void paint(Canvas canvas, Size size) {
    if (data.weeks <= 0 || _levelPaints.isEmpty) return;

    final stride = cellSize + cellSpacing;
    final scrollOffset = scrollOffsetOverride ??
        (scrollController != null && scrollController!.hasClients
            ? scrollController!.offset
            : 0.0);
    final effectiveViewport = viewportWidth > 0 ? viewportWidth : size.width;
    final range = ActivityHeatmap.visibleWeekRange(
      scrollOffset: scrollOffset,
      viewportWidth: effectiveViewport,
      totalWeeks: data.weeks,
      columnStride: stride,
    );
    if (range.firstWeek > range.lastWeek) return;

    final radius = Radius.circular(cellRadius);
    final maxLevel = _levelPaints.length - 1;

    for (var w = range.firstWeek; w <= range.lastWeek; w++) {
      final x = w * stride;
      final monthLabel = data.weekMonthLabels[w];
      if (monthLabel.isNotEmpty) {
        _labelPainter.text = TextSpan(text: monthLabel, style: labelStyle);
        _labelPainter.layout();
        _labelPainter.paint(canvas, Offset(x, 0));
      }

      final weekBase = w * 7;
      for (var d = 0; d < 7; d++) {
        final dayIdx = weekBase + d;
        final level = data.colorLevels[dayIdx].clamp(0, maxLevel);
        final y = gridTop + d * stride;
        final rect = Rect.fromLTWH(x, y, cellSize, cellSize);
        final rrect = RRect.fromRectAndRadius(rect, radius);
        canvas.drawRRect(rrect, _levelPaints[level]);

        if (dayIdx == selectedDayIndex) {
          canvas.drawRRect(rrect.inflate(0.75), _highlightPaint);
        } else if (dayIdx == hoveredDayIndex) {
          canvas.drawRRect(rrect.inflate(0.5), _hoverPaint);
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant ActivityHeatmapPainter oldDelegate) {
    if (!identical(oldDelegate.data, data)) return true;
    if (oldDelegate.selectedDayIndex != selectedDayIndex) return true;
    if (oldDelegate.hoveredDayIndex != hoveredDayIndex) return true;
    if (oldDelegate.viewportWidth != viewportWidth) return true;
    if (oldDelegate.scrollOffsetOverride != scrollOffsetOverride) return true;
    if (oldDelegate.highlightColor != highlightColor) return true;
    if (oldDelegate.labelStyle != labelStyle) return true;
    if (oldDelegate.palette.length != palette.length) return true;
    for (var i = 0; i < palette.length; i++) {
      if (oldDelegate.palette[i] != palette[i]) return true;
    }
    return false;
  }
}

/// Shared, viewport-culled `CustomPainter` Activity Heatmap widget.
class ActivityHeatmap extends StatefulWidget {
  static const double kCellSize = 12.0;
  static const double kCellSpacing = 4.0;
  static const double kColumnStride = kCellSize + kCellSpacing;
  static const double kRowStride = kCellSize + kCellSpacing;
  static const double kMonthLabelHeight = 14.0;
  static const double kMonthLabelGap = 6.0;
  static const double kGridTop = kMonthLabelHeight + kMonthLabelGap;
  static const double kCellRadius = 3.0;
  static const double kTotalHeight = kGridTop + 7 * kRowStride - kCellSpacing;

  final Map<DateTime, DayActivity> activityMap;
  final double maxVolume;
  final int weeks;
  final DateTime? referenceDate;
  final bool showLegend;

  const ActivityHeatmap({
    super.key,
    required this.activityMap,
    required this.maxVolume,
    required this.weeks,
    this.referenceDate,
    this.showLegend = true,
  });

  /// Total canvas width for [weeks] columns.
  static double totalWidthForWeeks(
    int weeks, {
    double columnStride = kColumnStride,
  }) {
    if (weeks <= 0) return 0.0;
    return weeks * columnStride;
  }

  /// Computes the inclusive `[firstWeek, lastWeek]` column range intersecting
  /// `[scrollOffset, scrollOffset + viewportWidth]`, with [overscanWeeks]
  /// padding so month labels spanning adjacent columns never pop at edges.
  ///
  /// Returns `(firstWeek: 0, lastWeek: -1)` when no weeks are visible.
  static ({int firstWeek, int lastWeek}) visibleWeekRange({
    required double scrollOffset,
    required double viewportWidth,
    required int totalWeeks,
    double columnStride = kColumnStride,
    int overscanWeeks = 1,
  }) {
    if (totalWeeks <= 0 || viewportWidth <= 0 || columnStride <= 0) {
      return (firstWeek: 0, lastWeek: -1);
    }
    final rawFirst = (scrollOffset / columnStride).floor() - overscanWeeks;
    final rawLast =
        ((scrollOffset + viewportWidth) / columnStride).ceil() + overscanWeeks;
    if (rawLast < 0 || rawFirst >= totalWeeks) {
      return (firstWeek: 0, lastWeek: -1);
    }
    return (
      firstWeek: rawFirst.clamp(0, totalWeeks - 1),
      lastWeek: rawLast.clamp(0, totalWeeks - 1),
    );
  }

  /// O(1) hit-test mapping a local canvas [localPosition] to a flat `dayIndex`
  /// (`week * 7 + dayOfWeek`), or `null` if outside the 7-row grid.
  static int? hitTestDayIndex({
    required Offset localPosition,
    required int totalWeeks,
    double cellSize = kCellSize,
    double cellSpacing = kCellSpacing,
    double gridTop = kGridTop,
  }) {
    if (totalWeeks <= 0) return null;
    final stride = cellSize + cellSpacing;
    if (stride <= 0) return null;

    final x = localPosition.dx;
    final y = localPosition.dy - gridTop;
    if (x < 0 || y < 0) return null;

    final gridWidth = totalWeeks * stride - cellSpacing;
    final gridHeight = 7 * stride - cellSpacing;
    if (x > gridWidth || y > gridHeight) return null;

    final col = (x / stride).floor();
    final row = (y / stride).floor();
    if (col < 0 || col >= totalWeeks || row < 0 || row >= 7) return null;

    return col * 7 + row;
  }

  @override
  State<ActivityHeatmap> createState() => _ActivityHeatmapState();
}

class _ActivityHeatmapState extends State<ActivityHeatmap> {
  late final ScrollController _scrollController;
  ActivityHeatmapData? _data;
  String? _locale;
  int? _selectedDayIndex;
  int? _hoveredDayIndex;

  @override
  void initState() {
    super.initState();
    _scrollController = ScrollController();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final locale = Localizations.localeOf(context).languageCode;
    if (_data == null || _locale != locale) {
      _locale = locale;
      _rebuildData(locale);
    }
  }

  @override
  void didUpdateWidget(covariant ActivityHeatmap oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.activityMap, widget.activityMap) ||
        oldWidget.maxVolume != widget.maxVolume ||
        oldWidget.weeks != widget.weeks ||
        oldWidget.referenceDate != widget.referenceDate) {
      final locale = _locale ?? Localizations.localeOf(context).languageCode;
      _rebuildData(locale);
      if (_selectedDayIndex != null &&
          _selectedDayIndex! >= (_data?.totalDays ?? 0)) {
        _selectedDayIndex = null;
      }
      if (_hoveredDayIndex != null &&
          _hoveredDayIndex! >= (_data?.totalDays ?? 0)) {
        _hoveredDayIndex = null;
      }
    }
  }

  void _rebuildData(String locale) {
    _data = ActivityHeatmapData.fromActivityMap(
      activityMap: widget.activityMap,
      maxVolume: widget.maxVolume,
      weeks: widget.weeks,
      referenceDate: widget.referenceDate,
      locale: locale,
    );
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _handleTapUp(TapUpDetails details) {
    final data = _data;
    if (data == null) return;
    final hit = ActivityHeatmap.hitTestDayIndex(
      localPosition: details.localPosition,
      totalWeeks: data.weeks,
    );
    if (hit != null && hit >= 0 && hit < data.totalDays) {
      final volumeRatio = data.maxVolume > 0
          ? (data.volumes[hit] / data.maxVolume).clamp(0.0, 1.0)
          : 0.0;
      InstrumentHaptics.instance.heatmapDayTapped(volumeRatio: volumeRatio);
    }
    setState(() {
      if (hit == null || hit == _selectedDayIndex) {
        _selectedDayIndex = null;
      } else {
        _selectedDayIndex = hit;
      }
    });
  }

  void _handleHover(PointerEvent event) {
    final data = _data;
    if (data == null) return;
    final hit = ActivityHeatmap.hitTestDayIndex(
      localPosition: event.localPosition,
      totalWeeks: data.weeks,
    );
    if (hit != _hoveredDayIndex) {
      setState(() => _hoveredDayIndex = hit);
    }
  }

  void _handleExit(PointerEvent _) {
    if (_hoveredDayIndex != null) {
      setState(() => _hoveredDayIndex = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = _data;
    if (data == null) return const SizedBox.shrink();

    final l10n = AppLocalizations.of(context);
    final locale = _locale ?? Localizations.localeOf(context).languageCode;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final palette = ActivityHeatmapColors.palette(context);
    final labelStyle = InstrumentTheme.tabular(
      TextStyle(
        fontSize: 10,
        fontWeight: FontWeight.w600,
        color: scheme.onSurfaceVariant,
      ),
    );
    final canvasWidth = ActivityHeatmap.totalWidthForWeeks(data.weeks);
    final activeIndex = _selectedDayIndex ?? _hoveredDayIndex;

    final semanticsLabel =
        '${l10n.activityTitle}, ${l10n.lastWeeks(data.weeks)}, '
        '${l10n.maxKgPerDay(data.maxVolume.toStringAsFixed(0))}';

    return Semantics(
      container: true,
      label: semanticsLabel,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          LayoutBuilder(
            builder: (context, constraints) {
              final viewportWidth = constraints.maxWidth.isFinite
                  ? constraints.maxWidth
                  : canvasWidth;
              return SingleChildScrollView(
                controller: _scrollController,
                scrollDirection: Axis.horizontal,
                child: MouseRegion(
                  onHover: _handleHover,
                  onExit: _handleExit,
                  cursor: data.weeks > 0
                      ? SystemMouseCursors.click
                      : SystemMouseCursors.basic,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTapUp: _handleTapUp,
                    child: RepaintBoundary(
                      child: CustomPaint(
                        size: Size(canvasWidth, ActivityHeatmap.kTotalHeight),
                        painter: ActivityHeatmapPainter(
                          data: data,
                          palette: palette,
                          labelStyle: labelStyle,
                          highlightColor: scheme.onSurface,
                          viewportWidth: viewportWidth,
                          scrollController: _scrollController,
                          selectedDayIndex: _selectedDayIndex,
                          hoveredDayIndex: _hoveredDayIndex,
                        ),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
          if (activeIndex != null && activeIndex < data.totalDays) ...[
            const SizedBox(height: 8),
            _ActivityDayReadout(
              data: data,
              dayIndex: activeIndex,
              locale: locale,
              l10n: l10n,
            ),
          ],
          if (widget.showLegend) ...[
            const SizedBox(height: 10),
            ActivityHeatmapLegend(palette: palette),
          ],
        ],
      ),
    );
  }
}

class _ActivityDayReadout extends StatelessWidget {
  final ActivityHeatmapData data;
  final int dayIndex;
  final String locale;
  final AppLocalizations l10n;

  const _ActivityDayReadout({
    required this.data,
    required this.dayIndex,
    required this.locale,
    required this.l10n,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final date = data.dateForIndex(dayIndex);
    final formattedDate = _safeDateFormat('MMM d', locale).format(date);
    final hasActivity = data.hasActivity(dayIndex);
    final sessionCount = data.sessionCounts[dayIndex];
    final volume = data.volumes[dayIndex];

    // Borderless translucent readout strip (Max Border Depth = 1 compliance).
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Wrap(
        spacing: 8,
        runSpacing: 2,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(
            formattedDate,
            style: InstrumentTheme.tabular(
              (theme.textTheme.bodySmall ?? const TextStyle()).copyWith(
                fontWeight: FontWeight.w700,
                color: scheme.onSurface,
              ),
            ),
          ),
          if (hasActivity) ...[
            Text(
              l10n.sessionsCount(sessionCount),
              style: InstrumentTheme.tabular(
                (theme.textTheme.bodySmall ?? const TextStyle()).copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
            Text(
              '${volume.toStringAsFixed(0)} kg',
              style: InstrumentTheme.tabular(
                (theme.textTheme.bodySmall ?? const TextStyle()).copyWith(
                  fontWeight: FontWeight.w600,
                  color: scheme.onSurface,
                ),
              ),
            ),
          ] else
            Text(
              l10n.noActivity,
              style: (theme.textTheme.bodySmall ?? const TextStyle()).copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
        ],
      ),
    );
  }
}

/// Shared intensity legend for [ActivityHeatmap].
class ActivityHeatmapLegend extends StatelessWidget {
  final List<Color>? palette;

  const ActivityHeatmapLegend({super.key, this.palette});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = palette ?? ActivityHeatmapColors.palette(context);
    final onSurfaceVariant = Theme.of(context).colorScheme.onSurfaceVariant;

    return Center(
      child: Wrap(
        spacing: 4,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        alignment: WrapAlignment.center,
        children: [
          Text(
            l10n.less,
            style: TextStyle(fontSize: 10, color: onSurfaceVariant),
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var i = 0; i < colors.length; i++) ...[
                if (i > 0) const SizedBox(width: 2),
                Container(
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(
                    color: colors[i],
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ],
            ],
          ),
          Text(
            l10n.more,
            style: TextStyle(fontSize: 10, color: onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}
