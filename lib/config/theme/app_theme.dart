import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:workout_app/config/constants/theme_constants.dart';
import 'package:workout_app/widgets/ambient_scaffold_shell.dart';
import 'instrument_theme.dart';
import 'ui_dimensions.dart';

class AppTheme {
  static TextTheme _configuredTextTheme(TextTheme base, double factor) {
    TextStyle? styled(
      TextStyle? style,
      String fontFamily, {
      double? minFontSize,
    }) {
      if (style == null) return null;
      final scaled = style.fontSize == null ? null : style.fontSize! * factor;
      final fontSize = scaled == null
          ? null
          : (minFontSize != null && scaled < minFontSize
                ? minFontSize
                : scaled);
      return style.copyWith(
        fontFamily: fontFamily,
        fontSize: fontSize,
      );
    }

    return base.copyWith(
      displayLarge: styled(base.displayLarge, AppTypography.displayFontFamily),
      displayMedium: styled(
        base.displayMedium,
        AppTypography.displayFontFamily,
      ),
      displaySmall: styled(base.displaySmall, AppTypography.displayFontFamily),
      headlineLarge: styled(
        base.headlineLarge,
        AppTypography.displayFontFamily,
      ),
      headlineMedium: styled(
        base.headlineMedium,
        AppTypography.displayFontFamily,
      ),
      headlineSmall: styled(
        base.headlineSmall,
        AppTypography.displayFontFamily,
      ),
      titleLarge: styled(base.titleLarge, AppTypography.displayFontFamily),
      titleMedium: styled(base.titleMedium, AppTypography.displayFontFamily),
      titleSmall: styled(base.titleSmall, AppTypography.displayFontFamily),
      bodyLarge: styled(base.bodyLarge, AppTypography.bodyFontFamily),
      bodyMedium: styled(base.bodyMedium, AppTypography.bodyFontFamily),
      bodySmall: styled(
        base.bodySmall,
        AppTypography.bodyFontFamily,
        minFontSize: 11.0,
      ),
      labelLarge: styled(base.labelLarge, AppTypography.bodyFontFamily),
      labelMedium: styled(
        base.labelMedium,
        AppTypography.bodyFontFamily,
        minFontSize: 11.0,
      ),
      labelSmall: styled(
        base.labelSmall,
        AppTypography.bodyFontFamily,
        minFontSize: 11.0,
      ),
    );
  }

  static ThemeData lightTheme({UiDensity density = UiDensity.compact}) =>
      _buildTheme(brightness: Brightness.light, density: density);

  static ThemeData darkTheme({UiDensity density = UiDensity.compact}) =>
      _buildTheme(brightness: Brightness.dark, density: density);

  static ThemeData _buildTheme({
    required Brightness brightness,
    required UiDensity density,
  }) {
    final isDark = brightness == Brightness.dark;
    final seededScheme = ColorScheme.fromSeed(
      seedColor: AppColors.primary,
      brightness: brightness,
    );
    final colorScheme = isDark
        ? seededScheme.copyWith(
            primary: InstrumentPalette.workingAura,
            onPrimary: const Color(0xFF04131E),
            primaryContainer: const Color(0xFF10324A),
            onPrimaryContainer: const Color(0xFFE0F2FE),
            secondary: InstrumentPalette.deloadAura,
            onSecondary: const Color(0xFF041A18),
            secondaryContainer: const Color(0xFF0F3532),
            onSecondaryContainer: const Color(0xFFCCFBF1),
            tertiary: InstrumentPalette.stormAura,
            onTertiary: const Color(0xFF1F1202),
            tertiaryContainer: const Color(0xFF3A2506),
            onTertiaryContainer: const Color(0xFFFEF3C7),
            error: InstrumentPalette.stormCoral,
            surface: InstrumentPalette.obsidianCanvas,
            surfaceContainerLowest: InstrumentPalette.obsidianLowest,
            surfaceContainerLow: InstrumentPalette.obsidianCardLow,
            surfaceContainer: InstrumentPalette.obsidianCardMid,
            surfaceContainerHigh: InstrumentPalette.obsidianSlotHigh,
            surfaceContainerHighest: InstrumentPalette.obsidianSlotHighest,
            onSurface: const Color(0xFFF1F5F9),
            onSurfaceVariant: const Color(0xFF94A3B8),
            outline: InstrumentPalette.obsidianOutline,
            outlineVariant: InstrumentPalette.obsidianHairline,
          )
        : seededScheme.copyWith(
            primary: InstrumentTheme.light.workingAura,
            secondary: InstrumentTheme.light.deloadAura,
            tertiary: InstrumentTheme.light.stormAura,
            surface: InstrumentPalette.iceCanvas,
            surfaceContainerLowest: InstrumentPalette.iceSurface,
            surfaceContainerLow: const Color(0xFFF7FAFE),
            surfaceContainer: const Color(0xFFEEF4FB),
            surfaceContainerHigh: const Color(0xFFE4ECF6),
            surfaceContainerHighest: const Color(0xFFD9E4F2),
            onSurface: InstrumentPalette.iceInk,
            onSurfaceVariant: InstrumentPalette.iceMutedInk,
            outlineVariant: InstrumentPalette.iceHairline,
          );
    final baseTextTheme = isDark
        ? ThemeData.dark().textTheme
        : ThemeData.light().textTheme;
    final hairlineColor = isDark
        ? InstrumentPalette.obsidianHairline
        : colorScheme.outlineVariant.withValues(alpha: 0.7);

    return ThemeData(
      useMaterial3: true,
      fontFamily: AppTypography.bodyFontFamily,
      scaffoldBackgroundColor:
          isDark ? InstrumentPalette.obsidianCanvas : colorScheme.surface,
      canvasColor:
          isDark ? InstrumentPalette.obsidianCanvas : colorScheme.surface,
      extensions: [
        density == UiDensity.compact
            ? UiDimensions.compact
            : UiDimensions.comfortable,
        isDark ? InstrumentTheme.dark : InstrumentTheme.light,
      ],
      visualDensity: density == UiDensity.compact
          ? VisualDensity.compact
          : VisualDensity.comfortable,
      materialTapTargetSize: MaterialTapTargetSize.padded,
      colorScheme: colorScheme,
      textTheme: _configuredTextTheme(
        baseTextTheme,
        density == UiDensity.compact ? 0.94 : 1.0,
      ),
      listTileTheme: ListTileThemeData(
        contentPadding: EdgeInsets.symmetric(
          horizontal: density == UiDensity.compact ? 10 : 12,
        ),
        minVerticalPadding: density == UiDensity.compact ? 2 : 4,
        minTileHeight: 48,
      ),
      appBarTheme: const AppBarTheme(
        centerTitle: true,
        elevation: 0,
        scrolledUnderElevation: 0,
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        color: colorScheme.surfaceContainerLow,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(isDark ? 20 : 16),
          side: BorderSide(color: hairlineColor),
        ),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        elevation: 0,
        highlightElevation: 0,
        hoverElevation: 0,
        focusElevation: 0,
        backgroundColor: colorScheme.primary,
        foregroundColor: colorScheme.onPrimary,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(
            color: colorScheme.outlineVariant.withValues(alpha: 0.4),
          ),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide.none,
        ),
        filled: true,
        contentPadding: EdgeInsets.symmetric(
          horizontal: density == UiDensity.compact ? 10 : 12,
          vertical: density == UiDensity.compact ? 6 : 8,
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          padding: EdgeInsets.symmetric(
            horizontal: density == UiDensity.compact ? 14 : 16,
            vertical: density == UiDensity.compact ? 8 : 10,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      ),
      bottomSheetTheme: kIsWeb
          ? const BottomSheetThemeData(constraints: BoxConstraints(maxWidth: 640))
          : null,
      dialogTheme: kIsWeb
          ? const DialogThemeData(constraints: BoxConstraints(maxWidth: 640))
          : null,
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: <TargetPlatform, PageTransitionsBuilder>{
          TargetPlatform.iOS: ReducedMotionCupertinoPageTransitionsBuilder(),
          TargetPlatform.macOS: ReducedMotionCupertinoPageTransitionsBuilder(),
          TargetPlatform.android: SeamlessWidgetPageTransitionsBuilder(),
          TargetPlatform.linux: SeamlessWidgetPageTransitionsBuilder(),
          TargetPlatform.windows: SeamlessWidgetPageTransitionsBuilder(),
          TargetPlatform.fuchsia: SeamlessWidgetPageTransitionsBuilder(),
        },
      ),
    );
  }
}
