import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Design tokens for Stay On: A BatteryTwin following `06-ui-ux-spec.md`.
///
/// Uses tactile high-contrast sticker cards on a warm cream canvas with
/// strict contrast pairings, 8 dp spatial rhythm, hard offset shadows,
/// tabular numeric formatting, and reduced-motion helpers.
abstract final class StayOnTokens {
  // Surfaces & Ink
  static const Color creamBg = Color(0xFFFFFDF5);
  static const Color surfaceWhite = Color(0xFFFFFFFF);
  static const Color inkPrimary = Color(0xFF1E293B);
  static const Color inkSecondary = Color(0xFF475569);
  static const Color borderMuted = Color(0xFFCBD5E1);
  static const Color surfaceMuted = Color(0xFFE2E8F0);

  // Brand & Interactive Accent
  static const Color violetPrimary = Color(0xFF6D28D9);
  static const Color violetTint = Color(0xFFEDE9FE);

  // Semantic State Fills & Tints (always paired with icon + text label)
  static const Color emeraldSafe = Color(0xFF34D399);
  static const Color emeraldTint = Color(0xFFE3F5EC);
  static const Color emeraldInk = Color(0xFF1E6F50);

  static const Color amberCaution = Color(0xFFFBBF24);
  static const Color amberTint = Color(0xFFFFF4DE);

  static const Color berryAlert = Color(0xFFF472B6);
  static const Color berryTint = Color(0xFFFCE7F3);
  static const Color berryInk = Color(0xFF9D174D);

  // 8 dp Spatial Grid
  static const double space1 = 4.0;
  static const double space2 = 8.0;
  static const double space3 = 12.0;
  static const double space4 = 16.0;
  static const double space6 = 24.0;
  static const double space8 = 32.0;

  // Geometry & Touch Targets
  static const double radiusChip = 12.0;
  static const double radiusCard = 16.0;
  static const double radiusPill = 999.0;
  static const double borderWidth = 2.0;
  static const double minTouchTarget = 48.0;

  // Tactile Hard Offset Shadows
  static const List<BoxShadow> shadowCard = [
    BoxShadow(color: inkPrimary, offset: Offset(4, 4), blurRadius: 0),
  ];

  static const List<BoxShadow> shadowHero = [
    BoxShadow(color: inkPrimary, offset: Offset(6, 6), blurRadius: 0),
  ];

  static const List<BoxShadow> shadowAlert = [
    BoxShadow(color: berryAlert, offset: Offset(6, 6), blurRadius: 0),
  ];

  static const List<BoxShadow> shadowSubtle = [
    BoxShadow(color: surfaceMuted, offset: Offset(4, 4), blurRadius: 0),
  ];

  static const List<BoxShadow> shadowCompact = [
    BoxShadow(color: inkPrimary, offset: Offset(2, 2), blurRadius: 0),
  ];

  // Typography Families (system fallback when bundled fonts are absent offline)
  static const String displayFontFamily = 'Outfit';
  static const String bodyFontFamily = 'Plus Jakarta Sans';
  static const List<String> fontFallback = ['sans-serif', 'Roboto'];

  static const List<FontFeature> tabularFigures = [
    FontFeature.tabularFigures(),
  ];

  // Motion Durations & Curves
  static const Duration durationQuick = Duration(milliseconds: 140);
  static const Duration durationStandard = Duration(milliseconds: 220);
  static const Duration durationSignature = Duration(milliseconds: 420);
  static const Curve curveEmphasized = Curves.easeOutCubic;

  /// Optional lightweight haptic tick strictly on explicit user actions when
  /// motion is enabled. Safe no-op on hosts without haptic hardware.
  static void triggerSelectionHaptic(
    BuildContext context, {
    bool userPrefersReducedMotion = false,
  }) {
    if (shouldReduceMotion(
      context,
      userPrefersReducedMotion: userPrefersReducedMotion,
    )) {
      return;
    }
    try {
      HapticFeedback.selectionClick();
    } catch (_) {}
  }

  /// Returns whether motion should be suppressed based on OS accessibility
  /// settings or the user's in-app reduced-motion toggle.
  static bool shouldReduceMotion(
    BuildContext context, {
    bool userPrefersReducedMotion = false,
  }) {
    return userPrefersReducedMotion || MediaQuery.disableAnimationsOf(context);
  }

  /// Resolves [normal] animation duration to [Duration.zero] under reduced motion.
  static Duration motionDuration(
    BuildContext context,
    Duration normal, {
    bool userPrefersReducedMotion = false,
  }) {
    return shouldReduceMotion(
          context,
          userPrefersReducedMotion: userPrefersReducedMotion,
        )
        ? Duration.zero
        : normal;
  }

  static StayOnPalette paletteOf(BuildContext context) {
    return Theme.of(context).extension<StayOnPalette>() ?? StayOnPalette.light;
  }
}

/// Adaptive light/dark color palette preserving Stay On's high-contrast
/// surface, ink, semantic status tint, and border pairings across themes.
@immutable
class StayOnPalette extends ThemeExtension<StayOnPalette> {
  const StayOnPalette({
    required this.canvasBg,
    required this.cardSurface,
    required this.surfaceMuted,
    required this.inkPrimary,
    required this.inkSecondary,
    required this.borderMuted,
    required this.borderStrong,
    required this.shadowStrong,
    required this.shadowSubtleColor,
    required this.primaryActionBg,
    required this.onPrimaryAction,
    required this.violetAccent,
    required this.violetTint,
    required this.emeraldSafe,
    required this.emeraldTint,
    required this.emeraldInk,
    required this.amberCaution,
    required this.amberTint,
    required this.berryAlert,
    required this.berryTint,
    required this.berryInk,
  });

  final Color canvasBg;
  final Color cardSurface;
  final Color surfaceMuted;
  final Color inkPrimary;
  final Color inkSecondary;
  final Color borderMuted;
  final Color borderStrong;
  final Color shadowStrong;
  final Color shadowSubtleColor;
  final Color primaryActionBg;
  final Color onPrimaryAction;
  final Color violetAccent;
  final Color violetTint;
  final Color emeraldSafe;
  final Color emeraldTint;
  final Color emeraldInk;
  final Color amberCaution;
  final Color amberTint;
  final Color berryAlert;
  final Color berryTint;
  final Color berryInk;

  List<BoxShadow> get shadowCard => [
    BoxShadow(color: shadowStrong, offset: const Offset(4, 4), blurRadius: 0),
  ];

  List<BoxShadow> get shadowHero => [
    BoxShadow(color: shadowStrong, offset: const Offset(6, 6), blurRadius: 0),
  ];

  List<BoxShadow> get shadowAlert => [
    BoxShadow(color: berryAlert, offset: const Offset(6, 6), blurRadius: 0),
  ];

  List<BoxShadow> get shadowSubtle => [
    BoxShadow(
      color: shadowSubtleColor,
      offset: const Offset(4, 4),
      blurRadius: 0,
    ),
  ];

  List<BoxShadow> get shadowCompact => [
    BoxShadow(color: shadowStrong, offset: const Offset(2, 2), blurRadius: 0),
  ];

  static const StayOnPalette light = StayOnPalette(
    canvasBg: StayOnTokens.creamBg,
    cardSurface: StayOnTokens.surfaceWhite,
    surfaceMuted: StayOnTokens.surfaceMuted,
    inkPrimary: StayOnTokens.inkPrimary,
    inkSecondary: StayOnTokens.inkSecondary,
    borderMuted: StayOnTokens.borderMuted,
    borderStrong: StayOnTokens.inkPrimary,
    shadowStrong: StayOnTokens.inkPrimary,
    shadowSubtleColor: StayOnTokens.surfaceMuted,
    primaryActionBg: StayOnTokens.violetPrimary,
    onPrimaryAction: StayOnTokens.surfaceWhite,
    violetAccent: StayOnTokens.violetPrimary,
    violetTint: StayOnTokens.violetTint,
    emeraldSafe: StayOnTokens.emeraldSafe,
    emeraldTint: StayOnTokens.emeraldTint,
    emeraldInk: StayOnTokens.emeraldInk,
    amberCaution: StayOnTokens.amberCaution,
    amberTint: StayOnTokens.amberTint,
    berryAlert: StayOnTokens.berryAlert,
    berryTint: StayOnTokens.berryTint,
    berryInk: StayOnTokens.berryInk,
  );

  static const StayOnPalette dark = StayOnPalette(
    canvasBg: Color(0xFF0F172A),
    cardSurface: Color(0xFF1E293B),
    surfaceMuted: Color(0xFF334155),
    inkPrimary: Color(0xFFF8FAFC),
    inkSecondary: Color(0xFFCBD5E1),
    borderMuted: Color(0xFF475569),
    borderStrong: Color(0xFF94A3B8),
    shadowStrong: Color(0xFF020617),
    shadowSubtleColor: Color(0xFF020617),
    primaryActionBg: Color(0xFF7C3AED),
    onPrimaryAction: Color(0xFFFFFFFF),
    violetAccent: Color(0xFFC4B5FD),
    violetTint: Color(0xFF2E1065),
    emeraldSafe: Color(0xFF34D399),
    emeraldTint: Color(0xFF064E3B),
    emeraldInk: Color(0xFF6EE7B7),
    amberCaution: Color(0xFFFBBF24),
    amberTint: Color(0xFF451A03),
    berryAlert: Color(0xFFF472B6),
    berryTint: Color(0xFF500724),
    berryInk: Color(0xFFFBCFE8),
  );

  @override
  StayOnPalette copyWith({
    Color? canvasBg,
    Color? cardSurface,
    Color? surfaceMuted,
    Color? inkPrimary,
    Color? inkSecondary,
    Color? borderMuted,
    Color? borderStrong,
    Color? shadowStrong,
    Color? shadowSubtleColor,
    Color? primaryActionBg,
    Color? onPrimaryAction,
    Color? violetAccent,
    Color? violetTint,
    Color? emeraldSafe,
    Color? emeraldTint,
    Color? emeraldInk,
    Color? amberCaution,
    Color? amberTint,
    Color? berryAlert,
    Color? berryTint,
    Color? berryInk,
  }) {
    return StayOnPalette(
      canvasBg: canvasBg ?? this.canvasBg,
      cardSurface: cardSurface ?? this.cardSurface,
      surfaceMuted: surfaceMuted ?? this.surfaceMuted,
      inkPrimary: inkPrimary ?? this.inkPrimary,
      inkSecondary: inkSecondary ?? this.inkSecondary,
      borderMuted: borderMuted ?? this.borderMuted,
      borderStrong: borderStrong ?? this.borderStrong,
      shadowStrong: shadowStrong ?? this.shadowStrong,
      shadowSubtleColor: shadowSubtleColor ?? this.shadowSubtleColor,
      primaryActionBg: primaryActionBg ?? this.primaryActionBg,
      onPrimaryAction: onPrimaryAction ?? this.onPrimaryAction,
      violetAccent: violetAccent ?? this.violetAccent,
      violetTint: violetTint ?? this.violetTint,
      emeraldSafe: emeraldSafe ?? this.emeraldSafe,
      emeraldTint: emeraldTint ?? this.emeraldTint,
      emeraldInk: emeraldInk ?? this.emeraldInk,
      amberCaution: amberCaution ?? this.amberCaution,
      amberTint: amberTint ?? this.amberTint,
      berryAlert: berryAlert ?? this.berryAlert,
      berryTint: berryTint ?? this.berryTint,
      berryInk: berryInk ?? this.berryInk,
    );
  }

  @override
  StayOnPalette lerp(ThemeExtension<StayOnPalette>? other, double t) {
    if (other is! StayOnPalette) return this;
    return StayOnPalette(
      canvasBg: Color.lerp(canvasBg, other.canvasBg, t) ?? canvasBg,
      cardSurface: Color.lerp(cardSurface, other.cardSurface, t) ?? cardSurface,
      surfaceMuted:
          Color.lerp(surfaceMuted, other.surfaceMuted, t) ?? surfaceMuted,
      inkPrimary: Color.lerp(inkPrimary, other.inkPrimary, t) ?? inkPrimary,
      inkSecondary:
          Color.lerp(inkSecondary, other.inkSecondary, t) ?? inkSecondary,
      borderMuted: Color.lerp(borderMuted, other.borderMuted, t) ?? borderMuted,
      borderStrong:
          Color.lerp(borderStrong, other.borderStrong, t) ?? borderStrong,
      shadowStrong:
          Color.lerp(shadowStrong, other.shadowStrong, t) ?? shadowStrong,
      shadowSubtleColor:
          Color.lerp(shadowSubtleColor, other.shadowSubtleColor, t) ??
          shadowSubtleColor,
      primaryActionBg:
          Color.lerp(primaryActionBg, other.primaryActionBg, t) ??
          primaryActionBg,
      onPrimaryAction:
          Color.lerp(onPrimaryAction, other.onPrimaryAction, t) ??
          onPrimaryAction,
      violetAccent:
          Color.lerp(violetAccent, other.violetAccent, t) ?? violetAccent,
      violetTint: Color.lerp(violetTint, other.violetTint, t) ?? violetTint,
      emeraldSafe: Color.lerp(emeraldSafe, other.emeraldSafe, t) ?? emeraldSafe,
      emeraldTint: Color.lerp(emeraldTint, other.emeraldTint, t) ?? emeraldTint,
      emeraldInk: Color.lerp(emeraldInk, other.emeraldInk, t) ?? emeraldInk,
      amberCaution:
          Color.lerp(amberCaution, other.amberCaution, t) ?? amberCaution,
      amberTint: Color.lerp(amberTint, other.amberTint, t) ?? amberTint,
      berryAlert: Color.lerp(berryAlert, other.berryAlert, t) ?? berryAlert,
      berryTint: Color.lerp(berryTint, other.berryTint, t) ?? berryTint,
      berryInk: Color.lerp(berryInk, other.berryInk, t) ?? berryInk,
    );
  }
}

extension StayOnPaletteContext on BuildContext {
  StayOnPalette get palette => StayOnTokens.paletteOf(this);
}
