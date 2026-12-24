import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:workout_app/config/theme/app_theme.dart';
import 'package:workout_app/l10n/app_localizations.dart';
import 'package:workout_app/widgets/offline_snapshot_pill.dart';

Widget _buildApp({
  required Widget child,
  Locale locale = const Locale('en'),
  double textScale = 1.0,
  double? viewportWidth,
  bool disableAnimations = false,
}) {
  Widget home = Scaffold(
    body: Align(
      alignment: Alignment.topLeft,
      child: child,
    ),
  );
  if (viewportWidth != null) {
    home = Center(
      child: SizedBox(
        width: viewportWidth,
        child: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: child,
          ),
        ),
      ),
    );
  }
  return MaterialApp(
    locale: locale,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    theme: AppTheme.darkTheme(),
    builder: (context, appChild) => MediaQuery(
      data: MediaQuery.of(context).copyWith(
        textScaler: TextScaler.linear(textScale),
        disableAnimations: disableAnimations,
      ),
      child: appChild!,
    ),
    home: home,
  );
}

int _countBorderedDecorations(WidgetTester tester, Finder root) {
  int count = 0;
  final decoratedBoxes = find.descendant(
    of: root,
    matching: find.byType(DecoratedBox),
  );
  for (final element in decoratedBoxes.evaluate()) {
    final widget = element.widget as DecoratedBox;
    final decoration = widget.decoration;
    if (decoration is BoxDecoration && decoration.border != null) {
      count++;
    }
  }
  final containers = find.descendant(
    of: root,
    matching: find.byType(Container),
  );
  for (final element in containers.evaluate()) {
    final widget = element.widget as Container;
    final decoration = widget.decoration;
    if (decoration is BoxDecoration && decoration.border != null) {
      count++;
    }
  }
  return count;
}

void main() {
  group('OfflineSnapshotPill.formatSavedAt', () {
    test('formats same-day timestamps as HH:mm', () {
      final now = DateTime(2026, 12, 24, 18, 30);
      final savedAt = DateTime(2026, 12, 24, 9, 5);
      expect(OfflineSnapshotPill.formatSavedAt(savedAt, now: now), '09:05');
    });

    test('formats older timestamps as dd.MM HH:mm', () {
      final now = DateTime(2026, 12, 24, 18, 30);
      final savedAt = DateTime(2026, 12, 21, 7, 42);
      expect(
        OfflineSnapshotPill.formatSavedAt(savedAt, now: now),
        '21.12 07:42',
      );
    });
  });

  group('OfflineSnapshotPill localization & layout', () {
    testWidgets('renders EN copy with and without savedAt', (tester) async {
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day, 14, 5);

      await tester.pumpWidget(
        _buildApp(
          locale: const Locale('en'),
          child: OfflineSnapshotPill(savedAt: today),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.cloud_off_rounded), findsOneWidget);
      expect(find.text('Offline snapshot · 14:05'), findsOneWidget);
      expect(find.byType(IconButton), findsNothing);

      final textWidget = tester.widget<Text>(
        find.text('Offline snapshot · 14:05'),
      );
      expect(
        textWidget.style?.fontFeatures,
        contains(const FontFeature.tabularFigures()),
      );

      await tester.pumpWidget(
        _buildApp(
          locale: const Locale('en'),
          child: const OfflineSnapshotPill(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Offline snapshot'), findsOneWidget);
    });

    testWidgets('renders UK copy with and without savedAt', (tester) async {
      final now = DateTime.now();
      final older = DateTime(now.year - 1, 1, 7, 9, 3);

      await tester.pumpWidget(
        _buildApp(
          locale: const Locale('uk'),
          child: OfflineSnapshotPill(savedAt: older),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.cloud_off_rounded), findsOneWidget);
      expect(find.text('Офлайн-знімок · 07.01 09:03'), findsOneWidget);

      await tester.pumpWidget(
        _buildApp(
          locale: const Locale('uk'),
          child: const OfflineSnapshotPill(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Офлайн-знімок'), findsOneWidget);
    });

    testWidgets('retry button invokes callback and meets >= 48x48dp target', (
      tester,
    ) async {
      var retryCount = 0;

      await tester.pumpWidget(
        _buildApp(
          locale: const Locale('en'),
          child: OfflineSnapshotPill(
            savedAt: DateTime.now(),
            onRetry: () => retryCount++,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final buttonFinder = find.byType(IconButton);
      expect(buttonFinder, findsOneWidget);
      expect(find.byTooltip('Retry'), findsOneWidget);

      final size = tester.getSize(buttonFinder);
      expect(size.width, greaterThanOrEqualTo(48.0));
      expect(size.height, greaterThanOrEqualTo(48.0));

      await tester.tap(buttonFinder);
      await tester.pumpAndSettle();
      expect(retryCount, 1);
    });

    testWidgets('busy: true shows progress indicator and disables retry tap', (
      tester,
    ) async {
      var retryCount = 0;

      await tester.pumpWidget(
        _buildApp(
          locale: const Locale('uk'),
          disableAnimations: true,
          child: OfflineSnapshotPill(
            savedAt: DateTime.now(),
            onRetry: () => retryCount++,
            busy: true,
          ),
        ),
      );
      await tester.pump();

      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.byTooltip('Повторити'), findsOneWidget);

      final indicator = tester.widget<CircularProgressIndicator>(
        find.byType(CircularProgressIndicator),
      );
      expect(indicator.value, isNotNull);

      final button = tester.widget<IconButton>(find.byType(IconButton));
      expect(button.onPressed, isNull);
      await tester.tap(find.byType(IconButton));
      await tester.pump();
      expect(retryCount, 0);
    });

    testWidgets('zero RenderFlex overflow at 320px width and 2.0x scale in EN', (
      tester,
    ) async {
      final older = DateTime(2025, 11, 28, 22, 45);
      await tester.pumpWidget(
        _buildApp(
          locale: const Locale('en'),
          textScale: 2.0,
          viewportWidth: 320,
          child: OfflineSnapshotPill(
            savedAt: older,
            onRetry: () {},
            margin: const EdgeInsets.symmetric(horizontal: 12),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Offline snapshot · 28.11 22:45'), findsOneWidget);
    });

    testWidgets('zero RenderFlex overflow at 320px width and 2.0x scale in UK', (
      tester,
    ) async {
      final older = DateTime(2025, 11, 28, 22, 45);
      await tester.pumpWidget(
        _buildApp(
          locale: const Locale('uk'),
          textScale: 2.0,
          viewportWidth: 320,
          child: OfflineSnapshotPill(
            savedAt: older,
            onRetry: () {},
            margin: const EdgeInsets.symmetric(horizontal: 12),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Офлайн-знімок · 28.11 22:45'), findsOneWidget);
    });

    testWidgets('enforces Max Border Depth = 1 (no nested bordered boxes)', (
      tester,
    ) async {
      await tester.pumpWidget(
        _buildApp(
          locale: const Locale('en'),
          child: OfflineSnapshotPill(
            savedAt: DateTime.now(),
            onRetry: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      final borderedCount = _countBorderedDecorations(
        tester,
        find.byType(OfflineSnapshotPill),
      );
      expect(borderedCount, lessThanOrEqualTo(1));
    });
  });
}
