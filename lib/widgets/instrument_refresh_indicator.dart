import 'package:flutter/material.dart';
import 'package:workout_app/services/instrument_haptics.dart';

/// Drop-in replacement for [RefreshIndicator] that adds progressive
/// bow-tension ticks during pull (`35%`, `65%`, `90%`), a crisp latch snap
/// on trigger, and a gentle exhale when refresh completes.
///
/// Uses a non-interfering [NotificationListener] returning `false` so scroll
/// physics and gesture arenas behave identically to standard [RefreshIndicator].
class InstrumentRefreshIndicator extends StatefulWidget {
  final Widget child;
  final RefreshCallback onRefresh;
  final double displacement;
  final double edgeOffset;
  final Color? color;
  final Color? backgroundColor;
  final ScrollNotificationPredicate notificationPredicate;

  const InstrumentRefreshIndicator({
    super.key,
    required this.child,
    required this.onRefresh,
    this.displacement = 40.0,
    this.edgeOffset = 0.0,
    this.color,
    this.backgroundColor,
    this.notificationPredicate = defaultScrollNotificationPredicate,
  });

  @override
  State<InstrumentRefreshIndicator> createState() =>
      _InstrumentRefreshIndicatorState();
}

class _InstrumentRefreshIndicatorState
    extends State<InstrumentRefreshIndicator> {
  static const List<double> _thresholds = <double>[0.35, 0.65, 0.90];
  static const double _triggerDistance = 96.0;

  double _accumulatedOverscroll = 0.0;
  int _firedThresholdCount = 0;

  bool _handleScrollNotification(ScrollNotification notification) {
    if (!widget.notificationPredicate(notification)) return false;

    double? progress;
    if (notification is ScrollUpdateNotification) {
      final metrics = notification.metrics;
      if (metrics.pixels < metrics.minScrollExtent) {
        progress = (metrics.minScrollExtent - metrics.pixels) / _triggerDistance;
      } else if (metrics.pixels >= metrics.minScrollExtent) {
        _resetIfNeeded();
      }
    } else if (notification is OverscrollNotification) {
      if (notification.overscroll < 0) {
        _accumulatedOverscroll += -notification.overscroll;
        progress = _accumulatedOverscroll / _triggerDistance;
      } else {
        _resetIfNeeded();
      }
    } else if (notification is ScrollEndNotification) {
      _resetIfNeeded();
    }

    if (progress != null) {
      final clamped = progress.clamp(0.0, 1.0);
      if (clamped <= 0.05) {
        _resetIfNeeded();
      } else {
        while (_firedThresholdCount < _thresholds.length &&
            clamped >= _thresholds[_firedThresholdCount]) {
          InstrumentHaptics.instance.refreshTensionTick(
            _thresholds[_firedThresholdCount],
          );
          _firedThresholdCount += 1;
        }
      }
    }
    return false;
  }

  void _resetIfNeeded() {
    _accumulatedOverscroll = 0.0;
    _firedThresholdCount = 0;
  }

  Future<void> _handleRefresh() async {
    _resetIfNeeded();
    InstrumentHaptics.instance.refreshTriggered();
    try {
      await widget.onRefresh();
    } finally {
      InstrumentHaptics.instance.refreshSettled();
    }
  }

  @override
  Widget build(BuildContext context) {
    return NotificationListener<ScrollNotification>(
      onNotification: _handleScrollNotification,
      child: RefreshIndicator(
        displacement: widget.displacement,
        edgeOffset: widget.edgeOffset,
        color: widget.color,
        backgroundColor: widget.backgroundColor,
        notificationPredicate: widget.notificationPredicate,
        onRefresh: _handleRefresh,
        child: widget.child,
      ),
    );
  }
}
