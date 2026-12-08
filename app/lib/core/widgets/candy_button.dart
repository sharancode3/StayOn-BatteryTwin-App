import 'package:flutter/material.dart';

import '../theme/stay_on_tokens.dart';

/// Primary high-contrast violet action button enforcing >= 48 dp touch target.
class CandyPrimaryButton extends StatelessWidget {
  const CandyPrimaryButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.isFullWidth = true,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool isFullWidth;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final enabled = onPressed != null;
    final button = ConstrainedBox(
      constraints: const BoxConstraints(
        minWidth: StayOnTokens.minTouchTarget,
        minHeight: StayOnTokens.minTouchTarget,
      ),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: enabled ? p.primaryActionBg : p.surfaceMuted,
          borderRadius: BorderRadius.circular(StayOnTokens.radiusCard),
          border: Border.all(
            color: p.borderStrong,
            width: StayOnTokens.borderWidth,
          ),
          boxShadow: enabled ? p.shadowCard : const [],
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onPressed,
            borderRadius: BorderRadius.circular(StayOnTokens.radiusCard),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: StayOnTokens.space4,
                vertical: StayOnTokens.space3,
              ),
              child: Row(
                mainAxisSize: isFullWidth ? MainAxisSize.max : MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (icon != null) ...[
                    Icon(
                      icon,
                      size: 20,
                      color: enabled ? p.onPrimaryAction : p.inkSecondary,
                    ),
                    const SizedBox(width: StayOnTokens.space2),
                  ],
                  Flexible(
                    child: Text(
                      label,
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.labelLarge?.copyWith(
                        color: enabled ? p.onPrimaryAction : p.inkSecondary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    if (isFullWidth) {
      return SizedBox(width: double.infinity, child: button);
    }
    return button;
  }
}

/// Secondary outlined button enforcing >= 48 dp touch target.
class CandySecondaryButton extends StatelessWidget {
  const CandySecondaryButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.isFullWidth = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool isFullWidth;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final enabled = onPressed != null;
    final button = ConstrainedBox(
      constraints: const BoxConstraints(
        minWidth: StayOnTokens.minTouchTarget,
        minHeight: StayOnTokens.minTouchTarget,
      ),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: enabled ? p.cardSurface : p.surfaceMuted,
          borderRadius: BorderRadius.circular(StayOnTokens.radiusCard),
          border: Border.all(
            color: p.borderStrong,
            width: StayOnTokens.borderWidth,
          ),
          boxShadow: enabled ? p.shadowCompact : const [],
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onPressed,
            borderRadius: BorderRadius.circular(StayOnTokens.radiusCard),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: StayOnTokens.space4,
                vertical: StayOnTokens.space3,
              ),
              child: Row(
                mainAxisSize: isFullWidth ? MainAxisSize.max : MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (icon != null) ...[
                    Icon(
                      icon,
                      size: 18,
                      color: enabled ? p.inkPrimary : p.inkSecondary,
                    ),
                    const SizedBox(width: StayOnTokens.space2),
                  ],
                  Flexible(
                    child: Text(
                      label,
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.labelLarge?.copyWith(
                        color: enabled ? p.inkPrimary : p.inkSecondary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    if (isFullWidth) {
      return SizedBox(width: double.infinity, child: button);
    }
    return button;
  }
}

/// Accessible numeric stepper control with dedicated 48x48 dp increment and
/// decrement targets and tabular numeral display.
class CandyStepper extends StatelessWidget {
  const CandyStepper({
    super.key,
    required this.label,
    required this.valueText,
    required this.onDecrement,
    required this.onIncrement,
    this.subtitle,
    this.decrementTooltip,
    this.incrementTooltip,
  });

  final String label;
  final String valueText;
  final VoidCallback? onDecrement;
  final VoidCallback? onIncrement;
  final String? subtitle;
  final String? decrementTooltip;
  final String? incrementTooltip;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    Widget buildControls({required bool flexibleValue}) {
      final valueWidget = ConstrainedBox(
        constraints: BoxConstraints(minWidth: flexibleValue ? 48 : 72),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: StayOnTokens.space2),
          child: Semantics(
            label: '$label: $valueText',
            child: Text(
              valueText,
              textAlign: TextAlign.center,
              style: textTheme.titleMedium?.copyWith(
                fontFeatures: StayOnTokens.tabularFigures,
              ),
            ),
          ),
        ),
      );
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _StepperButton(
            icon: Icons.remove,
            tooltip: decrementTooltip ?? 'Decrease $label',
            onPressed: onDecrement,
          ),
          if (flexibleValue) Flexible(child: valueWidget) else valueWidget,
          _StepperButton(
            icon: Icons.add,
            tooltip: incrementTooltip ?? 'Increase $label',
            onPressed: onIncrement,
          ),
        ],
      );
    }

    final copy = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: textTheme.titleMedium),
        if (subtitle != null) ...[
          const SizedBox(height: 2),
          Text(subtitle!, style: textTheme.bodyMedium),
        ],
      ],
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final scaledBase = MediaQuery.textScalerOf(context).scale(16);
        final stackVertically = constraints.maxWidth < 290 || scaledBase > 20.5;
        if (stackVertically) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              copy,
              const SizedBox(height: StayOnTokens.space2),
              buildControls(flexibleValue: true),
            ],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(child: copy),
            const SizedBox(width: StayOnTokens.space2),
            buildControls(flexibleValue: false),
          ],
        );
      },
    );
  }
}

class _StepperButton extends StatelessWidget {
  const _StepperButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final enabled = onPressed != null;
    return Semantics(
      button: true,
      enabled: enabled,
      label: tooltip,
      child: Tooltip(
        message: tooltip,
        child: InkWell(
          onTap: onPressed,
          borderRadius: BorderRadius.circular(StayOnTokens.radiusChip),
          child: Container(
            width: StayOnTokens.minTouchTarget,
            height: StayOnTokens.minTouchTarget,
            decoration: BoxDecoration(
              color: enabled ? p.cardSurface : p.surfaceMuted,
              borderRadius: BorderRadius.circular(StayOnTokens.radiusChip),
              border: Border.all(
                color: p.borderStrong,
                width: StayOnTokens.borderWidth,
              ),
              boxShadow: enabled ? p.shadowCompact : const [],
            ),
            child: Icon(
              icon,
              size: 20,
              color: enabled ? p.inkPrimary : p.inkSecondary,
            ),
          ),
        ),
      ),
    );
  }
}
