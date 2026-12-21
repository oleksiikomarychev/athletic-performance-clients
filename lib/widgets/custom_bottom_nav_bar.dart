import 'package:flutter/material.dart';
import 'package:workout_app/config/theme/instrument_motion.dart';
import 'package:workout_app/config/theme/instrument_theme.dart';
import 'package:workout_app/config/theme/ui_dimensions.dart';
import 'package:workout_app/services/instrument_haptics.dart';
import 'package:workout_app/widgets/instrument_surface.dart';

class BottomNavBarItem {
  final IconData icon;
  final String label;
  final String? activeLabel;

  const BottomNavBarItem({
    required this.icon,
    required this.label,
    this.activeLabel,
  });
}

class CustomBottomNavBar extends StatefulWidget {
  final int currentIndex;
  final ValueChanged<int> onTap;
  final List<BottomNavBarItem> items;
  final Color? backgroundColor;
  final double elevation;
  final double height;
  final double iconSize;
  final double selectedFontSize;
  final double unselectedFontSize;
  final Duration animationDuration;
  final Curve animationCurve;

  const CustomBottomNavBar({
    super.key,
    required this.currentIndex,
    required this.onTap,
    required this.items,
    this.backgroundColor,
    this.elevation = 8.0,
    this.height = kBottomNavigationBarHeight,
    this.iconSize = 24.0,
    this.selectedFontSize = 12.0,
    this.unselectedFontSize = 12.0,
    this.animationDuration = const Duration(milliseconds: 200),
    this.animationCurve = Curves.easeInOut,
  }) : assert(items.length >= 2, 'BottomNavBar must have at least 2 items');

  @override
  State<CustomBottomNavBar> createState() => _CustomBottomNavBarState();
}

class _CustomBottomNavBarState extends State<CustomBottomNavBar>
    with SingleTickerProviderStateMixin {
  late final AnimationController _indicatorController;

  @override
  void initState() {
    super.initState();
    final initialIndex = widget.currentIndex
        .clamp(0, widget.items.length - 1)
        .toDouble();
    _indicatorController = AnimationController.unbounded(
      vsync: this,
      value: initialIndex,
    );
  }

  @override
  void dispose() {
    _indicatorController.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant CustomBottomNavBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    final maxIndex = widget.items.length - 1;
    final target = widget.currentIndex.clamp(0, maxIndex).toDouble();

    if (oldWidget.currentIndex != widget.currentIndex ||
        _indicatorController.value > maxIndex.toDouble()) {
      if (InstrumentMotion.isReducedMotion(context)) {
        _indicatorController.value = target;
      } else {
        final simulation = InstrumentMotion.simulation(
          spring: InstrumentMotion.snappy,
          from: _indicatorController.value,
          to: target,
          velocity: _indicatorController.velocity,
        );
        _indicatorController.animateWith(simulation);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final dimensions = UiDimensions.of(context);
    final bottomPadding = MediaQuery.paddingOf(context).bottom;
    final scaledLabelHeight =
        MediaQuery.textScalerOf(context).scale(
          widget.selectedFontSize > widget.unselectedFontSize
              ? widget.selectedFontSize
              : widget.unselectedFontSize,
        ) *
        1.1;
    final barHeight =
        widget.height > widget.iconSize + 4 + scaledLabelHeight * 2 + 20
        ? widget.height
        : widget.iconSize + 4 + scaledLabelHeight * 2 + 20;
    final outerHorizontalPadding = dimensions.navigationInset;
    final islandOffset = dimensions.navigationInset;
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final instrument = InstrumentTheme.of(context);
    final activeAccent = instrument.workingAura;
    final pillFill = activeAccent.withValues(alpha: isDark ? 0.18 : 0.14);
    final textDirection = Directionality.of(context);

    return Material(
      color: Colors.transparent,
      elevation: 0,
      child: SizedBox(
        height: barHeight + bottomPadding + islandOffset,
        child: SafeArea(
          top: false,
          bottom: true,
          child: Padding(
            padding: EdgeInsets.only(
              left: outerHorizontalPadding,
              right: outerHorizontalPadding,
              bottom: islandOffset,
            ),
            child: Align(
              alignment: Alignment.bottomCenter,
              child: InstrumentSurface(
                tier: GlassTier.chrome,
                borderRadius: BorderRadius.circular(999),
                constraints: const BoxConstraints(maxWidth: 600),
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
                fillColor: widget.backgroundColor,
                child: SizedBox(
                  height: barHeight - 6,
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final itemWidth =
                          constraints.maxWidth / widget.items.length;
                      final maxIndex = (widget.items.length - 1).toDouble();

                      return Stack(
                        children: [
                          AnimatedBuilder(
                            animation: _indicatorController,
                            builder: (context, _) {
                              final position = _indicatorController.value.clamp(
                                0.0,
                                maxIndex,
                              );
                              return Positioned.directional(
                                textDirection: textDirection,
                                start: position * itemWidth,
                                top: 0,
                                bottom: 0,
                                width: itemWidth,
                                child: IgnorePointer(
                                  child: DecoratedBox(
                                    key: const ValueKey(
                                      'bottom_nav_spring_indicator',
                                    ),
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(999),
                                      color: pillFill,
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: List.generate(
                              widget.items.length,
                              (index) => Expanded(
                                child: _buildNavItem(
                                  context: context,
                                  item: widget.items[index],
                                  isSelected: index == widget.currentIndex,
                                  onTap: () {
                                    if (index == widget.currentIndex) {
                                      InstrumentHaptics.instance.tabRetapped();
                                    } else {
                                      InstrumentHaptics.instance.tabSelected();
                                    }
                                    widget.onTap(index);
                                  },
                                ),
                              ),
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildNavItem({
    required BuildContext context,
    required BottomNavBarItem item,
    required bool isSelected,
    required VoidCallback onTap,
  }) {
    final theme = Theme.of(context);
    final textTheme = theme.textTheme;
    final instrument = InstrumentTheme.of(context);
    final label = isSelected ? (item.activeLabel ?? item.label) : item.label;
    final reducedMotion = MediaQuery.disableAnimationsOf(context);

    final activeAccent = instrument.workingAura;
    final Color iconColor = isSelected
        ? activeAccent
        : instrument.chromeMutedForegroundColor;
    final Color textColor = iconColor;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4.0, horizontal: 4.0),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(item.icon, size: widget.iconSize, color: iconColor),
              const SizedBox(height: 3.0),
              AnimatedDefaultTextStyle(
                duration: reducedMotion
                    ? Duration.zero
                    : widget.animationDuration,
                curve: widget.animationCurve,
                style: textTheme.labelSmall!.copyWith(
                  fontSize: isSelected
                      ? widget.selectedFontSize
                      : widget.unselectedFontSize,
                  color: textColor,
                  fontWeight: isSelected ? FontWeight.w600 : FontWeight.normal,
                  height: 1.1,
                ),
                child: Text(
                  label,
                  maxLines: 2,
                  textAlign: TextAlign.center,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
