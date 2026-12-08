import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/widgets/shell_scaffold.dart';
import '../features/basics/presentation/basics_screen.dart';
import '../features/evidence/presentation/evidence_privacy_screen.dart';
import '../features/mission/presentation/forecast_compare_screen.dart';
import '../features/mission/presentation/mission_planner_screen.dart';
import '../features/settings/presentation/settings_screen.dart';
import '../features/what_if/presentation/what_if_screen.dart';

/// Application routes:
/// - `/` (`Today` — current battery and next step)
/// - `/plan` (`Plan` Step 1 — activities before the next charge)
/// - `/plan/forecast` (`Plan` Step 2 — forecast result & baseline comparison)
/// - `/improve` (`Improve` — What-If tradeoffs and supported actions)
/// - `/history` (`History` — past forecasts, outcomes, and privacy tools)
/// - `/settings` (`Settings` — appearance, monitoring, assistant, data & about)
final appRouterProvider = Provider<GoRouter>((ref) {
  return GoRouter(
    initialLocation: '/',
    routes: [
      GoRoute(
        path: '/settings',
        pageBuilder: (context, state) =>
            const NoTransitionPage(child: SettingsScreen()),
      ),
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) {
          return StayOnShellScaffold(navigationShell: navigationShell);
        },
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/',
                pageBuilder: (context, state) =>
                    const NoTransitionPage(child: BasicsScreen()),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/plan',
                pageBuilder: (context, state) =>
                    const NoTransitionPage(child: MissionPlannerScreen()),
                routes: [
                  GoRoute(
                    path: 'forecast',
                    pageBuilder: (context, state) =>
                        const NoTransitionPage(child: ForecastCompareScreen()),
                  ),
                ],
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/improve',
                pageBuilder: (context, state) =>
                    const NoTransitionPage(child: WhatIfScreen()),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/history',
                pageBuilder: (context, state) =>
                    const NoTransitionPage(child: EvidencePrivacyScreen()),
              ),
            ],
          ),
        ],
      ),
    ],
  );
});
