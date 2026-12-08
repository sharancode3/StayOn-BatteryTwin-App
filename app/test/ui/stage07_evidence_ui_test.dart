import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stay_on/app/app.dart';
import 'package:stay_on/data/preferences/stay_on_preferences.dart';
import 'package:stay_on/data/repositories/sqlite_battery_sample_repository.dart';
import 'package:stay_on/data/repositories/sqlite_calibration_repository.dart';
import 'package:stay_on/data/repositories/sqlite_device_capability_repository.dart';
import 'package:stay_on/data/repositories/sqlite_forecast_repository.dart';
import 'package:stay_on/data/repositories/sqlite_local_data_admin_repository.dart';
import 'package:stay_on/data/repositories/sqlite_mission_repository.dart';
import 'package:stay_on/data/repositories/sqlite_recommendation_repository.dart';
import 'package:stay_on/domain/models/calibration_profile.dart';
import 'package:stay_on/domain/models/device_capability_profile.dart';
import 'package:stay_on/domain/models/forecast_run.dart';
import 'package:stay_on/domain/models/mission_plan.dart';
import 'package:stay_on/domain/models/provenance.dart';
import 'package:stay_on/domain/models/telemetry_snapshot.dart';
import 'package:stay_on/domain/ports/evidence_export_port.dart';
import 'package:stay_on/domain/ports/safe_action_port.dart';
import 'package:stay_on/domain/ports/telemetry_port.dart';
import 'package:stay_on/domain/repositories/local_data_admin_repository.dart';
import 'package:stay_on/features/shell/application/app_services_provider.dart';

import '../support/win_sqlite_executor.dart';

class _Stage07MockPlatform
    implements TelemetryPort, SafeActionPort, EvidenceExportPort {
  _Stage07MockPlatform({required this.snapshot, required this.capabilities});

  TelemetrySnapshot snapshot;
  DeviceCapabilityProfile capabilities;
  ExportStatus nextExportStatus = ExportStatus.canceled;
  String? lastExportedContent;
  String? lastExportedFileName;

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
  }) async {
    lastExportedContent = content;
    lastExportedFileName = fileName;
    if (nextExportStatus == ExportStatus.canceled) {
      return ExportExecutionResult(
        status: ExportStatus.canceled,
        fileName: fileName,
        message: 'Export canceled — local records unchanged.',
      );
    }
    return ExportExecutionResult(
      status: nextExportStatus,
      fileName: fileName,
      message: 'Exported $fileName via mocked SAF.',
    );
  }

  Future<void> dispose() => _controller.close();
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets(
    'Evidence tab separates measured vs simulated runs, verifies export/cancel/prune, and atomic Clear All Data',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final db = await WinSqliteDatabase.openInMemory();
      addTearDown(() async => db.close());

      final prefs = SharedPrefsStayOnStore(SharedPreferences.getInstance);
      final capRepo = SqliteDeviceCapabilityRepository(db);
      final sampleRepo = SqliteBatterySampleRepository(db);
      final calRepo = SqliteCalibrationRepository(db);
      final missionRepo = SqliteMissionRepository(db);
      final forecastRepo = SqliteForecastRepository(db);
      final recRepo = SqliteRecommendationRepository(db);
      final adminRepo = SqliteLocalDataAdminRepository(db, prefs);

      final nowMs = DateTime.now().millisecondsSinceEpoch;
      final caps = DeviceCapabilityProfile(
        coarseDeviceKey: 'Pixel_7a_API35',
        supportsChargeCounter: true,
        supportsCurrentNow: false,
        supportsCurrentAverage: false,
        supportsEnergyCounter: false,
        supportsThermalStatus: true,
        supportsCycleCount: false,
        currentSignConvention: CurrentSignConvention.unknown,
        probedAtEpochMs: nowMs,
      );

      // Seed an old (>30 day) unreferenced sample to verify pruning, plus a completed
      // measured validation run AND a simulated replay run.
      await sampleRepo.insertSample(
        TelemetrySnapshot.fromRawPlatform(
          snapshotId: 'old_35d',
          sourceType: TelemetrySource.liveDevice,
          capturedAtEpochMs:
              nowMs - LocalDataAdminRepository.thirtyDaysMs - 3600000,
          elapsedRealtimeMs: 50000,
          freshnessState: FreshnessState.fresh,
          rawCapacityPct: 80,
          chargeState: ChargeState.discharging,
          plugSource: PlugSource.unplugged,
          isOsPowerSaveMode: false,
          networkTransport: NetTransport.wifi,
        ),
      );
      await calRepo.saveProfile(
        CalibrationProfile(
          profileId: 1,
          coarseDeviceKey: caps.coarseDeviceKey,
          modelVersion: 'bt-hybrid-v1.0',
          alphaDev: 1.08,
          sampleCountN: 2,
          residualEmaPct: 0.9,
          residualStdPct: 1.2,
          effectiveEnergyMwh: 17400,
          lastUpdatedEpochMs: nowMs - 600000,
          lastSkipReason: null,
        ),
      );

      const mId = 'm_ev_test';
      await missionRepo.saveMission(
        MissionPlan(
          missionId: mId,
          title: 'Timed Validation Test',
          isPreset: false,
          horizonMin: 20,
          createdAtEpochMs: nowMs - 1200000,
          updatedAtEpochMs: nowMs - 1200000,
          segments: [
            MissionSegment(
              segmentId: 'seg_ev_1',
              missionId: mId,
              seqOrder: 0,
              taskType: MissionTaskType.navigation,
              durationMin: 20,
              priority: SegmentPriority.critical,
              brightnessTier: BrightnessTier.medium,
              networkSignalTier: NetworkSignalTier.wifiGood,
              cameraTier: CameraTier.none,
              thermalAssumption: ThermalAssumption.coolNormal,
            ),
          ],
        ),
      );
      await forecastRepo.saveForecastRun(
        ForecastRun(
          runId: 'meas_completed_1',
          missionId: mId,
          runKind: ForecastRunKind.timedValidation,
          isSimulated: false,
          provenance: ProvenanceKind.modelEstimate,
          startSocPct: 65,
          baselineEndSocPct: 62,
          baselineRatePctPerHr: 9.0,
          baselineStatus: 'VALID',
          twinLowEndSoc: 59,
          twinBaseEndSoc: 61,
          twinHighEndSoc: 63,
          riskBand: RiskBand.comfortable,
          confidenceBand: ConfidenceBand.low,
          confidenceRationale: 'Early calibration (2 windows)',
          uncertaintyDrivers: const [],
          observedEndSocPct: 60,
          observedEndEpochMs: nowMs - 2400000,
          observedDeltaSocPct: 5.0,
          validationStatus: ValidationStatus.completedClean,
          activityAdherence: ActivityAdherence.matchedPlan,
          createdAtEpochMs: nowMs - 3600000,
        ),
      );
      await forecastRepo.saveForecastRun(
        ForecastRun(
          runId: 'meas_completed_2',
          missionId: mId,
          runKind: ForecastRunKind.timedValidation,
          isSimulated: false,
          provenance: ProvenanceKind.modelEstimate,
          startSocPct: 60,
          baselineEndSocPct: 57,
          baselineRatePctPerHr: 9.0,
          baselineStatus: 'VALID',
          twinLowEndSoc: 54,
          twinBaseEndSoc: 56,
          twinHighEndSoc: 58,
          riskBand: RiskBand.comfortable,
          confidenceBand: ConfidenceBand.low,
          confidenceRationale: 'Early calibration (2 windows)',
          uncertaintyDrivers: const [],
          observedEndSocPct: 55,
          observedEndEpochMs: nowMs - 60000,
          observedDeltaSocPct: 5.0,
          validationStatus: ValidationStatus.completedClean,
          activityAdherence: ActivityAdherence.matchedPlan,
          createdAtEpochMs: nowMs - 1200000,
        ),
      );
      await forecastRepo.saveForecastRun(
        ForecastRun(
          runId: 'sim_replay_only_1',
          missionId: mId,
          runKind: ForecastRunKind.deterministicReplay,
          isSimulated: true,
          provenance: ProvenanceKind.simulated,
          startSocPct: 38,
          baselineStatus: 'REPLAY',
          twinLowEndSoc: 0,
          twinBaseEndSoc: 2,
          twinHighEndSoc: 10,
          riskBand: RiskBand.atRisk,
          confidenceBand: ConfidenceBand.uncalibrated,
          confidenceRationale: 'Replay trace',
          uncertaintyDrivers: const [],
          validationStatus: ValidationStatus.simulatedOnly,
          createdAtEpochMs: nowMs - 300000,
        ),
      );

      final mockPlatform = _Stage07MockPlatform(
        capabilities: caps,
        snapshot: TelemetrySnapshot.fromRawPlatform(
          snapshotId: 'live_now',
          sourceType: TelemetrySource.liveDevice,
          capturedAtEpochMs: nowMs,
          elapsedRealtimeMs: 600000,
          freshnessState: FreshnessState.fresh,
          rawCapacityPct: 60,
          chargeState: ChargeState.discharging,
          plugSource: PlugSource.unplugged,
          rawVoltageMv: 3860,
          rawTemperatureC: 31.2,
          rawChargeCounterUah: 2700000,
          thermalSeverity: ThermalSeverity.none,
          batteryHealthCat: HealthCategory.good,
          isOsPowerSaveMode: false,
          networkTransport: NetTransport.wifi,
        ),
      );
      addTearDown(mockPlatform.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            telemetryPortProvider.overrideWithValue(mockPlatform),
            safeActionPortProvider.overrideWithValue(mockPlatform),
            evidenceExportPortProvider.overrideWithValue(mockPlatform),
            stayOnDatabaseProvider.overrideWith((_) async => db),
            deviceCapabilityRepoProvider.overrideWith((_) async => capRepo),
            batterySampleRepoProvider.overrideWith((_) async => sampleRepo),
            calibrationRepoProvider.overrideWith((_) async => calRepo),
            missionRepoProvider.overrideWith((_) async => missionRepo),
            forecastRepoProvider.overrideWith((_) async => forecastRepo),
            recommendationRepoProvider.overrideWith((_) async => recRepo),
            localDataAdminRepoProvider.overrideWith((_) async => adminRepo),
            preferencesStoreProvider.overrideWithValue(prefs),
          ],
          child: const StayOnApp(),
        ),
      );
      await tester.pumpAndSettle();

      // Startup prune removed the >30d expired row while keeping live_now!
      final liveRowsAfterStartupPrune = await sampleRepo.getSamplesBySource(
        TelemetrySource.liveDevice,
      );
      expect(
        liveRowsAfterStartupPrune.any((s) => s.snapshotId == 'old_35d'),
        isFalse,
      );

      // Navigate to History tab (S5).
      await tester.tap(find.text('History'));
      await tester.pumpAndSettle();

      expect(
        find.text('Learning this phone (2 valid windows)'),
        findsOneWidget,
      );
      expect(find.text('Your Plans (2)'), findsOneWidget);
      expect(
        find.text('How accurate past plans were (2 real plans)'),
        findsOneWidget,
      );

      // Tap a plan row to inspect Forecast vs Observed detail sheet cleanly.
      final firstPlanCard = find.text('Timed Validation Test').first;
      await tester.ensureVisible(firstPlanCard);
      await tester.tap(firstPlanCard);
      await tester.pumpAndSettle();
      expect(
        find.text('Forecast at plan time (Model Estimate)'),
        findsOneWidget,
      );
      expect(find.text('Observed phone result'), findsOneWidget);
      await tester.tap(find.byTooltip('Close details'));
      await tester.pumpAndSettle();

      // Switch to Simulated tab cleanly.
      final simChip = find.text('Simulated (1)');
      await tester.ensureVisible(simChip);
      await tester.tap(simChip);
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Simulated example — no real phone reading'),
        findsOneWidget,
      );

      // Expand Technical details & data for reviewer inspection & DataTable.
      final auditHeader = find.text('Technical details & data');
      await tester.ensureVisible(auditHeader);
      await tester.tap(auditHeader);
      await tester.pumpAndSettle();
      expect(find.text('Measured Evaluation (N = 2 runs)'), findsOneWidget);
      expect(find.textContaining('alpha_dev'), findsWidgets);
      expect(find.text('1.08'), findsOneWidget);
      expect(find.text('2 window(s)'), findsOneWidget);
      expect(find.text('1.0 %-pts'), findsNWidgets(2));

      final tableBtn = find.text('Table View');
      await tester.ensureVisible(tableBtn);
      await tester.tap(tableBtn);
      await tester.pumpAndSettle();
      expect(find.byType(DataTable), findsOneWidget);

      // Export cancel leaves local records completely intact.
      mockPlatform.nextExportStatus = ExportStatus.canceled;
      final saveJsonBtn = find.text('Save JSON (SAF)');
      await tester.ensureVisible(saveJsonBtn);
      await tester.tap(saveJsonBtn);
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Export canceled — local records unchanged'),
        findsWidgets,
      );
      expect(
        (await forecastRepo.listForecastHistory(isSimulated: false)).length,
        2,
      );

      // Export CSV succeeds cleanly with valid partitioned CSV output.
      mockPlatform.nextExportStatus = ExportStatus.saved;
      final saveCsvBtn = find.text('Save CSV (SAF)');
      await tester.ensureVisible(saveCsvBtn);
      await tester.tap(saveCsvBtn);
      await tester.pumpAndSettle();
      expect(mockPlatform.lastExportedFileName, endsWith('.csv'));
      expect(mockPlatform.lastExportedContent, contains('MEASURED_PHONE'));
      expect(mockPlatform.lastExportedContent, contains('SIMULATED_REPLAY'));

      // Clear All Local Data -> Cancel first preserves all data.
      final clearBtn = find.text('Clear All Local Data');
      await tester.ensureVisible(clearBtn);
      await tester.tap(clearBtn);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(
        (await forecastRepo.listForecastHistory(isSimulated: false)).length,
        2,
      );

      // Clear All Local Data -> Confirm permanently erases runs and resets N_cal = 0, alpha_dev = 1.00.
      await tester.ensureVisible(clearBtn);
      await tester.tap(clearBtn);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Erase All Data'));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pumpAndSettle();

      final calAfterWipe = await calRepo.getProfile();
      expect(calAfterWipe?.sampleCountN, 0);
      expect(calAfterWipe?.alphaDev, 1.0);
      expect(await forecastRepo.listForecastHistory(), isEmpty);
      await tester.pumpAndSettle();
      expect(find.text('0 window(s)'), findsOneWidget);
      expect(find.text('No measured accuracy results yet'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
