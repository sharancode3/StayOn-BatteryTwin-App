import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stay_on/app/app.dart';
import 'package:stay_on/data/preferences/stay_on_preferences.dart';
import 'package:stay_on/domain/models/device_capability_profile.dart';
import 'package:stay_on/domain/models/provenance.dart';
import 'package:stay_on/domain/models/telemetry_snapshot.dart';
import 'package:stay_on/domain/ports/evidence_export_port.dart';
import 'package:stay_on/domain/ports/safe_action_port.dart';
import 'package:stay_on/domain/ports/telemetry_port.dart';
import 'package:stay_on/domain/replay/deterministic_replay_provider.dart';
import 'package:stay_on/features/mission/presentation/mission_twin_controller.dart';
import 'package:stay_on/features/shell/application/app_services_provider.dart';

class _Stage04FakePlatform
    implements TelemetryPort, SafeActionPort, EvidenceExportPort {
  _Stage04FakePlatform({
    required this.snapshot,
    required this.capabilities,
    this.resolveSettingsIntent = true,
  });

  TelemetrySnapshot snapshot;
  final DeviceCapabilityProfile capabilities;
  bool resolveSettingsIntent;
  SelfPollingMode? lastPollingMode;
  final List<SettingsTarget> openedTargets = [];
  final StreamController<TelemetrySnapshot> _controller =
      StreamController<TelemetrySnapshot>.broadcast();

  @override
  Future<DeviceCapabilityProfile> probeCapabilities() async => capabilities;

  @override
  Future<TelemetrySnapshot> getSnapshot({
    DeviceCapabilityProfile? capabilities,
  }) async => snapshot;

  @override
  Stream<TelemetrySnapshot> observeChanges() => _controller.stream;

  @override
  Future<bool> canResolveSettingsIntent(SettingsTarget target) async =>
      resolveSettingsIntent;

  @override
  Future<ActionExecutionResult> openSettingsScreen(
    SettingsTarget target,
  ) async {
    if (!resolveSettingsIntent) {
      return ActionExecutionResult(
        status: ActionExecutionStatus.intentNotResolved,
        target: target.channelValue,
        fallbackGuide: target.manualFallbackGuide,
      );
    }
    openedTargets.add(target);
    return ActionExecutionResult(
      status: ActionExecutionStatus.settingsOpened,
      target: target.channelValue,
    );
  }

  @override
  Future<ActionExecutionResult> setOwnLocationPriority({
    required bool enabledBalanced,
  }) async =>
      const ActionExecutionResult(status: ActionExecutionStatus.executedInApp);

  @override
  Future<ActionExecutionResult> setSelfPollingMode(SelfPollingMode mode) async {
    lastPollingMode = mode;
    return const ActionExecutionResult(
      status: ActionExecutionStatus.executedInApp,
    );
  }

  @override
  Future<ActionExecutionResult> updateSelfWorkConstraints({
    required bool requiresCharging,
  }) async =>
      const ActionExecutionResult(status: ActionExecutionStatus.executedInApp);

  @override
  Future<ExportExecutionResult> exportSanitizedFile({
    required String fileName,
    required String mimeType,
    required String content,
    required ExportMode mode,
  }) async => ExportExecutionResult(
    status: ExportStatus.saved,
    fileName: fileName,
    message: 'Saved',
  );

  Future<void> dispose() => _controller.close();
}

TelemetrySnapshot _liveSnap({int soc = 42, bool osSaverOn = false}) {
  return TelemetrySnapshot.fromRawPlatform(
    snapshotId: 'live_s4_$soc',
    sourceType: TelemetrySource.liveDevice,
    capturedAtEpochMs: DateTime.now().millisecondsSinceEpoch,
    elapsedRealtimeMs: 120000,
    freshnessState: FreshnessState.fresh,
    rawCapacityPct: soc,
    chargeState: ChargeState.discharging,
    plugSource: PlugSource.unplugged,
    rawVoltageMv: 3820,
    isOsPowerSaveMode: osSaverOn,
    networkTransport: NetTransport.cellular,
  );
}

Widget _buildStage04App(_Stage04FakePlatform platform) {
  return MediaQuery(
    data: const MediaQueryData(disableAnimations: true),
    child: ProviderScope(
      overrides: [
        telemetryPortProvider.overrideWithValue(platform),
        safeActionPortProvider.overrideWithValue(platform),
        evidenceExportPortProvider.overrideWithValue(platform),
        stayOnDatabaseProvider.overrideWith((_) async => null),
        preferencesStoreProvider.overrideWithValue(
          SharedPrefsStayOnStore(SharedPreferences.getInstance),
        ),
      ],
      child: const StayOnApp(),
    ),
  );
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets(
    'Missing and stale forecasts block stale What-If reuse and link back to Plan',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final platform = _Stage04FakePlatform(
        snapshot: _liveSnap(soc: 40),
        capabilities: DeviceCapabilityProfile.unprobed(),
      );
      addTearDown(platform.dispose);

      await tester.pumpWidget(_buildStage04App(platform));
      await tester.pumpAndSettle();

      // 1. Open Improve directly with no forecast -> shows compact 1-line prompt without tall empty card.
      await tester.tap(find.text('Improve'));
      await tester.pumpAndSettle();
      expect(
        find.text(
          'Run a forecast on Plan first to unlock custom activity tradeoffs.',
        ),
        findsOneWidget,
      );
      expect(find.text('Original vs. Simulated change'), findsNothing);
      // App-owned Stay On Saver remains clearly separated and available below.
      expect(find.text('This app only'), findsOneWidget);

      await tester.tap(find.text('Open Plan'));
      await tester.pumpAndSettle();
      expect(find.text('Plan before your next charge'), findsOneWidget);

      // 2. Run forecast, open Improve, then go back to Plan and edit horizon ->
      //    Improve must reject stale forecast and guide back to Plan.
      final runBtn = find.text('See battery forecast');
      await tester.ensureVisible(runBtn);
      await tester.tap(runBtn);
      await tester.pumpAndSettle();

      final compareBtn = find.text('Compare improvements');
      await tester.ensureVisible(compareBtn);
      await tester.tap(compareBtn);
      await tester.pumpAndSettle();
      expect(find.text('Original vs. Simulated change'), findsOneWidget);

      await tester.tap(find.text('Back to result'));
      await tester.pumpAndSettle();
      final editBtn = find.text('Edit plan');
      await tester.ensureVisible(editBtn);
      await tester.tap(editBtn);
      await tester.pumpAndSettle();

      final incHorizon = find.byTooltip('Increase Next Charge Horizon');
      await tester.ensureVisible(incHorizon);
      await tester.tap(incHorizon);
      await tester.pumpAndSettle();

      await tester.tap(find.text('Improve'));
      await tester.pumpAndSettle();
      expect(
        find.text(
          'Plan changed — update your forecast on Plan to refresh tradeoffs.',
        ),
        findsOneWidget,
      );
      expect(find.text('Original vs. Simulated change'), findsNothing);
      await tester.tap(find.text('Open Plan'));
      await tester.pumpAndSettle();
      expect(find.text('Plan before your next charge'), findsOneWidget);
    },
  );

  testWidgets(
    'Caps initial advice at 3 options with See more, preserves Critical tasks, and clarifies 4 facts',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final platform = _Stage04FakePlatform(
        snapshot: _liveSnap(soc: 72),
        capabilities: DeviceCapabilityProfile.unprobed(),
      );
      addTearDown(platform.dispose);

      await tester.pumpWidget(_buildStage04App(platform));
      await tester.pumpAndSettle();

      // Build a 4-option plan where all 4 policy candidates improve margin cleanly.
      await tester.tap(find.text('Plan next activity'));
      await tester.pumpAndSettle();
      final container = ProviderScope.containerOf(
        tester.element(find.byType(NavigationBar)),
      );
      final missionCtrl = container.read(
        missionTwinControllerProvider.notifier,
      );
      missionCtrl.selectPreset(ReplayScenarioId.navCamera4k90m);
      missionCtrl.setHorizonMin(120);
      missionCtrl.updateSegment(
        2,
        durationMin: 30,
        priority: SegmentPriority.deferrable,
        brightnessTier: BrightnessTier.high,
        networkSignalTier: NetworkSignalTier.fiveGGood,
      );
      missionCtrl.runForecast();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Improve'));
      await tester.pumpAndSettle();

      // Only the #1 best option visible initially, plus "See more options (3)".
      expect(find.text('Simulate this change'), findsNWidgets(1));
      final seeMoreBtn = find.text('See more options (3)');
      await tester.ensureVisible(seeMoreBtn);
      expect(seeMoreBtn, findsOneWidget);

      // Verify 4 plain facts + honest Simulated label + protected Critical task.
      expect(
        find.textContaining('What changes:', findRichText: true),
        findsWidgets,
      );
      expect(
        find.textContaining('Reserve effect:', findRichText: true),
        findsWidgets,
      );
      expect(
        find.textContaining('Cost / tradeoff:', findRichText: true),
        findsWidgets,
      );
      expect(
        find.textContaining('Protected:', findRichText: true),
        findsWidgets,
      );
      expect(
        find.textContaining('Navigation (45m)', findRichText: true),
        findsWidgets,
      );
      expect(find.text('Simulate · Plan edit'), findsWidgets);

      // Expand to see all 4 options.
      await tester.tap(seeMoreBtn);
      await tester.pumpAndSettle();
      expect(find.text('Simulate this change'), findsNWidgets(4));
      expect(find.text('Show fewer options'), findsOneWidget);

      // Also verify Critical Camera protection: mark 4K segment Critical and re-run forecast.
      missionCtrl.updateSegment(1, priority: SegmentPriority.critical);
      missionCtrl.runForecast();
      await tester.pumpAndSettle();

      // Switching 4K -> 1080p must now be excluded cleanly under skipped reasons!
      final skippedTile = find.textContaining('Why some options were skipped');
      await tester.ensureVisible(skippedTile);
      await tester.tap(skippedTile);
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Camera/Video is marked Critical'),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'Stay On Saver copy stays honest (app-only), undo works, and Settings handoff handles return/no-activity cleanly',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final platform = _Stage04FakePlatform(
        snapshot: _liveSnap(soc: 45, osSaverOn: false),
        capabilities: DeviceCapabilityProfile.unprobed(),
        resolveSettingsIntent: true,
      );
      addTearDown(platform.dispose);

      await tester.pumpWidget(_buildStage04App(platform));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Improve'));
      await tester.pumpAndSettle();

      // Honest app-only copy without promising unscheduled background check-ins.
      expect(find.text('This app only'), findsOneWidget);
      expect(find.textContaining('Foreground refresh'), findsWidgets);
      expect(
        find.textContaining('Background check-in: Charging-only'),
        findsNothing,
      );

      final applyBtn = find.text('Apply Stay On optimizations');
      await tester.ensureVisible(applyBtn);
      await tester.tap(applyBtn);
      await tester.pumpAndSettle();
      expect(platform.lastPollingMode, SelfPollingMode.saver);
      expect(find.text('Stay On optimizations active'), findsOneWidget);

      final undoBtn = find.text('Undo Stay On optimizations');
      await tester.ensureVisible(undoBtn);
      await tester.tap(undoBtn);
      await tester.pumpAndSettle();
      expect(platform.lastPollingMode, SelfPollingMode.normal);
      expect(find.text('Apply Stay On optimizations'), findsOneWidget);

      // Display settings handoff + return re-check.
      final displayBtn = find.text('Open Display Settings');
      await tester.ensureVisible(displayBtn);
      await tester.tap(displayBtn);
      await tester.pumpAndSettle();
      expect(platform.openedTargets, contains(SettingsTarget.display));

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Returned from DISPLAY Android Settings'),
        findsOneWidget,
      );

      // Battery Saver unavailable intent fallback guide.
      platform.resolveSettingsIntent = false;
      final saverOsBtn = find.text('Open OS Battery Saver');
      await tester.ensureVisible(saverOsBtn);
      await tester.tap(saverOsBtn);
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Open Settings -> Battery -> Battery Saver'),
        findsOneWidget,
      );
    },
  );
}
