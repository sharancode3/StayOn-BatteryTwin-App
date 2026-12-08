import 'package:flutter/material.dart';

import '../../../core/theme/stay_on_tokens.dart';
import 'stay_on_assistant_sheet.dart';

/// Persistent, visually quiet global entry point into `Ask Stay On` placed
/// in screen headers and Settings without adding a 5th bottom tab or FAB.
class AskStayOnButton extends StatelessWidget {
  const AskStayOnButton({
    super.key,
    required this.sourceRoute,
    required this.screenContextLabel,
  });

  final String sourceRoute;
  final String screenContextLabel;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Tooltip(
      message: 'Ask Stay On',
      child: Material(
        color: p.violetTint,
        borderRadius: BorderRadius.circular(StayOnTokens.radiusPill),
        child: InkWell(
          borderRadius: BorderRadius.circular(StayOnTokens.radiusPill),
          onTap: () => StayOnAssistantSheet.show(
            context,
            sourceRoute: sourceRoute,
            screenContextLabel: screenContextLabel,
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minWidth: StayOnTokens.minTouchTarget,
              minHeight: StayOnTokens.minTouchTarget,
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.auto_awesome_outlined,
                    size: 16,
                    color: p.violetAccent,
                  ),
                  const SizedBox(width: 5),
                  Text(
                    'Ask Stay On',
                    style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      color: p.inkPrimary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
