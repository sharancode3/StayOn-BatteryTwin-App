import 'dart:async';

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stay_on/app/app.dart';
import 'package:stay_on/app/router.dart';
import 'package:stay_on/data/preferences/stay_on_preferences.dart';
import 'package:stay_on/data/repositories/sqlite_battery_sample_repository.dart';
import 'package:stay_on/data/repositories/sqlite_calibration_repository.dart';
import 'package:stay_on/domain/models/calibration_profile.dart';
import 'package:stay_on/domain/models/device_capability_profile.dart';
import 'package:stay_on/domain/models/provenance.dart';
import 'package:stay_on/domain/models/telemetry_snapshot.dart';
import 'package:stay_on/domain/ports/evidence_export_port.dart';
import 'package:stay_on/domain/ports/safe_action_port.dart';
import 'package:stay_on/domain/ports/telemetry_port.dart';
import 'package:stay_on/domain/replay/deterministic_replay_provider.dart';
import 'package:stay_on/features/shell/application/app_services_provider.dart';

import '../support/win_sqlite_executor.dart';

class _Stage03FakePlatform
    implements TelemetryPort, SafeActionPort, EvidenceExportPort {
  _Stage03FakePlatform({required this.snapshot, required this.capabilities});

  final TelemetrySnapshot snapshot;
  final DeviceCapabilityProfile capabilities;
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
  Future<bool> canResolveSettingsIntent(SettingsTarget target) async => true;

  @override
  Future<ActionExecutionResult> openSettingsScreen(
    SettingsTarget target,
  ) async => ActionExecutionResult(
    status: ActionExecutionStatus.settingsOpened,
    target: target.channelValue,
  );

  @override
  Future<ActionExecutionResult> setOwnLocationPriority({
    required bool enabledBalanced,
  }) async =>
      const ActionExecutionResult(status: ActionExecutionStatus.executedInApp);

  @override
  Future<ActionExecutionResult> setSelfPollingMode(
    SelfPollingMode mode,
  ) async =>
      const ActionExecutionResult(status: ActionExecutionStatus.executedInApp);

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
    message: 'Saved in Stage 03 test',
  );

  Future<void> dispose() => _controller.close();
}

Future<Widget> _buildStage03TestApp({
  required _Stage03FakePlatform mock,
  required dynamic db,
}) async {
  return MediaQuery(
    data: const MediaQueryData(disableAnimations: true),
    child: ProviderScope(
      overrides: [
        telemetryPortProvider.overrideWithValue(mock),
        safeActionPortProvider.overrideWithValue(mock),
        evidenceExportPortProvider.overrideWithValue(mock),
        stayOnDatabaseProvider.overrideWith((_) async => db),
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
    'Cold start with no history explains unavailable baseline and answers reserve question',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final db = await WinSqliteDatabase.openInMemory();
      addTearDown(() async => db.close());

      final nowMs = DateTime.now().millisecondsSinceEpoch;
      final snap = TelemetrySnapshot.fromRawPlatform(
        snapshotId: 'live_cold',
        sourceType: TelemetrySource.liveDevice,
        capturedAtEpochMs: nowMs,
        elapsedRealtimeMs: 60000,
        freshnessState: FreshnessState.fresh,
        rawCapacityPct: 48,
        chargeState: ChargeState.discharging,
        plugSource: PlugSource.unplugged,
        networkTransport: NetTransport.wifi,
      );
      final mock = _Stage03FakePlatform(
        snapshot: snap,
        capabilities: DeviceCapabilityProfile.unprobed(
          coarseDeviceKey: 'Test_ColdStart',
          probedAtEpochMs: nowMs,
        ),
      );
      addTearDown(mock.dispose);

      await tester.pumpWidget(await _buildStage03TestApp(mock: mock, db: db));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Plan next activity'));
      await tester.pumpAndSettle();

      expect(find.text('Sample templates (optional)'), findsOneWidget);
      expect(find.text('Custom plan'), findsOneWidget);
      expect(find.text('Time until next charge'), findsOneWidget);
      expect(find.text('Plan summary'), findsOneWidget);
      expect(find.textContaining('Thermal: Cool / Normal'), findsNothing);

      final runBtn = find.text('See battery forecast');
      await tester.ensureVisible(runBtn);
      await tester.tap(runBtn);
      await tester.pumpAndSettle();

      expect(find.text('Step 2 of 2 · Result'), findsOneWidget);
      expect(find.textContaining('15% reserve'), findsWidgets);
      expect(find.text('Plan forecast'), findsOneWidget);
      expect(find.text('Recent-rate guess'), findsOneWidget);
      expect(find.text('Unavailable'), findsOneWidget);
      expect(find.text('Why this forecast?'), findsOneWidget);
      expect(find.textContaining('bt-hybrid-v1.0'), findsNothing);

      // Expanding Forecast details reveals engine/calibration diagnostics.
      final details = find.text('Forecast details');
      await tester.ensureVisible(details);
      await tester.tap(details);
      await tester.pumpAndSettle();
      expect(find.textContaining('bt-hybrid-v1.0'), findsOneWidget);
    },
  );

  testWidgets(
    'Calibrated history shows valid side-by-side recent-rate baseline and Forecast comparison',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final db = await WinSqliteDatabase.openInMemory();
      addTearDown(() async => db.close());

      final nowMs = DateTime.now().millisecondsSinceEpoch;
      final sampleRepo = SqliteBatterySampleRepository(db);
      final calRepo = SqliteCalibrationRepository(db);

      await calRepo.saveProfile(
        CalibrationProfile(
          coarseDeviceKey: 'Test_Calibrated',
          alphaDev: 1.06,
          sampleCountN: 5,
          residualEmaPct: 0.3,
          residualStdPct: 1.2,
          lastUpdatedEpochMs: nowMs,
        ),
      );

      for (int i = 0; i < 6; i++) {
        final offsetMin = (5 - i) * 6;
        final cap = 72 - i * 2;
        await sampleRepo.insertSample(
          TelemetrySnapshot.fromRawPlatform(
            snapshotId: 'hist_$i',
            sourceType: TelemetrySource.liveDevice,
            capturedAtEpochMs: nowMs - offsetMin * 60000,
            elapsedRealtimeMs: 60000 + i * 360000,
            freshnessState: FreshnessState.fresh,
            rawCapacityPct: cap,
            chargeState: ChargeState.discharging,
            plugSource: PlugSource.unplugged,
            networkTransport: NetTransport.wifi,
          ),
        );
      }

      final snap = TelemetrySnapshot.fromRawPlatform(
        snapshotId: 'live_cal_cur',
        sourceType: TelemetrySource.liveDevice,
        capturedAtEpochMs: nowMs,
        elapsedRealtimeMs: 60000 + 5 * 360000,
        freshnessState: FreshnessState.fresh,
        rawCapacityPct: 62,
        chargeState: ChargeState.discharging,
        plugSource: PlugSource.unplugged,
        networkTransport: NetTransport.wifi,
      );
      final mock = _Stage03FakePlatform(
        snapshot: snap,
        capabilities: DeviceCapabilityProfile.unprobed(
          coarseDeviceKey: 'Test_Calibrated',
          probedAtEpochMs: nowMs,
        ),
      );
      addTearDown(mock.dispose);

      await tester.pumpWidget(await _buildStage03TestApp(mock: mock, db: db));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Plan next activity'));
      await tester.pumpAndSettle();
      final runBtn = find.text('See battery forecast');
      await tester.ensureVisible(runBtn);
      await tester.tap(runBtn);
      await tester.pumpAndSettle();

      expect(find.text('Plan forecast'), findsOneWidget);
      expect(find.text('Recent-rate guess'), findsOneWidget);
      expect(find.textContaining('%/hr rate'), findsOneWidget);
      expect(find.text('Model Estimate'), findsWidgets);
    },
  );

  testWidgets(
    'Editing a plan invalidates previous forecast and guides re-running without showing stale output',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final db = await WinSqliteDatabase.openInMemory();
      addTearDown(() async => db.close());

      final nowMs = DateTime.now().millisecondsSinceEpoch;
      final snap = TelemetrySnapshot.fromRawPlatform(
        snapshotId: 'live_edit',
        sourceType: TelemetrySource.liveDevice,
        capturedAtEpochMs: nowMs,
        elapsedRealtimeMs: 60000,
        freshnessState: FreshnessState.fresh,
        rawCapacityPct: 55,
        chargeState: ChargeState.discharging,
        plugSource: PlugSource.unplugged,
        networkTransport: NetTransport.wifi,
      );
      final mock = _Stage03FakePlatform(
        snapshot: snap,
        capabilities: DeviceCapabilityProfile.unprobed(
          coarseDeviceKey: 'Test_Edit',
          probedAtEpochMs: nowMs,
        ),
      );
      addTearDown(mock.dispose);

      await tester.pumpWidget(await _buildStage03TestApp(mock: mock, db: db));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Plan next activity'));
      await tester.pumpAndSettle();
      final runBtn = find.text('See battery forecast');
      await tester.ensureVisible(runBtn);
      await tester.tap(runBtn);
      await tester.pumpAndSettle();
      expect(find.byType(LineChart), findsOneWidget);

      // Tap Edit plan, adjust horizon, then verify navigating directly to /plan/forecast prompts re-run.
      final editPlanBtn = find.text('Edit plan');
      await tester.ensureVisible(editPlanBtn);
      await tester.tap(editPlanBtn);
      await tester.pumpAndSettle();
      final incHorizon = find.byTooltip('Increase Next Charge Horizon');
      await tester.ensureVisible(incHorizon);
      await tester.tap(incHorizon);
      await tester.pumpAndSettle();

      final container = ProviderScope.containerOf(
        tester.element(find.byType(NavigationBar)),
      );
      container.read(appRouterProvider).go('/plan/forecast');
      await tester.pumpAndSettle();

      expect(
        find.text('Plan changed — run forecast to update'),
        findsOneWidget,
      );
      expect(find.byType(LineChart), findsNothing);
      final runUpdatedBtn = find.text('Run updated forecast');
      await tester.ensureVisible(runUpdatedBtn);
      await tester.tap(runUpdatedBtn);
      await tester.pumpAndSettle();

      expect(find.text('Plan forecast'), findsOneWidget);
      expect(find.byType(LineChart), findsOneWidget);

      // Compare improvements -> Back to result -> Edit plan keeps same custom plan draft!
      final compareBtn = find.text('Compare improvements');
      await tester.ensureVisible(compareBtn);
      await tester.tap(compareBtn);
      await tester.pumpAndSettle();
      expect(find.text('Back to result'), findsOneWidget);
      await tester.tap(find.text('Back to result'));
      await tester.pumpAndSettle();
      final editPlanBtn2 = find.text('Edit plan');
      await tester.ensureVisible(editPlanBtn2);
      await tester.tap(editPlanBtn2);
      await tester.pumpAndSettle();
      expect(find.text('1h 15m'), findsWidgets);
    },
  );

  testWidgets(
    'Custom plan starts an editable plan and simulated replay scenario keeps Simulated provenance',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(const ProviderScope(child: StayOnApp()));
      await tester.pumpAndSettle();

      // Switch to Replay Scenario on Today.
      final demoToggle = find.text('Sample scenario (Demo)');
      await tester.ensureVisible(demoToggle);
      await tester.tap(demoToggle);
      await tester.pumpAndSettle();
      final replayChip = find.text('Replay Scenario (Simulated)');
      await tester.ensureVisible(replayChip);
      await tester.tap(replayChip);
      await tester.pumpAndSettle();

      await tester.tap(find.text('Plan next activity'));
      await tester.pumpAndSettle();

      final customChip = find.text('Custom plan');
      await tester.ensureVisible(customChip);
      await tester.tap(customChip);
      await tester.pumpAndSettle();
      expect(find.textContaining('Started custom plan'), findsOneWidget);
      expect(find.textContaining('30 min'), findsWidgets);

      final runBtn = find.text('See battery forecast');
      await tester.ensureVisible(runBtn);
      await tester.tap(runBtn);
      await tester.pumpAndSettle();

      expect(find.textContaining('Simulated Sample Trace'), findsOneWidget);
      expect(find.text('Simulated'), findsWidgets);
      expect(find.text('Custom plan • 1h 30m • Keep 15%'), findsOneWidget);

      // Verify validation guard when selecting a shorter duration preset than active block.
      final editBtn = find.text('Edit plan');
      await tester.ensureVisible(editBtn);
      await tester.tap(editBtn);
      await tester.pumpAndSettle();
      final navCamPreset = find.text(ReplayScenarioId.navCamera4k90m.title);
      await tester.ensureVisible(navCamPreset);
      await tester.tap(navCamPreset);
      await tester.pumpAndSettle();
      final fortyFive = find.text('45 min');
      await tester.ensureVisible(fortyFive);
      await tester.tap(fortyFive);
      await tester.pumpAndSettle();
      expect(find.textContaining('exceed horizon'), findsOneWidget);
    },
  );
}
