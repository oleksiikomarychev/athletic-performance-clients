import 'package:flutter/material.dart';
import 'package:workout_app/config/constants/theme_constants.dart';

/// Explicit obsidian-graphite surface constants and ambient spectrum palette
/// for the Adaptive Training Instrument UI.
abstract final class InstrumentPalette {
  static const Color obsidianCanvas = Color(0xFF0A0E14);
  static const Color obsidianLowest = Color(0xFF070A0F);
  static const Color obsidianCardLow = Color(0xFF111722);
  static const Color obsidianCardMid = Color(0xFF141B28);
  static const Color obsidianSlotHigh = Color(0xFF172030);
  static const Color obsidianSlotHighest = Color(0xFF1E293D);
  static const Color obsidianHairline = Color(0xFF263449);
  static const Color obsidianOutline = Color(0xFF384B66);
  static const Color obsidianDock = Color(0xFF0D131D);

  static const Color iceCanvas = Color(0xFFECF2F9);
  static const Color iceSurface = Color(0xFFFFFFFF);
  static const Color iceInk = Color(0xFF0F172A);
  static const Color iceMutedInk = Color(0xFF475569);
  static const Color iceHairline = Color(0xFFD0DCEB);

  static const Color deloadAura = Color(0xFF2DD4BF);
  static const Color workingAura = Color(0xFF38BDF8);
  static const Color stormAura = Color(0xFFF59E0B);
  static const Color stormCoral = Color(0xFFEF4444);
  static const Color executionAccent = Color(0xFF10B981);
}

/// Semantic colors and typography helpers for the Adaptive Training Instrument UI.
@immutable
class InstrumentTheme extends ThemeExtension<InstrumentTheme> {
  final Color lightEffortColor;
  final Color moderateEffortColor;
  final Color peakEffortColor;
  final Color successColor;
  final Color derivedColor;
  final Color deloadAura;
  final Color workingAura;
  final Color stormAura;
  final Color executionAccent;
  final Color dockBackground;
  final Color glassOrbBackground;
  final Color chromeGlassBackground;
  final Color surfaceGlassBackground;
  final Color chromeForegroundColor;
  final Color chromeMutedForegroundColor;
  final Color hairlineBorder;
  final Color glassHighlightColor;
  final double chromeGlassAlpha;
  final double modalGlassAlpha;
  final double heroGlassAlpha;
  final double cardGlassAlpha;
  final double chromeBlurSigma;
  final double modalBlurSigma;
  final double heroBlurSigma;
  final double cardBlurSigma;
  final double surfaceBorderWidth;

  const InstrumentTheme({
    required this.lightEffortColor,
    required this.moderateEffortColor,
    required this.peakEffortColor,
    required this.successColor,
    required this.derivedColor,
    this.deloadAura = InstrumentPalette.deloadAura,
    this.workingAura = InstrumentPalette.workingAura,
    this.stormAura = InstrumentPalette.stormAura,
    this.executionAccent = InstrumentPalette.executionAccent,
    this.dockBackground = InstrumentPalette.obsidianDock,
    this.glassOrbBackground = InstrumentPalette.obsidianCardLow,
    this.chromeGlassBackground = InstrumentPalette.obsidianDock,
    this.surfaceGlassBackground = InstrumentPalette.obsidianCardLow,
    this.chromeForegroundColor = const Color(0xFFF8FAFC),
    this.chromeMutedForegroundColor = const Color(0xFF94A3B8),
    this.hairlineBorder = InstrumentPalette.obsidianHairline,
    this.glassHighlightColor = Colors.white,
    this.chromeGlassAlpha = 0.22,
    this.modalGlassAlpha = 0.62,
    this.heroGlassAlpha = 0.56,
    this.cardGlassAlpha = 0.58,
    this.chromeBlurSigma = 16.0,
    this.modalBlurSigma = 16.0,
    this.heroBlurSigma = 0.0,
    this.cardBlurSigma = 0.0,
    this.surfaceBorderWidth = 0.85,
  });

  static const light = InstrumentTheme(
    lightEffortColor: Color(0xFF007A72),
    moderateEffortColor: Color(0xFFB05109),
    peakEffortColor: Color(0xFFD32222),
    successColor: Color(0xFF157D3C),
    derivedColor: Color(0xFF0063B0),
    deloadAura: Color(0xFF0B7A70),
    workingAura: Color(0xFF0272AC),
    stormAura: Color(0xFFA45A05),
    executionAccent: Color(0xFF047C57),
    dockBackground: InstrumentPalette.iceSurface,
    glassOrbBackground: InstrumentPalette.iceSurface,
    chromeGlassBackground: InstrumentPalette.iceSurface,
    surfaceGlassBackground: InstrumentPalette.iceSurface,
    chromeForegroundColor: InstrumentPalette.iceInk,
    chromeMutedForegroundColor: InstrumentPalette.iceMutedInk,
    hairlineBorder: InstrumentPalette.iceHairline,
    glassHighlightColor: Colors.white,
    chromeGlassAlpha: 0.56,
    modalGlassAlpha: 0.74,
    heroGlassAlpha: 0.64,
    cardGlassAlpha: 0.64,
    chromeBlurSigma: 16.0,
    modalBlurSigma: 16.0,
    heroBlurSigma: 0.0,
    cardBlurSigma: 0.0,
    surfaceBorderWidth: 0.75,
  );

  static const dark = InstrumentTheme(
    lightEffortColor: Color(0xFF2DD4BF),
    moderateEffortColor: Color(0xFFF59E0B),
    peakEffortColor: Color(0xFFEF4444),
    successColor: Color(0xFF10B981),
    derivedColor: Color(0xFF38BDF8),
    deloadAura: InstrumentPalette.deloadAura,
    workingAura: InstrumentPalette.workingAura,
    stormAura: InstrumentPalette.stormAura,
    executionAccent: InstrumentPalette.executionAccent,
    dockBackground: InstrumentPalette.obsidianDock,
    glassOrbBackground: InstrumentPalette.obsidianCardLow,
    chromeGlassBackground: InstrumentPalette.obsidianDock,
    surfaceGlassBackground: InstrumentPalette.obsidianCardLow,
    chromeForegroundColor: Color(0xFFF8FAFC),
    chromeMutedForegroundColor: Color(0xFF94A3B8),
    hairlineBorder: InstrumentPalette.obsidianHairline,
    glassHighlightColor: Colors.white,
    chromeGlassAlpha: 0.22,
    modalGlassAlpha: 0.62,
    heroGlassAlpha: 0.56,
    cardGlassAlpha: 0.58,
    chromeBlurSigma: 16.0,
    modalBlurSigma: 16.0,
    heroBlurSigma: 0.0,
    cardBlurSigma: 0.0,
    surfaceBorderWidth: 0.85,
  );

  static InstrumentTheme of(BuildContext context) {
    final ext = Theme.of(context).extension<InstrumentTheme>();
    if (ext != null) return ext;
    return Theme.of(context).brightness == Brightness.dark ? dark : light;
  }

  /// Returns `#0A0E14` or `Colors.white` based on whichever provides the
  /// higher WCAG contrast ratio against [accent].
  static Color onAccentColor(Color accent) {
    final accentLum = accent.computeLuminance();
    final darkLum = InstrumentPalette.obsidianCanvas.computeLuminance();
    final contrastWithDark = accentLum > darkLum
        ? (accentLum + 0.05) / (darkLum + 0.05)
        : (darkLum + 0.05) / (accentLum + 0.05);
    final contrastWithWhite = (1.0 + 0.05) / (accentLum + 0.05);
    return contrastWithDark >= contrastWithWhite
        ? InstrumentPalette.obsidianCanvas
        : Colors.white;
  }

  /// Maps an RPE value (1–10) to the semantic intensity spectrum.
  Color colorForRpe(double? rpe, ColorScheme scheme) {
    if (rpe == null || rpe <= 0) return scheme.onSurfaceVariant;
    if (rpe >= 9.0) return peakEffortColor;
    if (rpe >= 7.5) return moderateEffortColor;
    return lightEffortColor;
  }

  /// Applies tabular numerals so weights, reps, RPE and timers never jitter.
  static TextStyle tabular(TextStyle base) =>
      base.copyWith(fontFeatures: const [FontFeature.tabularFigures()]);

  static TextStyle microLabel(BuildContext context, {Color? color}) {
    final scheme = Theme.of(context).colorScheme;
    return TextStyle(
      fontFamily: AppTypography.bodyFontFamily,
      fontSize: 11.5,
      fontWeight: FontWeight.w500,
      letterSpacing: 0.25,
      color: color ?? scheme.onSurfaceVariant,
    );
  }

  /// Hairline input decoration for instrument forms, search fields, and numeric cells.
  static InputDecoration inputDecoration(
    BuildContext context, {
    String? labelText,
    String? hintText,
    Widget? prefixIcon,
    Widget? suffixIcon,
    double radius = 10.0,
    EdgeInsetsGeometry? contentPadding,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final restBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(radius),
      borderSide: BorderSide(
        color: scheme.outlineVariant.withValues(alpha: 0.45),
        width: 1.0,
      ),
    );
    return InputDecoration(
      isDense: true,
      filled: true,
      fillColor: scheme.surfaceContainerHighest.withValues(alpha: 0.45),
      labelText: labelText,
      hintText: hintText,
      prefixIcon: prefixIcon,
      suffixIcon: suffixIcon,
      contentPadding:
          contentPadding ??
          const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
      border: restBorder,
      enabledBorder: restBorder,
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(radius),
        borderSide: BorderSide(color: scheme.primary, width: 1.5),
      ),
    );
  }

  @override
  InstrumentTheme copyWith({
    Color? lightEffortColor,
    Color? moderateEffortColor,
    Color? peakEffortColor,
    Color? successColor,
    Color? derivedColor,
    Color? deloadAura,
    Color? workingAura,
    Color? stormAura,
    Color? executionAccent,
    Color? dockBackground,
    Color? glassOrbBackground,
    Color? chromeGlassBackground,
    Color? surfaceGlassBackground,
    Color? chromeForegroundColor,
    Color? chromeMutedForegroundColor,
    Color? hairlineBorder,
    Color? glassHighlightColor,
    double? chromeGlassAlpha,
    double? modalGlassAlpha,
    double? heroGlassAlpha,
    double? cardGlassAlpha,
    double? chromeBlurSigma,
    double? modalBlurSigma,
    double? heroBlurSigma,
    double? cardBlurSigma,
    double? surfaceBorderWidth,
  }) => InstrumentTheme(
    lightEffortColor: lightEffortColor ?? this.lightEffortColor,
    moderateEffortColor: moderateEffortColor ?? this.moderateEffortColor,
    peakEffortColor: peakEffortColor ?? this.peakEffortColor,
    successColor: successColor ?? this.successColor,
    derivedColor: derivedColor ?? this.derivedColor,
    deloadAura: deloadAura ?? this.deloadAura,
    workingAura: workingAura ?? this.workingAura,
    stormAura: stormAura ?? this.stormAura,
    executionAccent: executionAccent ?? this.executionAccent,
    dockBackground: dockBackground ?? this.dockBackground,
    glassOrbBackground: glassOrbBackground ?? this.glassOrbBackground,
    chromeGlassBackground:
        chromeGlassBackground ?? this.chromeGlassBackground,
    surfaceGlassBackground:
        surfaceGlassBackground ?? this.surfaceGlassBackground,
    chromeForegroundColor:
        chromeForegroundColor ?? this.chromeForegroundColor,
    chromeMutedForegroundColor:
        chromeMutedForegroundColor ?? this.chromeMutedForegroundColor,
    hairlineBorder: hairlineBorder ?? this.hairlineBorder,
    glassHighlightColor: glassHighlightColor ?? this.glassHighlightColor,
    chromeGlassAlpha: chromeGlassAlpha ?? this.chromeGlassAlpha,
    modalGlassAlpha: modalGlassAlpha ?? this.modalGlassAlpha,
    heroGlassAlpha: heroGlassAlpha ?? this.heroGlassAlpha,
    cardGlassAlpha: cardGlassAlpha ?? this.cardGlassAlpha,
    chromeBlurSigma: chromeBlurSigma ?? this.chromeBlurSigma,
    modalBlurSigma: modalBlurSigma ?? this.modalBlurSigma,
    heroBlurSigma: heroBlurSigma ?? this.heroBlurSigma,
    cardBlurSigma: cardBlurSigma ?? this.cardBlurSigma,
    surfaceBorderWidth: surfaceBorderWidth ?? this.surfaceBorderWidth,
  );

  @override
  InstrumentTheme lerp(ThemeExtension<InstrumentTheme>? other, double t) {
    if (other is! InstrumentTheme) return this;
    return InstrumentTheme(
      lightEffortColor: Color.lerp(lightEffortColor, other.lightEffortColor, t)!,
      moderateEffortColor: Color.lerp(
        moderateEffortColor,
        other.moderateEffortColor,
        t,
      )!,
      peakEffortColor: Color.lerp(peakEffortColor, other.peakEffortColor, t)!,
      successColor: Color.lerp(successColor, other.successColor, t)!,
      derivedColor: Color.lerp(derivedColor, other.derivedColor, t)!,
      deloadAura: Color.lerp(deloadAura, other.deloadAura, t)!,
      workingAura: Color.lerp(workingAura, other.workingAura, t)!,
      stormAura: Color.lerp(stormAura, other.stormAura, t)!,
      executionAccent: Color.lerp(executionAccent, other.executionAccent, t)!,
      dockBackground: Color.lerp(dockBackground, other.dockBackground, t)!,
      glassOrbBackground: Color.lerp(
        glassOrbBackground,
        other.glassOrbBackground,
        t,
      )!,
      chromeGlassBackground: Color.lerp(
        chromeGlassBackground,
        other.chromeGlassBackground,
        t,
      )!,
      surfaceGlassBackground: Color.lerp(
        surfaceGlassBackground,
        other.surfaceGlassBackground,
        t,
      )!,
      chromeForegroundColor: Color.lerp(
        chromeForegroundColor,
        other.chromeForegroundColor,
        t,
      )!,
      chromeMutedForegroundColor: Color.lerp(
        chromeMutedForegroundColor,
        other.chromeMutedForegroundColor,
        t,
      )!,
      hairlineBorder: Color.lerp(hairlineBorder, other.hairlineBorder, t)!,
      glassHighlightColor: Color.lerp(
        glassHighlightColor,
        other.glassHighlightColor,
        t,
      )!,
      chromeGlassAlpha:
          chromeGlassAlpha + (other.chromeGlassAlpha - chromeGlassAlpha) * t,
      modalGlassAlpha:
          modalGlassAlpha + (other.modalGlassAlpha - modalGlassAlpha) * t,
      heroGlassAlpha:
          heroGlassAlpha + (other.heroGlassAlpha - heroGlassAlpha) * t,
      cardGlassAlpha:
          cardGlassAlpha + (other.cardGlassAlpha - cardGlassAlpha) * t,
      chromeBlurSigma:
          chromeBlurSigma + (other.chromeBlurSigma - chromeBlurSigma) * t,
      modalBlurSigma:
          modalBlurSigma + (other.modalBlurSigma - modalBlurSigma) * t,
      heroBlurSigma: heroBlurSigma + (other.heroBlurSigma - heroBlurSigma) * t,
      cardBlurSigma: cardBlurSigma + (other.cardBlurSigma - cardBlurSigma) * t,
      surfaceBorderWidth:
          surfaceBorderWidth +
          (other.surfaceBorderWidth - surfaceBorderWidth) * t,
    );
  }
}
