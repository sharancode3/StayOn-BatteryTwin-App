import 'package:flutter/material.dart';

import '../../domain/models/provenance.dart';
import '../theme/stay_on_tokens.dart';
import 'candy_button.dart';
import 'provenance_badge.dart';
import 'sticker_card.dart';

/// Renders an explicit boundary-aware action item distinguishing:
/// - App control (affects only Stay On itself)
/// - Android Settings (opens system screen for manual user change)
/// - Simulation only (what-if estimate only)
class SafeActionRow extends StatelessWidget {
  const SafeActionRow({
    super.key,
    required this.title,
    required this.description,
    this.controlType = ActionTier.simulatedUserPlan,
    this.explicitControlType,
    this.showControlCode = false,
    this.actionLabel,
    this.onPressed,
    this.trailingWidget,
  });

  final String title;
  final String description;
  final ActionTier controlType;
  final ControlType? explicitControlType;
  final bool showControlCode;
  final String? actionLabel;
  final VoidCallback? onPressed;
  final Widget? trailingWidget;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return StickerCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (explicitControlType != null)
            ProvenanceBadge.controlType(
              explicitControlType!,
              compact: true,
              showCode: showControlCode,
            )
          else
            ProvenanceBadge.control(controlType, compact: true),
          const SizedBox(height: StayOnTokens.space2),
          Text(title, style: textTheme.titleMedium),
          const SizedBox(height: StayOnTokens.space1),
          Text(
            description,
            style: textTheme.bodyMedium?.copyWith(
              color: StayOnTokens.inkPrimary,
            ),
          ),
          if (trailingWidget != null) ...[
            const SizedBox(height: StayOnTokens.space3),
            trailingWidget!,
          ] else if (actionLabel != null) ...[
            const SizedBox(height: StayOnTokens.space3),
            CandySecondaryButton(
              label: actionLabel!,
              icon: switch (controlType) {
                ActionTier.settingsHandoff => Icons.open_in_new,
                ActionTier.directSelfControl => Icons.tune,
                ActionTier.simulatedUserPlan => Icons.visibility_outlined,
              },
              onPressed: onPressed,
            ),
          ],
        ],
      ),
    );
  }
}
