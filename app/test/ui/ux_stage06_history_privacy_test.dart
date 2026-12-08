import 'dart:async';
import 'dart:convert';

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
import 'package:stay_on/domain/evidence/evidence_export_serializer.dart';
import 'package:stay_on/domain/models/calibration_profile.dart';
import 'package:stay_on/domain/models/device_capability_profile.dart';
import 'package:stay_on/domain/models/forecast_run.dart';
import 'package:stay_on/domain/models/mission_plan.dart';
import 'package:stay_on/domain/models/provenance.dart';
import 'package:stay_on/domain/models/telemetry_snapshot.dart';
import 'package:stay_on/domain/ports/evidence_export_port.dart';
import 'package:stay_on/domain/ports/safe_action_port.dart';
import 'package:stay_on/domain/ports/telemetry_port.dart';
import 'package:stay_on/features/evidence/presentation/evidence_summary_provider.dart';
import 'package:stay_on/features/shell/application/app_services_provider.dart';

import '../support/win_sqlite_executor.dart';

class _Stage06FakeHost
    implements TelemetryPort, SafeActionPort, EvidenceExportPort {
  _Stage06FakeHost({required this.snapshot, required this.capabilities});

  final TelemetrySnapshot snapshot;
  final DeviceCapabilityProfile capabilities;
  ExportStatus nextExportStatus = ExportStatus.saved;
  bool throwOnExport = false;
  String? lastExportedJson;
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
    if (throwOnExport) {
      throw StateError('Simulated SAF I/O failure');
    }
    if (mimeType == 'application/json') {
      lastExportedJson = content;
    }
    if (nextExportStatus == ExportStatus.failed) {
      return ExportExecutionResult(
        status: ExportStatus.failed,
        fileName: fileName,
        message: 'Export failed — local records unchanged.',
      );
    }
    return ExportExecutionResult(
      status: nextExportStatus,
      fileName: fileName,
      message: 'Exported $fileName safely.',
    );
  }

  Future<void> dispose() => _controller.close();
}

MissionPlan _makePlan(
  String id,
  String title,
  int ts, {
  int horizonMin = 30,
  int reserve = 15,
}) {
  return MissionPlan(
    missionId: id,
    title: title,
    isPreset: false,
    horizonMin: horizonMin,
    reserveSocPct: reserve,
    createdAtEpochMs: ts,
    updatedAtEpochMs: ts,
    segments: [
      MissionSegment(
        segmentId: 'seg_$id',
        missionId: id,
        seqOrder: 0,
        taskType: MissionTaskType.navigation,
        durationMin: horizonMin,
        priority: SegmentPriority.critical,
        brightnessTier: BrightnessTier.medium,
        networkSignalTier: NetworkSignalTier.fourGGood,
        cameraTier: CameraTier.none,
        thermalAssumption: ThermalAssumption.coolNormal,
      ),
    ],
  );
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({
      'stayon.has_completed_first_run_check': true,
    });
  });

  group('Stage 06 — History, Progressive Evidence & Privacy', () {
    testWidgets(
      'Empty history & single-run threshold show honest empty accuracy without zero scores',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final db = await WinSqliteDatabase.openInMemory();
        addTearDown(() async => db.close());

        final nowMs = DateTime.now().millisecondsSinceEpoch;
        final caps = DeviceCapabilityProfile(
          coarseDeviceKey: 'Pixel_Test_API35',
          supportsChargeCounter: true,
          supportsCurrentNow: true,
          supportsCurrentAverage: false,
          supportsEnergyCounter: false,
          supportsThermalStatus: true,
          supportsCycleCount: false,
          currentSignConvention: CurrentSignConvention.negativeIsDischarge,
          probedAtEpochMs: nowMs,
        );
        final host = _Stage06FakeHost(
          capabilities: caps,
          snapshot: TelemetrySnapshot.fromRawPlatform(
            snapshotId: 'empty_now',
            sourceType: TelemetrySource.liveDevice,
            capturedAtEpochMs: nowMs,
            elapsedRealtimeMs: 120000,
            freshnessState: FreshnessState.fresh,
            rawCapacityPct: 78,
            chargeState: ChargeState.discharging,
            plugSource: PlugSource.unplugged,
            isOsPowerSaveMode: false,
            networkTransport: NetTransport.wifi,
          ),
        );
        addTearDown(host.dispose);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              telemetryPortProvider.overrideWithValue(host),
              safeActionPortProvider.overrideWithValue(host),
              evidenceExportPortProvider.overrideWithValue(host),
              stayOnDatabaseProvider.overrideWith((_) async => db),
              preferencesStoreProvider.overrideWithValue(
                SharedPrefsStayOnStore(SharedPreferences.getInstance),
              ),
            ],
            child: const StayOnApp(),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('History'));
        await tester.pumpAndSettle();

        expect(find.text('Not enough reliable history yet'), findsOneWidget);
        expect(find.text('No measured accuracy results yet'), findsOneWidget);
        expect(find.textContaining('No saved phone plans yet'), findsOneWidget);
        expect(find.textContaining('0.0 %-pts'), findsNothing);
        // Technical details are collapsed by default for ordinary users.
        expect(find.text('Device Calibration Status'), findsNothing);

        // Now insert a single forecast-only PENDING run and a single completed run ->
        // aggregate MAE/RMSE remains gated below N=2!
        final missionRepo = SqliteMissionRepository(db);
        final forecastRepo = SqliteForecastRepository(db);
        await missionRepo.saveMission(
          _makePlan('m_pending', 'Afternoon walk', nowMs - 300000),
        );
        await forecastRepo.saveForecastRun(
          ForecastRun(
            runId: 'run_pending_1',
            missionId: 'm_pending',
            runKind: ForecastRunKind.liveForecast,
            isSimulated: false,
            provenance: ProvenanceKind.modelEstimate,
            startSocPct: 78,
            baselineStatus: 'UNAVAILABLE',
            twinLowEndSoc: 68,
            twinBaseEndSoc: 71,
            twinHighEndSoc: 74,
            riskBand: RiskBand.comfortable,
            confidenceBand: ConfidenceBand.low,
            confidenceRationale: 'Uncalibrated prior',
            uncertaintyDrivers: const [],
            validationStatus: ValidationStatus.pending,
            createdAtEpochMs: nowMs - 300000,
          ),
        );
        await missionRepo.saveMission(
          _makePlan('m_one', 'Single completed trip', nowMs - 3600000),
        );
        await forecastRepo.saveForecastRun(
          ForecastRun(
            runId: 'run_one_clean',
            missionId: 'm_one',
            runKind: ForecastRunKind.timedValidation,
            isSimulated: false,
            provenance: ProvenanceKind.modelEstimate,
            startSocPct: 82,
            baselineStatus: 'VALID',
            baselineEndSocPct: 77,
            baselineRatePctPerHr: 10.0,
            twinLowEndSoc: 74,
            twinBaseEndSoc: 77,
            twinHighEndSoc: 79,
            riskBand: RiskBand.comfortable,
            confidenceBand: ConfidenceBand.low,
            confidenceRationale: 'Single window',
            uncertaintyDrivers: const [],
            observedEndSocPct: 76,
            observedEndEpochMs: nowMs - 1800000,
            observedDeltaSocPct: 6.0,
            validationStatus: ValidationStatus.completedClean,
            activityAdherence: ActivityAdherence.matchedPlan,
            createdAtEpochMs: nowMs - 3600000,
          ),
        );

        ProviderScope.containerOf(
          tester.element(find.text('History').last),
        ).invalidate(evidenceSummaryProvider);
        await tester.pumpAndSettle();

        expect(find.text('Afternoon walk'), findsOneWidget);
        expect(
          find.text('Observed outcome: Not collected yet'),
          findsOneWidget,
        );
        expect(find.text('No aggregate accuracy scores yet'), findsOneWidget);
        expect(find.textContaining('Windowed ΔSOC MAE'), findsNothing);
      },
    );

    testWidgets(
      'Isolates legacy passive & simulated runs, displays invalid runs, handles export failure, and renders at 1.6x text scale',
      (tester) async {
        tester.view.physicalSize = const Size(360, 640);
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
        await capRepo.saveProfile(caps);
        await calRepo.saveProfile(
          CalibrationProfile(
            profileId: 1,
            coarseDeviceKey: caps.coarseDeviceKey,
            modelVersion: 'bt-hybrid-v1.0',
            alphaDev: 1.04,
            sampleCountN: 2,
            residualEmaPct: 0.8,
            residualStdPct: 1.0,
            effectiveEnergyMwh: 17500,
            lastUpdatedEpochMs: nowMs - 60000,
          ),
        );

        // 1. Legacy passive run from earlier pre-Stage-05 build.
        await missionRepo.saveMission(
          _makePlan(
            'm_passive_old',
            'Measured Unplugged Window',
            nowMs - 9000000,
            horizonMin: 15,
          ),
        );
        await forecastRepo.saveForecastRun(
          ForecastRun(
            runId: 'run_val_legacy_1',
            missionId: 'm_passive_old',
            runKind: ForecastRunKind.timedValidation,
            isSimulated: false,
            provenance: ProvenanceKind.modelEstimate,
            startSocPct: 90,
            baselineStatus: 'VALID',
            twinLowEndSoc: 85,
            twinBaseEndSoc: 87,
            twinHighEndSoc: 89,
            riskBand: RiskBand.comfortable,
            confidenceBand: ConfidenceBand.low,
            confidenceRationale: 'Measured live timing window',
            uncertaintyDrivers: const [],
            observedEndSocPct: 88,
            observedEndEpochMs: nowMs - 8100000,
            observedDeltaSocPct: 2.0,
            validationStatus: ValidationStatus.completedClean,
            createdAtEpochMs: nowMs - 9000000,
          ),
        );

        // 2. Two clean non-overlapping user plans + one skipped-charged run + one simulated replay.
        await missionRepo.saveMission(
          _makePlan('m_clean_a', 'Morning Transit', nowMs - 7200000),
        );
        await forecastRepo.saveForecastRun(
          ForecastRun(
            runId: 'run_clean_a',
            missionId: 'm_clean_a',
            runKind: ForecastRunKind.timedValidation,
            isSimulated: false,
            provenance: ProvenanceKind.modelEstimate,
            startSocPct: 80,
            baselineEndSocPct: 76,
            baselineRatePctPerHr: 8.0,
            baselineStatus: 'VALID',
            twinLowEndSoc: 72,
            twinBaseEndSoc: 75,
            twinHighEndSoc: 78,
            riskBand: RiskBand.comfortable,
            confidenceBand: ConfidenceBand.low,
            confidenceRationale: 'Calibrated on 2 windows',
            uncertaintyDrivers: const [
              UncertaintyDriverEntry(
                code: 'GPS_LOAD',
                label: 'Navigation GPS load',
                impactLevel: 'Moderate',
              ),
            ],
            observedEndSocPct: 74,
            observedEndEpochMs: nowMs - 5400000,
            observedDeltaSocPct: 6.0,
            validationStatus: ValidationStatus.completedClean,
            activityAdherence: ActivityAdherence.matchedPlan,
            createdAtEpochMs: nowMs - 7200000,
          ),
        );

        await missionRepo.saveMission(
          _makePlan('m_clean_b', 'Evening Errands', nowMs - 4000000),
        );
        await forecastRepo.saveForecastRun(
          ForecastRun(
            runId: 'run_clean_b',
            missionId: 'm_clean_b',
            runKind: ForecastRunKind.timedValidation,
            isSimulated: false,
            provenance: ProvenanceKind.modelEstimate,
            startSocPct: 70,
            baselineEndSocPct: 66,
            baselineRatePctPerHr: 8.0,
            baselineStatus: 'VALID',
            twinLowEndSoc: 62,
            twinBaseEndSoc: 65,
            twinHighEndSoc: 68,
            riskBand: RiskBand.comfortable,
            confidenceBand: ConfidenceBand.low,
            confidenceRationale: 'Calibrated on 2 windows',
            uncertaintyDrivers: const [],
            observedEndSocPct: 64,
            observedEndEpochMs: nowMs - 2200000,
            observedDeltaSocPct: 6.0,
            validationStatus: ValidationStatus.completedClean,
            activityAdherence: ActivityAdherence.matchedPlan,
            createdAtEpochMs: nowMs - 4000000,
          ),
        );

        await missionRepo.saveMission(
          _makePlan('m_skip', 'Desk Session', nowMs - 1500000),
        );
        await forecastRepo.saveForecastRun(
          ForecastRun(
            runId: 'run_skip_chg',
            missionId: 'm_skip',
            runKind: ForecastRunKind.liveForecast,
            isSimulated: false,
            provenance: ProvenanceKind.modelEstimate,
            startSocPct: 64,
            baselineStatus: 'UNAVAILABLE',
            twinLowEndSoc: 57,
            twinBaseEndSoc: 60,
            twinHighEndSoc: 62,
            riskBand: RiskBand.comfortable,
            confidenceBand: ConfidenceBand.low,
            confidenceRationale: 'Early calibration',
            uncertaintyDrivers: const [],
            validationStatus: ValidationStatus.skippedCharged,
            createdAtEpochMs: nowMs - 1500000,
          ),
        );

        await missionRepo.saveMission(
          _makePlan(
            'm_sim_demo',
            'Demo Heavy Shoot',
            nowMs - 900000,
            horizonMin: 90,
          ),
        );
        await forecastRepo.saveForecastRun(
          ForecastRun(
            runId: 'run_sim_demo',
            missionId: 'm_sim_demo',
            runKind: ForecastRunKind.deterministicReplay,
            isSimulated: true,
            provenance: ProvenanceKind.simulated,
            startSocPct: 45,
            baselineStatus: 'REPLAY',
            twinLowEndSoc: 4,
            twinBaseEndSoc: 9,
            twinHighEndSoc: 16,
            riskBand: RiskBand.atRisk,
            confidenceBand: ConfidenceBand.uncalibrated,
            confidenceRationale: 'Simulated deterministic replay',
            uncertaintyDrivers: const [],
            validationStatus: ValidationStatus.simulatedOnly,
            createdAtEpochMs: nowMs - 900000,
          ),
        );

        final host = _Stage06FakeHost(
          capabilities: caps,
          snapshot: TelemetrySnapshot.fromRawPlatform(
            snapshotId: 'live_now',
            sourceType: TelemetrySource.liveDevice,
            capturedAtEpochMs: nowMs,
            elapsedRealtimeMs: 500000,
            freshnessState: FreshnessState.fresh,
            rawCapacityPct: 62,
            chargeState: ChargeState.discharging,
            plugSource: PlugSource.unplugged,
            isOsPowerSaveMode: false,
            networkTransport: NetTransport.wifi,
          ),
        );
        addTearDown(host.dispose);

        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(
              size: Size(360, 640),
              textScaler: TextScaler.linear(1.6),
            ),
            child: ProviderScope(
              overrides: [
                telemetryPortProvider.overrideWithValue(host),
                safeActionPortProvider.overrideWithValue(host),
                evidenceExportPortProvider.overrideWithValue(host),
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
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('History'));
        await tester.pumpAndSettle();

        // Ordinary user sees verified plans (3 non-legacy plans: 2 clean + 1 skipped),
        // while legacy passive is isolated in Legacy Passive Records & simulated in Simulated (1).
        expect(find.text('Your Plans (3)'), findsOneWidget);
        expect(find.text('Simulated (1)'), findsOneWidget);
        expect(find.text('Legacy Passive Records (1)'), findsOneWidget);
        expect(find.text('Morning Transit'), findsOneWidget);
        expect(find.text('Observed on phone: 74% (6.0% used)'), findsOneWidget);
        expect(
          find.text('Skipped: Plugged into charger during plan'),
          findsOneWidget,
        );

        // Semantics distinguishes Forecast vs Observed result on Morning Transit row.
        final transitSemantics = tester.getSemantics(
          find
              .ancestor(
                of: find.text('Morning Transit'),
                matching: find.byType(Semantics),
              )
              .first,
        );
        expect(transitSemantics.label, contains('Forecast:'));
        expect(transitSemantics.label, contains('Observed on phone:'));

        // Open Morning Transit detail sheet and verify distinct sections.
        await tester.ensureVisible(find.text('Morning Transit'));
        await tester.tap(find.text('Morning Transit'));
        await tester.pumpAndSettle();
        expect(
          find.text('Forecast at plan time (Model Estimate)'),
          findsOneWidget,
        );
        expect(find.text('Observed phone result'), findsOneWidget);
        final driverFinder = find.textContaining(
          'Navigation GPS load (Moderate)',
        );
        await tester.ensureVisible(driverFinder);
        expect(driverFinder, findsOneWidget);
        await tester.tap(find.byTooltip('Close details'));
        await tester.pumpAndSettle();

        // Expand collapsed Technical details & data for SAF export controls.
        final techDetails = find.text('Technical details & data');
        await tester.ensureVisible(techDetails);
        await tester.tap(techDetails);
        await tester.pumpAndSettle();

        // Export failure preserves data and surfaces clear error status.
        host.throwOnExport = true;
        final saveJson = find.text('Save JSON (SAF)');
        await tester.ensureVisible(saveJson);
        await tester.pumpAndSettle();
        await tester.tap(saveJson);
        await tester.pumpAndSettle();
        expect(
          find.text('Export canceled or failed — local records unchanged.'),
          findsOneWidget,
        );

        // Valid JSON export partitions simulated vs measured and marks legacy row!
        host.throwOnExport = false;
        await tester.tap(saveJson);
        await tester.pumpAndSettle();
        expect(host.lastExportedJson, isNotNull);
        final decoded =
            jsonDecode(host.lastExportedJson!) as Map<String, Object?>;
        expect(
          EvidenceExportSerializer.containsForbiddenFields(
            host.lastExportedJson!,
          ),
          isFalse,
        );
        final simList = decoded['simulated_runs'] as List<Object?>;
        expect(simList.length, 1);
        final measList = decoded['measured_runs'] as List<Object?>;
        final legacyExported = measList.cast<Map<String, Object?>>().firstWhere(
          (r) => r['run_id'] == 'run_val_legacy_1',
        );
        expect(legacyExported['is_legacy_unverified'], isTrue);
        expect(legacyExported['partition_group'], 'LEGACY_PASSIVE_UNVERIFIED');

        expect(tester.takeException(), isNull);
      },
    );
  });
}
