import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stay_on/app/app.dart';
import 'package:stay_on/app/router.dart';
import 'package:stay_on/core/theme/stay_on_tokens.dart';
import 'package:stay_on/domain/replay/deterministic_replay_provider.dart';

Widget _buildStage01App() {
  return const ProviderScope(child: StayOnApp());
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets(
    'Navigates Today -> Plan -> preset -> Result -> Improve -> Back to result -> Edit plan -> Today -> Plan preserving state',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(_buildStage01App());
      await tester.pumpAndSettle();

      // 1. Exactly four primary destinations exist with Today active and >=48dp targets.
      final navBar = tester.widget<NavigationBar>(find.byType(NavigationBar));
      expect(navBar.destinations.length, 4);
      expect(navBar.selectedIndex, 0);
      for (final label in const ['Today', 'Plan', 'Improve', 'History']) {
        expect(find.text(label), findsWidgets);
        final rect = tester.getSize(
          find.widgetWithText(NavigationDestination, label),
        );
        expect(rect.height, greaterThanOrEqualTo(StayOnTokens.minTouchTarget));
      }

      // Switch to Replay Scenario via Sample scenario (Demo) on Today so a forecast can run cleanly.
      final demoToggle = find.text('Sample scenario (Demo)');
      await tester.ensureVisible(demoToggle);
      await tester.tap(demoToggle);
      await tester.pumpAndSettle();
      final replayChip = find.text('Replay Scenario (Simulated)');
      await tester.ensureVisible(replayChip);
      await tester.tap(replayChip);
      await tester.pumpAndSettle();

      // 2. Today -> Plan Step 1.
      await tester.tap(find.text('Plan next activity'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
        1,
      );
      expect(find.text('Step 1 of 2 · Plan'), findsOneWidget);

      // Choose a preset inside Plan.
      final commutePreset = ReplayScenarioId.commuteWeak5gTransition.title;
      await tester.tap(find.text(commutePreset));
      await tester.pumpAndSettle();

      // 3. Plan -> Result (Step 2 of 2), active bottom tab remains Plan!
      final seeForecastBtn = find.text('See battery forecast');
      await tester.ensureVisible(seeForecastBtn);
      await tester.tap(seeForecastBtn);
      await tester.pumpAndSettle();
      expect(
        tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
        1,
      );
      expect(find.text('Step 2 of 2 · Result'), findsOneWidget);
      expect(find.textContaining(commutePreset), findsOneWidget);
      expect(find.byType(LineChart), findsOneWidget);

      // Re-tapping active Plan bottom tab does NOT reset back to Step 1!
      await tester.tap(find.widgetWithText(NavigationDestination, 'Plan'));
      await tester.pumpAndSettle();
      expect(find.text('Step 2 of 2 · Result'), findsOneWidget);
      expect(find.textContaining(commutePreset), findsOneWidget);

      // 4. Result -> Compare improvements (Improve) retains source forecast + Back to result.
      final improveCta = find.text('Compare improvements');
      await tester.ensureVisible(improveCta);
      await tester.tap(improveCta);
      await tester.pumpAndSettle();
      expect(
        tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
        2,
      );
      expect(find.text('Original vs. Simulated change'), findsOneWidget);

      final backResultBtn = find.text('Back to result');
      await tester.ensureVisible(backResultBtn);
      await tester.tap(backResultBtn);
      await tester.pumpAndSettle();
      expect(
        tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
        1,
      );
      expect(find.text('Step 2 of 2 · Result'), findsOneWidget);
      expect(find.textContaining(commutePreset), findsOneWidget);

      // 5. Edit plan returns to Step 1 preserving draft, and edits survive Today -> Plan switch.
      final editPlanBtn = find.text('Edit plan');
      await tester.ensureVisible(editPlanBtn);
      await tester.tap(editPlanBtn);
      await tester.pumpAndSettle();
      expect(
        tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
        1,
      );
      expect(find.text('Step 1 of 2 · Plan'), findsOneWidget);

      final incHorizon = find.byTooltip('Increase Next Charge Horizon');
      await tester.ensureVisible(incHorizon);
      await tester.tap(incHorizon);
      await tester.pumpAndSettle();
      expect(find.text('1h 30m'), findsOneWidget);

      // Leave to Today and return via Plan tab: unsaved 1h 30m edit persists cleanly!
      await tester.tap(find.widgetWithText(NavigationDestination, 'Today'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
        0,
      );

      await tester.tap(find.widgetWithText(NavigationDestination, 'Plan'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
        1,
      );
      expect(find.text('Step 1 of 2 · Plan'), findsOneWidget);
      expect(find.text('1h 30m'), findsOneWidget);
      expect(find.text('Cancel Unsaved Edits'), findsOneWidget);

      // 6. Run forecast again, switch to Today, switch back to Plan -> Result still restored.
      final runAgainBtn = find.text('See battery forecast');
      await tester.ensureVisible(runAgainBtn);
      await tester.tap(runAgainBtn);
      await tester.pumpAndSettle();
      expect(find.text('Step 2 of 2 · Result'), findsOneWidget);
      expect(find.textContaining('1h 30m'), findsOneWidget);

      await tester.tap(find.widgetWithText(NavigationDestination, 'Today'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(NavigationDestination, 'Plan'));
      await tester.pumpAndSettle();
      expect(find.text('Step 2 of 2 · Result'), findsOneWidget);
      expect(find.textContaining('1h 30m'), findsOneWidget);

      // System Back on Forecast pops cleanly back to Step 1 without losing 1h 30m draft!
      final GoRouter router = ProviderScope.containerOf(
        tester.element(find.byType(NavigationBar)),
      ).read(appRouterProvider);
      expect(router.canPop(), isTrue);
      router.pop();
      await tester.pumpAndSettle();
      expect(find.text('Step 1 of 2 · Plan'), findsOneWidget);
      expect(find.text('1h 30m'), findsOneWidget);
    },
  );

  testWidgets(
    'Direct navigation to empty forecast explains missing plan and offers single Create a plan CTA with no empty chart',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(_buildStage01App());
      await tester.pumpAndSettle();

      final container = ProviderScope.containerOf(
        tester.element(find.byType(NavigationBar)),
      );
      container.read(appRouterProvider).go('/plan/forecast');
      await tester.pumpAndSettle();

      expect(
        tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
        1,
      );
      expect(find.text('Step 2 of 2 · Result'), findsOneWidget);
      expect(find.text('Run a plan first'), findsOneWidget);
      expect(find.text('Forecast result'), findsNothing);
      expect(find.byType(LineChart), findsNothing);
      expect(find.text('Create or update plan'), findsOneWidget);

      await tester.tap(find.text('Create or update plan'));
      await tester.pumpAndSettle();
      expect(find.text('Step 1 of 2 · Plan'), findsOneWidget);
      expect(find.text('Plan before your next charge'), findsOneWidget);
    },
  );
}
