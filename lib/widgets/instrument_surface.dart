import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:workout_app/config/theme/instrument_theme.dart';
import 'package:workout_app/providers/ambient_environment_provider.dart';
import 'package:workout_app/widgets/ambient_scaffold_shell.dart';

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
    final double effectiveBlur = suppressBlur ? 0.0 : baseBlur;

    final double baseAlpha = switch (tier) {
      GlassTier.chrome => instrument.chromeGlassAlpha,
      GlassTier.modal => instrument.modalGlassAlpha,
      GlassTier.hero => instrument.heroGlassAlpha,
      GlassTier.card => instrument.cardGlassAlpha,
    };

    final double resolvedAlpha = isLiveExecution && tier != GlassTier.modal
        ? (baseAlpha + 0.34).clamp(0.0, 0.94)
        : (reducedMotion ? (baseAlpha + 0.22).clamp(0.0, 0.96) : baseAlpha);

    final Color defaultBaseFill = switch (tier) {
      GlassTier.chrome => instrument.chromeGlassBackground,
      GlassTier.modal ||
      GlassTier.hero ||
      GlassTier.card => instrument.surfaceGlassBackground,
    };

    final Color resolvedFill =
        fillColor ?? defaultBaseFill.withValues(alpha: resolvedAlpha);

    final double fillAlpha = resolvedFill.a;
    final Gradient effectiveFillGradient =
        fillGradient ??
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

    final double resolvedBorderWidth =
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

    final double sheenAlpha = isLiveExecution
        ? 0.0
        : (isDark
              ? switch (tier) {
                  GlassTier.chrome => 0.07,
                  GlassTier.modal => 0.08,
                  GlassTier.hero => 0.11,
                  GlassTier.card => 0.05,
                }
              : switch (tier) {
                  GlassTier.chrome => 0.14,
                  GlassTier.modal => 0.20,
                  GlassTier.hero => 0.22,
                  GlassTier.card => 0.12,
                });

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

    Widget surface = Container(
      width: width,
      height: height,
      constraints: constraints,
      child: Stack(
        fit: StackFit.passthrough,
        children: [
          if (effectiveBlur > 0)
            Positioned.fill(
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
            ),
          Positioned.fill(
            key: const ValueKey('_instrument_surface_fill'),
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  shape: isCircular ? BoxShape.circle : BoxShape.rectangle,
                  borderRadius: isCircular ? null : borderRadius,
                  color: fillColor != null && fillGradient == null
                      ? resolvedFill
                      : null,
                  gradient: fillColor != null && fillGradient == null
                      ? null
                      : effectiveFillGradient,
                ),
              ),
            ),
          ),
          if (sheenAlpha > 0)
            Positioned.fill(
              key: const ValueKey('_instrument_surface_sheen'),
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    shape: isCircular ? BoxShape.circle : BoxShape.rectangle,
                    borderRadius: isCircular ? null : borderRadius,
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        instrument.glassHighlightColor.withValues(
                          alpha: sheenAlpha,
                        ),
                        if (accentColor != null)
                          accentColor!.withValues(alpha: sheenAlpha * 0.45),
                        Colors.transparent,
                      ],
                      stops: accentColor != null
                          ? const [0.0, 0.28, 0.72]
                          : const [0.0, 0.65],
                    ),
                  ),
                ),
              ),
            ),
          content,
        ],
      ),
    );

    if (resolvedBorderWidth > 0) {
      surface = CustomPaint(
        foregroundPainter: _GlassRimPainter(
          borderRadius: borderRadius,
          isCircular: isCircular,
          topColor: topHighlight,
          bottomColor: bottomShadow,
          strokeWidth: resolvedBorderWidth,
          topBorderOnly: topBorderOnly,
        ),
        child: surface,
      );
    }

    if (isCircular) {
      return ClipOval(child: surface);
    }
    return ClipRRect(borderRadius: borderRadius, child: surface);
  }
}

class _GlassRimPainter extends CustomPainter {
  final BorderRadius borderRadius;
  final bool isCircular;
  final Color topColor;
  final Color bottomColor;
  final double strokeWidth;
  final bool topBorderOnly;

  const _GlassRimPainter({
    required this.borderRadius,
    required this.isCircular,
    required this.topColor,
    required this.bottomColor,
    required this.strokeWidth,
    required this.topBorderOnly,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty || strokeWidth <= 0) return;

    final rect = Offset.zero & size;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [topColor, bottomColor],
      ).createShader(rect);

    final inset = strokeWidth / 2.0;
    final deflated = rect.deflate(inset);

    if (isCircular) {
      final radius = (mathMin(deflated.width, deflated.height)) / 2.0;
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

  static double mathMin(double a, double b) => a < b ? a : b;

  @override
  bool shouldRepaint(covariant _GlassRimPainter oldDelegate) =>
      oldDelegate.borderRadius != borderRadius ||
      oldDelegate.isCircular != isCircular ||
      oldDelegate.topColor != topColor ||
      oldDelegate.bottomColor != bottomColor ||
      oldDelegate.strokeWidth != strokeWidth ||
      oldDelegate.topBorderOnly != topBorderOnly;
}
