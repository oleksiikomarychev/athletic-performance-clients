import 'package:flutter/material.dart';
import 'package:workout_app/config/theme/instrument_motion.dart';
import 'package:workout_app/config/theme/instrument_theme.dart';
import 'package:workout_app/l10n/app_localizations.dart';
import 'package:workout_app/providers/interface_maker_provider.dart';
import 'package:workout_app/services/instrument_haptics.dart';

/// Descriptor for one cell in an [InstrumentMetricMatrix].
@immutable
class InstrumentMetricCellData {
  final MetricSlot slot;
  final String? label;
  final String value;
  final String? subValue;
  final Color? valueColor;
  final bool isAutoDerived;

  const InstrumentMetricCellData({
    required this.slot,
    this.label,
    required this.value,
    this.subValue,
    this.valueColor,
    this.isAutoDerived = false,
  });

  String get effectiveLabel => label ?? slot.shortLabel;

  String localizedLabel(AppLocalizations l10n) =>
      label ?? slot.localizedShortLabel(l10n);
}

/// Bare 4-column telemetry matrix ("Data Point Picker") placed at the bottom
/// of a single-contour [InstrumentCard].
///
/// Strictly enforces `Zero Nested Boxes`: cells have NO outer or inner
/// `BoxDecoration(border: ...)`, separated only by `1px` hairlines.
/// Automatically switches to a `2x2` hairline grid at `< 340px` width or
/// `textScale > 1.35`.
class InstrumentMetricMatrix extends StatelessWidget {
  final List<InstrumentMetricCellData> cells;
  final MetricSlot? selectedSlot;
  final ValueChanged<MetricSlot>? onSelectSlot;
  final Color? accentColor;
  final EdgeInsetsGeometry padding;
  final int labelMaxLines;
  final double? valueFontSize;
  final bool alignValuesBottom;

  const InstrumentMetricMatrix({
    super.key,
    required this.cells,
    this.selectedSlot,
    this.onSelectSlot,
    this.accentColor,
    this.padding = const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
    this.labelMaxLines = 1,
    this.valueFontSize,
    this.alignValuesBottom = false,
  });

  @override
  Widget build(BuildContext context) {
    if (cells.isEmpty) return const SizedBox.shrink();

    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final instrument = InstrumentTheme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final hairline = (isDark
            ? instrument.hairlineBorder
            : scheme.outlineVariant)
        .withValues(alpha: isDark ? 0.85 : 0.55);
    final activeAccent = accentColor ?? instrument.workingAura;
    final textScale = MediaQuery.textScalerOf(context).scale(1.0);

    return LayoutBuilder(
      builder: (context, constraints) {
        final useTwoByTwo =
            cells.length == 4 &&
            (constraints.maxWidth < 340 || textScale > 1.35);
        final useStackedThree =
            cells.length == 3 &&
            (constraints.maxWidth < 300 || textScale > 1.5);

        if (useStackedThree) {
          return Padding(
            padding: padding,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (int i = 0; i < cells.length; i++) ...[
                  if (i > 0) Container(height: 1, color: hairline),
                  _MatrixCell(
                    data: cells[i],
                    isSelected: selectedSlot == cells[i].slot,
                    activeAccent: activeAccent,
                    labelMaxLines: labelMaxLines,
                    valueFontSize: valueFontSize,
                    stackedRow: true,
                    onTap: onSelectSlot != null
                        ? () => onSelectSlot!(cells[i].slot)
                        : null,
                  ),
                ],
              ],
            ),
          );
        }

        if (useTwoByTwo) {
          return Padding(
            padding: padding,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _buildRow(
                  context,
                  cells.sublist(0, 2),
                  hairline: hairline,
                  activeAccent: activeAccent,
                ),
                Container(height: 1, color: hairline),
                _buildRow(
                  context,
                  cells.sublist(2, 4),
                  hairline: hairline,
                  activeAccent: activeAccent,
                ),
              ],
            ),
          );
        }

        return Padding(
          padding: padding,
          child: _buildRow(
            context,
            cells,
            hairline: hairline,
            activeAccent: activeAccent,
          ),
        );
      },
    );
  }

  Widget _buildRow(
    BuildContext context,
    List<InstrumentMetricCellData> rowCells, {
    required Color hairline,
    required Color activeAccent,
  }) {
    final row = Row(
      crossAxisAlignment: alignValuesBottom
          ? CrossAxisAlignment.stretch
          : CrossAxisAlignment.center,
      children: [
        for (int i = 0; i < rowCells.length; i++) ...[
          if (i > 0)
            Container(
              width: 1,
              height: alignValuesBottom ? null : 36,
              margin: alignValuesBottom
                  ? const EdgeInsets.symmetric(vertical: 8)
                  : EdgeInsets.zero,
              color: hairline,
            ),
          Expanded(
            child: _MatrixCell(
              data: rowCells[i],
              isSelected: selectedSlot == rowCells[i].slot,
              activeAccent: activeAccent,
              labelMaxLines: labelMaxLines,
              valueFontSize: valueFontSize,
              alignValuesBottom: alignValuesBottom,
              onTap: onSelectSlot != null
                  ? () => onSelectSlot!(rowCells[i].slot)
                  : null,
            ),
          ),
        ],
      ],
    );
    return alignValuesBottom ? IntrinsicHeight(child: row) : row;
  }
}

class _MatrixCell extends StatelessWidget {
  final InstrumentMetricCellData data;
  final bool isSelected;
  final Color activeAccent;
  final VoidCallback? onTap;
  final int labelMaxLines;
  final double? valueFontSize;
  final bool alignValuesBottom;
  final bool stackedRow;

  const _MatrixCell({
    required this.data,
    required this.isSelected,
    required this.activeAccent,
    this.onTap,
    this.labelMaxLines = 1,
    this.valueFontSize,
    this.alignValuesBottom = false,
    this.stackedRow = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final instrument = InstrumentTheme.of(context);

    final labelColor = isSelected ? activeAccent : scheme.onSurfaceVariant;
    final valueColor = data.valueColor ??
        (isSelected ? scheme.onSurface : scheme.onSurface);

    final valueStyle = InstrumentTheme.tabular(
      (theme.textTheme.titleSmall ?? const TextStyle(fontSize: 14)).copyWith(
        fontSize: valueFontSize,
        fontWeight: FontWeight.w700,
        color: valueColor,
        letterSpacing: valueFontSize != null ? -0.4 : -0.2,
      ),
    );

    final labelWidget = Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Flexible(
          child: Text(
            data.localizedLabel(AppLocalizations.of(context)),
            maxLines: labelMaxLines,
            overflow: TextOverflow.ellipsis,
            style: InstrumentTheme.microLabel(
              context,
              color: labelColor,
            ).copyWith(
              fontSize: 11.0,
              fontWeight: FontWeight.w500,
              letterSpacing: 0.2,
              height: 1.2,
            ),
          ),
        ),
        if (data.isAutoDerived) ...[
          const SizedBox(width: 4),
          Text(
            'AUTO',
            style: InstrumentTheme.microLabel(
              context,
              color: instrument.derivedColor,
            ).copyWith(fontSize: 10.0, letterSpacing: 0.2),
          ),
        ],
      ],
    );

    final valueWidget = Text(
      data.value,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: valueStyle,
    );

    final content = stackedRow
        ? ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(child: labelWidget),
                  const SizedBox(width: 12),
                  valueWidget,
                ],
              ),
            ),
          )
        : ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 52),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
              child: Column(
                mainAxisSize: alignValuesBottom ? MainAxisSize.max : MainAxisSize.min,
                mainAxisAlignment: alignValuesBottom
                    ? MainAxisAlignment.spaceBetween
                    : MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  labelWidget,
                  const SizedBox(height: 4),
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      valueWidget,
                      if (data.subValue != null && data.subValue!.isNotEmpty) ...[
                        const SizedBox(height: 1),
                        Text(
                          data.subValue!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: InstrumentTheme.tabular(
                            theme.textTheme.labelSmall?.copyWith(
                                  fontSize: 11.0,
                                  color: scheme.onSurfaceVariant,
                                ) ??
                                TextStyle(
                                  fontSize: 11.0,
                                  color: scheme.onSurfaceVariant,
                                ),
                          ),
                        ),
                      ],
                      if (onTap != null || isSelected) ...[
                        const SizedBox(height: 5),
                        AnimatedContainer(
                          duration: InstrumentMotion.effectiveDuration(
                            context,
                            InstrumentMotion.snappyDuration,
                            suppressInLiveExecution: true,
                          ),
                          curve: InstrumentMotion.snappyClampedCurve,
                          height: 2.5,
                          width: isSelected ? 26 : 0,
                          decoration: BoxDecoration(
                            color: isSelected ? activeAccent : Colors.transparent,
                            borderRadius: BorderRadius.circular(999),
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
          );

    if (onTap == null) return content;

    return Semantics(
      button: true,
      selected: isSelected,
      label: '${data.localizedLabel(AppLocalizations.of(context))}: ${data.value}',
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () {
            InstrumentHaptics.instance.matrixCellSelected();
            onTap!();
          },
          borderRadius: BorderRadius.circular(10),
          child: content,
        ),
      ),
    );
  }
}
