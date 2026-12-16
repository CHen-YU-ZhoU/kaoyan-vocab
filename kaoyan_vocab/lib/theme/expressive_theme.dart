import 'package:flutter/material.dart';

import '../models/vocab_models.dart';

abstract final class ExpressiveRadii {
  static const double xs = 8;
  static const double sm = 12;
  static const double md = 20;
  static const double lg = 24;
  static const double xl = 28;
}

abstract final class ExpressiveTheme {
  static const ColorScheme oceanLightScheme = ColorScheme(
    brightness: Brightness.light,
    primary: Color(0xFF006494),
    onPrimary: Color(0xFFFFFFFF),
    primaryContainer: Color(0xFFCBE6FF),
    onPrimaryContainer: Color(0xFF001E30),
    secondary: Color(0xFF50606F),
    onSecondary: Color(0xFFFFFFFF),
    secondaryContainer: Color(0xFFD3E5F6),
    onSecondaryContainer: Color(0xFF0C1D29),
    tertiary: Color(0xFF006B58),
    onTertiary: Color(0xFFFFFFFF),
    tertiaryContainer: Color(0xFF7AF8DA),
    onTertiaryContainer: Color(0xFF002019),
    error: Color(0xFFBA1A1A),
    onError: Color(0xFFFFFFFF),
    errorContainer: Color(0xFFFFDAD6),
    onErrorContainer: Color(0xFF410002),
    surface: Color(0xFFF7F9FC),
    onSurface: Color(0xFF181C20),
    onSurfaceVariant: Color(0xFF41474D),
    surfaceContainerLowest: Color(0xFFFFFFFF),
    surfaceContainerLow: Color(0xFFF1F4F9),
    surfaceContainer: Color(0xFFEBEEF3),
    surfaceContainerHigh: Color(0xFFE5E8ED),
    surfaceContainerHighest: Color(0xFFDFE3E8),
    outline: Color(0xFF71787E),
    outlineVariant: Color(0xFFC1C7CE),
    shadow: Color(0xFF000000),
    scrim: Color(0xFF000000),
    inverseSurface: Color(0xFF2D3135),
    onInverseSurface: Color(0xFFEEF1F6),
    inversePrimary: Color(0xFF8FCEFF),
  );

  static const ColorScheme oceanDarkScheme = ColorScheme(
    brightness: Brightness.dark,
    primary: Color(0xFF8FCEFF),
    onPrimary: Color(0xFF00344F),
    primaryContainer: Color(0xFF004B70),
    onPrimaryContainer: Color(0xFFCBE6FF),
    secondary: Color(0xFFB7C9D9),
    onSecondary: Color(0xFF22323F),
    secondaryContainer: Color(0xFF394956),
    onSecondaryContainer: Color(0xFFD3E5F6),
    tertiary: Color(0xFF5ADBBF),
    onTertiary: Color(0xFF00382D),
    tertiaryContainer: Color(0xFF005142),
    onTertiaryContainer: Color(0xFF7AF8DA),
    error: Color(0xFFFFB4AB),
    onError: Color(0xFF690005),
    errorContainer: Color(0xFF93000A),
    onErrorContainer: Color(0xFFFFDAD6),
    surface: Color(0xFF101418),
    onSurface: Color(0xFFE0E2E8),
    onSurfaceVariant: Color(0xFFC1C7CE),
    surfaceContainerLowest: Color(0xFF0B0F13),
    surfaceContainerLow: Color(0xFF181C20),
    surfaceContainer: Color(0xFF1C2024),
    surfaceContainerHigh: Color(0xFF262A2F),
    surfaceContainerHighest: Color(0xFF31353A),
    outline: Color(0xFF8B9198),
    outlineVariant: Color(0xFF41474D),
    shadow: Color(0xFF000000),
    scrim: Color(0xFF000000),
    inverseSurface: Color(0xFFE0E2E8),
    onInverseSurface: Color(0xFF2D3135),
    inversePrimary: Color(0xFF006494),
  );

  static ColorScheme resolveColorScheme({
    required AppPalette palette,
    required Brightness brightness,
    ColorScheme? dynamicScheme,
    bool useDynamicColor = false,
  }) {
    if (useDynamicColor && dynamicScheme != null) {
      return dynamicScheme;
    }
    if (palette == AppPalette.ocean) {
      return brightness == Brightness.light
          ? oceanLightScheme
          : oceanDarkScheme;
    }
    return ColorScheme.fromSeed(
      seedColor: palette.seedColor,
      brightness: brightness,
    );
  }

  static ThemeData buildTheme({
    required AppPalette palette,
    required Brightness brightness,
    ColorScheme? dynamicScheme,
    bool useDynamicColor = false,
  }) {
    final scheme = resolveColorScheme(
      palette: palette,
      brightness: brightness,
      dynamicScheme: dynamicScheme,
      useDynamicColor: useDynamicColor,
    );

    final base = ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      brightness: brightness,
      scaffoldBackgroundColor: scheme.surface,
      splashFactory: InkRipple.splashFactory,
    );

    const tabular = [FontFeature.tabularFigures()];
    final textTheme = base.textTheme.copyWith(
      displayLarge: base.textTheme.displayLarge?.copyWith(
        fontFeatures: tabular,
        fontWeight: FontWeight.w600,
      ),
      displayMedium: base.textTheme.displayMedium?.copyWith(
        fontFeatures: tabular,
        fontWeight: FontWeight.w600,
      ),
      displaySmall: base.textTheme.displaySmall?.copyWith(
        fontFeatures: tabular,
        fontWeight: FontWeight.w600,
      ),
      headlineLarge: base.textTheme.headlineLarge?.copyWith(
        fontFeatures: tabular,
        fontWeight: FontWeight.w600,
      ),
      // Clean M3 headlineMedium weight (avoids heavy CJK bold rendering on Android/Web)
      headlineMedium: base.textTheme.headlineMedium?.copyWith(
        fontFeatures: tabular,
        fontWeight: FontWeight.w500,
        letterSpacing: 0.0,
      ),
      headlineSmall: base.textTheme.headlineSmall?.copyWith(
        fontFeatures: tabular,
        fontWeight: FontWeight.w600,
      ),
      titleLarge: base.textTheme.titleLarge?.copyWith(
        fontFeatures: tabular,
        fontWeight: FontWeight.w600,
      ),
      titleMedium: base.textTheme.titleMedium?.copyWith(
        fontFeatures: tabular,
        fontWeight: FontWeight.w600,
      ),
      titleSmall: base.textTheme.titleSmall?.copyWith(
        fontFeatures: tabular,
        fontWeight: FontWeight.w600,
      ),
      bodyLarge: base.textTheme.bodyLarge?.copyWith(fontFeatures: tabular),
      bodyMedium: base.textTheme.bodyMedium?.copyWith(fontFeatures: tabular),
      bodySmall: base.textTheme.bodySmall?.copyWith(fontFeatures: tabular),
      labelLarge: base.textTheme.labelLarge?.copyWith(
        fontFeatures: tabular,
        fontWeight: FontWeight.w600,
      ),
      labelMedium: base.textTheme.labelMedium?.copyWith(
        fontFeatures: tabular,
        fontWeight: FontWeight.w600,
      ),
      labelSmall: base.textTheme.labelSmall?.copyWith(fontFeatures: tabular),
    );

    return base.copyWith(
      textTheme: textTheme,
      cardTheme: CardThemeData(
        color: scheme.surfaceContainerLow,
        elevation: 0,
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(ExpressiveRadii.lg),
        ),
      ),
      switchTheme: SwitchThemeData(
        splashRadius: 20,
        overlayColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.pressed)) {
            return scheme.primary.withValues(alpha: 0.18);
          }
          if (states.contains(WidgetState.hovered)) {
            return scheme.primary.withValues(alpha: 0.08);
          }
          return null;
        }),
        thumbColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return scheme.onPrimary;
          }
          return scheme.outline;
        }),
        trackColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return scheme.primary;
          }
          return scheme.surfaceContainerHighest;
        }),
        trackOutlineColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return Colors.transparent;
          }
          return scheme.outline.withValues(alpha: 0.6);
        }),
      ),
      chipTheme: base.chipTheme.copyWith(
        side: BorderSide.none,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(999),
        ),
        backgroundColor: scheme.surfaceContainerHigh,
        selectedColor: scheme.primaryContainer,
        labelStyle: textTheme.labelMedium?.copyWith(
          color: scheme.onSurfaceVariant,
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: scheme.surfaceContainerHigh,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(ExpressiveRadii.xl),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: scheme.surfaceContainerLow,
        surfaceTintColor: Colors.transparent,
        showDragHandle: true,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(ExpressiveRadii.xl),
          ),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          elevation: 0,
          shape: const StadiumBorder(),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          shape: const StadiumBorder(),
          side: BorderSide(color: scheme.outlineVariant),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          shape: const StadiumBorder(),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: scheme.surfaceContainerHighest.withValues(alpha: 0.55),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(ExpressiveRadii.md),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(ExpressiveRadii.md),
          borderSide: BorderSide(color: scheme.primary, width: 1.5),
        ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 13,
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: scheme.inverseSurface,
        contentTextStyle: textTheme.bodyMedium?.copyWith(
          color: scheme.onInverseSurface,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
        ),
      ),
      dividerTheme: DividerThemeData(
        color: scheme.outlineVariant.withValues(alpha: 0.4),
        thickness: 1,
        space: 1,
      ),
    );
  }
}
