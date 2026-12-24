import 'package:flutter/material.dart';
import 'package:workout_app/services/instrument_haptics.dart';

/// Drop-in replacement for [RefreshIndicator] that emits a viewport-scaled
/// 10-impulse tactile sequence: `7` progressively stretched tension ticks
/// after a `0.12` deadzone (`[0.120..0.835]`), `1` crisp hard-stop latch
/// click at `100%` while pulling, `1` softened trigger cue on release, and
/// `1` gentle exhale when refresh completes (plus a quiet unlatch pulse if
/// the user retreats below `0.85` after latching without refreshing).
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

  /// Canonical scroll physics for every pull-to-refresh screen so iOS bounce
  /// and overscroll haptics behave identically across the app.
  static const ScrollPhysics scrollPhysics = BouncingScrollPhysics(
    parent: AlwaysScrollableScrollPhysics(),
  );

  /// Deadzone-offset progressive stretch thresholds (`p_i = 0.12 + 0.88 * ((i - 1) / 7)^1.35`).
  @visibleForTesting
  static const List<double> tensionThresholds = <double>[
    0.120,
    0.184,
    0.282,
    0.400,
    0.533,
    0.679,
    0.835,
  ];

  @visibleForTesting
  static const double latchThreshold = 1.00;

  @visibleForTesting
  static const double unlatchThreshold = 0.85;

  @visibleForTesting
  static const double fallbackTriggerDistance = 96.0;

  @visibleForTesting
  static double resolveTriggerDistance(ScrollMetrics metrics) {
    final viewport = metrics.viewportDimension;
    return viewport > 0 ? (viewport * 0.25 / 1.5) : fallbackTriggerDistance;
  }

  @override
  State<InstrumentRefreshIndicator> createState() =>
      _InstrumentRefreshIndicatorState();
}

class _InstrumentRefreshIndicatorState
    extends State<InstrumentRefreshIndicator> {
  double _accumulatedOverscroll = 0.0;
  int _firedThresholdCount = 0;
  bool _isLatched = false;
  bool _isRefreshing = false;
  bool _reportedRefreshPullActive = false;

  void _setRefreshPullActive(bool active) {
    if (_reportedRefreshPullActive == active) return;
    _reportedRefreshPullActive = active;
    InstrumentHaptics.instance.setRefreshPullActive(active);
  }

  @override
  void dispose() {
    _setRefreshPullActive(false);
    super.dispose();
  }

  int _countThresholdsAtOrBelow(double progress) {
    var count = 0;
    while (count < InstrumentRefreshIndicator.tensionThresholds.length &&
        progress >= InstrumentRefreshIndicator.tensionThresholds[count]) {
      count += 1;
    }
    return count;
  }

  bool _handleScrollNotification(ScrollNotification notification) {
    if (!widget.notificationPredicate(notification)) return false;
    if (_isRefreshing) return false;

    final triggerDistance = InstrumentRefreshIndicator.resolveTriggerDistance(
      notification.metrics,
    );

    double? progress;
    var isUserDragging = false;
    if (notification is ScrollUpdateNotification) {
      isUserDragging = notification.dragDetails != null;
      final metrics = notification.metrics;
      if (metrics.pixels < metrics.minScrollExtent) {
        progress = (metrics.minScrollExtent - metrics.pixels) / triggerDistance;
      } else {
        _resetIfNeeded();
      }
    } else if (notification is OverscrollNotification) {
      isUserDragging = notification.dragDetails != null;
      if (notification.overscroll < 0) {
        _accumulatedOverscroll += -notification.overscroll;
        progress = _accumulatedOverscroll / triggerDistance;
      } else {
        _resetIfNeeded();
      }
    } else if (notification is ScrollEndNotification) {
      _resetIfNeeded();
    }

    if (progress != null) {
      final clamped = progress.clamp(0.0, 1.2);
      if (clamped <= 0.05) {
        _resetIfNeeded();
      } else {
        _setRefreshPullActive(true);
        if (_isLatched &&
            clamped < InstrumentRefreshIndicator.unlatchThreshold) {
          _isLatched = false;
          _firedThresholdCount = _countThresholdsAtOrBelow(clamped);
          if (isUserDragging) {
            InstrumentHaptics.instance.refreshUnlatched();
          }
        } else {
          var highestCrossed = -1;
          while (_firedThresholdCount <
                  InstrumentRefreshIndicator.tensionThresholds.length &&
              clamped >=
                  InstrumentRefreshIndicator
                      .tensionThresholds[_firedThresholdCount]) {
            highestCrossed = _firedThresholdCount;
            _firedThresholdCount += 1;
          }
          if (highestCrossed >= 0) {
            InstrumentHaptics.instance.refreshTensionTick(
              InstrumentRefreshIndicator.tensionThresholds[highestCrossed],
            );
          }
          if (clamped >= InstrumentRefreshIndicator.latchThreshold &&
              !_isLatched) {
            _isLatched = true;
            InstrumentHaptics.instance.refreshLatched();
          }
        }
      }
    }
    return false;
  }

  void _resetIfNeeded() {
    _accumulatedOverscroll = 0.0;
    _firedThresholdCount = 0;
    _isLatched = false;
    if (!_isRefreshing) {
      _setRefreshPullActive(false);
    }
  }

  Future<void> _handleRefresh() async {
    _isRefreshing = true;
    _resetIfNeeded();
    InstrumentHaptics.instance.refreshTriggered();
    try {
      await widget.onRefresh();
    } finally {
      _isRefreshing = false;
      _setRefreshPullActive(false);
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
