import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:workout_app/config/theme/instrument_motion.dart';
import 'package:workout_app/config/theme/instrument_theme.dart';
import 'package:workout_app/config/theme/ui_dimensions.dart';
import 'package:workout_app/l10n/app_localizations.dart';
import 'package:workout_app/providers/ambient_environment_provider.dart';
import 'package:workout_app/services/instrument_haptics.dart';
import 'package:workout_app/widgets/ambient_scaffold_shell.dart';
import 'package:workout_app/widgets/instrument_modal.dart';
import 'package:workout_app/widgets/instrument_surface.dart';

/// Controller managing inter-set rest countdown state cleanly outside widget builds.
class RestTimerController extends ChangeNotifier {
  static const List<int> defaultPresets = <int>[60, 90, 120, 180];
  static const int defaultPresetSeconds = 90;
  static const int minSeconds = 0;
  static const int maxSeconds = 3600;

  RestTimerController({
    int initialPresetSeconds = defaultPresetSeconds,
    bool autoStartOnSetComplete = true,
  })  : _presetSeconds = initialPresetSeconds.clamp(15, maxSeconds),
        _activeTotalSeconds = initialPresetSeconds.clamp(15, maxSeconds),
        _remainingSeconds = initialPresetSeconds.clamp(15, maxSeconds),
        _autoStartOnSetComplete = autoStartOnSetComplete {
    _countdownNotifier = ValueNotifier<({int remainingSeconds, double progress})>(
      (remainingSeconds: _remainingSeconds, progress: progress),
    );
    _chromeNotifier = ValueNotifier<
        ({
          bool isRunning,
          bool isPaused,
          bool isFinished,
          int presetSeconds,
          bool autoStartOnSetComplete,
        })>((
      isRunning: _isRunning,
      isPaused: _isPaused,
      isFinished: _isFinished,
      presetSeconds: _presetSeconds,
      autoStartOnSetComplete: _autoStartOnSetComplete,
    ));
  }

  int _presetSeconds;
  int _activeTotalSeconds;
  int _remainingSeconds;
  bool _isRunning = false;
  bool _isPaused = false;
  bool _isFinished = false;
  bool _autoStartOnSetComplete;
  Timer? _timer;
  bool _disposed = false;
  late final ValueNotifier<({int remainingSeconds, double progress})>
      _countdownNotifier;
  late final ValueNotifier<
      ({
        bool isRunning,
        bool isPaused,
        bool isFinished,
        int presetSeconds,
        bool autoStartOnSetComplete,
      })> _chromeNotifier;

  ValueListenable<({int remainingSeconds, double progress})>
      get countdownListenable => _countdownNotifier;

  ValueListenable<
      ({
        bool isRunning,
        bool isPaused,
        bool isFinished,
        int presetSeconds,
        bool autoStartOnSetComplete,
      })> get chromeListenable => _chromeNotifier;

  int get presetSeconds => _presetSeconds;
  int get remainingSeconds => _remainingSeconds;
  bool get isRunning => _isRunning;
  bool get isPaused => _isPaused;
  bool get isFinished => _isFinished;
  bool get autoStartOnSetComplete => _autoStartOnSetComplete;

  double get progress {
    if (_activeTotalSeconds <= 0) return 0.0;
    return (_remainingSeconds / _activeTotalSeconds).clamp(0.0, 1.0);
  }

  String get formattedRemaining => formatSeconds(_remainingSeconds);

  static String formatSeconds(int totalSeconds) {
    final safe = totalSeconds < 0 ? 0 : totalSeconds;
    final minutes = (safe ~/ 60).toString().padLeft(2, '0');
    final seconds = (safe % 60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }

  void selectPreset(int seconds) {
    final clamped = seconds.clamp(15, maxSeconds);
    InstrumentHaptics.instance.restControl();
    _cancelTimer();
    _isRunning = false;
    _isPaused = false;
    _isFinished = false;
    _presetSeconds = clamped;
    _activeTotalSeconds = clamped;
    _remainingSeconds = clamped;
    _safeNotify();
  }

  void adjustBy(int deltaSeconds) {
    final previous = _remainingSeconds;
    final next = (_remainingSeconds + deltaSeconds).clamp(
      minSeconds,
      maxSeconds,
    );
    _remainingSeconds = next;
    if (next > _activeTotalSeconds) {
      _activeTotalSeconds = next;
    }
    if (next == 0) {
      _cancelTimer();
      _isRunning = false;
      _isPaused = false;
      _isFinished = true;
      if (previous > 0) {
        InstrumentHaptics.instance.restFinished(manual: true);
      }
    } else {
      _isFinished = false;
      InstrumentHaptics.instance.restControl(isAdjust: true);
    }
    _safeNotify();
  }

  void start() {
    if (_isRunning) return;
    if (_remainingSeconds <= 0) {
      _remainingSeconds = _presetSeconds;
      _activeTotalSeconds = _presetSeconds;
    }
    _isFinished = false;
    _isPaused = false;
    _isRunning = true;
    InstrumentHaptics.instance.restControl(isStart: true);
    _startPeriodicTimer();
    _safeNotify();
  }

  void pause() {
    if (!_isRunning) return;
    _cancelTimer();
    _isRunning = false;
    _isPaused = true;
    InstrumentHaptics.instance.restControl(isPause: true);
    _safeNotify();
  }

  void toggleStartPause() {
    if (_isRunning) {
      pause();
    } else {
      start();
    }
  }

  void reset() {
    _cancelTimer();
    _isRunning = false;
    _isPaused = false;
    _isFinished = false;
    _activeTotalSeconds = _presetSeconds;
    _remainingSeconds = _presetSeconds;
    InstrumentHaptics.instance.restControl(isReset: true);
    _safeNotify();
  }

  void startFreshRest() {
    _cancelTimer();
    _activeTotalSeconds = _presetSeconds;
    _remainingSeconds = _presetSeconds;
    _isFinished = false;
    _isPaused = false;
    _isRunning = true;
    _startPeriodicTimer();
    _safeNotify();
  }

  void setAutoStartOnSetComplete(bool value) {
    if (_autoStartOnSetComplete == value) return;
    _autoStartOnSetComplete = value;
    _safeNotify();
  }

  void toggleAutoStart() {
    final next = !_autoStartOnSetComplete;
    InstrumentHaptics.instance.switchToggled(value: next);
    setAutoStartOnSetComplete(next);
  }

  void _startPeriodicTimer() {
    _cancelTimer();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
  }

  void _tick() {
    if (_disposed || !_isRunning) return;
    if (_remainingSeconds <= 1) {
      _remainingSeconds = 0;
      _isRunning = false;
      _isFinished = true;
      _cancelTimer();
      InstrumentHaptics.instance.restFinished(manual: false);
    } else {
      _remainingSeconds -= 1;
      if (_remainingSeconds <= 3) {
        InstrumentHaptics.instance.restCountdownTick(_remainingSeconds);
      }
    }
    _safeNotify();
  }

  void _cancelTimer() {
    _timer?.cancel();
    _timer = null;
  }

  void _safeNotify() {
    if (!_disposed) {
      _countdownNotifier.value = (
        remainingSeconds: _remainingSeconds,
        progress: progress,
      );
      _chromeNotifier.value = (
        isRunning: _isRunning,
        isPaused: _isPaused,
        isFinished: _isFinished,
        presetSeconds: _presetSeconds,
        autoStartOnSetComplete: _autoStartOnSetComplete,
      );
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _cancelTimer();
    _countdownNotifier.dispose();
    _chromeNotifier.dispose();
    super.dispose();
  }
}

/// Single-contour (`Max Border Depth = 1`) tabular inter-set rest countdown module.
class RestTimerModule extends StatelessWidget {
  final RestTimerController controller;
  final List<int> presets;
  final Color? accentColor;

  const RestTimerModule({
    super.key,
    required this.controller,
    this.presets = RestTimerController.defaultPresets,
    this.accentColor,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final instrument = InstrumentTheme.of(context);
    final dimensions = UiDimensions.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final isLiveExecution =
        AmbientScaffoldShell.currentEnvironmentOf(context)?.state ==
            TrainingEnvironmentState.liveExecution;

    final hairline =
        (isDark ? instrument.hairlineBorder : scheme.outlineVariant)
            .withValues(alpha: isDark ? 0.85 : 0.55);

    return RepaintBoundary(
      child: ValueListenableBuilder<
          ({
            bool isRunning,
            bool isPaused,
            bool isFinished,
            int presetSeconds,
            bool autoStartOnSetComplete,
          })>(
        valueListenable: controller.chromeListenable,
        builder: (context, chrome, _) {
          final bool isFinished = chrome.isFinished;
          final bool isRunning = chrome.isRunning;
          final bool isPaused = chrome.isPaused;

          final String statusLabel = isFinished
              ? l10n.restTimerStatusDone
              : isRunning
                  ? l10n.restTimerStatusResting
                  : isPaused
                      ? l10n.restTimerStatusPaused
                      : l10n.restTimerStatusReady;

          final Color baseAccent = accentColor ??
              (isLiveExecution
                  ? instrument.executionAccent
                  : instrument.workingAura);

          final Color statusAccent = isFinished
              ? instrument.successColor
              : isPaused
                  ? instrument.moderateEffortColor
                  : baseAccent;

          final countdownStyle = InstrumentTheme.tabular(
            (theme.textTheme.headlineMedium ?? const TextStyle(fontSize: 28))
                .copyWith(
              fontWeight: FontWeight.w800,
              letterSpacing: -0.5,
              color: isFinished ? instrument.successColor : scheme.onSurface,
            ),
          );

          final progressBar = ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: SizedBox(
              height: 4,
              width: double.infinity,
              child: ColoredBox(
                color:
                    scheme.onSurface.withValues(alpha: isDark ? 0.12 : 0.08),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: ValueListenableBuilder<
                      ({int remainingSeconds, double progress})>(
                    valueListenable: controller.countdownListenable,
                    builder: (context, countdown, fillChild) {
                      return disableAnimations
                          ? FractionallySizedBox(
                              widthFactor: countdown.progress,
                              child: fillChild,
                            )
                          : AnimatedFractionallySizedBox(
                              duration: InstrumentMotion.snappyDuration,
                              curve: InstrumentMotion.snappyClampedCurve,
                              widthFactor: countdown.progress,
                              child: fillChild,
                            );
                    },
                    child: ColoredBox(color: statusAccent),
                  ),
                ),
              ),
            ),
          );

          return InstrumentSurface(
            key: const ValueKey('rest_timer_module'),
            tier: GlassTier.card,
            accentColor: statusAccent,
            borderRadius: BorderRadius.circular(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    dimensions.cardPadding,
                    14,
                    dimensions.cardPadding,
                    12,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 10,
                        runSpacing: 8,
                        children: [
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                l10n.restTimerEyebrow,
                                style: InstrumentTheme.microLabel(
                                  context,
                                  color: statusAccent,
                                ),
                              ),
                              const SizedBox(height: 2),
                              ValueListenableBuilder<
                                  ({int remainingSeconds, double progress})>(
                                valueListenable: controller.countdownListenable,
                                builder: (context, countdown, _) {
                                  return Text(
                                    RestTimerController.formatSeconds(
                                      countdown.remainingSeconds,
                                    ),
                                    key: const ValueKey('rest_timer_countdown'),
                                    style: countdownStyle,
                                  );
                                },
                              ),
                            ],
                          ),
                          Wrap(
                            spacing: 8,
                            runSpacing: 6,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              InstrumentStatusPill(
                                key: const ValueKey('rest_timer_status'),
                                label: statusLabel,
                                icon: isFinished
                                    ? Icons.check_circle_outline_rounded
                                    : Icons.timer_outlined,
                                color: statusAccent,
                              ),
                              ConstrainedBox(
                                constraints: const BoxConstraints(
                                  minWidth: 48,
                                  minHeight: 48,
                                ),
                                child: InstrumentSelectablePill(
                                  key: const ValueKey(
                                    'rest_timer_autostart_toggle',
                                  ),
                                  label: chrome.autoStartOnSetComplete
                                      ? l10n.restTimerAutoOn
                                      : l10n.restTimerAutoOff,
                                  icon: Icons.bolt_rounded,
                                  selected: chrome.autoStartOnSetComplete,
                                  bordered: false,
                                  emitHaptic: false,
                                  accentColor: statusAccent,
                                  onTap: controller.toggleAutoStart,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      progressBar,
                    ],
                  ),
                ),
                Container(height: 1, color: hairline),
                Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: dimensions.cardPadding,
                    vertical: 8,
                  ),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: presets.map((seconds) {
                      final selected = chrome.presetSeconds == seconds;
                      return ConstrainedBox(
                        constraints: const BoxConstraints(
                          minWidth: 48,
                          minHeight: 48,
                        ),
                        child: InstrumentSelectablePill(
                          key: ValueKey('rest_timer_preset_${seconds}s'),
                          label: '${seconds}s',
                          selected: selected,
                          bordered: false,
                          emitHaptic: false,
                          accentColor: statusAccent,
                          onTap: () => controller.selectPreset(seconds),
                        ),
                      );
                    }).toList(growable: false),
                  ),
                ),
                Container(height: 1, color: hairline),
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    dimensions.cardPadding,
                    10,
                    dimensions.cardPadding,
                    12,
                  ),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      _RestControlPill(
                        key: const ValueKey('rest_timer_minus_15'),
                        label: '-15s',
                        onTap: () => controller.adjustBy(-15),
                      ),
                      _RestControlPill(
                        key: const ValueKey('rest_timer_toggle'),
                        label: isRunning
                            ? l10n.restTimerPause
                            : l10n.restTimerStart,
                        icon: isRunning
                            ? Icons.pause_rounded
                            : Icons.play_arrow_rounded,
                        emphasized: true,
                        accentColor: statusAccent,
                        onTap: controller.toggleStartPause,
                      ),
                      _RestControlPill(
                        key: const ValueKey('rest_timer_plus_15'),
                        label: '+15s',
                        onTap: () => controller.adjustBy(15),
                      ),
                      _RestControlPill(
                        key: const ValueKey('rest_timer_reset'),
                        label: l10n.resetLabel,
                        icon: Icons.refresh_rounded,
                        onTap: controller.reset,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// Borderless tonal control pill enforcing >= 48x48dp tap target and Max Border Depth = 1.
class _RestControlPill extends StatelessWidget {
  final String label;
  final IconData? icon;
  final bool emphasized;
  final Color? accentColor;
  final VoidCallback onTap;

  const _RestControlPill({
    super.key,
    required this.label,
    this.icon,
    this.emphasized = false,
    this.accentColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final instrument = InstrumentTheme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final accent = accentColor ?? instrument.workingAura;

    final Color bg = emphasized
        ? accent.withValues(alpha: isDark ? 0.24 : 0.16)
        : (isDark
              ? InstrumentPalette.obsidianSlotHigh.withValues(alpha: 0.78)
              : scheme.surfaceContainerHigh.withValues(alpha: 0.72));
    final Color fg = emphasized
        ? (isDark ? accent : scheme.primary)
        : scheme.onSurface;

    return Semantics(
      button: true,
      label: label,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(999),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            child: Ink(
              decoration: BoxDecoration(
                color: bg,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    if (icon != null) ...[
                      Icon(icon, size: 17, color: fg),
                      const SizedBox(width: 6),
                    ],
                    Flexible(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: InstrumentTheme.tabular(
                          (theme.textTheme.labelLarge ?? const TextStyle())
                              .copyWith(
                            color: fg,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
