import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:workout_app/config/theme/app_theme.dart';
import 'package:workout_app/l10n/app_localizations.dart';
import 'package:workout_app/models/user_stats.dart';
import 'package:workout_app/widgets/activity_heatmap.dart';

Widget _wrapTestApp(
  Widget child, {
  double textScale = 1.0,
  double width = 400,
}) {
  return MaterialApp(
    theme: AppTheme.darkTheme(),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    locale: const Locale('en'),
    builder: (context, inner) => MediaQuery(
      data: MediaQuery.of(context).copyWith(
        disableAnimations: true,
        textScaler: TextScaler.linear(textScale),
      ),
      child: inner!,
    ),
    home: Scaffold(
      body: Center(
        child: SizedBox(
          width: width,
          child: child,
        ),
      ),
    ),
  );
}

void main() {
  group('ActivityHeatmapData', () {
    test('builds flat typed buffers with O(1) day indexing and quantization', () {
      // Reference: Wednesday 2026-04-15 -> Monday of that week is 2026-04-13.
      // 4 weeks => startWeekStart = 2026-03-23 (Monday), totalDays = 28.
      final refDate = DateTime(2026, 4, 15);
      final data = ActivityHeatmapData.fromActivityMap(
        activityMap: {
          DateTime(2026, 3, 23): const DayActivity(sessionCount: 1, volume: 200),
          DateTime(2026, 3, 24): const DayActivity(sessionCount: 2, volume: 500),
          DateTime(2026, 3, 25): const DayActivity(sessionCount: 1, volume: 750),
          DateTime(2026, 4, 15, 18, 30): const DayActivity(
            sessionCount: 3,
            volume: 1000,
          ),
          // Out-of-range dates should be ignored safely.
          DateTime(2025, 1, 1): const DayActivity(sessionCount: 5, volume: 9999),
          DateTime(2027, 1, 1): const DayActivity(sessionCount: 5, volume: 9999),
        },
        maxVolume: 1000,
        weeks: 4,
        referenceDate: refDate,
        locale: 'en',
      );

      expect(data.startWeekStart, DateTime(2026, 3, 23));
      expect(data.startWeekStart.weekday, DateTime.monday);
      expect(data.weeks, 4);
      expect(data.totalDays, 28);
      expect(data.volumes, isA<Float32List>());
      expect(data.sessionCounts, isA<Uint16List>());
      expect(data.colorLevels, isA<Uint8List>());
      expect(data.volumes.length, 28);
      expect(data.sessionCounts.length, 28);
      expect(data.colorLevels.length, 28);
      expect(data.activeDaysCount, 4);

      // Day 0 (2026-03-23): 200 / 1000 = 0.20 -> level 1
      expect(data.dayIndexForDate(DateTime(2026, 3, 23)), 0);
      expect(data.dateForIndex(0), DateTime(2026, 3, 23));
      expect(data.volumes[0], closeTo(200, 0.01));
      expect(data.sessionCounts[0], 1);
      expect(data.colorLevels[0], 1);

      // Day 1 (2026-03-24): 500 / 1000 = 0.50 -> level 2
      expect(data.colorLevels[1], 2);
      expect(data.sessionCounts[1], 2);

      // Day 2 (2026-03-25): 750 / 1000 = 0.75 -> level 3
      expect(data.colorLevels[2], 3);

      // Day 3 (2026-03-26): empty -> level 0
      expect(data.volumes[3], 0);
      expect(data.sessionCounts[3], 0);
      expect(data.colorLevels[3], 0);
      expect(data.hasActivity(3), isFalse);

      // Reference date (week 3, Wednesday = index 23): 1000 / 1000 = 1.0 -> level 4
      final refIdx = data.dayIndex(3, 2);
      expect(refIdx, 23);
      expect(data.dayIndexForDate(refDate), refIdx);
      expect(data.dateForIndex(refIdx), DateTime(2026, 4, 15));
      expect(data.volumes[refIdx], closeTo(1000, 0.01));
      expect(data.sessionCounts[refIdx], 3);
      expect(data.colorLevels[refIdx], 4);
      expect(data.hasActivity(refIdx), isTrue);

      // Week 1 starts 2026-03-30 and contains 2026-04-01 -> precomputed 'Apr'
      expect(data.weekMonthLabels[1], 'Apr');
      expect(data.weekMonthLabels[0], '');
    });

    test('handles empty map, zero weeks, and maxVolume == 0', () {
      final emptyData = ActivityHeatmapData.fromActivityMap(
        activityMap: const {},
        maxVolume: 0,
        weeks: 12,
        referenceDate: DateTime(2026, 4, 15),
        locale: 'en',
      );
      expect(emptyData.totalDays, 84);
      expect(emptyData.activeDaysCount, 0);
      expect(emptyData.colorLevels.every((l) => l == 0), isTrue);

      final zeroMaxData = ActivityHeatmapData.fromActivityMap(
        activityMap: {
          DateTime(2026, 4, 15): const DayActivity(sessionCount: 1, volume: 500),
        },
        maxVolume: 0,
        weeks: 4,
        referenceDate: DateTime(2026, 4, 15),
        locale: 'en',
      );
      final idx = zeroMaxData.dayIndexForDate(DateTime(2026, 4, 15))!;
      expect(zeroMaxData.volumes[idx], closeTo(500, 0.01));
      expect(zeroMaxData.colorLevels[idx], 0);

      final zeroWeeks = ActivityHeatmapData.fromActivityMap(
        activityMap: const {},
        maxVolume: 1000,
        weeks: 0,
        referenceDate: DateTime(2026, 4, 15),
        locale: 'en',
      );
      expect(zeroWeeks.totalDays, 0);
      expect(zeroWeeks.volumes, isEmpty);
      expect(zeroWeeks.sessionCounts, isEmpty);
      expect(zeroWeeks.weekMonthLabels, isEmpty);
      expect(zeroWeeks.dayIndexForDate(DateTime(2026, 4, 15)), isNull);
    });

    test('spans multiple years accurately across leap year and DST boundaries', () {
      final refDate = DateTime(2026, 4, 15);
      final twoYearsAgo = DateTime(2024, 5, 1);
      final leapDay = DateTime(2024, 2, 29); // outside 104-week window
      final data = ActivityHeatmapData.fromActivityMap(
        activityMap: {
          twoYearsAgo: const DayActivity(sessionCount: 2, volume: 3200),
          DateTime(2025, 1, 1): const DayActivity(sessionCount: 1, volume: 1600),
          refDate: const DayActivity(sessionCount: 1, volume: 4000),
          leapDay: const DayActivity(sessionCount: 1, volume: 2000),
        },
        maxVolume: 4000,
        weeks: 104,
        referenceDate: refDate,
        locale: 'en',
      );

      expect(data.totalDays, 728);
      final idx2024 = data.dayIndexForDate(twoYearsAgo)!;
      expect(data.dateForIndex(idx2024), twoYearsAgo);
      expect(data.volumes[idx2024], closeTo(3200, 0.01));
      expect(data.colorLevels[idx2024], 4);

      final idxNewYear = data.dayIndexForDate(DateTime(2025, 1, 1))!;
      expect(data.dateForIndex(idxNewYear), DateTime(2025, 1, 1));
      expect(data.colorLevels[idxNewYear], 2);

      // Should have ~24 non-empty month labels across 2 years.
      final nonEmptyLabels =
          data.weekMonthLabels.where((l) => l.isNotEmpty).length;
      expect(nonEmptyLabels, greaterThanOrEqualTo(23));
    });
  });

  group('ActivityHeatmap.visibleWeekRange', () {
    test('culls columns outside horizontal viewport with overscan', () {
      // Stride = 16px, 48 weeks (total width = 768px).
      final start = ActivityHeatmap.visibleWeekRange(
        scrollOffset: 0,
        viewportWidth: 160, // 10 columns
        totalWeeks: 48,
      );
      expect(start.firstWeek, 0);
      expect(start.lastWeek, 11); // 10 + 1 overscan

      final middle = ActivityHeatmap.visibleWeekRange(
        scrollOffset: 320, // week 20
        viewportWidth: 160, // weeks 20..30
        totalWeeks: 48,
      );
      expect(middle.firstWeek, 19); // 20 - 1 overscan
      expect(middle.lastWeek, 31); // 30 + 1 overscan

      final end = ActivityHeatmap.visibleWeekRange(
        scrollOffset: 640, // week 40
        viewportWidth: 200,
        totalWeeks: 48,
      );
      expect(end.firstWeek, 39);
      expect(end.lastWeek, 47);
    });

    test('returns empty range for degenerate or out-of-bounds inputs', () {
      final zeroWeeks = ActivityHeatmap.visibleWeekRange(
        scrollOffset: 0,
        viewportWidth: 200,
        totalWeeks: 0,
      );
      expect(zeroWeeks.firstWeek > zeroWeeks.lastWeek, isTrue);

      final zeroViewport = ActivityHeatmap.visibleWeekRange(
        scrollOffset: 0,
        viewportWidth: 0,
        totalWeeks: 48,
      );
      expect(zeroViewport.firstWeek > zeroViewport.lastWeek, isTrue);

      final pastEnd = ActivityHeatmap.visibleWeekRange(
        scrollOffset: 5000,
        viewportWidth: 200,
        totalWeeks: 48,
      );
      expect(pastEnd.firstWeek > pastEnd.lastWeek, isTrue);
    });
  });

  group('ActivityHeatmap.hitTestDayIndex', () {
    test('maps local canvas coordinates to O(1) dayIndex', () {
      const stride = ActivityHeatmap.kColumnStride;
      const half = ActivityHeatmap.kCellSize / 2;
      const top = ActivityHeatmap.kGridTop;

      // Week 0, Day 0 (Monday)
      expect(
        ActivityHeatmap.hitTestDayIndex(
          localPosition: const Offset(half, top + half),
          totalWeeks: 48,
        ),
        0,
      );

      // Week 5, Day 6 (Sunday) -> 5 * 7 + 6 = 41
      expect(
        ActivityHeatmap.hitTestDayIndex(
          localPosition: const Offset(5 * stride + half, top + 6 * stride + half),
          totalWeeks: 48,
        ),
        41,
      );

      // Above gridTop (month header area) -> null
      expect(
        ActivityHeatmap.hitTestDayIndex(
          localPosition: const Offset(half, top - 2),
          totalWeeks: 48,
        ),
        isNull,
      );

      // Negative coordinates -> null
      expect(
        ActivityHeatmap.hitTestDayIndex(
          localPosition: const Offset(-1, top + half),
          totalWeeks: 48,
        ),
        isNull,
      );

      // Past right edge -> null
      expect(
        ActivityHeatmap.hitTestDayIndex(
          localPosition: const Offset(48 * stride + 10, top + half),
          totalWeeks: 48,
        ),
        isNull,
      );

      // Past bottom edge -> null
      expect(
        ActivityHeatmap.hitTestDayIndex(
          localPosition: const Offset(half, top + 7 * stride + 5),
          totalWeeks: 48,
        ),
        isNull,
      );
    });
  });

  group('ActivityHeatmap widget', () {
    testWidgets('renders CustomPaint, supports tap inspection and toggle', (
      tester,
    ) async {
      // Reference: 2026-04-15 (Wed), 4 weeks => startWeekStart = 2026-03-23 (Mon).
      final refDate = DateTime(2026, 4, 15);
      await tester.pumpWidget(
        _wrapTestApp(
          ActivityHeatmap(
            activityMap: {
              DateTime(2026, 3, 23): const DayActivity(
                sessionCount: 2,
                volume: 4250,
              ),
            },
            maxVolume: 5000,
            weeks: 4,
            referenceDate: refDate,
          ),
        ),
      );

      // Single CustomPaint replaces hundreds of per-cell Tooltip/Container widgets.
      expect(
        find.descendant(
          of: find.byType(ActivityHeatmap),
          matching: find.byType(CustomPaint),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byType(ActivityHeatmap),
          matching: find.byType(Tooltip),
        ),
        findsNothing,
      );
      expect(find.text('Less'), findsOneWidget);
      expect(find.text('More'), findsOneWidget);

      // Tap cell (0, 0) -> 2026-03-23 (active day: 2 sessions, 4250 kg).
      final paintFinder = find.descendant(
        of: find.byType(ActivityHeatmap),
        matching: find.byType(CustomPaint),
      );
      final topLeft = tester.getTopLeft(paintFinder);
      final cell00 = topLeft +
          const Offset(
            ActivityHeatmap.kCellSize / 2,
            ActivityHeatmap.kGridTop + ActivityHeatmap.kCellSize / 2,
          );
      await tester.tapAt(cell00);
      await tester.pump();

      expect(find.text('Mar 23'), findsOneWidget);
      expect(find.text('4250 kg'), findsOneWidget);

      // Tap inactive cell (0, 1) -> 2026-03-24 -> shows localized noActivity.
      // Re-read topLeft because the readout bar shifted the centered Column.
      final cell01 = tester.getTopLeft(paintFinder) +
          const Offset(
            ActivityHeatmap.kCellSize / 2,
            ActivityHeatmap.kGridTop +
                ActivityHeatmap.kRowStride +
                ActivityHeatmap.kCellSize / 2,
          );
      await tester.tapAt(cell01);
      await tester.pump();

      expect(find.text('Mar 24'), findsOneWidget);
      expect(find.text('No activity'), findsOneWidget);

      // Tapping the same cell toggles selection off.
      await tester.tapAt(cell01);
      await tester.pump();
      expect(find.text('Mar 24'), findsNothing);
    });

    testWidgets('renders without overflow at 320px width and 2.0 textScale', (
      tester,
    ) async {
      // Reference: 2026-04-15 (Wed), 48 weeks => startWeekStart = 2025-05-19 (Mon).
      final refDate = DateTime(2026, 4, 15);
      final firstDay = DateTime(2025, 5, 19);
      await tester.pumpWidget(
        _wrapTestApp(
          ActivityHeatmap(
            activityMap: {
              firstDay: const DayActivity(
                sessionCount: 3,
                volume: 12500,
              ),
            },
            maxVolume: 12500,
            weeks: 48,
            referenceDate: refDate,
          ),
          width: 320,
          textScale: 2.0,
        ),
      );

      // Tap the first cell to also show the detail readout at 320px + 2.0x text.
      final paintFinder = find.descendant(
        of: find.byType(ActivityHeatmap),
        matching: find.byType(CustomPaint),
      );
      final topLeft = tester.getTopLeft(paintFinder);
      await tester.tapAt(
        topLeft +
            const Offset(
              ActivityHeatmap.kCellSize / 2,
              ActivityHeatmap.kGridTop + ActivityHeatmap.kCellSize / 2,
            ),
      );
      await tester.pump();

      expect(tester.takeException(), isNull);
      expect(find.text('12500 kg'), findsOneWidget);
    });
  });
}
