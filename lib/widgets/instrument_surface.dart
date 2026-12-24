import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/rendering.dart';
import 'package:workout_app/config/theme/instrument_motion.dart';
import 'package:workout_app/config/theme/instrument_theme.dart';
import 'package:workout_app/providers/ambient_environment_provider.dart';
import 'package:workout_app/providers/app_surface_mode_provider.dart';
import 'package:workout_app/services/instrument_audio.dart';
import 'package:workout_app/services/instrument_haptics.dart';
import 'package:workout_app/services/instrument_parallax.dart';
import 'package:workout_app/widgets/ambient_scaffold_shell.dart';
import 'package:workout_app/widgets/parallax_depth_child.dart';

/// Semantic glassmorphism surface tiers for the Adaptive Training Instrument UI.
///
/// Centralizing glass parameters here guarantees visual consistency across
/// chrome, modals, hero telemetry, and scrolling cards without depending on any
/// third-party glassmorphism package.
enum GlassTier {
  /// Floating top orbs, title pills, and bottom capsule dock (`BackdropFilter`).
  chrome,

  /// Dialogs, bottom sheets, and chat overlay (`BackdropFilter`).
  modal,

  /// Primary above-the-fold telemetry cards sitting over the plasma aura (`BackdropFilter`).
  hero,

  /// Scrolling list cards: optical translucent glass + specular rim without
  /// per-item `BackdropFilter` so `ListView` stays at 120fps.
  card,
}

/// Wraps [BackdropGroup] with a state-owned [BackdropKey] so rebuilds of
/// stateless parents do not recreate the group key and invalidate cached
/// backdrop layers.
class StableBackdropGroup extends StatefulWidget {
  final Widget child;

  const StableBackdropGroup({super.key, required this.child});

  @override
  State<StableBackdropGroup> createState() => _StableBackdropGroupState();
}

class _StableBackdropGroupState extends State<StableBackdropGroup> {
  final BackdropKey _backdropKey = BackdropKey();

  @override
  Widget build(BuildContext context) {
    return BackdropGroup(
      backdropKey: _backdropKey,
      child: widget.child,
    );
  }
}

/// Single-source-of-truth glassmorphic surface widget built purely on Flutter SDK
/// primitives (`ClipRRect`/`ClipOval`, `BackdropFilter`, directional sheen, and
/// a `1px` specular gradient border preserving `Max Border Depth = 1`).
class InstrumentSurface extends StatelessWidget {
  final GlassTier tier;
  final Widget child;
  final BorderRadius borderRadius;
  final bool isCircular;
  final Color? accentColor;
  final Color? fillColor;
  final Gradient? fillGradient;
  final Color? borderColor;
  final double? borderWidth;
  final EdgeInsetsGeometry? padding;
  final BoxConstraints? constraints;
  final double? width;
  final double? height;
  final VoidCallback? onTap;
  final bool topBorderOnly;
  final BackdropKey? backdropKey;
  final bool enableBlur;
  final bool enableTilt;

  const InstrumentSurface({
    super.key,
    required this.tier,
    required this.child,
    this.borderRadius = const BorderRadius.all(Radius.circular(22)),
    this.isCircular = false,
    this.accentColor,
    this.fillColor,
    this.fillGradient,
    this.borderColor,
    this.borderWidth,
    this.padding,
    this.constraints,
    this.width,
    this.height,
    this.onTap,
    this.topBorderOnly = false,
    this.backdropKey,
    this.enableBlur = true,
    this.enableTilt = true,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final instrument = InstrumentTheme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final reducedMotion = MediaQuery.disableAnimationsOf(context);
    final envState = AmbientScaffoldShell.currentEnvironmentOf(context)?.state;
    final isLiveExecution = envState == TrainingEnvironmentState.liveExecution;

    final bool isAffectedTier = tier != GlassTier.modal;

    final double baseBlur = switch (tier) {
      GlassTier.chrome => instrument.chromeBlurSigma,
      GlassTier.modal => instrument.modalBlurSigma,
      GlassTier.hero => instrument.heroBlurSigma,
      GlassTier.card => instrument.cardBlurSigma,
    };

    final bool suppressBlur =
        !enableBlur ||
        reducedMotion ||
        baseBlur <= 0.0 ||
        (isLiveExecution &&
            (tier == GlassTier.hero || tier == GlassTier.card));
    final double glassBlur = suppressBlur ? 0.0 : baseBlur;

    final double baseAlpha = switch (tier) {
      GlassTier.chrome => instrument.chromeGlassAlpha,
      GlassTier.modal => instrument.modalGlassAlpha,
      GlassTier.hero => instrument.heroGlassAlpha,
      GlassTier.card => instrument.cardGlassAlpha,
    };

    final double glassAlpha = isLiveExecution && tier != GlassTier.modal
        ? (baseAlpha + 0.34).clamp(0.0, 0.94)
        : (reducedMotion ? (baseAlpha + 0.22).clamp(0.0, 0.96) : baseAlpha);

    final Color defaultBaseFill = switch (tier) {
      GlassTier.chrome => instrument.chromeGlassBackground,
      GlassTier.modal ||
      GlassTier.hero ||
      GlassTier.card => instrument.surfaceGlassBackground,
    };

    final double glassBorderWidth =
        borderWidth ?? instrument.surfaceBorderWidth;

    final Color defaultHairline = isDark
        ? instrument.hairlineBorder
        : scheme.outlineVariant.withValues(alpha: 0.65);
    final Color tintedBorderBase = accentColor != null
        ? Color.lerp(defaultHairline, accentColor, isDark ? 0.42 : 0.48)!
        : defaultHairline;
    final Color resolvedBorderBase = borderColor ?? tintedBorderBase;

    final Color topHighlight = Color.lerp(
      resolvedBorderBase,
      instrument.glassHighlightColor,
      isDark
          ? (tier == GlassTier.hero || tier == GlassTier.chrome || tier == GlassTier.modal
                ? 0.42
                : 0.28)
          : 0.62,
    )!;
    final Color bottomShadow = resolvedBorderBase.withValues(
      alpha: isDark ? 0.52 : 0.34,
    );

    final double glassSheenAlpha = isDark
        ? switch (tier) {
            GlassTier.chrome => 0.048,
            GlassTier.modal => 0.052,
            GlassTier.hero => 0.056,
            GlassTier.card => 0.038,
          }
        : switch (tier) {
            GlassTier.chrome => 0.11,
            GlassTier.modal => 0.13,
            GlassTier.hero => 0.15,
            GlassTier.card => 0.09,
          };

    final bool isNested = ParallaxSurfaceScope.maybeOf(context) != null;

    Widget content = child;
    if (padding != null) {
      content = Padding(padding: padding!, child: content);
    }

    if (onTap != null) {
      content = Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: isCircular ? BorderRadius.circular(999) : borderRadius,
          child: content,
        ),
      );
    }

    Widget buildForMode(AppSurfaceMode surfaceMode, {double reveal = 0.0}) {
      final bool isGlass = surfaceMode == AppSurfaceMode.glass;

      final double effectiveBlur;
      final Color resolvedFill;
      final double fillAlpha;
      final double sheenAlpha;
      final double resolvedBorderWidth;
      final bool allowTilt;
      final Gradient? customGradient;

      switch (surfaceMode) {
        case AppSurfaceMode.glass:
          effectiveBlur = glassBlur;
          resolvedFill =
              fillColor ?? defaultBaseFill.withValues(alpha: glassAlpha);
          fillAlpha = resolvedFill.a;
          sheenAlpha = glassSheenAlpha;
          resolvedBorderWidth = glassBorderWidth;
          allowTilt = enableTilt && !isNested && !reducedMotion;
          customGradient = fillGradient;
        case AppSurfaceMode.veil:
          effectiveBlur = 0.0;
          final double veilScale = 0.08 / baseAlpha.clamp(0.08, 1.0);
          if (fillColor == null) {
            fillAlpha = 0.08;
            resolvedFill = defaultBaseFill.withValues(alpha: fillAlpha);
          } else if (fillColor == Colors.transparent || fillColor!.a <= 0.0) {
            fillAlpha = 0.0;
            resolvedFill = fillColor!.withValues(alpha: 0.0);
          } else {
            fillAlpha = (fillColor!.a * veilScale).clamp(0.0, 1.0);
            resolvedFill = fillColor!.withValues(alpha: fillAlpha);
          }
          customGradient = fillGradient != null
              ? _scaleGradientAlpha(fillGradient!, veilScale.clamp(0.0, 1.0))
              : null;
          sheenAlpha = 0.015;
          resolvedBorderWidth = 0.0;
          allowTilt = enableTilt && !isNested && !reducedMotion;
        case AppSurfaceMode.ghost:
          effectiveBlur = 0.0;
          fillAlpha = 0.0;
          resolvedFill = Colors.transparent;
          customGradient = null;
          sheenAlpha = 0.0;
          resolvedBorderWidth = 0.0;
          allowTilt = enableTilt && !isNested && !reducedMotion;
        case AppSurfaceMode.reactiveGhost:
          effectiveBlur = 0.0;
          final double targetAlpha = (0.24 * reveal).clamp(0.0, 1.0);
          if (fillColor == Colors.transparent ||
              (fillColor != null && fillColor!.a <= 0.0)) {
            fillAlpha = 0.0;
            resolvedFill = Colors.transparent;
          } else {
            fillAlpha = targetAlpha;
            resolvedFill = (fillColor ?? defaultBaseFill).withValues(
              alpha: fillAlpha,
            );
          }
          customGradient = (fillGradient != null && fillAlpha > 0.001)
              ? _scaleGradientAlpha(fillGradient!, fillAlpha)
              : null;
          sheenAlpha = 0.032 * reveal;
          resolvedBorderWidth = 0.75 * reveal;
          allowTilt = enableTilt && !isNested && !reducedMotion;
      }

      final Gradient effectiveFillGradient =
          customGradient ??
          LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Color.lerp(
                resolvedFill,
                instrument.glassHighlightColor,
                isDark ? (tier == GlassTier.chrome ? 0.05 : 0.04) : 0.18,
              )!.withValues(alpha: fillAlpha),
              resolvedFill,
              Color.lerp(
                resolvedFill,
                isDark ? Colors.black : scheme.primary,
                isDark ? (tier == GlassTier.chrome ? 0.04 : 0.08) : 0.03,
              )!.withValues(alpha: fillAlpha),
            ],
            stops: const [0.0, 0.45, 1.0],
          );

      final bool showFill = isGlass
          ? (customGradient != null || fillAlpha > 0.001)
          : (fillAlpha > 0.001);
      final bool showSheen = isGlass ? (sheenAlpha > 0.0) : (sheenAlpha > 0.001);
      final bool showRim = isGlass
          ? (resolvedBorderWidth > 0.0)
          : (resolvedBorderWidth > 0.001);

      final bool useTouchTiltScope =
          allowTilt &&
          tier != GlassTier.chrome &&
          InstrumentParallax.instance.isThreeDimensionalActive;

      Widget buildSurfaceTree(
        BuildContext ctx,
        ValueListenable<Offset>? tiltListenable,
      ) {
        final Widget? sheenLayer = showSheen
            ? _buildSheenLayer(
                tiltListenable: tiltListenable,
                sheenAlpha: sheenAlpha,
                isDark: isDark,
                reducedMotion: reducedMotion,
                isNested: isNested,
                instrument: instrument,
              )
            : null;

        Widget surface = Container(
          width: width,
          height: height,
          constraints: constraints,
          child: Stack(
            fit: StackFit.passthrough,
            children: [
              effectiveBlur > 0
                  ? Positioned.fill(
                      key: const ValueKey('_instrument_surface_blur'),
                      child: backdropKey != null
                          ? BackdropFilter(
                              backdropGroupKey: backdropKey,
                              filter: ImageFilter.blur(
                                sigmaX: effectiveBlur,
                                sigmaY: effectiveBlur,
                              ),
                              child: const SizedBox.expand(),
                            )
                          : BackdropFilter.grouped(
                              filter: ImageFilter.blur(
                                sigmaX: effectiveBlur,
                                sigmaY: effectiveBlur,
                              ),
                              child: const SizedBox.expand(),
                            ),
                    )
                  : const SizedBox.shrink(),
              showFill
                  ? Positioned.fill(
                      key: const ValueKey('_instrument_surface_fill'),
                      child: IgnorePointer(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            shape: isCircular
                                ? BoxShape.circle
                                : BoxShape.rectangle,
                            borderRadius: isCircular ? null : borderRadius,
                            color: fillColor != null && customGradient == null
                                ? resolvedFill
                                : null,
                            gradient: fillColor != null && customGradient == null
                                ? null
                                : effectiveFillGradient,
                          ),
                        ),
                      ),
                    )
                  : const SizedBox.shrink(),
              sheenLayer ?? const SizedBox.shrink(),
              KeyedSubtree(
                key: const ValueKey('_instrument_surface_content'),
                child: (!isNested && tiltListenable != null)
                    ? ParallaxSurfaceScope(tilt: tiltListenable, child: content)
                    : content,
              ),
            ],
          ),
        );

        final ValueListenable<AcousticFeatures>? audioListenable =
            (showRim && !isNested && !reducedMotion)
            ? InstrumentAudio.instance.features
            : null;
        if (isNested || tiltListenable == null) {
          surface = CustomPaint(
            foregroundPainter: showRim
                ? _GlassRimPainter(
                    borderRadius: borderRadius,
                    isCircular: isCircular,
                    topColor: topHighlight,
                    bottomColor: bottomShadow,
                    strokeWidth: resolvedBorderWidth,
                    topBorderOnly: topBorderOnly,
                    accentColor: accentColor,
                    audioFeatures: audioListenable,
                  )
                : null,
            child: surface,
          );
        } else {
          surface = ValueListenableBuilder<Offset>(
            valueListenable: tiltListenable,
            child: surface,
            builder: (context, tilt, staticChild) {
              if (!showRim) {
                return CustomPaint(
                  foregroundPainter: null,
                  child: staticChild,
                );
              }
              final effectiveTilt =
                  !reducedMotion && InstrumentParallax.instance.isEffectActive
                  ? tilt
                  : Offset.zero;
              final Alignment rimBegin;
              final Alignment rimEnd;
              if (effectiveTilt == Offset.zero) {
                rimBegin = Alignment.topLeft;
                rimEnd = Alignment.bottomRight;
              } else {
                final angle =
                    -math.pi * 0.75 +
                    (effectiveTilt.dx - effectiveTilt.dy) * 0.35;
                final dx = math.cos(angle) * math.sqrt2;
                final dy = math.sin(angle) * math.sqrt2;
                rimBegin = Alignment(dx, dy);
                rimEnd = Alignment(-dx, -dy);
              }
              return CustomPaint(
                foregroundPainter: _GlassRimPainter(
                  borderRadius: borderRadius,
                  isCircular: isCircular,
                  topColor: topHighlight,
                  bottomColor: bottomShadow,
                  strokeWidth: resolvedBorderWidth,
                  topBorderOnly: topBorderOnly,
                  gradientBegin: rimBegin,
                  gradientEnd: rimEnd,
                  accentColor: accentColor,
                  audioFeatures: audioListenable,
                ),
                child: staticChild,
              );
            },
          );
        }

        final Widget clipped = isCircular
            ? ClipOval(child: surface)
            : ClipRRect(borderRadius: borderRadius, child: surface);

        if (!allowTilt || tiltListenable == null) {
          return clipped;
        }

        return ValueListenableBuilder<Offset>(
          valueListenable: tiltListenable,
          child: clipped,
          builder: (context, tilt, staticChild) {
            if (!InstrumentParallax.instance.isThreeDimensionalActive) {
              return staticChild!;
            }

            if (tier == GlassTier.chrome) {
              return Transform.translate(
                offset: tilt == Offset.zero
                    ? Offset.zero
                    : Offset(tilt.dx * 4.5, tilt.dy * 4.5),
                transformHitTests: false,
                child: staticChild,
              );
            }

            final bool isCard = tier == GlassTier.card;
            // Suppress floating dark rectangle shadows behind borderless/invisible
            // modes (`veil`, `ghost`, and resting `reactiveGhost`).
            final bool hasVisibleSurface =
                isGlass ? fillAlpha > 0.001 : (surfaceMode == AppSurfaceMode.reactiveGhost && fillAlpha > 0.05);
            final bool showShadow =
                hasVisibleSurface && (!isCard || tilt != Offset.zero);
            final double maxAngle = isCard ? 0.040 : 0.085;
            final double maxTranslate = isCard ? 1.5 : 4.0;
            final double shadowOffsetScale = isCard ? 6.0 : 10.0;
            final double shadowBlur = isCard ? 14.0 : 24.0;
            final double shadowAlpha = isCard
                ? (isDark ? 0.30 : 0.10)
                : (isDark ? 0.38 : 0.14);

            final Matrix4 matrix = tilt == Offset.zero
                ? Matrix4.identity()
                : (Matrix4.identity()
                    ..setEntry(3, 2, 0.0014)
                    ..translateByDouble(
                      tilt.dx * maxTranslate,
                      tilt.dy * maxTranslate,
                      0.0,
                      1.0,
                    )
                    ..rotateY(tilt.dx * maxAngle)
                    ..rotateX(-tilt.dy * maxAngle));

            // Keep a stable Transform -> DecoratedBox -> staticChild tree shape
            // and disable hit-test transformation so transitioning tilt on
            // pointer down or gyro motion never unmounts InkWell, shifts hit
            // targets mid-tap, or cancels an active tap/scroll gesture.
            return Transform(
              alignment: Alignment.center,
              transform: matrix,
              transformHitTests: false,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  shape: isCircular ? BoxShape.circle : BoxShape.rectangle,
                  borderRadius: isCircular ? null : borderRadius,
                  boxShadow: showShadow
                      ? [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: shadowAlpha),
                            blurRadius: shadowBlur,
                            offset: Offset(
                              -tilt.dx * shadowOffsetScale,
                              -tilt.dy * shadowOffsetScale,
                            ),
                          ),
                        ]
                      : null,
                ),
                child: staticChild,
              ),
            );
          },
        );
      }

      if (useTouchTiltScope) {
        final double touchWeight =
            (tier == GlassTier.hero || tier == GlassTier.modal) ? 0.85 : 0.65;
        return _SkeuomorphicTiltScope(
          touchWeight: touchWeight,
          builder: buildSurfaceTree,
        );
      }

      return buildSurfaceTree(
        context,
        (isNested || !allowTilt) ? null : InstrumentParallax.instance.tilt,
      );
    }

    if (!isAffectedTier) {
      return buildForMode(AppSurfaceMode.glass);
    }

    return ValueListenableBuilder<AppSurfaceMode>(
      valueListenable: InstrumentSurfaceStyle.instance.mode,
      builder: (context, surfaceMode, _) {
        if (surfaceMode == AppSurfaceMode.reactiveGhost) {
          return _ReactiveGhostRevealScope(
            builder: (context, reveal) =>
                buildForMode(AppSurfaceMode.reactiveGhost, reveal: reveal),
          );
        }
        return buildForMode(surfaceMode);
      },
    );
  }

  Widget _buildSheenLayer({
    required ValueListenable<Offset>? tiltListenable,
    required double sheenAlpha,
    required bool isDark,
    required bool reducedMotion,
    required bool isNested,
    required InstrumentTheme instrument,
  }) {
    final Color baseTint = isDark
        ? (Color.lerp(instrument.glassHighlightColor, const Color(0xFF93C5FD), 0.28) ??
            instrument.glassHighlightColor)
        : instrument.glassHighlightColor;
    final Color midTint = accentColor != null
        ? (Color.lerp(baseTint, accentColor!, 0.55) ?? baseTint)
        : baseTint;

    final Color coreColor = baseTint.withValues(alpha: sheenAlpha.clamp(0.0, 0.18));
    final Color midColor = midTint.withValues(
      alpha: (sheenAlpha * (accentColor != null ? 0.42 : 0.30)).clamp(0.0, 0.12),
    );

    return Positioned.fill(
      key: const ValueKey('_instrument_surface_sheen'),
      child: IgnorePointer(
        child: _WorldSpaceSheen(
          tiltListenable: (isNested || reducedMotion) ? null : tiltListenable,
          coreColor: coreColor,
          midColor: midColor,
          borderRadius: borderRadius,
          isCircular: isCircular,
        ),
      ),
    );
  }
}

/// Paints a single viewport-anchored studio reflection across glass surfaces
/// so stacked cards NEVER show identical synchronized spotlights.
///
/// Computes the card's real screen-space origin during paint (`localToGlobal`)
/// and converts the shared overhead light source into local card coordinates —
/// zero `GlobalKey`, zero layout pass, zero `setState` rebuilds.
class _WorldSpaceSheen extends SingleChildRenderObjectWidget {
  final ValueListenable<Offset>? tiltListenable;
  final Color coreColor;
  final Color midColor;
  final BorderRadius borderRadius;
  final bool isCircular;

  const _WorldSpaceSheen({
    required this.tiltListenable,
    required this.coreColor,
    required this.midColor,
    required this.borderRadius,
    required this.isCircular,
  });

  @override
  RenderObject createRenderObject(BuildContext context) {
    return _RenderWorldSpaceSheen(
      tiltListenable: tiltListenable,
      coreColor: coreColor,
      midColor: midColor,
      borderRadius: borderRadius,
      isCircular: isCircular,
      viewportSize: MediaQuery.sizeOf(context),
    );
  }

  @override
  void updateRenderObject(
    BuildContext context,
    covariant _RenderWorldSpaceSheen renderObject,
  ) {
    renderObject
      ..tiltListenable = tiltListenable
      ..coreColor = coreColor
      ..midColor = midColor
      ..borderRadius = borderRadius
      ..isCircular = isCircular
      ..viewportSize = MediaQuery.sizeOf(context);
  }
}

class _RenderWorldSpaceSheen extends RenderBox {
  ValueListenable<Offset>? _tiltListenable;
  Color _coreColor;
  Color _midColor;
  BorderRadius _borderRadius;
  bool _isCircular;
  Size _viewportSize;

  _RenderWorldSpaceSheen({
    required ValueListenable<Offset>? tiltListenable,
    required Color coreColor,
    required Color midColor,
    required BorderRadius borderRadius,
    required bool isCircular,
    required Size viewportSize,
  }) : _tiltListenable = tiltListenable,
       _coreColor = coreColor,
       _midColor = midColor,
       _borderRadius = borderRadius,
       _isCircular = isCircular,
       _viewportSize = viewportSize;

  set tiltListenable(ValueListenable<Offset>? value) {
    if (identical(_tiltListenable, value)) return;
    if (attached) {
      _tiltListenable?.removeListener(_onTiltChanged);
    }
    _tiltListenable = value;
    if (attached) {
      _tiltListenable?.addListener(_onTiltChanged);
      markNeedsPaint();
    }
  }

  set coreColor(Color value) {
    if (_coreColor == value) return;
    _coreColor = value;
    markNeedsPaint();
  }

  set midColor(Color value) {
    if (_midColor == value) return;
    _midColor = value;
    markNeedsPaint();
  }

  set borderRadius(BorderRadius value) {
    if (_borderRadius == value) return;
    _borderRadius = value;
    markNeedsPaint();
  }

  set isCircular(bool value) {
    if (_isCircular == value) return;
    _isCircular = value;
    markNeedsPaint();
  }

  set viewportSize(Size value) {
    if (_viewportSize == value) return;
    _viewportSize = value;
    markNeedsPaint();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _tiltListenable?.addListener(_onTiltChanged);
  }

  @override
  void detach() {
    _tiltListenable?.removeListener(_onTiltChanged);
    super.detach();
  }

  void _onTiltChanged() {
    if (!attached) return;
    markNeedsPaint();
  }

  @override
  void performLayout() {
    size = constraints.biggest;
  }

  /// Exposed for unit verification of world-space light divergence across cards.
  static Offset computeLocalLightCenter({
    required Offset cardGlobalOrigin,
    required Size viewportSize,
    required Offset tilt,
  }) {
    final vw = viewportSize.width > 0 ? viewportSize.width : 390.0;
    final vh = viewportSize.height > 0 ? viewportSize.height : 844.0;
    final lightGlobal = Offset(
      vw * (0.28 + tilt.dx * 0.52),
      vh * (0.14 + tilt.dy * 0.54),
    );
    return lightGlobal - cardGlobalOrigin;
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (size.isEmpty) return;

    final tilt = (InstrumentParallax.instance.isEffectActive &&
            _tiltListenable != null)
        ? _tiltListenable!.value
        : Offset.zero;

    Offset globalOrigin = Offset.zero;
    try {
      globalOrigin = localToGlobal(Offset.zero);
    } catch (_) {
      globalOrigin = Offset.zero;
    }
    if (!globalOrigin.dx.isFinite || !globalOrigin.dy.isFinite) {
      globalOrigin = Offset.zero;
    }

    final vw = _viewportSize.width > 0 ? _viewportSize.width : size.width;
    final vh = _viewportSize.height > 0 ? _viewportSize.height : size.height;
    final localLight = computeLocalLightCenter(
      cardGlobalOrigin: globalOrigin,
      viewportSize: Size(vw, vh),
      tilt: tilt,
    );
    final radius = math.max(vw, vh) * 0.72;
    final alignX = ((offset.dx + localLight.dx) / size.width) * 2.0 - 1.0;
    final alignY = ((offset.dy + localLight.dy) / size.height) * 2.0 - 1.0;
    if (!alignX.isFinite || !alignY.isFinite || !radius.isFinite) return;

    final paint = Paint()
      ..shader = RadialGradient(
        center: Alignment(alignX, alignY),
        radius: radius / math.max(size.shortestSide * 0.5, 1.0),
        colors: [
          _coreColor,
          _midColor,
          Colors.transparent,
        ],
        stops: const [0.0, 0.36, 1.0],
      ).createShader(offset & size);

    final rect = offset & size;
    if (_isCircular) {
      context.canvas.drawOval(rect, paint);
    } else {
      context.canvas.drawRRect(_borderRadius.toRRect(rect), paint);
    }
  }
}

/// Passive touch-point tilt scope that combines device motion tilt with local
/// pointer pressure and springs back via [InstrumentMotion.tactile].
///
/// Uses [Listener] with [HitTestBehavior.translucent] so it never enters the
/// gesture arena or blocks taps, `InkWell`, or `ListView` scrolling.
class _SkeuomorphicTiltScope extends StatefulWidget {
  final double touchWeight;
  final Widget Function(BuildContext context, ValueListenable<Offset> tilt)
  builder;

  const _SkeuomorphicTiltScope({
    required this.touchWeight,
    required this.builder,
  });

  @override
  State<_SkeuomorphicTiltScope> createState() => _SkeuomorphicTiltScopeState();
}

class _SkeuomorphicTiltScopeState extends State<_SkeuomorphicTiltScope>
    with SingleTickerProviderStateMixin {
  late final AnimationController _springController;
  final ValueNotifier<Offset> _combinedTilt = ValueNotifier<Offset>(
    Offset.zero,
  );
  Offset _touchTilt = Offset.zero;
  Offset _releaseStart = Offset.zero;
  Offset? _pointerDownPosition;
  bool _scrollCancelled = false;
  bool _cornerDetentFired = false;

  @override
  void initState() {
    super.initState();
    _springController = AnimationController.unbounded(vsync: this)
      ..addListener(_handleSpringTick)
      ..addStatusListener(_handleSpringStatus);
    InstrumentParallax.instance.tilt.addListener(_updateCombined);
    _updateCombined();
  }

  @override
  void dispose() {
    InstrumentParallax.instance.tilt.removeListener(_updateCombined);
    _springController.dispose();
    _combinedTilt.dispose();
    super.dispose();
  }

  void _springTouchTiltToZero() {
    if (_touchTilt == Offset.zero) return;
    _releaseStart = _touchTilt;
    final simulation = SpringSimulation(
      InstrumentMotion.tactile,
      0.0,
      1.0,
      0.0,
    );
    _springController.animateWith(simulation);
  }

  void _handlePointerDown(PointerDownEvent event) {
    _pointerDownPosition = event.position;
    _scrollCancelled = false;
    _applyTouchTilt(event);
  }

  void _handlePointerMove(PointerMoveEvent event) {
    if (_scrollCancelled) return;
    final down = _pointerDownPosition;
    if (down != null) {
      final delta = event.position - down;
      // Release 3D touch tilt once a vertical scroll/pull-to-refresh gesture
      // takes over so cards glide cleanly without jittering or re-compositing
      // BackdropFilter mid-drag.
      if (delta.dy.abs() > kTouchSlop && delta.dy.abs() > delta.dx.abs() * 1.25) {
        _scrollCancelled = true;
        _cornerDetentFired = false;
        _springTouchTiltToZero();
        return;
      }
    }
    _applyTouchTilt(event);
  }

  void _applyTouchTilt(PointerEvent event) {
    final renderObject = context.findRenderObject();
    if (renderObject is! RenderBox || !renderObject.hasSize) return;
    final size = renderObject.size;
    if (size.width <= 0 || size.height <= 0) return;

    final halfW = size.width / 2.0;
    final halfH = size.height / 2.0;
    final normX = ((event.localPosition.dx - halfW) / halfW).clamp(-1.0, 1.0);
    final normY = ((event.localPosition.dy - halfH) / halfH).clamp(-1.0, 1.0);

    if (math.max(normX.abs(), normY.abs()) >= 0.65 && !_cornerDetentFired) {
      _cornerDetentFired = true;
      InstrumentHaptics.instance.cardCornerDetent(pressed: true);
    }

    if (_springController.isAnimating) {
      _springController.stop();
    }
    _touchTilt = Offset(normX * widget.touchWeight, normY * widget.touchWeight);
    _updateCombined();
  }

  void _handlePointerRelease(PointerEvent _) {
    _pointerDownPosition = null;
    final wasScrollCancelled = _scrollCancelled;
    _scrollCancelled = false;
    if (!wasScrollCancelled && _cornerDetentFired) {
      _cornerDetentFired = false;
      InstrumentHaptics.instance.cardCornerDetent(pressed: false);
    } else {
      _cornerDetentFired = false;
    }
    _springTouchTiltToZero();
  }

  void _handleSpringTick() {
    _touchTilt =
        Offset.lerp(_releaseStart, Offset.zero, _springController.value) ??
        Offset.zero;
    _updateCombined();
  }

  void _handleSpringStatus(AnimationStatus status) {
    if (!mounted) return;
    if (status == AnimationStatus.completed ||
        status == AnimationStatus.dismissed) {
      _touchTilt = Offset.zero;
      _updateCombined();
    }
  }

  void _updateCombined() {
    final device = InstrumentParallax.instance.tilt.value;
    final next = Offset(
      (device.dx + _touchTilt.dx).clamp(-1.0, 1.0),
      (device.dy + _touchTilt.dy).clamp(-1.0, 1.0),
    );
    final current = _combinedTilt.value;
    if ((next == Offset.zero && current != Offset.zero) ||
        (next.dx - current.dx).abs() > 0.001 ||
        (next.dy - current.dy).abs() > 0.001) {
      _combinedTilt.value = next;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: _handlePointerDown,
      onPointerMove: _handlePointerMove,
      onPointerUp: _handlePointerRelease,
      onPointerCancel: _handlePointerRelease,
      child: widget.builder(context, _combinedTilt),
    );
  }
}

class _GlassRimPainter extends CustomPainter {
  final BorderRadius borderRadius;
  final bool isCircular;
  final Color topColor;
  final Color bottomColor;
  final double strokeWidth;
  final bool topBorderOnly;
  final Alignment gradientBegin;
  final Alignment gradientEnd;
  final Color? accentColor;
  final ValueListenable<AcousticFeatures>? audioFeatures;

  const _GlassRimPainter({
    required this.borderRadius,
    required this.isCircular,
    required this.topColor,
    required this.bottomColor,
    required this.strokeWidth,
    required this.topBorderOnly,
    this.gradientBegin = Alignment.topLeft,
    this.gradientEnd = Alignment.bottomRight,
    this.accentColor,
    this.audioFeatures,
  }) : super(repaint: audioFeatures);

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty || strokeWidth <= 0) return;

    Color effectiveTopColor = topColor;
    Color effectiveBottomColor = bottomColor;
    double effectiveStrokeWidth = strokeWidth;

    if (audioFeatures != null && InstrumentAudio.instance.isRimGlowActive) {
      final feat = audioFeatures!.value;
      final rimPulse = (feat.bassFlux * 0.7 + feat.air * 0.5).clamp(0.0, 1.0);
      if (rimPulse > 0.0) {
        Color bevelTint = accentColor ?? const Color(0xFF93C5FD);
        if (InstrumentAudio.instance.isColorShiftActive && !feat.isZero) {
          final weights = AcousticFeatures.spectralRgbWeights(feat);
          final spectral = AcousticFeatures.resolveSpectralPalette(
            blue: weights.blue,
            green: weights.green,
            red: weights.red,
            punchBoost: rimPulse,
          );
          if (spectral.purity > 0.05) {
            bevelTint = spectral.primary;
          }
        }
        final hsl = HSLColor.fromColor(
          AcousticFeatures.lerpHueVivid(topColor, bevelTint, 0.58 * rimPulse),
        );
        final brightenedTop = hsl
            .withLightness(
              (hsl.lightness + 0.14 * rimPulse).clamp(0.0, 0.88),
            )
            .toColor();
        effectiveTopColor = brightenedTop.withValues(
          alpha: (topColor.a + (1.0 - topColor.a) * 0.45 * rimPulse)
              .clamp(0.0, 1.0),
        );
        effectiveBottomColor = Color.lerp(
          bottomColor,
          bevelTint.withValues(
            alpha: (bottomColor.a + 0.18 * rimPulse).clamp(0.0, 1.0),
          ),
          0.22 * rimPulse,
        )!;
        effectiveStrokeWidth = strokeWidth + 0.65 * rimPulse;
      }
    }

    final rect = Offset.zero & size;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = effectiveStrokeWidth
      ..shader = LinearGradient(
        begin: gradientBegin,
        end: gradientEnd,
        colors: [effectiveTopColor, effectiveBottomColor],
      ).createShader(rect);

    final inset = effectiveStrokeWidth / 2.0;
    final deflated = rect.deflate(inset);

    if (isCircular) {
      final radius = (math.min(deflated.width, deflated.height)) / 2.0;
      canvas.drawCircle(deflated.center, radius, paint);
      return;
    }

    final rrect = borderRadius.toRRect(deflated);
    if (!topBorderOnly) {
      canvas.drawRRect(rrect, paint);
      return;
    }

    // Top-rim-only stroke for bottom sheets so side/bottom edges stay seamless.
    final path = Path()
      ..moveTo(rrect.left, rrect.top + rrect.tlRadiusY)
      ..arcToPoint(
        Offset(rrect.left + rrect.tlRadiusX, rrect.top),
        radius: Radius.elliptical(rrect.tlRadiusX, rrect.tlRadiusY),
      )
      ..lineTo(rrect.right - rrect.trRadiusX, rrect.top)
      ..arcToPoint(
        Offset(rrect.right, rrect.top + rrect.trRadiusY),
        radius: Radius.elliptical(rrect.trRadiusX, rrect.trRadiusY),
      );
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _GlassRimPainter oldDelegate) =>
      oldDelegate.borderRadius != borderRadius ||
      oldDelegate.isCircular != isCircular ||
      oldDelegate.topColor != topColor ||
      oldDelegate.bottomColor != bottomColor ||
      oldDelegate.strokeWidth != strokeWidth ||
      oldDelegate.topBorderOnly != topBorderOnly ||
      oldDelegate.gradientBegin != gradientBegin ||
      oldDelegate.gradientEnd != gradientEnd ||
      oldDelegate.accentColor != accentColor ||
      !identical(oldDelegate.audioFeatures, audioFeatures);
}

Gradient _scaleGradientAlpha(Gradient gradient, double factor) {
  final clamped = factor.clamp(0.0, 1.0);
  if (clamped >= 0.999) return gradient;
  List<Color> scaleColors(List<Color> colors) => colors
      .map((c) => c.withValues(alpha: (c.a * clamped).clamp(0.0, 1.0)))
      .toList(growable: false);
  if (gradient is LinearGradient) {
    return LinearGradient(
      begin: gradient.begin,
      end: gradient.end,
      colors: scaleColors(gradient.colors),
      stops: gradient.stops,
      tileMode: gradient.tileMode,
      transform: gradient.transform,
    );
  }
  if (gradient is RadialGradient) {
    return RadialGradient(
      center: gradient.center,
      radius: gradient.radius,
      colors: scaleColors(gradient.colors),
      stops: gradient.stops,
      tileMode: gradient.tileMode,
      focal: gradient.focal,
      focalRadius: gradient.focalRadius,
      transform: gradient.transform,
    );
  }
  if (gradient is SweepGradient) {
    return SweepGradient(
      center: gradient.center,
      startAngle: gradient.startAngle,
      endAngle: gradient.endAngle,
      colors: scaleColors(gradient.colors),
      stops: gradient.stops,
      tileMode: gradient.tileMode,
      transform: gradient.transform,
    );
  }
  return gradient;
}

/// Passive touch-reveal scope for [AppSurfaceMode.reactiveGhost].
///
/// Uses [Listener] with [HitTestBehavior.translucent] so it never enters the
/// gesture arena or blocks taps, `InkWell`, or `ListView` scrolling.
class _ReactiveGhostRevealScope extends StatefulWidget {
  final Widget Function(BuildContext context, double reveal) builder;

  const _ReactiveGhostRevealScope({required this.builder});

  @override
  State<_ReactiveGhostRevealScope> createState() =>
      _ReactiveGhostRevealScopeState();
}

class _ReactiveGhostRevealScopeState extends State<_ReactiveGhostRevealScope>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  Offset? _pointerDownPosition;
  bool _scrollCancelled = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, value: 0.0);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _reveal() {
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.value = 1.0;
      return;
    }
    _controller.animateTo(
      1.0,
      duration: const Duration(milliseconds: 110),
      curve: Curves.easeOutCubic,
    );
  }

  void _conceal() {
    if (_controller.value == 0.0 && !_controller.isAnimating) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.value = 0.0;
      return;
    }
    _controller.animateTo(
      0.0,
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
    );
  }

  void _handlePointerDown(PointerDownEvent event) {
    _pointerDownPosition = event.position;
    _scrollCancelled = false;
    _reveal();
  }

  void _handlePointerMove(PointerMoveEvent event) {
    if (_scrollCancelled) return;
    final down = _pointerDownPosition;
    if (down != null) {
      final delta = event.position - down;
      if (delta.dy.abs() > kTouchSlop &&
          delta.dy.abs() > delta.dx.abs() * 1.25) {
        _scrollCancelled = true;
        _conceal();
      }
    }
  }

  void _handlePointerRelease(PointerEvent _) {
    _pointerDownPosition = null;
    _scrollCancelled = false;
    _conceal();
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: _handlePointerDown,
      onPointerMove: _handlePointerMove,
      onPointerUp: _handlePointerRelease,
      onPointerCancel: _handlePointerRelease,
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) => widget.builder(context, _controller.value),
      ),
    );
  }
}
