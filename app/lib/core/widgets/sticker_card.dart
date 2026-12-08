import 'package:flutter/material.dart';

import '../theme/stay_on_tokens.dart';

/// Tactile card container with crisp theme-adaptive outline and hard offset shadow.
class StickerCard extends StatelessWidget {
  const StickerCard({
    super.key,
    required this.child,
    this.backgroundColor,
    this.padding = const EdgeInsets.all(StayOnTokens.space4),
    this.isHero = false,
    this.isAlert = false,
    this.isFlat = false,
    this.onTap,
    this.semanticLabel,
  });

  final Widget child;
  final Color? backgroundColor;
  final EdgeInsetsGeometry padding;
  final bool isHero;
  final bool isAlert;
  final bool isFlat;
  final VoidCallback? onTap;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final decoration = BoxDecoration(
      color: backgroundColor ?? p.cardSurface,
      borderRadius: BorderRadius.circular(StayOnTokens.radiusCard),
      border: Border.all(
        color: isAlert ? p.berryInk : (isFlat ? p.borderMuted : p.borderStrong),
        width: isFlat ? 1.5 : StayOnTokens.borderWidth,
      ),
      boxShadow: isFlat
          ? const []
          : (isAlert
                ? p.shadowAlert
                : (isHero ? p.shadowHero : p.shadowSubtle)),
    );

    if (onTap == null) {
      return Semantics(
        label: semanticLabel,
        container: semanticLabel != null,
        child: Container(
          decoration: decoration,
          child: Material(
            type: MaterialType.transparency,
            borderRadius: BorderRadius.circular(StayOnTokens.radiusCard),
            child: Padding(padding: padding, child: child),
          ),
        ),
      );
    }

    return Semantics(
      button: true,
      label: semanticLabel,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(StayOnTokens.radiusCard),
          child: Ink(
            decoration: decoration,
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                minHeight: StayOnTokens.minTouchTarget,
              ),
              child: Padding(padding: padding, child: child),
            ),
          ),
        ),
      ),
    );
  }
}
