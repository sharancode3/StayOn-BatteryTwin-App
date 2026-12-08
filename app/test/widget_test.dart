import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:stay_on/app/app.dart';
import 'package:stay_on/core/theme/stay_on_tokens.dart';
import 'package:stay_on/core/widgets/isometric_mission_hero.dart';

Widget _buildTestApp({
  Size surfaceSize = const Size(390, 844),
  double textScale = 1.0,
}) {
  return MediaQuery(
    data: MediaQueryData(
      size: surfaceSize,
      textScaler: TextScaler.linear(textScale),
    ),
    child: const ProviderScope(child: StayOnApp()),
  );
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets(
    'S1 shows Stay On honest empty/unavailable state without fake telemetry',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(_buildTestApp());
      await tester.pumpAndSettle();

      expect(find.text('Stay On'), findsOneWidget);
      expect(find.text('Plan next activity'), findsOneWidget);
      expect(find.text('-- %'), findsOneWidget);
      expect(find.textContaining('38%'), findsNothing);
      expect(find.byType(IsometricMissionHero), findsOneWidget);

      expect(find.text('Today'), findsOneWidget);
      expect(find.text('Plan'), findsOneWidget);
      expect(find.text('Improve'), findsOneWidget);
      expect(find.text('History'), findsOneWidget);

      final ctaSize = tester.getSize(
        find.widgetWithText(InkWell, 'Plan next activity'),
      );
      expect(ctaSize.height, greaterThanOrEqualTo(StayOnTokens.minTouchTarget));
    },
  );

  testWidgets('Navigates across all five screens cleanly on unprobed host', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(_buildTestApp());
    await tester.pumpAndSettle();

    final planCta = find.text('Plan next activity');
    await tester.ensureVisible(planCta);
    await tester.tap(planCta);
    await tester.pumpAndSettle();
    expect(find.text('Plan before your next charge'), findsOneWidget);
    expect(find.text('Step 1 of 2 · Plan'), findsOneWidget);
    expect(find.text('1h'), findsWidgets);

    final increaseHorizon = find.byTooltip('Increase Next Charge Horizon');
    expect(tester.getSize(increaseHorizon).width, greaterThanOrEqualTo(48));
    expect(tester.getSize(increaseHorizon).height, greaterThanOrEqualTo(48));
    await tester.ensureVisible(increaseHorizon);
    await tester.tap(increaseHorizon);
    await tester.pumpAndSettle();
    expect(find.text('1h 15m'), findsOneWidget);

    // Switch to Replay via Sample scenario (Demo) on Today then run forecast.
    await tester.tap(find.text('Today'));
    await tester.pumpAndSettle();
    final demoToggle = find.text('Sample scenario (Demo)');
    await tester.ensureVisible(demoToggle);
    await tester.tap(demoToggle);
    await tester.pumpAndSettle();
    final replayChip = find.text('Replay Scenario (Simulated)');
    await tester.ensureVisible(replayChip);
    await tester.tap(replayChip);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Plan'));
    await tester.pumpAndSettle();
    final runForecastBtn = find.text('See battery forecast');
    await tester.ensureVisible(runForecastBtn);
    await tester.tap(runForecastBtn);
    await tester.pumpAndSettle();
    expect(find.text('Step 2 of 2 · Result'), findsOneWidget);
    expect(find.text('Forecast result'), findsOneWidget);

    final tableChip = find.text('Table');
    await tester.ensureVisible(tableChip);
    await tester.tap(tableChip);
    await tester.pumpAndSettle();
    expect(find.byType(DataTable), findsOneWidget);

    await tester.tap(find.text('Improve'));
    await tester.pumpAndSettle();
    expect(find.text('Improve'), findsWidgets);
    expect(find.text('Original vs. Simulated change'), findsOneWidget);

    await tester.tap(find.text('History'));
    await tester.pumpAndSettle();
    expect(find.text('History'), findsWidgets);

    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    final reduceSwitch = find.widgetWithText(SwitchListTile, 'Reduced motion');
    await tester.ensureVisible(reduceSwitch);
    await tester.tap(reduceSwitch);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();

    final innerContext = tester.element(find.text('Phone Learning'));
    expect(MediaQuery.disableAnimationsOf(innerContext), isTrue);
  });

  testWidgets(
    'Supports compact viewport and 1.6x text scale without overflow',
    (tester) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        _buildTestApp(surfaceSize: const Size(360, 640), textScale: 1.6),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      await tester.tap(find.text('Plan'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      await tester.tap(find.text('Improve'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      await tester.tap(find.text('History'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Meets Flutter accessibility tap target and label guidelines on S1',
    (tester) async {
      final SemanticsHandle handle = tester.ensureSemantics();

      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(_buildTestApp());
      await tester.pumpAndSettle();

      try {
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        await expectLater(tester, meetsGuideline(textContrastGuideline));
      } finally {
        handle.dispose();
      }
    },
  );
}
