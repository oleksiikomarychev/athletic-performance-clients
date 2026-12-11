import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:workout_app/config/theme/instrument_theme.dart';
import 'package:workout_app/providers/ambient_environment_provider.dart';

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
              final suppressAura = !active.showAura ||
                  env.state == TrainingEnvironmentState.liveExecution;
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
  Duration get reverseTransitionDuration => const Duration(milliseconds: 280);

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (MediaQuery.disableAnimationsOf(context)) {
      return child;
    }

    final enterSlide = Tween<Offset>(
      begin: const Offset(0.06, 0),
      end: Offset.zero,
    ).animate(
      CurvedAnimation(parent: animation, curve: Curves.easeOutCubic),
    );
    final enterFade = CurvedAnimation(
      parent: animation,
      curve: const Interval(0.12, 1.0, curve: Curves.easeOutCubic),
    );
    final enterScale = Tween<double>(
      begin: 0.982,
      end: 1.0,
    ).animate(
      CurvedAnimation(parent: animation, curve: Curves.easeOutCubic),
    );

    final exitSlide = Tween<Offset>(
      begin: Offset.zero,
      end: const Offset(-0.05, 0),
    ).animate(
      CurvedAnimation(parent: secondaryAnimation, curve: Curves.easeInOutCubic),
    );
    final exitFade = Tween<double>(
      begin: 1.0,
      end: 0.0,
    ).animate(
      CurvedAnimation(
        parent: secondaryAnimation,
        curve: const Interval(0.0, 0.55, curve: Curves.easeOutCubic),
      ),
    );
    final exitScale = Tween<double>(
      begin: 1.0,
      end: 0.985,
    ).animate(
      CurvedAnimation(parent: secondaryAnimation, curve: Curves.easeInOutCubic),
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
    return safeBottom + 86 + extra;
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
    } else {
      stage.deactivate(this);
    }
  }

  @override
  void dispose() {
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
    final suppressAura = !widget.showAura ||
        widget.environment.state == TrainingEnvironmentState.liveExecution;

    final canvasColor = isHosted
        ? Colors.transparent
        : (isDark
            ? InstrumentPalette.obsidianCanvas
            : theme.scaffoldBackgroundColor);
    final auraColor = widget.environment.accentColor(instrument);
    final isStorm = widget.environment.state == TrainingEnvironmentState.cnsStorm;
    final safeTop = MediaQuery.paddingOf(context).top;
    final Widget maskedBody =
        widget.extendBodyBehindAppBar && widget.featherTopEdge && safeTop > 0
            ? ShaderMask(
                blendMode: BlendMode.dstIn,
                shaderCallback: (rect) {
                  if (rect.height <= safeTop + 34) {
                    return const LinearGradient(
                      colors: [Colors.white, Colors.white],
                    ).createShader(rect);
                  }
                  final start = ((safeTop + 4.0) / rect.height).clamp(0.0, 1.0);
                  final end = ((safeTop + 34.0) / rect.height).clamp(start + 0.001, 1.0);
                  return LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: const [
                      Colors.transparent,
                      Colors.transparent,
                      Colors.white,
                      Colors.white,
                    ],
                    stops: [0.0, start, end, 1.0],
                  ).createShader(rect);
                },
                child: widget.body,
              )
            : widget.body;

    return Scaffold(
      backgroundColor: canvasColor,
      extendBody: widget.extendBody,
      extendBodyBehindAppBar: widget.extendBodyBehindAppBar,
      appBar: widget.appBar,
      bottomNavigationBar: widget.bottomNavigationBar,
      floatingActionButton: widget.floatingActionButton,
      floatingActionButtonLocation: widget.floatingActionButtonLocation,
      body: isHosted
          ? maskedBody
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
                maskedBody,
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
  static const Duration _morphDuration = Duration(seconds: 14);
  static const Duration _colorTransitionDuration = Duration(milliseconds: 420);

  late final AnimationController _morphController;
  late final AnimationController _colorController;
  late final Listenable _repaintListenable;

  late Color _fromAuraColor;
  late Color _toAuraColor;
  late Color _fromSecondaryColor;
  late Color _toSecondaryColor;
  late double _fromStormMix;
  late double _toStormMix;

  @override
  void initState() {
    super.initState();
    _morphController = AnimationController(
      vsync: this,
      duration: _morphDuration,
    );
    _colorController = AnimationController(
      vsync: this,
      duration: _colorTransitionDuration,
      value: 1.0,
    );
    _repaintListenable = Listenable.merge([_morphController, _colorController]);

    _fromAuraColor = widget.auraColor;
    _toAuraColor = widget.auraColor;
    _fromSecondaryColor = widget.secondaryColor;
    _toSecondaryColor = widget.secondaryColor;
    _fromStormMix = widget.isStorm ? 1.0 : 0.0;
    _toStormMix = _fromStormMix;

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
      _fromAuraColor = Color.lerp(_fromAuraColor, _toAuraColor, t) ?? _toAuraColor;
      _fromSecondaryColor =
          Color.lerp(_fromSecondaryColor, _toSecondaryColor, t) ?? _toSecondaryColor;
      _fromStormMix = _fromStormMix + (_toStormMix - _fromStormMix) * t;

      _toAuraColor = widget.auraColor;
      _toSecondaryColor = widget.secondaryColor;
      _toStormMix = widget.isStorm ? 1.0 : 0.0;

      if (widget.reducedMotion) {
        _colorController.value = 1.0;
      } else {
        _colorController.forward(from: 0.0);
      }
    }
  }

  void _syncTickerState() {
    if (widget.reducedMotion) {
      if (_morphController.isAnimating) {
        _morphController.stop();
      }
      _morphController.value = 0.0;
    } else if (widget.suppressed) {
      if (_morphController.isAnimating) {
        _morphController.stop();
      }
    } else if (!_morphController.isAnimating) {
      _morphController.repeat();
    }
  }

  @override
  void dispose() {
    _morphController.dispose();
    _colorController.dispose();
    super.dispose();
  }

  static const double _topOverflow = 190.0;
  static const double _bottomOverflow = 190.0;

  @override
  Widget build(BuildContext context) {
    final viewportHeight = MediaQuery.sizeOf(context).height;
    final halfSpanHeight = (viewportHeight * 0.54).clamp(320.0, 760.0);
    final layerHeight = _topOverflow + halfSpanHeight + _bottomOverflow;

    final painter = _PlasmaAuraPainter(
      morphAnimation: _morphController,
      colorAnimation: _colorController,
      repaint: _repaintListenable,
      getFromAuraColor: () => _fromAuraColor,
      getToAuraColor: () => _toAuraColor,
      getFromSecondaryColor: () => _fromSecondaryColor,
      getToSecondaryColor: () => _toSecondaryColor,
      getFromStormMix: () => _fromStormMix,
      getToStormMix: () => _toStormMix,
      isDark: widget.isDark,
      reducedMotion: widget.reducedMotion,
      viewportHeight: viewportHeight,
      topOverflow: _topOverflow,
    );

    final plasmaCanvas = RepaintBoundary(
      child: CustomPaint(
        key: const ValueKey<String>('drifting_ambient_aura'),
        painter: painter,
        size: Size.infinite,
      ),
    );

    if (widget.reducedMotion) {
      return Positioned(
        top: -_topOverflow,
        left: -240,
        right: -240,
        height: layerHeight,
        child: IgnorePointer(
          child: AnimatedOpacity(
            key: const ValueKey<String>('drifting_ambient_aura_opacity'),
            opacity: widget.suppressed ? 0.0 : 1.0,
            duration: Duration.zero,
            child: plasmaCanvas,
          ),
        ),
      );
    }

    return Positioned(
      top: -_topOverflow,
      left: -240,
      right: -240,
      height: layerHeight,
      child: IgnorePointer(
        child: AnimatedOpacity(
          key: const ValueKey<String>('drifting_ambient_aura_opacity'),
          opacity: widget.suppressed ? 0.0 : 1.0,
          duration: const Duration(milliseconds: 320),
          curve: Curves.easeOutCubic,
          child: plasmaCanvas,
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

class _PlasmaAuraPainter extends CustomPainter {
  final Animation<double> morphAnimation;
  final Animation<double> colorAnimation;
  final Color Function() getFromAuraColor;
  final Color Function() getToAuraColor;
  final Color Function() getFromSecondaryColor;
  final Color Function() getToSecondaryColor;
  final double Function() getFromStormMix;
  final double Function() getToStormMix;
  final bool isDark;
  final bool reducedMotion;
  final double viewportHeight;
  final double topOverflow;

  _PlasmaAuraPainter({
    required this.morphAnimation,
    required this.colorAnimation,
    required Listenable repaint,
    required this.getFromAuraColor,
    required this.getToAuraColor,
    required this.getFromSecondaryColor,
    required this.getToSecondaryColor,
    required this.getFromStormMix,
    required this.getToStormMix,
    required this.isDark,
    required this.reducedMotion,
    required this.viewportHeight,
    required this.topOverflow,
  }) : super(repaint: repaint);

  static const int _controlPointCount = 12;

  /// Deterministic 16-star celestial field (10 four-point sparkles + 6 five-point
  /// stars across 3 parallax tiers) anchored around the plasma dome.
  static final List<_PlasmaStarSpec> _stars = _generateStars();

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

  static double _gaussianField(Offset p, Offset c, double rx, double ry) {
    final nx = (p.dx - c.dx) / rx;
    final ny = (p.dy - c.dy) / ry;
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
    required double cx,
    required double cy,
    required double baseSpan,
    required double coronaRy,
    required double tendrilRy,
    required double coreRy,
    required double morphProgress,
    required Offset coronaCenter,
    required Offset tendrilCenter,
    required Offset? coreCenter,
    required Color auraColor,
    required Color secondaryColor,
    required Color outerAccent,
    required double stormMix,
  }) {
    final flowShiftX = (coronaCenter.dx - cx) * 0.16;
    final flowShiftY = (coronaCenter.dy - cy) * 0.16;
    final starPaint = Paint()..style = PaintingStyle.fill;
    final haloPaint = Paint()..style = PaintingStyle.fill;

    for (var i = 0; i < _stars.length; i++) {
      final spec = _stars[i];
      // In reducedMotion, render only a calm static subset of stars.
      if (reducedMotion && (spec.tier == 0 || i.isOdd)) continue;

      final baseStarY = topOverflow + spec.baseYNorm * viewportHeight;

      final double u;
      final double lifeFade;
      final double twinkle;
      final double scale;
      final double rotation;
      final Offset pos;

      if (reducedMotion) {
        u = 0.5;
        lifeFade = 0.82;
        twinkle = 1.0;
        scale = 0.92;
        rotation = spec.baseAngle;
        pos = Offset(cx + spec.baseXNorm * baseSpan, baseStarY);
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
        scale = (0.30 + 0.70 * sinLife) * (0.92 + 0.14 * twinkle);
        rotation = spec.baseAngle + spec.spinDirection * u * spec.spinRadians;

        final centeredU = u - 0.5;
        final dx =
            spec.slideX * centeredU +
            math.sin(u * 2 * math.pi + spec.baseAngle) * spec.wobbleX +
            flowShiftX;
        final dy =
            spec.slideY * centeredU +
            math.cos(u * math.pi + spec.baseAngle) * spec.wobbleY +
            flowShiftY;
        pos = Offset(cx + spec.baseXNorm * baseSpan + dx, baseStarY + dy);
      }

      // Couple each star's visibility to the live plasma density at its position.
      final coronaField = _gaussianField(
        pos,
        coronaCenter,
        baseSpan * 1.35,
        coronaRy * 1.22,
      );
      final tendrilField = _gaussianField(
        pos,
        tendrilCenter,
        baseSpan * 1.15,
        tendrilRy * 1.22,
      );
      final coreField = coreCenter == null
          ? 0.0
          : _gaussianField(pos, coreCenter, baseSpan * 0.90, coreRy * 1.25);
      final fieldIntensity =
          (0.70 * coronaField + 0.62 * tendrilField + 0.55 * coreField)
              .clamp(0.0, 1.0);
      if (fieldIntensity <= 0.06) continue;

      final themeScale = isDark ? (1.0 + stormMix * 0.16) : 0.44;
      final alpha =
          (spec.baseAlpha * lifeFade * twinkle * fieldIntensity * themeScale)
              .clamp(0.0, isDark ? 0.78 : 0.34);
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
        final haloRadius = drawRadius * 2.6;
        final haloRect = Rect.fromCircle(center: pos, radius: haloRadius);
        haloPaint
          ..blendMode = isDark ? BlendMode.plus : BlendMode.srcOver
          ..shader = RadialGradient(
            colors: [
              tintBase.withValues(alpha: alpha * (isDark ? 0.42 : 0.26)),
              Colors.transparent,
            ],
          ).createShader(haloRect);
        canvas.drawCircle(pos, haloRadius, haloPaint);
      }

      final starPath = spec.points == 4
          ? _buildFourPointStarPath(drawRadius, spec.innerRatio)
          : _buildFivePointStarPath(drawRadius, spec.innerRatio);

      starPaint
        ..blendMode = (isDark && spec.tier == 2)
            ? BlendMode.plus
            : BlendMode.srcOver
        ..color = starColor.withValues(alpha: alpha);

      canvas.save();
      canvas.translate(pos.dx, pos.dy);
      canvas.rotate(rotation);
      canvas.drawPath(starPath, starPaint);
      canvas.restore();
    }
  }

  /// Builds a C1-continuous closed cubic spline blob whose radial contour
  /// morphs dynamically via multi-harmonic waves.
  Path _buildMorphingBlobPath({
    required Offset center,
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
    final points = List<Offset>.generate(_controlPointCount, (i) {
      final theta = (i / _controlPointCount) * 2 * math.pi;
      final harmonic =
          1.0 +
          a2 * math.sin(2 * theta + t * f1 + p2) +
          a3 * math.cos(3 * theta - t * f2 + p3) +
          a4 * math.sin(4 * theta + t * f2 + p4) +
          a5 * math.cos(5 * theta - t * f3 + p5);

      final localX = math.cos(theta) * baseRx * harmonic;
      final localY = math.sin(theta) * baseRy * harmonic;

      return Offset(
        center.dx + localX * cosRot - localY * sinRot,
        center.dy + localX * sinRot + localY * cosRot,
      );
    }, growable: false);

    final path = Path()..moveTo(points.first.dx, points.first.dy);
    for (var i = 0; i < _controlPointCount; i++) {
      final prev = points[(i - 1 + _controlPointCount) % _controlPointCount];
      final curr = points[i];
      final next = points[(i + 1) % _controlPointCount];
      final afterNext = points[(i + 2) % _controlPointCount];

      final cp1 = Offset(
        curr.dx + (next.dx - prev.dx) / 6.0,
        curr.dy + (next.dy - prev.dy) / 6.0,
      );
      final cp2 = Offset(
        next.dx - (afterNext.dx - curr.dx) / 6.0,
        next.dy - (afterNext.dy - curr.dy) / 6.0,
      );
      path.cubicTo(cp1.dx, cp1.dy, cp2.dx, cp2.dy, next.dx, next.dy);
    }
    path.close();
    return path;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final colorT = Curves.easeOutCubic.transform(colorAnimation.value);
    final auraColor =
        Color.lerp(getFromAuraColor(), getToAuraColor(), colorT) ??
        getToAuraColor();
    final secondaryColor =
        Color.lerp(getFromSecondaryColor(), getToSecondaryColor(), colorT) ??
        getToSecondaryColor();
    final stormMix =
        getFromStormMix() + (getToStormMix() - getFromStormMix()) * colorT;
    final outerAccent =
        Color.lerp(auraColor, InstrumentPalette.stormCoral, stormMix) ??
        auraColor;

    final t = reducedMotion ? 0.0 : morphAnimation.value * 2 * math.pi;
    final cx = size.width * 0.5;
    final cy = topOverflow + viewportHeight * 0.22;
    final baseSpan = math.min(size.width * 0.28, 225.0);
    final coronaRy = (viewportHeight * 0.21).clamp(112.0, 230.0);
    final tendrilRy = (viewportHeight * 0.18).clamp(96.0, 200.0);
    final coreRy = (viewportHeight * 0.13).clamp(72.0, 150.0);

    // 1. Outer plasma corona: broad, slow-undulating field spanning half the screen.
    final coronaCenter = Offset(
      cx + math.sin(t) * 68.0 + math.sin(2 * t + 0.7) * 18.0,
      cy + math.cos(t + 0.5) * (viewportHeight * 0.028),
    );
    final coronaPath = _buildMorphingBlobPath(
      center: coronaCenter,
      baseRx: baseSpan * 1.14,
      baseRy: coronaRy,
      t: t,
      f1: 1,
      f2: 2,
      f3: 3,
      a2: 0.20,
      a3: 0.14,
      a4: 0.09,
      a5: 0.05,
      p2: 0.2,
      p3: 1.1,
      p4: 2.3,
      p5: 0.6,
      rotation: math.sin(t) * 0.35,
    );
    final coronaRect = coronaPath.getBounds();
    final coronaPaint = Paint()
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 58)
      ..shader = LinearGradient(
        begin: Alignment(math.cos(t) * 0.9, math.sin(t) * 0.9),
        end: Alignment(-math.cos(t) * 0.9, -math.sin(t) * 0.9),
        colors: [
          auraColor.withValues(alpha: isDark ? 0.34 : 0.18),
          outerAccent.withValues(alpha: isDark ? 0.20 : 0.11),
        ],
      ).createShader(coronaRect);
    canvas.drawPath(coronaPath, coronaPaint);

    // 2. Counter-flowing plasma tendril: creates asymmetric bi-chromatic folds.
    final tendrilCenter = Offset(
      cx + math.cos(t + 1.1) * 86.0 - math.sin(2 * t) * 22.0,
      cy + (viewportHeight * 0.03) + math.sin(2 * t + 0.9) * (viewportHeight * 0.034),
    );
    final tendrilPath = _buildMorphingBlobPath(
      center: tendrilCenter,
      baseRx: baseSpan * 0.94,
      baseRy: tendrilRy,
      t: -t,
      f1: 1,
      f2: 2,
      f3: 3,
      a2: 0.22,
      a3: 0.17,
      a4: 0.11,
      a5: 0.06,
      p2: 1.7,
      p3: 0.4,
      p4: 2.8,
      p5: 1.9,
      rotation: -0.4 + math.cos(t) * 0.42,
    );
    final tendrilRect = tendrilPath.getBounds();
    final tendrilPaint = Paint()
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 46)
      ..shader = LinearGradient(
        begin: Alignment(-math.sin(t) * 0.85, math.cos(t) * 0.85),
        end: Alignment(math.sin(t) * 0.85, -math.cos(t) * 0.85),
        colors: [
          secondaryColor.withValues(alpha: isDark ? 0.30 : 0.15),
          auraColor.withValues(alpha: isDark ? 0.16 : 0.08),
        ],
      ).createShader(tendrilRect);
    canvas.drawPath(tendrilPath, tendrilPaint);

    if (reducedMotion) {
      _paintStars(
        canvas: canvas,
        cx: cx,
        cy: cy,
        baseSpan: baseSpan,
        coronaRy: coronaRy,
        tendrilRy: tendrilRy,
        coreRy: coreRy,
        morphProgress: 0.0,
        coronaCenter: coronaCenter,
        tendrilCenter: tendrilCenter,
        coreCenter: null,
        auraColor: auraColor,
        secondaryColor: secondaryColor,
        outerAccent: outerAccent,
        stormMix: stormMix,
      );
      return;
    }

    // 3. Hot plasma filament core: energetic pinched ribbon with additive glow.
    final coreCenter = Offset(
      cx + math.sin(2 * t + 0.8) * 58.0,
      cy - (viewportHeight * 0.025) + math.cos(t * 2 + 1.4) * (viewportHeight * 0.026),
    );
    final corePath = _buildMorphingBlobPath(
      center: coreCenter,
      baseRx: baseSpan * 0.70,
      baseRy: coreRy,
      t: t,
      f1: 2,
      f2: 3,
      f3: 4,
      a2: 0.26,
      a3: 0.18,
      a4: 0.10,
      a5: 0.05,
      p2: 2.5,
      p3: 1.3,
      p4: 0.7,
      p5: 3.1,
      rotation: 0.6 + math.sin(2 * t) * 0.5,
    );
    final coreRect = corePath.getBounds();
    final hotCoreColor =
        Color.lerp(auraColor, Colors.white, isDark ? 0.32 : 0.16) ?? auraColor;
    final corePaint = Paint()
      ..blendMode = isDark ? BlendMode.plus : BlendMode.srcOver
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 30)
      ..shader = RadialGradient(
        center: Alignment(math.sin(t) * 0.3, math.cos(2 * t) * 0.3),
        radius: 0.95,
        colors: [
          hotCoreColor.withValues(alpha: isDark ? 0.24 : 0.11),
          secondaryColor.withValues(alpha: isDark ? 0.12 : 0.05),
          Colors.transparent,
        ],
        stops: const [0.0, 0.55, 1.0],
      ).createShader(coreRect);
    canvas.drawPath(corePath, corePaint);

    // 4. Dynamic 4- and 5-point stars riding the live plasma field.
    _paintStars(
      canvas: canvas,
      cx: cx,
      cy: cy,
      baseSpan: baseSpan,
      coronaRy: coronaRy,
      tendrilRy: tendrilRy,
      coreRy: coreRy,
      morphProgress: morphAnimation.value,
      coronaCenter: coronaCenter,
      tendrilCenter: tendrilCenter,
      coreCenter: coreCenter,
      auraColor: auraColor,
      secondaryColor: secondaryColor,
      outerAccent: outerAccent,
      stormMix: stormMix,
    );
  }

  @override
  bool shouldRepaint(covariant _PlasmaAuraPainter oldDelegate) =>
      oldDelegate.isDark != isDark ||
      oldDelegate.reducedMotion != reducedMotion ||
      oldDelegate.morphAnimation != morphAnimation ||
      oldDelegate.colorAnimation != colorAnimation;
}
