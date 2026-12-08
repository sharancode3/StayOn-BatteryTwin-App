import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/alerts/presentation/alert_tap_banner.dart';
import '../../features/shell/presentation/shell_state_providers.dart';
import '../theme/stay_on_tokens.dart';

/// Top-level scaffold housing the 4 primary navigation destinations of
/// Stay On: A BatteryTwin (`Today`, `Plan`, `Improve`, `History`).
class StayOnShellScaffold extends ConsumerWidget {
  const StayOnShellScaffold({super.key, required this.navigationShell});

  final StatefulNavigationShell navigationShell;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final reduceMotion = StayOnTokens.shouldReduceMotion(
      context,
      userPrefersReducedMotion: ref.watch(reducedMotionPreferenceProvider),
    );

    final p = context.palette;
    return Scaffold(
      body: Column(
        children: [
          const AlertTapContextBanner(),
          Expanded(child: navigationShell),
        ],
      ),
      bottomNavigationBar: DecoratedBox(
        decoration: BoxDecoration(
          color: p.cardSurface,
          border: Border(
            top: BorderSide(
              color: p.borderStrong,
              width: StayOnTokens.borderWidth,
            ),
          ),
        ),
        child: NavigationBar(
          selectedIndex: navigationShell.currentIndex,
          animationDuration: reduceMotion
              ? Duration.zero
              : StayOnTokens.durationQuick,
          onDestinationSelected: (index) {
            // Preserve each branch's active step/draft on tab switch or reselect.
            navigationShell.goBranch(index, initialLocation: false);
          },
          destinations: const [
            NavigationDestination(
              icon: Icon(Icons.battery_unknown_outlined),
              selectedIcon: Icon(Icons.battery_std),
              label: 'Today',
              tooltip: 'Today: current battery status and next step',
            ),
            NavigationDestination(
              icon: Icon(Icons.route_outlined),
              selectedIcon: Icon(Icons.route),
              label: 'Plan',
              tooltip: 'Plan: upcoming activities and forecast',
            ),
            NavigationDestination(
              icon: Icon(Icons.tune_outlined),
              selectedIcon: Icon(Icons.tune),
              label: 'Improve',
              tooltip: 'Improve: compare tradeoffs and supported actions',
            ),
            NavigationDestination(
              icon: Icon(Icons.history_outlined),
              selectedIcon: Icon(Icons.history),
              label: 'History',
              tooltip: 'History: past forecasts, outcomes, and privacy tools',
            ),
          ],
        ),
      ),
    );
  }
}
