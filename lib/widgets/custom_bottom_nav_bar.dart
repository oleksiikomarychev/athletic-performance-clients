import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:workout_app/config/theme/instrument_motion.dart';
import 'package:workout_app/config/theme/instrument_theme.dart';
import 'package:workout_app/services/instrument_haptics.dart';

class BottomNavBarItem {
  /// Retained for NavigationRail / API parity; the mobile dock intentionally
  /// renders text-only chrome.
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
  final ValueListenable<double>? pagePosition;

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
    this.pagePosition,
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
    final maxFontSize = math.max(
      widget.selectedFontSize,
      widget.unselectedFontSize,
    );
    final scaledLabelHeight =
        MediaQuery.textScalerOf(context).scale(maxFontSize) * 1.2;
    final barHeight = math.max(48.0, scaledLabelHeight + 14.0);
    final safeBottom = MediaQuery.paddingOf(context).bottom;
    // Sit text flush just above the home indicator bar while keeping a >= 48dp hit target.
    final bottomInset = safeBottom > 0 ? math.max(6.0, safeBottom - 16.0) : 0.0;
    final instrument = InstrumentTheme.of(context);
    final activeAccent = instrument.workingAura;
    final textDirection = Directionality.of(context);
    final indicatorListenable = widget.pagePosition != null
        ? Listenable.merge(<Listenable>[
            _indicatorController,
            widget.pagePosition!,
          ])
        : _indicatorController;

    return Material(
      color: Colors.transparent,
      elevation: 0,
      child: Padding(
        padding: EdgeInsets.only(bottom: bottomInset),
        child: Align(
          alignment: Alignment.bottomCenter,
          heightFactor: 1.0,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 600),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: SizedBox(
                height: barHeight,
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final itemWidth =
                        constraints.maxWidth / widget.items.length;
                    final maxIndex = (widget.items.length - 1).toDouble();
                    final indicatorWidth = (itemWidth * 0.36)
                        .clamp(16.0, 28.0)
                        .clamp(0.0, itemWidth);

                    return Stack(
                      children: [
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
                        AnimatedBuilder(
                          animation: indicatorListenable,
                          builder: (context, _) {
                            final rawPosition =
                                widget.pagePosition?.value ??
                                _indicatorController.value;
                            final position = rawPosition.clamp(0.0, maxIndex);
                            final start =
                                position * itemWidth +
                                (itemWidth - indicatorWidth) / 2;
                            return Positioned.directional(
                              textDirection: textDirection,
                              start: start,
                              bottom: 1.0,
                              width: indicatorWidth,
                              height: 2.0,
                              child: IgnorePointer(
                                child: DecoratedBox(
                                  key: const ValueKey(
                                    'bottom_nav_spring_indicator',
                                  ),
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(999),
                                    color: activeAccent,
                                  ),
                                ),
                              ),
                            );
                          },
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
    );
  }

  Widget _buildNavItem({
    required BuildContext context,
    required BottomNavBarItem item,
    required bool isSelected,
    required VoidCallback onTap,
  }) {
    final textTheme = Theme.of(context).textTheme;
    final instrument = InstrumentTheme.of(context);
    final label = isSelected ? (item.activeLabel ?? item.label) : item.label;
    final reducedMotion = MediaQuery.disableAnimationsOf(context);

    final activeAccent = instrument.workingAura;
    final Color textColor = isSelected
        ? activeAccent
        : instrument.chromeMutedForegroundColor;
    final baseStyle = textTheme.labelSmall ?? const TextStyle();

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Align(
          alignment: Alignment.bottomCenter,
          child: Padding(
            padding: const EdgeInsets.only(bottom: 6, left: 2, right: 2),
            child: AnimatedDefaultTextStyle(
              duration: reducedMotion
                  ? Duration.zero
                  : widget.animationDuration,
              curve: widget.animationCurve,
              style: baseStyle.copyWith(
                fontSize: isSelected
                    ? widget.selectedFontSize
                    : widget.unselectedFontSize,
                color: textColor,
                fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                letterSpacing: 0.1,
                height: 1.15,
              ),
              child: Text(
                label,
                maxLines: 1,
                softWrap: false,
                textAlign: TextAlign.center,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
