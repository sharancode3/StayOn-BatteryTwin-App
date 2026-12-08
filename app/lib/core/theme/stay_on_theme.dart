import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'stay_on_tokens.dart';

/// Builds Material 3 Light and Dark themes for Stay On: A BatteryTwin.
abstract final class StayOnTheme {
  static ThemeData light() {
    const p = StayOnPalette.light;
    final colorScheme = ColorScheme(
      brightness: Brightness.light,
      primary: p.primaryActionBg,
      onPrimary: p.onPrimaryAction,
      primaryContainer: p.violetTint,
      onPrimaryContainer: p.inkPrimary,
      secondary: p.emeraldSafe,
      onSecondary: p.inkPrimary,
      secondaryContainer: p.emeraldTint,
      onSecondaryContainer: p.inkPrimary,
      tertiary: p.amberCaution,
      onTertiary: p.inkPrimary,
      tertiaryContainer: p.amberTint,
      onTertiaryContainer: p.inkPrimary,
      error: p.berryInk,
      onError: p.cardSurface,
      errorContainer: p.berryTint,
      onErrorContainer: p.berryInk,
      surface: p.cardSurface,
      onSurface: p.inkPrimary,
      surfaceContainerHighest: p.surfaceMuted,
      onSurfaceVariant: p.inkSecondary,
      outline: p.borderStrong,
      outlineVariant: p.borderMuted,
      shadow: p.shadowStrong,
    );
    return _buildTheme(colorScheme: colorScheme, palette: p);
  }

  static ThemeData dark() {
    const p = StayOnPalette.dark;
    final colorScheme = ColorScheme(
      brightness: Brightness.dark,
      primary: p.violetAccent,
      onPrimary: Color(0xFF0F172A),
      primaryContainer: p.violetTint,
      onPrimaryContainer: p.inkPrimary,
      secondary: p.emeraldSafe,
      onSecondary: Color(0xFF0F172A),
      secondaryContainer: p.emeraldTint,
      onSecondaryContainer: p.inkPrimary,
      tertiary: p.amberCaution,
      onTertiary: Color(0xFF0F172A),
      tertiaryContainer: p.amberTint,
      onTertiaryContainer: p.inkPrimary,
      error: p.berryInk,
      onError: Color(0xFF0F172A),
      errorContainer: p.berryTint,
      onErrorContainer: p.berryInk,
      surface: p.cardSurface,
      onSurface: p.inkPrimary,
      surfaceContainerHighest: p.surfaceMuted,
      onSurfaceVariant: p.inkSecondary,
      outline: p.borderStrong,
      outlineVariant: p.borderMuted,
      shadow: p.shadowStrong,
    );
    return _buildTheme(colorScheme: colorScheme, palette: p);
  }

  static ThemeData _buildTheme({
    required ColorScheme colorScheme,
    required StayOnPalette palette,
  }) {
    final textTheme = _buildTextTheme(palette);
    final isDark = colorScheme.brightness == Brightness.dark;

    return ThemeData(
      useMaterial3: true,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: palette.canvasBg,
      textTheme: textTheme,
      iconTheme: IconThemeData(color: palette.inkPrimary),
      extensions: [palette],
      appBarTheme: AppBarTheme(
        backgroundColor: palette.canvasBg,
        foregroundColor: palette.inkPrimary,
        iconTheme: IconThemeData(color: palette.inkPrimary),
        actionsIconTheme: IconThemeData(color: palette.inkPrimary),
        systemOverlayStyle: isDark
            ? SystemUiOverlayStyle.light
            : SystemUiOverlayStyle.dark,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: textTheme.titleLarge,
        surfaceTintColor: Colors.transparent,
      ),
      dividerTheme: DividerThemeData(
        color: palette.borderMuted,
        thickness: 1.5,
        space: StayOnTokens.space4,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: palette.cardSurface,
        titleTextStyle: textTheme.titleLarge,
        contentTextStyle: textTheme.bodyMedium?.copyWith(
          color: palette.inkPrimary,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(StayOnTokens.radiusCard),
          side: BorderSide(
            color: palette.borderStrong,
            width: StayOnTokens.borderWidth,
          ),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: palette.cardSurface,
        surfaceTintColor: Colors.transparent,
        indicatorColor: palette.violetTint,
        elevation: 0,
        height: 72,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        iconTheme: WidgetStateProperty.resolveWith((states) {
          final isSelected = states.contains(WidgetState.selected);
          return IconThemeData(
            color: isSelected ? palette.violetAccent : palette.inkSecondary,
            size: 24,
          );
        }),
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final isSelected = states.contains(WidgetState.selected);
          return TextStyle(
            fontFamily: StayOnTokens.bodyFontFamily,
            fontFamilyFallback: StayOnTokens.fontFallback,
            fontSize: 12,
            fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
            color: isSelected ? palette.violetAccent : palette.inkSecondary,
          );
        }),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return palette.onPrimaryAction;
          }
          return palette.inkPrimary;
        }),
        trackColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return palette.primaryActionBg;
          }
          return palette.surfaceMuted;
        }),
        trackOutlineColor: WidgetStateProperty.all(palette.borderStrong),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: palette.cardSurface,
        selectedColor: palette.violetTint,
        side: BorderSide(
          color: palette.borderStrong,
          width: StayOnTokens.borderWidth,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(StayOnTokens.radiusPill),
        ),
        labelStyle: textTheme.labelMedium!,
        padding: const EdgeInsets.symmetric(
          horizontal: StayOnTokens.space2,
          vertical: StayOnTokens.space1,
        ),
      ),
    );
  }

  static TextTheme _buildTextTheme(StayOnPalette palette) {
    return TextTheme(
      displayLarge: TextStyle(
        fontFamily: StayOnTokens.displayFontFamily,
        fontFamilyFallback: StayOnTokens.fontFallback,
        fontSize: 36,
        height: 1.15,
        fontWeight: FontWeight.w800,
        color: palette.inkPrimary,
        fontFeatures: StayOnTokens.tabularFigures,
      ),
      headlineMedium: TextStyle(
        fontFamily: StayOnTokens.displayFontFamily,
        fontFamilyFallback: StayOnTokens.fontFallback,
        fontSize: 24,
        height: 1.25,
        fontWeight: FontWeight.w700,
        color: palette.inkPrimary,
      ),
      titleLarge: TextStyle(
        fontFamily: StayOnTokens.displayFontFamily,
        fontFamilyFallback: StayOnTokens.fontFallback,
        fontSize: 20,
        height: 1.25,
        fontWeight: FontWeight.w700,
        color: palette.inkPrimary,
      ),
      titleMedium: TextStyle(
        fontFamily: StayOnTokens.displayFontFamily,
        fontFamilyFallback: StayOnTokens.fontFallback,
        fontSize: 16,
        height: 1.3,
        fontWeight: FontWeight.w700,
        color: palette.inkPrimary,
      ),
      bodyLarge: TextStyle(
        fontFamily: StayOnTokens.bodyFontFamily,
        fontFamilyFallback: StayOnTokens.fontFallback,
        fontSize: 16,
        height: 1.45,
        fontWeight: FontWeight.w500,
        color: palette.inkPrimary,
      ),
      bodyMedium: TextStyle(
        fontFamily: StayOnTokens.bodyFontFamily,
        fontFamilyFallback: StayOnTokens.fontFallback,
        fontSize: 14,
        height: 1.45,
        fontWeight: FontWeight.w500,
        color: palette.inkSecondary,
      ),
      labelLarge: TextStyle(
        fontFamily: StayOnTokens.bodyFontFamily,
        fontFamilyFallback: StayOnTokens.fontFallback,
        fontSize: 14,
        height: 1.2,
        fontWeight: FontWeight.w700,
        color: palette.inkPrimary,
      ),
      labelMedium: TextStyle(
        fontFamily: StayOnTokens.bodyFontFamily,
        fontFamilyFallback: StayOnTokens.fontFallback,
        fontSize: 12,
        height: 1.2,
        fontWeight: FontWeight.w700,
        letterSpacing: 0.4,
        color: palette.inkPrimary,
      ),
      labelSmall: TextStyle(
        fontFamily: StayOnTokens.bodyFontFamily,
        fontFamilyFallback: StayOnTokens.fontFallback,
        fontSize: 11,
        height: 1.2,
        fontWeight: FontWeight.w700,
        letterSpacing: 0.5,
        color: palette.inkSecondary,
      ),
    );
  }
}
