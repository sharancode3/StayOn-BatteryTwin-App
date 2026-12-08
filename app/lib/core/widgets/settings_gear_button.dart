import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../theme/stay_on_tokens.dart';

/// Consistent, visually quiet settings entry point placed on primary screens
/// without crowding the 4-destination bottom navigation bar.
class SettingsGearButton extends StatelessWidget {
  const SettingsGearButton({super.key});

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return IconButton(
      onPressed: () => context.push('/settings'),
      tooltip: 'Settings',
      constraints: const BoxConstraints(
        minWidth: StayOnTokens.minTouchTarget,
        minHeight: StayOnTokens.minTouchTarget,
      ),
      icon: Icon(Icons.settings_outlined, color: p.inkSecondary),
    );
  }
}
