import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:workout_app/config/theme/instrument_motion.dart';
import 'package:workout_app/config/theme/instrument_theme.dart';
import 'package:workout_app/providers/ambient_environment_provider.dart';
import 'package:workout_app/providers/app_surface_mode_provider.dart';
import 'package:workout_app/services/instrument_audio.dart';
import 'package:workout_app/services/instrument_haptics.dart';
import 'package:workout_app/services/instrument_parallax.dart';

@immutable
class _AmbientStagePayload {
  final TrainingEnvironmentData environment;
  final bool showAura;

  const _AmbientStagePayload({
    required this.environment,
    required this.showAura,
  });

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is _AmbientStagePayload &&
          environment == other.environment &&
          showAura == other.showAura;

  @override
  int get hashCode => Object.hash(environment, showAura);
}

/// Coordinates active screen [TrainingEnvironmentData] for a single root
/// [GlobalAmbientStage] behind all routes and tabs.
class _AmbientStageController extends ChangeNotifier {
  static const _AmbientStagePayload _defaultPayload = _AmbientStagePayload(
    environment: TrainingEnvironmentData.idle(),
    showAura: true,
  );

  final Map<Object, _AmbientStagePayload> _entries =
      <Object, _AmbientStagePayload>{};
  bool _notifyScheduled = false;
  bool _disposed = false;

  _AmbientStagePayload get current =>
      _entries.isEmpty ? _defaultPayload : _entries.values.last;

  void activate(
    Object token,
    TrainingEnvironmentData environment, {
    required bool showAura,
  }) {
    final next = _AmbientStagePayload(
      environment: environment,
      showAura: showAura,
    );
    final before = current;
    final existing = _entries[token];
    if (existing == next &&
        _entries.isNotEmpty &&
        identical(_entries.keys.last, token)) {
      return;
    }
    _entries.remove(token);
    _entries[token] = next;
    if (before != current) {
      _scheduleNotify();
    }
  }

  void deactivate(Object token) {
    if (!_entries.containsKey(token)) return;
    final before = current;
    _entries.remove(token);
    if (before != current) {
      _scheduleNotify();
    }
  }

  void _scheduleNotify() {
    if (_disposed) return;
    final phase = SchedulerBinding.instance.schedulerPhase;
    if (phase == SchedulerPhase.idle ||
        phase == SchedulerPhase.postFrameCallbacks) {
      notifyListeners();
      return;
    }
    if (_notifyScheduled) return;
    _notifyScheduled = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _notifyScheduled = false;
      if (!_disposed) {
        notifyListeners();
      }
    });
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

class _AmbientStageScope extends InheritedWidget {
  final _AmbientStageController controller;

  const _AmbientStageScope({
    required this.controller,
    required super.child,
  });

  static _AmbientStageController? maybeOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<_AmbientStageScope>()
      ?.controller;

  @override
  bool updateShouldNotify(covariant _AmbientStageScope oldWidget) =>
      !identical(controller, oldWidget.controller);
}

Color _resolveSecondaryAuraColor(
  TrainingEnvironmentData env,
  InstrumentTheme instrument,
) {
  return switch (env.state) {
    TrainingEnvironmentState.cnsStorm => InstrumentPalette.stormCoral,
    TrainingEnvironmentState.deload => instrument.workingAura,
    TrainingEnvironmentState.workingVolume => instrument.deloadAura,
    TrainingEnvironmentState.liveExecution => env.accentColor(instrument),
  };
}

/// Root persistent obsidian canvas and continuously drifting physiological aura
/// placed in `MaterialApp.builder` behind the entire [Navigator].
///
/// Keeping one aura layer behind transparent routes and screens prevents phase
/// resets or hard page-edge gradient seams during navigation and ensures every
/// screen in the app inherits the ambient atmosphere.
class GlobalAmbientStage extends StatefulWidget {
  final Widget child;
  final bool? disableAnimationsOverride;

  const GlobalAmbientStage({
    super.key,
    required this.child,
    this.disableAnimationsOverride,
  });

  @override
  State<GlobalAmbientStage> createState() => _GlobalAmbientStageState();
}

class _GlobalAmbientStageState extends State<GlobalAmbientStage> {
  final _AmbientStageController _controller = _AmbientStageController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final instrument = InstrumentTheme.of(context);
    final reducedMotion = widget.disableAnimationsOverride ??
        MediaQuery.disableAnimationsOf(context);
    final activeEnv = _controller.current.environment;
    InstrumentHaptics.instance.syncEnvironment(
      reducedMotion: reducedMotion,
      isLiveExecution:
          activeEnv.state == TrainingEnvironmentState.liveExecution,
    );
    InstrumentParallax.instance.syncEnvironment(
      reducedMotion: reducedMotion,
      isLiveExecution:
          activeEnv.state == TrainingEnvironmentState.liveExecution,
    );
    InstrumentAudio.instance.syncEnvironment(
      reducedMotion: reducedMotion,
    );
    final canvasColor =
        isDark ? InstrumentPalette.obsidianCanvas : theme.scaffoldBackgroundColor;

    return _AmbientStageScope(
      controller: _controller,
      child: Stack(
        fit: StackFit.expand,
        children: [
          ColoredBox(color: canvasColor),
          AnimatedBuilder(
            animation: _controller,
            builder: (context, _) {
              final active = _controller.current;
              final env = active.environment;
              final suppressAura = !active.showAura;
              final auraColor = env.accentColor(instrument);
              final isStorm = env.state == TrainingEnvironmentState.cnsStorm;
              return _DriftingAmbientAura(
                auraColor: auraColor,
                secondaryColor: _resolveSecondaryAuraColor(env, instrument),
                isDark: isDark,
                isStorm: isStorm,
                reducedMotion: reducedMotion,
                suppressed: suppressAura,
              );
            },
          ),
          Theme(
            data: theme.copyWith(scaffoldBackgroundColor: Colors.transparent),
            child: widget.child,
          ),
        ],
      ),
    );
  }
}

/// Seamless foreground widget glide transition builder used across routes so
/// navigation moves UI modules over [GlobalAmbientStage] without page-edge
/// gradient cuts.
class SeamlessWidgetPageTransitionsBuilder extends PageTransitionsBuilder {
  const SeamlessWidgetPageTransitionsBuilder();

  @override
  Duration get transitionDuration => const Duration(milliseconds: 340);

  @override
  Duration get reverseTransitionDuration =>
      InstrumentMotion.routeReverseDuration;

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (InstrumentMotion.isReducedMotion(context)) {
      return child;
    }

    final enterSlide = Tween<Offset>(
      begin: const Offset(0.06, 0),
      end: Offset.zero,
    ).animate(
      CurvedAnimation(parent: animation, curve: InstrumentMotion.routeCurve),
    );
    final enterFade = CurvedAnimation(
      parent: animation,
      curve: Interval(0.12, 1.0, curve: InstrumentMotion.routeCurve),
    );
    final enterScale = Tween<double>(
      begin: 0.982,
      end: 1.0,
    ).animate(
      CurvedAnimation(parent: animation, curve: InstrumentMotion.routeCurve),
    );

    final exitSlide = Tween<Offset>(
      begin: Offset.zero,
      end: const Offset(-0.05, 0),
    ).animate(
      CurvedAnimation(
        parent: secondaryAnimation,
        curve: InstrumentMotion.routeCurve,
      ),
    );
    final exitFade = Tween<double>(
      begin: 1.0,
      end: 0.0,
    ).animate(
      CurvedAnimation(
        parent: secondaryAnimation,
        curve: Interval(0.0, 0.55, curve: InstrumentMotion.routeCurve),
      ),
    );
    final exitScale = Tween<double>(
      begin: 1.0,
      end: 0.985,
    ).animate(
      CurvedAnimation(
        parent: secondaryAnimation,
        curve: InstrumentMotion.routeCurve,
      ),
    );

    return FadeTransition(
      opacity: exitFade,
      child: SlideTransition(
        position: exitSlide,
        child: ScaleTransition(
          scale: exitScale,
          child: FadeTransition(
            opacity: enterFade,
            child: SlideTransition(
              position: enterSlide,
              child: ScaleTransition(
                scale: enterScale,
                child: child,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Native iOS/macOS Cupertino push/pop transition wrapper (preserving edge-swipe
/// back gestures) that snaps directly to [child] when reduced motion is active
/// and cross-fades transparent routes so outgoing and incoming text never collide
/// over the shared [GlobalAmbientStage].
class ReducedMotionCupertinoPageTransitionsBuilder
    extends PageTransitionsBuilder {
  const ReducedMotionCupertinoPageTransitionsBuilder();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (InstrumentMotion.isReducedMotion(context)) {
      return child;
    }
    final enterFade = CurvedAnimation(
      parent: animation,
      curve: const Interval(0.18, 0.85, curve: Curves.easeInOut),
    );
    final exitFade = Tween<double>(begin: 1.0, end: 0.0).animate(
      CurvedAnimation(
        parent: secondaryAnimation,
        curve: const Interval(0.0, 0.42, curve: Curves.easeOut),
      ),
    );
    final fadedChild = FadeTransition(
      opacity: exitFade,
      child: FadeTransition(
        opacity: enterFade,
        child: child,
      ),
    );
    return const CupertinoPageTransitionsBuilder().buildTransitions<T>(
      route,
      context,
      animation,
      secondaryAnimation,
      fadedChild,
    );
  }
}

/// Layer 0 continuous obsidian canvas and top physiological radial aura shell.
///
/// Wraps [Scaffold] with `extendBody: true` and `extendBodyBehindAppBar: true`
/// so detached glass orbs/pills and scrolling telemetry cards share one
/// unbroken ambient surface.
///
/// Inside [GlobalAmbientStage], forwards its active [environment] to the shared
/// root aura so transitions remain continuous without duplicating gradient layers.
/// When rendered standalone (e.g. isolated widget tests), renders the cached
/// [RepaintBoundary] drifting aura locally. Automatically suppresses decorative
/// gradients and animations during [TrainingEnvironmentState.liveExecution] or
/// when `MediaQuery.disableAnimations` is true.
class AmbientScaffoldShell extends StatefulWidget {
  final TrainingEnvironmentData environment;
  final PreferredSizeWidget? appBar;
  final Widget body;
  final Widget? bottomNavigationBar;
  final Widget? floatingActionButton;
  final FloatingActionButtonLocation? floatingActionButtonLocation;
  final bool extendBody;
  final bool extendBodyBehindAppBar;
  final bool showAura;
  final bool featherTopEdge;
  final bool? disableAnimationsOverride;

  const AmbientScaffoldShell({
    super.key,
    this.environment = const TrainingEnvironmentData.idle(),
    this.appBar,
    required this.body,
    this.bottomNavigationBar,
    this.floatingActionButton,
    this.floatingActionButtonLocation,
    this.extendBody = true,
    this.extendBodyBehindAppBar = true,
    this.showAura = true,
    this.featherTopEdge = true,
    this.disableAnimationsOverride,
  });

  /// Returns `true` when mounted underneath a root [GlobalAmbientStage].
  static bool isHosted(BuildContext context) =>
      _AmbientStageScope.maybeOf(context) != null;

  /// Returns the currently active stage [TrainingEnvironmentData] when hosted
  /// under [GlobalAmbientStage], or `null` otherwise.
  static TrainingEnvironmentData? currentEnvironmentOf(BuildContext context) =>
      _AmbientStageScope.maybeOf(context)?.current.environment;

  /// Recommended top padding for scroll views underneath a detached header bar.
  static double topContentInset(BuildContext context, {double extra = 12}) {
    final safeTop = MediaQuery.paddingOf(context).top;
    return safeTop + kToolbarHeight + extra;
  }

  /// Recommended bottom padding for scroll views floating behind [CustomBottomNavBar].
  static double bottomContentInset(BuildContext context, {double extra = 16}) {
    final safeBottom = MediaQuery.paddingOf(context).bottom;
    return safeBottom + 56 + extra;
  }

  @override
  State<AmbientScaffoldShell> createState() => _AmbientScaffoldShellState();
}

class _AmbientScaffoldShellState extends State<AmbientScaffoldShell> {
  _AmbientStageController? _stage;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final nextStage = _AmbientStageScope.maybeOf(context);
    if (!identical(_stage, nextStage)) {
      _stage?.deactivate(this);
      _stage = nextStage;
    }
    _syncStage();
  }

  @override
  void didUpdateWidget(covariant AmbientScaffoldShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.environment != widget.environment ||
        oldWidget.showAura != widget.showAura) {
      _syncStage();
    }
  }

  void _syncStage() {
    final stage = _stage;
    if (stage == null || !mounted) return;
    final route = ModalRoute.of(context);
    final routeCurrent = route?.isCurrent ?? true;
    // Keep the underlying route's atmosphere active when a non-opaque PopupRoute
    // (bottom sheet or dialog) is pushed on top; PageRoutes drive secondaryAnimation.
    final coveredByPopupOnly = route != null &&
        !routeCurrent &&
        route.isActive &&
        route.secondaryAnimation?.status == AnimationStatus.dismissed;
    final tickerEnabled = TickerMode.of(context);
    if ((routeCurrent || coveredByPopupOnly) && tickerEnabled) {
      stage.activate(this, widget.environment, showAura: widget.showAura);
      final reducedMotion = widget.disableAnimationsOverride ??
          MediaQuery.disableAnimationsOf(context);
      InstrumentHaptics.instance.syncEnvironment(
        isLiveExecution:
            widget.environment.state == TrainingEnvironmentState.liveExecution,
      );
      InstrumentParallax.instance.syncEnvironment(
        reducedMotion: reducedMotion,
        isLiveExecution:
            widget.environment.state == TrainingEnvironmentState.liveExecution,
      );
      InstrumentAudio.instance.syncEnvironment(
        reducedMotion: reducedMotion,
      );
      InstrumentHaptics.instance.environmentChanged(
        widget.environment.state,
        isIdle: widget.environment.isIdle,
      );
    } else {
      stage.deactivate(this);
    }
  }

  @override
  void deactivate() {
    InstrumentHaptics.instance.stopScrollTexture();
    super.deactivate();
  }

  @override
  void dispose() {
    InstrumentHaptics.instance.stopScrollTexture();
    _stage?.deactivate(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isHosted = _stage != null;
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final instrument = InstrumentTheme.of(context);
    final reducedMotion = widget.disableAnimationsOverride ??
        MediaQuery.disableAnimationsOf(context);
    if (!isHosted) {
      InstrumentHaptics.instance.syncEnvironment(
        reducedMotion: reducedMotion,
        isLiveExecution:
            widget.environment.state == TrainingEnvironmentState.liveExecution,
      );
      InstrumentParallax.instance.syncEnvironment(
        reducedMotion: reducedMotion,
        isLiveExecution:
            widget.environment.state == TrainingEnvironmentState.liveExecution,
      );
      InstrumentAudio.instance.syncEnvironment(
        reducedMotion: reducedMotion,
      );
    }
    final suppressAura = !widget.showAura;

    final safeTop = MediaQuery.paddingOf(context).top;
    final featherColor = isDark
        ? InstrumentPalette.obsidianCanvas
        : theme.scaffoldBackgroundColor;
    final canvasColor = isHosted ? Colors.transparent : featherColor;
    final auraColor = widget.environment.accentColor(instrument);
    final isStorm = widget.environment.state == TrainingEnvironmentState.cnsStorm;
    final Widget bodyContent =
        widget.extendBodyBehindAppBar && widget.featherTopEdge && safeTop > 0
            ? Stack(
                fit: StackFit.expand,
                children: [
                  widget.body,
                  ValueListenableBuilder<AppSurfaceMode>(
                    valueListenable: InstrumentSurfaceStyle.instance.mode,
                    builder: (context, surfaceMode, _) {
                      final isGhost =
                          surfaceMode == AppSurfaceMode.ghost ||
                          surfaceMode == AppSurfaceMode.reactiveGhost;
                      final scrimHeight =
                          isGhost ? safeTop + 46 : safeTop + 34;
                      final topAlpha = isGhost
                          ? (isDark ? 0.94 : 0.90)
                          : (isDark ? 0.88 : 0.82);
                      final midAlpha = isGhost
                          ? (isDark ? 0.56 : 0.48)
                          : (isDark ? 0.42 : 0.36);
                      return Positioned(
                        top: 0,
                        left: 0,
                        right: 0,
                        height: scrimHeight,
                        child: IgnorePointer(
                          child: DecoratedBox(
                            key: const ValueKey<String>(
                              'ambient_top_feather_scrim',
                            ),
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [
                                  featherColor.withValues(alpha: topAlpha),
                                  featherColor.withValues(alpha: midAlpha),
                                  Colors.transparent,
                                ],
                                stops: const [0.0, 0.55, 1.0],
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ],
              )
            : widget.body;

    final Widget scrollListenedBody = NotificationListener<ScrollNotification>(
      onNotification: (notification) {
        InstrumentHaptics.instance.handleScrollNotification(notification);
        return false;
      },
      child: bodyContent,
    );

    return Scaffold(
      backgroundColor: canvasColor,
      extendBody: widget.extendBody,
      extendBodyBehindAppBar: widget.extendBodyBehindAppBar,
      appBar: widget.appBar,
      bottomNavigationBar: widget.bottomNavigationBar,
      floatingActionButton: widget.floatingActionButton,
      floatingActionButtonLocation: widget.floatingActionButtonLocation,
      body: isHosted
          ? scrollListenedBody
          : Stack(
              fit: StackFit.expand,
              children: [
                if (!suppressAura)
                  _DriftingAmbientAura(
                    auraColor: auraColor,
                    secondaryColor: _resolveSecondaryAuraColor(
                      widget.environment,
                      instrument,
                    ),
                    isDark: isDark,
                    isStorm: isStorm,
                    reducedMotion: reducedMotion,
                  ),
                scrollListenedBody,
              ],
            ),
    );
  }
}

class _DriftingAmbientAura extends StatefulWidget {
  final Color auraColor;
  final Color secondaryColor;
  final bool isDark;
  final bool isStorm;
  final bool reducedMotion;
  final bool suppressed;

  const _DriftingAmbientAura({
    required this.auraColor,
    required this.secondaryColor,
    required this.isDark,
    required this.isStorm,
    required this.reducedMotion,
    this.suppressed = false,
  });

  @override
  State<_DriftingAmbientAura> createState() => _DriftingAmbientAuraState();
}

class _DriftingAmbientAuraState extends State<_DriftingAmbientAura>
    with TickerProviderStateMixin {
  static const double _baseMorphRate = 1.0 / 14.0;
  static const Duration _colorTransitionDuration = Duration(milliseconds: 420);
  static const int _morphMinFrameIntervalMicros = 33333;

  late final Ticker _morphTicker;
  late final AnimationController _colorController;
  final ValueNotifier<double> _throttledMorph = ValueNotifier<double>(0.0);
  final ValueNotifier<double> _spinNotifier = ValueNotifier<double>(0.0);
  double _morphPhase = 0.0;
  double _spinPhase = 0.0;
  Duration? _lastTickElapsed;
  int _lastMorphUpdateMicros = 0;
  late final Listenable _repaintListenable;
  late final _PlasmaAuraScratch _scratch;

  @override
  void initState() {
    super.initState();
    _morphTicker = createTicker(_onMorphTick);
    _colorController = AnimationController(
      vsync: this,
      duration: _colorTransitionDuration,
      value: 1.0,
    );
    _repaintListenable = Listenable.merge([
      _throttledMorph,
      _spinNotifier,
      _colorController,
      InstrumentParallax.instance.tilt,
      InstrumentAudio.instance.features,
    ]);

    final initialStormMix = widget.isStorm ? 1.0 : 0.0;
    _scratch = _PlasmaAuraScratch(
      fromAuraColor: widget.auraColor,
      toAuraColor: widget.auraColor,
      fromSecondaryColor: widget.secondaryColor,
      toSecondaryColor: widget.secondaryColor,
      fromStormMix: initialStormMix,
      toStormMix: initialStormMix,
    );

    _syncTickerState();
  }

  @override
  void didUpdateWidget(covariant _DriftingAmbientAura oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.reducedMotion != widget.reducedMotion ||
        oldWidget.suppressed != widget.suppressed) {
      _syncTickerState();
    }

    if (oldWidget.auraColor != widget.auraColor ||
        oldWidget.secondaryColor != widget.secondaryColor ||
        oldWidget.isStorm != widget.isStorm) {
      final t = Curves.easeOutCubic.transform(_colorController.value);
      _scratch.fromAuraColor =
          Color.lerp(_scratch.fromAuraColor, _scratch.toAuraColor, t) ??
          _scratch.toAuraColor;
      _scratch.fromSecondaryColor =
          Color.lerp(
            _scratch.fromSecondaryColor,
            _scratch.toSecondaryColor,
            t,
          ) ??
          _scratch.toSecondaryColor;
      _scratch.fromStormMix =
          _scratch.fromStormMix +
          (_scratch.toStormMix - _scratch.fromStormMix) * t;

      _scratch.toAuraColor = widget.auraColor;
      _scratch.toSecondaryColor = widget.secondaryColor;
      _scratch.toStormMix = widget.isStorm ? 1.0 : 0.0;

      if (widget.reducedMotion) {
        _colorController.value = 1.0;
      } else {
        _colorController.forward(from: 0.0);
      }
    }
  }

  void _syncTickerState() {
    if (widget.reducedMotion) {
      if (_morphTicker.isActive) {
        _morphTicker.stop();
      }
      _lastTickElapsed = null;
      _morphPhase = 0.0;
      _spinPhase = 0.0;
      _throttledMorph.value = 0.0;
      _spinNotifier.value = 0.0;
    } else if (widget.suppressed) {
      if (_morphTicker.isActive) {
        _morphTicker.stop();
      }
      _lastTickElapsed = null;
    } else if (!_morphTicker.isActive) {
      _lastTickElapsed = null;
      _morphTicker.start();
    }
  }

  void _onMorphTick(Duration elapsed) {
    final prev = _lastTickElapsed;
    _lastTickElapsed = elapsed;
    final dt = prev == null
        ? 0.0
        : ((elapsed - prev).inMicroseconds / 1e6).clamp(0.0, 0.05);

    final feat = (!widget.reducedMotion && InstrumentAudio.instance.isEffectActive)
        ? InstrumentAudio.instance.features.value
        : AcousticFeatures.zero;
    final morphRate = _baseMorphRate * (1.0 + 1.65 * feat.mid + 0.55 * feat.flux);
    _morphPhase = (_morphPhase + dt * morphRate) % 1.0;
    _spinPhase += dt * (1.0 + 3.8 * feat.air + 4.5 * feat.growlGrit);

    // Smooth full-RGB spectral accumulators (zero allocations, no strobing).
    if (!widget.reducedMotion &&
        InstrumentAudio.instance.isColorShiftActive &&
        !feat.isZero) {
      final weights = AcousticFeatures.spectralRgbWeights(feat);
      final gainB = 1.0 - math.exp(-dt / 1.5);
      final gainG = 1.0 - math.exp(-dt / 1.5);
      final gainR = 1.0 - math.exp(-dt / 1.0);
      _scratch.spectralBlue += (weights.blue - _scratch.spectralBlue) * gainB;
      _scratch.spectralGreen += (weights.green - _scratch.spectralGreen) * gainG;
      _scratch.spectralRed += (weights.red - _scratch.spectralRed) * gainR;

      final energy = math.max(
        feat.rms,
        math.max(feat.bass, math.max(feat.growl, feat.air)),
      );
      final targetBlend = (energy * 3.2).clamp(0.0, 1.0);
      final blendTau = targetBlend > _scratch.moodBlend ? 0.65 : 2.2;
      _scratch.moodBlend +=
          (targetBlend - _scratch.moodBlend) * (1.0 - math.exp(-dt / blendTau));
    } else {
      final decay = 1.0 - math.exp(-dt / 2.0);
      _scratch.moodBlend += (0.0 - _scratch.moodBlend) * decay;
      if (_scratch.moodBlend < 0.005) {
        _scratch.moodBlend = 0.0;
        _scratch.spectralBlue = 0.0;
        _scratch.spectralGreen = 0.0;
        _scratch.spectralRed = 0.0;
      }
    }

    final nowMicros =
        SchedulerBinding.instance.currentFrameTimeStamp.inMicroseconds;
    final delta = nowMicros - _lastMorphUpdateMicros;
    if (_colorController.isAnimating ||
        _morphPhase == 0.0 ||
        delta < 0 ||
        delta >= _morphMinFrameIntervalMicros) {
      _lastMorphUpdateMicros = nowMicros;
      _throttledMorph.value = _morphPhase;
      _spinNotifier.value = _spinPhase;
    }
  }

  @override
  void dispose() {
    _morphTicker.dispose();
    _throttledMorph.dispose();
    _spinNotifier.dispose();
    _colorController.dispose();
    super.dispose();
  }

  static const double _topOverflow = 190.0;
  static const double _bottomOverflow = 190.0;
  static const double _lowerOverflow = 130.0;
  static const double _lowerTopOverflow = 120.0;

  @override
  Widget build(BuildContext context) {
    final viewportHeight = MediaQuery.sizeOf(context).height;
    final halfSpanHeight = (viewportHeight * 0.54).clamp(320.0, 760.0);
    final layerHeight = _topOverflow + halfSpanHeight + _bottomOverflow;
    final lowerSpanHeight = (viewportHeight * 0.32).clamp(200.0, 440.0);
    final lowerLayerHeight =
        _lowerOverflow + lowerSpanHeight + _lowerTopOverflow;

    final painter = _PlasmaAuraPainter(
      morphAnimation: _throttledMorph,
      spinPhase: _spinNotifier,
      acousticFeatures: InstrumentAudio.instance.features,
      colorAnimation: _colorController,
      parallaxTilt: InstrumentParallax.instance.tilt,
      repaint: _repaintListenable,
      scratch: _scratch,
      isDark: widget.isDark,
      reducedMotion: widget.reducedMotion,
      viewportHeight: viewportHeight,
      topOverflow: _topOverflow,
    );

    final lowerPainter = _PlasmaAuraPainter(
      morphAnimation: _throttledMorph,
      spinPhase: _spinNotifier,
      acousticFeatures: InstrumentAudio.instance.features,
      colorAnimation: _colorController,
      parallaxTilt: InstrumentParallax.instance.tilt,
      repaint: _repaintListenable,
      scratch: _scratch,
      isDark: widget.isDark,
      reducedMotion: widget.reducedMotion,
      viewportHeight: viewportHeight,
      topOverflow: _lowerOverflow,
      isLower: true,
      alphaScale: 0.60,
      phaseOffset: 0.42,
    );

    final plasmaCanvas = RepaintBoundary(
      child: CustomPaint(
        key: const ValueKey<String>('drifting_ambient_aura'),
        painter: painter,
        size: Size.infinite,
      ),
    );

    final lowerPlasmaCanvas = RepaintBoundary(
      child: CustomPaint(
        key: const ValueKey<String>('drifting_lower_ambient_aura'),
        painter: lowerPainter,
        size: Size.infinite,
      ),
    );

    final opacityDuration = widget.reducedMotion
        ? Duration.zero
        : const Duration(milliseconds: 320);

    final topPositioned = Positioned(
      top: -_topOverflow,
      left: -240,
      right: -240,
      height: layerHeight,
      child: AnimatedOpacity(
        key: const ValueKey<String>('drifting_ambient_aura_opacity'),
        opacity: widget.suppressed ? 0.0 : 1.0,
        duration: opacityDuration,
        curve: Curves.easeOutCubic,
        child: plasmaCanvas,
      ),
    );

    final lowerPositioned = Positioned(
      bottom: -_lowerOverflow,
      left: -200,
      right: -200,
      height: lowerLayerHeight,
      child: AnimatedOpacity(
        key: const ValueKey<String>('drifting_lower_ambient_aura_opacity'),
        opacity: widget.suppressed ? 0.0 : 1.0,
        duration: opacityDuration,
        curve: Curves.easeOutCubic,
        child: lowerPlasmaCanvas,
      ),
    );

    return Positioned.fill(
      child: IgnorePointer(
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            topPositioned,
            lowerPositioned,
          ],
        ),
      ),
    );
  }
}

@immutable
class _PlasmaStarSpec {
  final int points;
  final int tier;
  final double baseXNorm;
  final double baseYNorm;
  final double slideX;
  final double slideY;
  final double wobbleX;
  final double wobbleY;
  final double radius;
  final double innerRatio;
  final int cycles;
  final double phaseOffset;
  final double baseAngle;
  final double spinRadians;
  final double spinDirection;
  final int twinkleFreq;
  final bool useSecondaryColor;
  final bool hasHalo;
  final double baseAlpha;

  const _PlasmaStarSpec({
    required this.points,
    required this.tier,
    required this.baseXNorm,
    required this.baseYNorm,
    required this.slideX,
    required this.slideY,
    required this.wobbleX,
    required this.wobbleY,
    required this.radius,
    required this.innerRatio,
    required this.cycles,
    required this.phaseOffset,
    required this.baseAngle,
    required this.spinRadians,
    required this.spinDirection,
    required this.twinkleFreq,
    required this.useSecondaryColor,
    required this.hasHalo,
    required this.baseAlpha,
  });
}

/// Persistent per-instance scratch buffers and reusable GPU paint/path state
/// owned by [_DriftingAmbientAuraState] so neither per-frame ticks nor widget
/// rebuilds re-allocate control point lists, paths, paints, or color lists.
class _PlasmaAuraScratch {
  Color fromAuraColor;
  Color toAuraColor;
  Color fromSecondaryColor;
  Color toSecondaryColor;
  double fromStormMix;
  double toStormMix;

  // Smoothed full-RGB spectral mood accumulators (Blue / Green / Red).
  double spectralBlue = 0.0;
  double spectralGreen = 0.0;
  double spectralRed = 0.0;
  double moodBlend = 0.0;

  final Float32List ctrlX = Float32List(_PlasmaAuraPainter._controlPointCount);
  final Float32List ctrlY = Float32List(_PlasmaAuraPainter._controlPointCount);

  final Path blobPath = Path();

  final Paint coronaPaint = Paint()..style = PaintingStyle.fill;

  final Paint tendrilPaint = Paint()..style = PaintingStyle.fill;

  final Paint corePaint = Paint()..style = PaintingStyle.fill;

  final Paint starPaint = Paint()..style = PaintingStyle.fill;
  final Paint haloPaint = Paint()..style = PaintingStyle.fill;

  final List<Color> twoColorScratch = List<Color>.filled(2, Colors.transparent);
  final List<Color> fiveColorScratch = List<Color>.filled(
    5,
    Colors.transparent,
  );

  _PlasmaAuraScratch({
    required this.fromAuraColor,
    required this.toAuraColor,
    required this.fromSecondaryColor,
    required this.toSecondaryColor,
    required this.fromStormMix,
    required this.toStormMix,
  });
}

class _PlasmaAuraPainter extends CustomPainter {
  final ValueListenable<double> morphAnimation;
  final ValueListenable<double> spinPhase;
  final ValueListenable<AcousticFeatures> acousticFeatures;
  final Animation<double> colorAnimation;
  final ValueListenable<Offset> parallaxTilt;
  final _PlasmaAuraScratch scratch;
  final bool isDark;
  final bool reducedMotion;
  final double viewportHeight;
  final double topOverflow;
  final bool isLower;
  final double alphaScale;
  final double phaseOffset;

  _PlasmaAuraPainter({
    required this.morphAnimation,
    required this.spinPhase,
    required this.acousticFeatures,
    required this.colorAnimation,
    required this.parallaxTilt,
    required Listenable repaint,
    required this.scratch,
    required this.isDark,
    required this.reducedMotion,
    required this.viewportHeight,
    required this.topOverflow,
    this.isLower = false,
    this.alphaScale = 1.0,
    this.phaseOffset = 0.0,
  }) : super(repaint: repaint);

  static const int _controlPointCount = 12;
  static const List<double> _plasmaStops = <double>[
    0.0,
    0.24,
    0.52,
    0.78,
    1.0,
  ];

  static final Float32List _cosTheta = Float32List.fromList(
    List<double>.generate(
      _controlPointCount,
      (i) => math.cos((i / _controlPointCount) * 2 * math.pi),
      growable: false,
    ),
  );

  static final Float32List _sinTheta = Float32List.fromList(
    List<double>.generate(
      _controlPointCount,
      (i) => math.sin((i / _controlPointCount) * 2 * math.pi),
      growable: false,
    ),
  );

  static final Float32List _theta2 = Float32List.fromList(
    List<double>.generate(
      _controlPointCount,
      (i) => 2.0 * (i / _controlPointCount) * 2 * math.pi,
      growable: false,
    ),
  );

  static final Float32List _theta3 = Float32List.fromList(
    List<double>.generate(
      _controlPointCount,
      (i) => 3.0 * (i / _controlPointCount) * 2 * math.pi,
      growable: false,
    ),
  );

  static final Float32List _theta4 = Float32List.fromList(
    List<double>.generate(
      _controlPointCount,
      (i) => 4.0 * (i / _controlPointCount) * 2 * math.pi,
      growable: false,
    ),
  );

  static final Float32List _theta5 = Float32List.fromList(
    List<double>.generate(
      _controlPointCount,
      (i) => 5.0 * (i / _controlPointCount) * 2 * math.pi,
      growable: false,
    ),
  );

  /// Deterministic 16-star celestial field (10 four-point sparkles + 6 five-point
  /// stars across 3 parallax tiers) anchored around the plasma dome.
  static final List<_PlasmaStarSpec> _stars = _generateStars();

  /// Deterministic 9-star secondary celestial field (0.45–0.65x radius scale)
  /// anchored around the lower ambient plasma dome.
  static final List<_PlasmaStarSpec> _lowerStars = _generateLowerStars();

  /// Pre-baked unit-radius (r = 1.0) star paths for each star spec so
  /// [_paintStars] never allocates a [Path] per star per frame.
  static final List<Path> _unitStarPaths = List<Path>.generate(
    _stars.length,
    (i) {
      final spec = _stars[i];
      return spec.points == 4
          ? _buildFourPointStarPath(1.0, spec.innerRatio)
          : _buildFivePointStarPath(1.0, spec.innerRatio);
    },
    growable: false,
  );

  /// Pre-baked unit-radius (r = 1.0) star paths for the lower dome starfield.
  static final List<Path> _unitLowerStarPaths = List<Path>.generate(
    _lowerStars.length,
    (i) {
      final spec = _lowerStars[i];
      return spec.points == 4
          ? _buildFourPointStarPath(1.0, spec.innerRatio)
          : _buildFivePointStarPath(1.0, spec.innerRatio);
    },
    growable: false,
  );

  static List<_PlasmaStarSpec> _generateLowerStars() {
    final rng = math.Random(20261224);
    const total = 9;
    const goldenConjugate = 0.61803398875;

    return List<_PlasmaStarSpec>.generate(total, (i) {
      final int tier;
      if (i < 2) {
        tier = 2;
      } else if (i < 6) {
        tier = 1;
      } else {
        tier = 0;
      }

      final points = tier == 2 ? 4 : (i % 3 == 0 ? 5 : 4);
      final lane = ((i + 0.5) / total) * 2.0 - 1.0;
      final baseXNorm = (lane * 1.15 + (rng.nextDouble() - 0.5) * 0.34)
          .clamp(-1.25, 1.25);
      final baseYNorm = 0.03 + rng.nextDouble() * 0.23;

      final speedScale = tier == 2 ? 0.95 : (tier == 1 ? 0.78 : 0.56);
      final slideX = (rng.nextDouble() * 2.0 - 1.0) * 32.0 * speedScale;
      final slideY = (-16.0 + rng.nextDouble() * 28.0) * speedScale;
      final wobbleX = (4.5 + rng.nextDouble() * 7.5) * speedScale;
      final wobbleY = (4.0 + rng.nextDouble() * 6.5) * speedScale;

      final radiusScale = 0.45 + rng.nextDouble() * 0.20;
      final baseRadius = switch (tier) {
        2 => 9.2 + rng.nextDouble() * 2.0,
        1 => 5.6 + rng.nextDouble() * 2.6,
        _ => 3.5 + rng.nextDouble() * 1.4,
      };
      final radius = baseRadius * radiusScale;
      final innerRatio = points == 4
          ? (0.06 + rng.nextDouble() * 0.06)
          : (0.37 + rng.nextDouble() * 0.05);

      final cycles = switch (tier) {
        2 => (i.isEven ? 2 : 1),
        1 => (i % 3 == 0 ? 3 : 2),
        _ => (i.isEven ? 2 : 1),
      };
      final phaseOffset = (i * goldenConjugate + rng.nextDouble() * 0.14) % 1.0;

      final baseAngle = rng.nextDouble() * 2 * math.pi;
      final spinRadians = (0.55 + rng.nextDouble() * 0.80) * math.pi;
      final spinDirection = i.isEven ? -1.0 : 1.0;
      final twinkleFreq = tier == 2 ? 2 : (1 + (i % 3));

      final baseAlpha = switch (tier) {
        2 => 0.68,
        1 => 0.48 + rng.nextDouble() * 0.10,
        _ => 0.32 + rng.nextDouble() * 0.08,
      };

      return _PlasmaStarSpec(
        points: points,
        tier: tier,
        baseXNorm: baseXNorm,
        baseYNorm: baseYNorm,
        slideX: slideX,
        slideY: slideY,
        wobbleX: wobbleX,
        wobbleY: wobbleY,
        radius: radius,
        innerRatio: innerRatio,
        cycles: cycles,
        phaseOffset: phaseOffset,
        baseAngle: baseAngle,
        spinRadians: spinRadians,
        spinDirection: spinDirection,
        twinkleFreq: twinkleFreq,
        useSecondaryColor: i.isEven,
        hasHalo: tier == 2,
        baseAlpha: baseAlpha,
      );
    }, growable: false);
  }

  static List<_PlasmaStarSpec> _generateStars() {
    final rng = math.Random(20261210);
    const total = 16;
    const goldenConjugate = 0.61803398875;

    return List<_PlasmaStarSpec>.generate(total, (i) {
      final int tier;
      if (i < 3) {
        tier = 2; // Accent halo sparkles
      } else if (i < 10) {
        tier = 1; // Mid-field 4- and 5-point stars
      } else {
        tier = 0; // Distant micro-motes
      }

      // ~62% 4-point optical sparkles, ~38% 5-point stars; accent tier favors 4-point.
      final points = tier == 2
          ? (i == 2 ? 5 : 4)
          : (i % 3 == 0 ? 5 : 4);

      // Spread X smoothly across [-1.22, +1.22] * baseSpan with jitter.
      final lane = ((i + 0.5) / total) * 2.0 - 1.0;
      final baseXNorm = (lane * 1.12 + (rng.nextDouble() - 0.5) * 0.36)
          .clamp(-1.25, 1.25);

      // Spread Y across the upper ~46% of the viewport height.
      final baseYNorm = 0.04 + rng.nextDouble() * 0.42;

      final speedScale = tier == 2 ? 1.15 : (tier == 1 ? 0.92 : 0.65);
      final slideX = (rng.nextDouble() * 2.0 - 1.0) * 44.0 * speedScale;
      final slideY = (-30.0 + rng.nextDouble() * 42.0) * speedScale;
      final wobbleX = (6.0 + rng.nextDouble() * 10.0) * speedScale;
      final wobbleY = (5.0 + rng.nextDouble() * 9.0) * speedScale;

      final radius = switch (tier) {
        2 => 9.2 + rng.nextDouble() * 2.0,
        1 => 5.6 + rng.nextDouble() * 2.6,
        _ => 3.5 + rng.nextDouble() * 1.4,
      };
      final innerRatio = points == 4
          ? (0.06 + rng.nextDouble() * 0.06)
          : (0.37 + rng.nextDouble() * 0.05);

      // Integer cycle counts guarantee a 100% seamless 14-second loop.
      final cycles = switch (tier) {
        2 => (i.isEven ? 2 : 1),
        1 => (i % 3 == 0 ? 3 : 2),
        _ => (i.isEven ? 2 : 1),
      };
      final phaseOffset = (i * goldenConjugate + rng.nextDouble() * 0.12) % 1.0;

      final baseAngle = rng.nextDouble() * 2 * math.pi;
      final spinRadians = (0.55 + rng.nextDouble() * 0.85) * math.pi;
      final spinDirection = i.isEven ? 1.0 : -1.0;
      final twinkleFreq = tier == 2 ? 2 : (1 + (i % 3));

      final baseAlpha = switch (tier) {
        2 => 0.72,
        1 => 0.52 + rng.nextDouble() * 0.10,
        _ => 0.34 + rng.nextDouble() * 0.10,
      };

      return _PlasmaStarSpec(
        points: points,
        tier: tier,
        baseXNorm: baseXNorm,
        baseYNorm: baseYNorm,
        slideX: slideX,
        slideY: slideY,
        wobbleX: wobbleX,
        wobbleY: wobbleY,
        radius: radius,
        innerRatio: innerRatio,
        cycles: cycles,
        phaseOffset: phaseOffset,
        baseAngle: baseAngle,
        spinRadians: spinRadians,
        spinDirection: spinDirection,
        twinkleFreq: twinkleFreq,
        useSecondaryColor: i % 2 == 1,
        hasHalo: tier == 2,
        baseAlpha: baseAlpha,
      );
    }, growable: false);
  }

  static double _gaussianField(
    double px,
    double py,
    double cx,
    double cy,
    double rx,
    double ry,
  ) {
    final nx = (px - cx) / rx;
    final ny = (py - cy) / ry;
    return math.exp(-0.5 * (nx * nx + ny * ny));
  }

  /// Builds a crisp 4-point concave optical sparkle centered at (0, 0).
  static Path _buildFourPointStarPath(double radius, double curveTightness) {
    final c = radius * curveTightness;
    return Path()
      ..moveTo(0, -radius)
      ..quadraticBezierTo(c, -c, radius, 0)
      ..quadraticBezierTo(c, c, 0, radius)
      ..quadraticBezierTo(-c, c, -radius, 0)
      ..quadraticBezierTo(-c, -c, 0, -radius)
      ..close();
  }

  /// Builds a crisp 5-point star centered at (0, 0).
  static Path _buildFivePointStarPath(double radius, double innerRatio) {
    final inner = radius * innerRatio;
    final path = Path();
    const totalVertices = 10;
    for (var i = 0; i < totalVertices; i++) {
      final r = i.isEven ? radius : inner;
      final angle = -math.pi / 2 + (i * math.pi / 5);
      final x = math.cos(angle) * r;
      final y = math.sin(angle) * r;
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    path.close();
    return path;
  }

  void _paintStars({
    required Canvas canvas,
    required double canvasHeight,
    required double cx,
    required double cy,
    required double domeCx,
    required double domeCy,
    required Offset effectiveTilt,
    required double baseSpan,
    required double coronaRy,
    required double tendrilRy,
    required double coreRy,
    required double morphProgress,
    required double coronaCenterX,
    required double coronaCenterY,
    required double tendrilCenterX,
    required double tendrilCenterY,
    required bool hasCore,
    required double coreCenterX,
    required double coreCenterY,
    required Color auraColor,
    required Color secondaryColor,
    required Color outerAccent,
    required double stormMix,
    required double spinPhaseValue,
    required AcousticFeatures feat,
  }) {
    final stars = isLower ? _lowerStars : _stars;
    final unitPaths = isLower ? _unitLowerStarPaths : _unitStarPaths;
    final flowShiftX = (coronaCenterX - domeCx) * 0.16;
    final flowShiftY = (coronaCenterY - domeCy) * 0.16;
    final starPaint = scratch.starPaint
      ..shader = null
      ..maskFilter = null;
    final haloPaint = scratch.haloPaint..maskFilter = null;
    final twoColors = scratch.twoColorScratch;

    for (var i = 0; i < stars.length; i++) {
      final spec = stars[i];
      // In reducedMotion, render only a calm static subset of stars.
      if (reducedMotion && (spec.tier == 0 || i.isOdd)) continue;

      final baseStarY = isLower
          ? canvasHeight - topOverflow - spec.baseYNorm * viewportHeight
          : topOverflow + spec.baseYNorm * viewportHeight;

      final double u;
      final double lifeFade;
      final double twinkle;
      final double scale;
      final double rotation;
      final double posX;
      final double posY;

      if (reducedMotion) {
        u = 0.5;
        lifeFade = 0.82;
        twinkle = 1.0;
        scale = 0.92;
        rotation = spec.baseAngle;
        posX = cx + spec.baseXNorm * baseSpan;
        posY = baseStarY;
      } else {
        u = (morphProgress * spec.cycles + spec.phaseOffset) % 1.0;
        final sinLife = math.sin(u * math.pi).clamp(0.0, 1.0);
        lifeFade = math.pow(sinLife, 1.25).toDouble();
        if (lifeFade <= 0.01) continue;

        final twinkleWave = math.sin(
          u * 2 * math.pi * spec.twinkleFreq + spec.baseAngle,
        );
        final twinkleDepth = 0.24 + stormMix * 0.10;
        twinkle = (1.0 - twinkleDepth) + twinkleDepth * (0.5 + 0.5 * twinkleWave);
        scale = (0.30 + 0.70 * sinLife) *
            (0.92 + 0.14 * twinkle) *
            (1.0 + 0.32 * feat.flux + 0.18 * feat.treble);
        rotation = spec.baseAngle +
            spec.spinDirection * (u * spec.spinRadians + spinPhaseValue * 0.35);

        final centeredU = u - 0.5;
        final starParallaxScale = switch (spec.tier) {
          2 => -16.0,
          1 => -10.0,
          _ => -5.0,
        };
        final dx =
            spec.slideX * centeredU +
            math.sin(u * 2 * math.pi + spec.baseAngle) * spec.wobbleX +
            flowShiftX +
            effectiveTilt.dx * starParallaxScale;
        final dy =
            spec.slideY * centeredU +
            math.cos(u * math.pi + spec.baseAngle) * spec.wobbleY +
            flowShiftY +
            effectiveTilt.dy * starParallaxScale;
        posX = cx + spec.baseXNorm * baseSpan + dx;
        posY = baseStarY + dy;
      }

      // Couple each star's visibility to the live plasma density at its position.
      final coronaField = _gaussianField(
        posX,
        posY,
        coronaCenterX,
        coronaCenterY,
        baseSpan * 1.35,
        coronaRy * 1.22,
      );
      final tendrilField = _gaussianField(
        posX,
        posY,
        tendrilCenterX,
        tendrilCenterY,
        baseSpan * 1.15,
        tendrilRy * 1.22,
      );
      final coreField = !hasCore
          ? 0.0
          : _gaussianField(
              posX,
              posY,
              coreCenterX,
              coreCenterY,
              baseSpan * 0.90,
              coreRy * 1.25,
            );
      final fieldIntensity =
          (0.70 * coronaField + 0.62 * tendrilField + 0.55 * coreField)
              .clamp(0.0, 1.0);
      if (fieldIntensity <= 0.06) continue;

      final themeScale = isDark ? (1.0 + stormMix * 0.16) : 0.44;
      final alpha =
          (spec.baseAlpha *
                  lifeFade *
                  twinkle *
                  fieldIntensity *
                  themeScale *
                  alphaScale)
              .clamp(0.0, (isDark ? 0.78 : 0.34) * alphaScale);
      if (alpha <= 0.015) continue;

      final tintBase = spec.useSecondaryColor
          ? Color.lerp(secondaryColor, outerAccent, stormMix * 0.45)!
          : auraColor;
      final starColor = isDark
          ? (Color.lerp(
                tintBase,
                Colors.white,
                spec.tier == 2 ? 0.76 : (spec.tier == 1 ? 0.60 : 0.45),
              ) ??
              tintBase)
          : tintBase;

      final drawRadius = spec.radius * scale * (0.85 + 0.22 * fieldIntensity);
      if (drawRadius <= 0.8) continue;

      if (spec.hasHalo) {
        final haloRadius =
            drawRadius * 2.6 * (1.0 + 0.45 * feat.rms + 0.35 * feat.treble);
        final haloPos = Offset(posX, posY);
        twoColors[0] = tintBase.withValues(
          alpha: alpha * (isDark ? 0.42 : 0.26),
        );
        twoColors[1] = Colors.transparent;
        haloPaint
          ..blendMode = isDark ? BlendMode.plus : BlendMode.srcOver
          ..shader = ui.Gradient.radial(haloPos, haloRadius, twoColors);
        canvas.drawCircle(haloPos, haloRadius, haloPaint);
      }

      starPaint
        ..blendMode = (isDark && spec.tier == 2)
            ? BlendMode.plus
            : BlendMode.srcOver
        ..color = starColor.withValues(alpha: alpha);

      canvas.save();
      canvas.translate(posX, posY);
      canvas.rotate(rotation);
      canvas.scale(drawRadius);
      canvas.drawPath(unitPaths[i], starPaint);
      canvas.restore();
    }
  }

  /// Builds a C1-continuous closed cubic spline blob whose radial contour
  /// morphs dynamically via multi-harmonic waves, reusing [scratch] buffers
  /// and [scratch.blobPath] to avoid per-frame heap allocations.
  Path _buildMorphingBlobPath({
    required double centerX,
    required double centerY,
    required double baseRx,
    required double baseRy,
    required double t,
    required int f1,
    required int f2,
    required int f3,
    required double a2,
    required double a3,
    required double a4,
    required double a5,
    required double p2,
    required double p3,
    required double p4,
    required double p5,
    required double rotation,
  }) {
    final cosRot = math.cos(rotation);
    final sinRot = math.sin(rotation);
    final ctrlX = scratch.ctrlX;
    final ctrlY = scratch.ctrlY;
    final tf1p2 = t * f1 + p2;
    final negTf2p3 = -t * f2 + p3;
    final tf2p4 = t * f2 + p4;
    final negTf3p5 = -t * f3 + p5;

    for (var i = 0; i < _controlPointCount; i++) {
      final harmonic =
          1.0 +
          a2 * math.sin(_theta2[i] + tf1p2) +
          a3 * math.cos(_theta3[i] + negTf2p3) +
          a4 * math.sin(_theta4[i] + tf2p4) +
          a5 * math.cos(_theta5[i] + negTf3p5);

      final localX = _cosTheta[i] * baseRx * harmonic;
      final localY = _sinTheta[i] * baseRy * harmonic;

      ctrlX[i] = centerX + localX * cosRot - localY * sinRot;
      ctrlY[i] = centerY + localX * sinRot + localY * cosRot;
    }

    final path = scratch.blobPath..reset();
    path.moveTo(ctrlX[0], ctrlY[0]);
    for (var i = 0; i < _controlPointCount; i++) {
      final prevIdx = i == 0 ? _controlPointCount - 1 : i - 1;
      final nextIdx = i + 1 == _controlPointCount ? 0 : i + 1;
      final afterNextIdx = (i + 2) % _controlPointCount;

      final prevX = ctrlX[prevIdx];
      final prevY = ctrlY[prevIdx];
      final currX = ctrlX[i];
      final currY = ctrlY[i];
      final nextX = ctrlX[nextIdx];
      final nextY = ctrlY[nextIdx];
      final afterNextX = ctrlX[afterNextIdx];
      final afterNextY = ctrlY[afterNextIdx];

      path.cubicTo(
        currX + (nextX - prevX) / 6.0,
        currY + (nextY - prevY) / 6.0,
        nextX - (afterNextX - currX) / 6.0,
        nextY - (afterNextY - currY) / 6.0,
        nextX,
        nextY,
      );
    }
    path.close();
    return path;
  }

  Offset _resolveEffectiveTilt() {
    if (reducedMotion || !InstrumentParallax.instance.isEffectActive) {
      return Offset.zero;
    }
    final modeScale =
        InstrumentParallax.instance.mode == AppParallaxMode.subtle ? 0.65 : 1.0;
    final raw = parallaxTilt.value;
    return Offset(raw.dx * modeScale, raw.dy * modeScale);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final colorT = Curves.easeOutCubic.transform(colorAnimation.value);
    final baseAuraColor =
        Color.lerp(scratch.fromAuraColor, scratch.toAuraColor, colorT) ??
        scratch.toAuraColor;
    final baseSecondaryColor =
        Color.lerp(
          scratch.fromSecondaryColor,
          scratch.toSecondaryColor,
          colorT,
        ) ??
        scratch.toSecondaryColor;
    final stormMix =
        scratch.fromStormMix +
        (scratch.toStormMix - scratch.fromStormMix) * colorT;

    final AcousticFeatures feat =
        (!reducedMotion && InstrumentAudio.instance.isEffectActive)
            ? acousticFeatures.value
            : AcousticFeatures.zero;

    Color auraColor = baseAuraColor;
    Color secondaryColor = baseSecondaryColor;
    if (!reducedMotion &&
        InstrumentAudio.instance.isColorShiftActive &&
        scratch.moodBlend > 0.005) {
      final punchBoost = (feat.bassFlux * 0.55 + feat.growlGrit * 0.60)
          .clamp(0.0, 1.0);
      final palette = AcousticFeatures.resolveSpectralPalette(
        blue: scratch.spectralBlue,
        green: scratch.spectralGreen,
        red: scratch.spectralRed,
        isDark: isDark,
        punchBoost: punchBoost,
      );
      if (palette.purity > 0.0) {
        final primaryShift = (0.90 * scratch.moodBlend).clamp(0.0, 0.90);
        final secondaryShift = (0.82 * scratch.moodBlend).clamp(0.0, 0.82);
        auraColor = AcousticFeatures.lerpHueVivid(
          baseAuraColor,
          palette.primary,
          primaryShift,
        );
        secondaryColor = AcousticFeatures.lerpHueVivid(
          baseSecondaryColor,
          palette.secondary,
          secondaryShift,
        );
      }
    }
    final outerAccent =
        Color.lerp(auraColor, InstrumentPalette.stormCoral, stormMix) ??
        auraColor;

    final swellScale =
        (1.0 + 0.14 * feat.rms + 0.24 * feat.bass + 0.30 * feat.bassFlux)
            .clamp(1.0, 1.68);
    final corePulse =
        (1.0 + 0.32 * feat.bass + 0.38 * feat.bassFlux).clamp(1.0, 1.70);
    final combinedCoreScale = (swellScale * corePulse).clamp(1.0, 2.35);
    final harmonicBurst =
        1.0 + 0.45 * feat.flux + 0.30 * (1.0 - feat.clarity) * feat.rms;
    final spinPhaseValue = reducedMotion ? 0.0 : spinPhase.value;
    final growlGrit = feat.growlGrit;
    final gritRipple = reducedMotion
        ? 0.0
        : math.sin(spinPhaseValue * 7.0) * 0.045 * growlGrit;
    final gritJitterX = reducedMotion
        ? 0.0
        : math.sin(spinPhaseValue * 11.0) * 4.0 * growlGrit;
    final gritJitterY = reducedMotion
        ? 0.0
        : math.cos(spinPhaseValue * 13.0) * 4.0 * growlGrit;
    final effectiveMorph = isLower
        ? (morphAnimation.value + phaseOffset) % 1.0
        : morphAnimation.value;
    final t = reducedMotion
        ? (isLower ? phaseOffset * 2 * math.pi : 0.0)
        : effectiveMorph * 2 * math.pi;
    final cosT = math.cos(t);
    final sinT = math.sin(t);
    final effectiveTilt = _resolveEffectiveTilt();
    final cx = size.width * 0.5;
    final cy = isLower
        ? size.height - topOverflow - viewportHeight * 0.10
        : topOverflow + viewportHeight * 0.22;
    final domeCx = cx + effectiveTilt.dx * -12.0 + gritJitterX;
    final domeCy = cy + effectiveTilt.dy * -12.0 + gritJitterY;
    final spanScale = isLower ? 0.72 : 1.0;
    final verticalSign = isLower ? -1.0 : 1.0;
    final baseSpan = math.min(size.width * 0.28, 225.0) * spanScale;
    final coronaRy =
        (viewportHeight * (isLower ? 0.135 : 0.21))
            .clamp(isLower ? 76.0 : 112.0, isLower ? 150.0 : 230.0) *
        swellScale;
    final tendrilRy =
        (viewportHeight * (isLower ? 0.115 : 0.18))
            .clamp(isLower ? 64.0 : 96.0, isLower ? 128.0 : 200.0) *
        swellScale;
    final coreRy =
        (viewportHeight * (isLower ? 0.085 : 0.13))
            .clamp(isLower ? 48.0 : 72.0, isLower ? 98.0 : 150.0) *
        combinedCoreScale;
    final fiveColors = scratch.fiveColorScratch;

    // 1. Outer plasma corona: broad, slow-undulating field with soft radial falloff
    // (replaces offscreen MaskFilter.blur for zero-allocation single-pass rasterization).
    final coronaCenterX =
        domeCx + (sinT * 68.0 + math.sin(2 * t + 0.7) * 18.0) * spanScale;
    final coronaCenterY =
        domeCy +
        verticalSign * math.cos(t + 0.5) * (viewportHeight * 0.028 * spanScale);
    final coronaPath = _buildMorphingBlobPath(
      centerX: coronaCenterX,
      centerY: coronaCenterY,
      baseRx: baseSpan * 1.14 * swellScale,
      baseRy: coronaRy,
      t: t,
      f1: 1,
      f2: 2,
      f3: 3,
      a2: 0.20 * harmonicBurst,
      a3: 0.14 * harmonicBurst,
      a4: 0.09 * harmonicBurst + gritRipple,
      a5: 0.05 * harmonicBurst + gritRipple,
      p2: 0.2,
      p3: 1.1,
      p4: 2.3,
      p5: 0.6,
      rotation: sinT * 0.35,
    );
    final coronaRect = coronaPath.getBounds();
    final coronaHalfW = coronaRect.width * 0.5;
    final coronaHalfH = coronaRect.height * 0.5;
    final coronaShaderCenter = Offset(
      coronaRect.left + coronaHalfW + cosT * 0.08 * coronaHalfW,
      coronaRect.top + coronaHalfH + sinT * 0.08 * coronaHalfH,
    );
    fiveColors[0] = auraColor.withValues(
      alpha: (isDark ? 0.36 : 0.26) * alphaScale,
    );
    fiveColors[1] = outerAccent.withValues(
      alpha: (isDark ? 0.27 : 0.19) * alphaScale,
    );
    fiveColors[2] = outerAccent.withValues(
      alpha: (isDark ? 0.14 : 0.09) * alphaScale,
    );
    fiveColors[3] = outerAccent.withValues(
      alpha: (isDark ? 0.04 : 0.025) * alphaScale,
    );
    fiveColors[4] = Colors.transparent;
    scratch.coronaPaint
      ..blendMode = BlendMode.srcOver
      ..shader = ui.Gradient.radial(
        coronaShaderCenter,
        math.max(1.0, 0.48 * coronaRect.shortestSide),
        fiveColors,
        _plasmaStops,
      );
    canvas.drawPath(coronaPath, scratch.coronaPaint);

    // 2. Counter-flowing plasma tendril: creates asymmetric bi-chromatic folds.
    final tendrilCenterX =
        domeCx + (math.cos(t + 1.1) * 86.0 - math.sin(2 * t) * 22.0) * spanScale;
    final tendrilCenterY =
        domeCy +
        verticalSign *
            ((viewportHeight * 0.03 * spanScale) +
                math.sin(2 * t + 0.9) * (viewportHeight * 0.034 * spanScale));
    final tendrilPath = _buildMorphingBlobPath(
      centerX: tendrilCenterX,
      centerY: tendrilCenterY,
      baseRx: baseSpan * 0.94 * swellScale,
      baseRy: tendrilRy,
      t: -t,
      f1: 1,
      f2: 2,
      f3: 3,
      a2: 0.22 * harmonicBurst,
      a3: 0.17 * harmonicBurst,
      a4: 0.11 * harmonicBurst + gritRipple,
      a5: 0.06 * harmonicBurst + gritRipple,
      p2: 1.7,
      p3: 0.4,
      p4: 2.8,
      p5: 1.9,
      rotation: -0.4 + cosT * 0.42,
    );
    final tendrilRect = tendrilPath.getBounds();
    final tendrilHalfW = tendrilRect.width * 0.5;
    final tendrilHalfH = tendrilRect.height * 0.5;
    final tendrilShaderCenter = Offset(
      tendrilRect.left + tendrilHalfW - sinT * 0.08 * tendrilHalfW,
      tendrilRect.top + tendrilHalfH + cosT * 0.08 * tendrilHalfH,
    );
    fiveColors[0] = secondaryColor.withValues(
      alpha: (isDark ? 0.32 : 0.22) * alphaScale,
    );
    fiveColors[1] = auraColor.withValues(
      alpha: (isDark ? 0.23 : 0.15) * alphaScale,
    );
    fiveColors[2] = auraColor.withValues(
      alpha: (isDark ? 0.11 : 0.07) * alphaScale,
    );
    fiveColors[3] = auraColor.withValues(
      alpha: (isDark ? 0.03 : 0.02) * alphaScale,
    );
    fiveColors[4] = Colors.transparent;
    scratch.tendrilPaint
      ..blendMode = BlendMode.srcOver
      ..shader = ui.Gradient.radial(
        tendrilShaderCenter,
        math.max(1.0, 0.48 * tendrilRect.shortestSide),
        fiveColors,
        _plasmaStops,
      );
    canvas.drawPath(tendrilPath, scratch.tendrilPaint);

    if (reducedMotion) {
      _paintStars(
        canvas: canvas,
        canvasHeight: size.height,
        cx: cx,
        cy: cy,
        domeCx: domeCx,
        domeCy: domeCy,
        effectiveTilt: Offset.zero,
        baseSpan: baseSpan,
        coronaRy: coronaRy,
        tendrilRy: tendrilRy,
        coreRy: coreRy,
        morphProgress: 0.0,
        coronaCenterX: coronaCenterX,
        coronaCenterY: coronaCenterY,
        tendrilCenterX: tendrilCenterX,
        tendrilCenterY: tendrilCenterY,
        hasCore: false,
        coreCenterX: 0.0,
        coreCenterY: 0.0,
        auraColor: auraColor,
        secondaryColor: secondaryColor,
        outerAccent: outerAccent,
        stormMix: stormMix,
        spinPhaseValue: 0.0,
        feat: AcousticFeatures.zero,
      );
      return;
    }

    // 3. Hot plasma filament core: energetic pinched ribbon with additive glow.
    final coreCenterX = domeCx + math.sin(2 * t + 0.8) * 58.0 * spanScale;
    final coreCenterY =
        domeCy +
        verticalSign *
            (-(viewportHeight * 0.025 * spanScale) +
                math.cos(t * 2 + 1.4) * (viewportHeight * 0.026 * spanScale));
    final corePath = _buildMorphingBlobPath(
      centerX: coreCenterX,
      centerY: coreCenterY,
      baseRx: baseSpan * 0.70 * swellScale,
      baseRy: coreRy,
      t: t,
      f1: 2,
      f2: 3,
      f3: 4,
      a2: 0.26 * harmonicBurst,
      a3: 0.18 * harmonicBurst,
      a4: 0.10 * harmonicBurst + gritRipple,
      a5: 0.05 * harmonicBurst + gritRipple,
      p2: 2.5,
      p3: 1.3,
      p4: 0.7,
      p5: 3.1,
      rotation: 0.6 + math.sin(2 * t) * 0.5,
    );
    final coreRect = corePath.getBounds();
    final hotCoreColor =
        Color.lerp(auraColor, Colors.white, isDark ? 0.32 : 0.16) ?? auraColor;
    final coreHalfW = coreRect.width * 0.5;
    final coreHalfH = coreRect.height * 0.5;
    final coreShaderCenter = Offset(
      coreRect.left + coreHalfW + sinT * 0.10 * coreHalfW,
      coreRect.top + coreHalfH + math.cos(2 * t) * 0.10 * coreHalfH,
    );
    fiveColors[0] = hotCoreColor.withValues(
      alpha: (isDark ? 0.28 : 0.17) * alphaScale,
    );
    fiveColors[1] = auraColor.withValues(
      alpha: (isDark ? 0.20 : 0.12) * alphaScale,
    );
    fiveColors[2] = secondaryColor.withValues(
      alpha: (isDark ? 0.09 : 0.05) * alphaScale,
    );
    fiveColors[3] = secondaryColor.withValues(
      alpha: (isDark ? 0.025 : 0.015) * alphaScale,
    );
    fiveColors[4] = Colors.transparent;
    scratch.corePaint
      ..blendMode = isDark ? BlendMode.plus : BlendMode.srcOver
      ..shader = ui.Gradient.radial(
        coreShaderCenter,
        math.max(1.0, 0.48 * coreRect.shortestSide),
        fiveColors,
        _plasmaStops,
      );
    canvas.drawPath(corePath, scratch.corePaint);

    // 4. Dynamic 4- and 5-point stars riding the live plasma field.
    _paintStars(
      canvas: canvas,
      canvasHeight: size.height,
      cx: cx,
      cy: cy,
      domeCx: domeCx,
      domeCy: domeCy,
      effectiveTilt: effectiveTilt,
      baseSpan: baseSpan,
      coronaRy: coronaRy,
      tendrilRy: tendrilRy,
      coreRy: coreRy,
      morphProgress: effectiveMorph,
      coronaCenterX: coronaCenterX,
      coronaCenterY: coronaCenterY,
      tendrilCenterX: tendrilCenterX,
      tendrilCenterY: tendrilCenterY,
      hasCore: true,
      coreCenterX: coreCenterX,
      coreCenterY: coreCenterY,
      auraColor: auraColor,
      secondaryColor: secondaryColor,
      outerAccent: outerAccent,
      stormMix: stormMix,
      spinPhaseValue: spinPhaseValue,
      feat: feat,
    );
  }

  @override
  bool shouldRepaint(covariant _PlasmaAuraPainter oldDelegate) =>
      oldDelegate.isDark != isDark ||
      oldDelegate.reducedMotion != reducedMotion ||
      oldDelegate.morphAnimation != morphAnimation ||
      oldDelegate.spinPhase != spinPhase ||
      oldDelegate.acousticFeatures != acousticFeatures ||
      oldDelegate.colorAnimation != colorAnimation ||
      oldDelegate.parallaxTilt != parallaxTilt ||
      oldDelegate.viewportHeight != viewportHeight ||
      oldDelegate.topOverflow != topOverflow ||
      oldDelegate.isLower != isLower ||
      oldDelegate.alphaScale != alphaScale ||
      oldDelegate.phaseOffset != phaseOffset ||
      !identical(oldDelegate.scratch, scratch);
}

/// Exposes precomputed plasma geometry invariants for unit tests.
@visibleForTesting
int get debugPlasmaControlPointCount => _PlasmaAuraPainter._controlPointCount;

/// Exposes precomputed unit star paths (radius = 1.0) for unit tests.
@visibleForTesting
List<Path> get debugPlasmaUnitStarPaths => _PlasmaAuraPainter._unitStarPaths;

/// Exposes precomputed cos(theta) harmonic table for unit tests.
@visibleForTesting
Float32List get debugPlasmaCosTheta => _PlasmaAuraPainter._cosTheta;

/// Exposes precomputed sin(theta) harmonic table for unit tests.
@visibleForTesting
Float32List get debugPlasmaSinTheta => _PlasmaAuraPainter._sinTheta;

/// Returns whether two [_PlasmaAuraPainter] instances share the same persistent
/// scratch buffers across widget rebuilds.
@visibleForTesting
bool debugPlasmaPaintersShareScratch(
  CustomPainter? first,
  CustomPainter? second,
) {
  return first is _PlasmaAuraPainter &&
      second is _PlasmaAuraPainter &&
      identical(first.scratch, second.scratch);
}
