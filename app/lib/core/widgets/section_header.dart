import 'package:flutter/material.dart';

import '../theme/stay_on_tokens.dart';

/// Standardized section header with optional trailing widget (such as a badge
/// or compact action).
class SectionHeader extends StatelessWidget {
  const SectionHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.trailing,
  });

  final String title;
  final String? subtitle;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return LayoutBuilder(
      builder: (context, constraints) {
        final compactWidth = constraints.maxWidth < 340;
        if (compactWidth && trailing != null) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(child: Text(title, style: textTheme.titleLarge)),
                ],
              ),
              const SizedBox(height: StayOnTokens.space1),
              trailing!,
              if (subtitle != null) ...[
                const SizedBox(height: StayOnTokens.space1),
                Text(subtitle!, style: textTheme.bodyMedium),
              ],
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(child: Text(title, style: textTheme.titleLarge)),
                if (trailing != null) ...[
                  const SizedBox(width: StayOnTokens.space2),
                  trailing!,
                ],
              ],
            ),
            if (subtitle != null) ...[
              const SizedBox(height: StayOnTokens.space1),
              Text(subtitle!, style: textTheme.bodyMedium),
            ],
          ],
        );
      },
    );
  }
}
