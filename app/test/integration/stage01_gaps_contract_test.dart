import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stay_on/app/app.dart';
import 'package:stay_on/app/router.dart';
import 'package:stay_on/data/db/schema_sql.dart';
import 'package:stay_on/data/preferences/stay_on_preferences.dart';
import 'package:stay_on/data/repositories/sqlite_battery_sample_repository.dart';
import 'package:stay_on/data/repositories/sqlite_calibration_repository.dart';
import 'package:stay_on/data/repositories/sqlite_device_capability_repository.dart';
import 'package:stay_on/data/repositories/sqlite_forecast_repository.dart';
import 'package:stay_on/data/repositories/sqlite_local_data_admin_repository.dart';
import 'package:stay_on/data/repositories/sqlite_mission_repository.dart';
import 'package:stay_on/data/repositories/sqlite_recommendation_repository.dart';
import 'package:stay_on/domain/evidence/evidence_evaluator.dart';
import 'package:stay_on/domain/evidence/evidence_export_serializer.dart';
import 'package:stay_on/domain/forecast/forecast_engine.dart';
import 'package:stay_on/domain/models/calibration_profile.dart';
import 'package:stay_on/domain/models/device_capability_profile.dart';
import 'package:stay_on/domain/models/mission_plan.dart';
import 'package:stay_on/domain/models/provenance.dart';
import 'package:stay_on/domain/models/telemetry_snapshot.dart';
import 'package:stay_on/domain/ports/evidence_export_port.dart';
import 'package:stay_on/domain/ports/safe_action_port.dart';
import 'package:stay_on/domain/ports/telemetry_port.dart';
import 'package:stay_on/domain/repositories/local_data_admin_repository.dart';
import 'package:stay_on/features/mission/presentation/mission_twin_controller.dart';
import 'package:stay_on/features/shell/application/app_services_provider.dart';
import 'package:stay_on/features/telemetry/presentation/battery_center_controller.dart';

import '../support/win_sqlite_executor.dart';

class _Stage01FakeHost
    implements
        TelemetryPort,
        SafeActionPort,
        LifecyclePort,
        EvidenceExportPort {
  _Stage01FakeHost({required this.capabilities, required this.snapshot});

  DeviceCapabilityProfile capabilities;
  TelemetrySnapshot snapshot;
  bool isJobScheduled = false;
  bool lastWorkRequiresCharging = false;
  final StreamController<TelemetrySnapshot> _stream =
      StreamController<TelemetrySnapshot>.broadcast();

  @override
  Future<DeviceCapabilityProfile> probeCapabilities() async => capabilities;

  @override
  Future<TelemetrySnapshot> getSnapshot({
    DeviceCapabilityProfile? capabilities,
  }) async => snapshot;

  @override
  Stream<TelemetrySnapshot> observeChanges() => _stream.stream;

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
  }) async {
    lastWorkRequiresCharging = requiresCharging;
    return const ActionExecutionResult(
      status: ActionExecutionStatus.executedInApp,
    );
  }

  @override
  Future<ActionExecutionResult> schedulePeriodicCheckIn({
    int intervalMinutes = LifecyclePort.minPeriodicMinutes,
    bool requiresCharging = false,
  }) async {
    isJobScheduled = true;
    lastWorkRequiresCharging = requiresCharging;
    return const ActionExecutionResult(
      status: ActionExecutionStatus.executedInApp,
    );
  }

  @override
  Future<ActionExecutionResult> cancelPeriodicCheckIn() async {
    isJobScheduled = false;
    return const ActionExecutionResult(
      status: ActionExecutionStatus.executedInApp,
    );
  }

  @override
  Future<BackgroundCheckInMeta> getLastBackgroundRunMeta() async =>
      BackgroundCheckInMeta(
        isScheduled: isJobScheduled,
        requiresCharging: lastWorkRequiresCharging,
        runCount: 0,
      );

  @override
  Future<List<TelemetrySnapshot>> drainPendingBackgroundCheckIns() async =>
      const [];

  @override
  Future<ExportExecutionResult> exportSanitizedFile({
    required String fileName,
    required String mimeType,
    required String content,
    required ExportMode mode,
  }) async => const ExportExecutionResult(
    status: ExportStatus.saved,
    message: 'Saved mock export',
    fileName: 'mock.json',
  );

  void dispose() {
    _stream.close();
  }
}

DeviceCapabilityProfile _caps({required int probedAtMs}) =>
    DeviceCapabilityProfile(
      coarseDeviceKey: 'TEST_PIXEL_STAGE01',
      supportsChargeCounter: true,
      supportsCurrentNow: true,
      supportsCurrentAverage: false,
      supportsEnergyCounter: false,
      supportsThermalStatus: true,
      supportsCycleCount: false,
      currentSignConvention: CurrentSignConvention.negativeIsDischarge,
      probedAtEpochMs: probedAtMs,
    );

TelemetrySnapshot _liveSnap({
  required String id,
  required int epochMs,
  required int elapsedMs,
  required int soc,
  required int chargeCounterUah,
}) => TelemetrySnapshot.fromRawPlatform(
  snapshotId: id,
  sourceType: TelemetrySource.liveDevice,
  capturedAtEpochMs: epochMs,
  elapsedRealtimeMs: elapsedMs,
  freshnessState: FreshnessState.fresh,
  rawCapacityPct: soc,
  chargeState: ChargeState.discharging,
  plugSource: PlugSource.unplugged,
  rawVoltageMv: 3950,
  rawTemperatureC: 31.5,
  rawChargeCounterUah: chargeCounterUah,
  rawCurrentNowUa: -420000,
  thermalSeverity: ThermalSeverity.none,
  batteryHealthCat: HealthCategory.good,
  isOsPowerSaveMode: false,
  networkTransport: NetTransport.wifi,
);

MissionPlan _plan({
  required String id,
  required String title,
  required int createdMs,
  int horizonMin = 15,
}) => MissionPlan(
  missionId: id,
  title: title,
  isPreset: false,
  horizonMin: horizonMin,
  reserveSocPct: 15,
  createdAtEpochMs: createdMs,
  updatedAtEpochMs: createdMs,
  segments: [
    MissionSegment(
      segmentId: '${id}_s0',
      missionId: id,
      seqOrder: 0,
      taskType: MissionTaskType.navigation,
      durationMin: horizonMin,
      priority: SegmentPriority.critical,
      brightnessTier: BrightnessTier.high,
      networkSignalTier: NetworkSignalTier.fourGGood,
      cameraTier: CameraTier.none,
      thermalAssumption: ThermalAssumption.coolNormal,
    ),
  ],
);

void main() {
  test(
    'Schema v1 -> v2 upgrades non-destructively preserving existing forecast_runs',
    () async {
      final db = await WinSqliteDatabase.openInMemory(createSchema: false);
      addTearDown(() async => db.close());

      // Simulate an existing v1 database before end_sample_id & activity_adherence existed.
      await db.execute('''
CREATE TABLE missions (
  mission_id TEXT PRIMARY KEY,
  title TEXT NOT NULL,
  is_preset INTEGER NOT NULL,
  preset_code TEXT,
  horizon_min INTEGER NOT NULL,
  next_charge_epoch_ms INTEGER,
  reserve_soc_pct INTEGER NOT NULL DEFAULT 15,
  created_at_epoch_ms INTEGER NOT NULL,
  updated_at_epoch_ms INTEGER NOT NULL,
  is_deleted INTEGER NOT NULL DEFAULT 0
);
''');
      await db.execute('''
CREATE TABLE battery_samples (
  sample_id TEXT PRIMARY KEY
);
''');
      await db.execute('''
CREATE TABLE forecast_runs (
  run_id TEXT PRIMARY KEY,
  mission_id TEXT NOT NULL REFERENCES missions(mission_id) ON DELETE CASCADE,
  model_version TEXT NOT NULL,
  run_kind TEXT NOT NULL,
  is_simulated INTEGER NOT NULL,
  provenance TEXT NOT NULL,
  start_sample_id TEXT,
  start_soc_pct INTEGER NOT NULL,
  baseline_end_soc_pct REAL,
  baseline_rate_pct_per_hr REAL,
  baseline_status TEXT NOT NULL,
  twin_low_end_soc REAL NOT NULL,
  twin_base_end_soc REAL NOT NULL,
  twin_high_end_soc REAL NOT NULL,
  risk_band TEXT NOT NULL,
  confidence_band TEXT NOT NULL,
  confidence_rationale TEXT NOT NULL,
  uncertainty_drivers_json TEXT NOT NULL,
  observed_end_soc_pct INTEGER,
  observed_end_epoch_ms INTEGER,
  observed_delta_soc_pct REAL,
  validation_status TEXT NOT NULL,
  created_at_epoch_ms INTEGER NOT NULL
);
''');
      await db.rawInsert(
        "INSERT INTO missions VALUES ('m_v1', 'Legacy v1 Plan', 0, NULL, 30, NULL, 15, 1000, 1000, 0);",
      );
      await db.rawInsert(
        "INSERT INTO forecast_runs VALUES ('run_v1', 'm_v1', 'bt-hybrid-v1.0', 'TIMED_VALIDATION', 0, 'modelEstimate', NULL, 80, NULL, NULL, 'UNAVAILABLE', 70, 74, 77, 'comfortable', 'low', 'Old run', '[]', 73, 2800000, 7.0, 'COMPLETED_CLEAN', 1000);",
      );

      await StayOnSchemaSql.upgradeSchema(
        db,
        oldVersion: 1,
        newVersion: StayOnSchemaSql.currentVersion,
      );
      // Idempotent second call succeeds cleanly.
      await StayOnSchemaSql.upgradeSchema(
        db,
        oldVersion: 1,
        newVersion: StayOnSchemaSql.currentVersion,
      );

      final repo = SqliteForecastRepository(db);
      final loaded = await repo.getForecastRun('run_v1');
      expect(loaded, isNotNull);
      expect(loaded!.observedEndSocPct, 73);
      expect(loaded.activityAdherence, ActivityAdherence.unconfirmed);
      expect(loaded.endSampleId, isNull);
    },
  );

  test(
    'Post-horizon adherence confirmation gates calibration while keeping observed SOC visible',
    () async {
      final db = await WinSqliteDatabase.openInMemory();
      addTearDown(() async => db.close());
      final calRepo = SqliteCalibrationRepository(db);
      final capRepo = SqliteDeviceCapabilityRepository(db);
      final missionRepo = SqliteMissionRepository(db);
      final forecastRepo = SqliteForecastRepository(db);
      final sampleRepo = SqliteBatterySampleRepository(db);

      SharedPreferences.setMockInitialValues({
        'stayon.has_completed_first_run_check': true,
      });
      final prefStore = SharedPrefsStayOnStore(SharedPreferences.getInstance);

      final t0 = DateTime.now().millisecondsSinceEpoch - 50 * 60000;
      final caps = _caps(probedAtMs: t0 - 60000);
      await capRepo.saveProfile(caps);
      await calRepo.saveProfile(
        CalibrationProfile.initial(
          coarseDeviceKey: caps.coarseDeviceKey,
          updatedAtEpochMs: t0 - 60000,
        ),
      );

      final host = _Stage01FakeHost(
        capabilities: caps,
        snapshot: _liveSnap(
          id: 's_start',
          epochMs: t0,
          elapsedMs: 100000,
          soc: 80,
          chargeCounterUah: 3500000,
        ),
      );
      addTearDown(host.dispose);

      final container = ProviderContainer(
        overrides: [
          telemetryPortProvider.overrideWithValue(host),
          safeActionPortProvider.overrideWithValue(host),
          lifecyclePortProvider.overrideWithValue(host),
          preferencesStoreProvider.overrideWithValue(prefStore),
          calibrationRepoProvider.overrideWith((_) async => calRepo),
          deviceCapabilityRepoProvider.overrideWith((_) async => capRepo),
          missionRepoProvider.overrideWith((_) async => missionRepo),
          forecastRepoProvider.overrideWith((_) async => forecastRepo),
          batterySampleRepoProvider.overrideWith((_) async => sampleRepo),
        ],
      );
      addTearDown(container.dispose);

      final ctrl = container.read(batteryCenterControllerProvider.notifier);
      await ctrl.stream.firstWhere((s) => !s.isLoading && s.snapshot != null);

      // Save Plan A and complete 16m unplugged cleanly -> saved as UNCONFIRMED, N_cal == 0!
      final pA = _plan(id: 'm_partial', title: 'Partly Trip', createdMs: t0);
      await missionRepo.saveMission(pA);
      final stateStart = container.read(batteryCenterControllerProvider);
      final resA = ForecastEngine.run(
        runId: 'run_partial',
        currentSnapshot: stateStart.snapshot!,
        capabilities: caps,
        missionPlan: pA,
        calibration: stateStart.calibration!,
        trailingSamples: const [],
      );
      await forecastRepo.saveForecastRun(
        resA.toForecastRun(createdAtEpochMs: t0),
      );

      final t1 = t0 + 16 * 60000;
      host.snapshot = _liveSnap(
        id: 's_end_a',
        epochMs: t1,
        elapsedMs: 100000 + 16 * 60000,
        soc: 74,
        chargeCounterUah: 3260000,
      );
      await ctrl.refreshNow(reprobeCapabilities: false);

      var runA = await forecastRepo.getForecastRun('run_partial');
      expect(runA?.validationStatus, ValidationStatus.completedClean);
      expect(runA?.observedEndSocPct, 74);
      expect(runA?.endSampleId, 's_end_a');
      expect(runA?.activityAdherence, ActivityAdherence.unconfirmed);
      expect(
        container
            .read(batteryCenterControllerProvider)
            .calibration
            ?.sampleCountN,
        0,
      );

      // User confirms Partly matched -> excluded from calibration (N_cal stays 0!), observed SOC remains preserved.
      await ctrl.confirmRunActivityAdherence(
        runId: 'run_partial',
        adherence: ActivityAdherence.partlyMatched,
      );
      runA = await forecastRepo.getForecastRun('run_partial');
      expect(runA?.activityAdherence, ActivityAdherence.partlyMatched);
      expect(runA?.observedEndSocPct, 74);
      expect(
        container
            .read(batteryCenterControllerProvider)
            .calibration
            ?.sampleCountN,
        0,
      );

      // EvidenceEvaluator excludes Partly matched from MAE while preserving run_partial in export JSON.
      final evalOnlyPartial = EvidenceEvaluator.compute(
        measuredRuns: [runA!],
        simulatedRuns: const [],
        calibration: container
            .read(batteryCenterControllerProvider)
            .calibration,
        capabilities: caps,
        missionsById: {pA.missionId: pA},
      );
      expect(evalOnlyPartial.completedMeasuredCount, 0);
      expect(
        evalOnlyPartial.excludedRuns.any(
          (e) =>
              e.runId == 'run_partial' &&
              e.reasonCode == 'ADHERENCE_NOT_MATCHED',
        ),
        isTrue,
      );

      final exportJson = EvidenceExportSerializer.toSanitizedJson(
        SanitizedEvidenceExport(
          exportedAtEpochMs: t1,
          capabilityProfile: caps,
          calibrationProfile: container
              .read(batteryCenterControllerProvider)
              .calibration,
          forecastRuns: [runA],
          missions: [pA],
          decisions: const [],
        ),
      );
      final decoded = jsonDecode(exportJson) as Map<String, dynamic>;
      final serializedRun =
          (decoded['measured_runs'] as List).single as Map<String, dynamic>;
      expect(serializedRun['activity_adherence'], 'PARTLY_MATCHED');
      expect(serializedRun['observed_end_soc_pct'], 74);

      // Save Plan B, complete 16m unplugged cleanly, then confirm Matched plan -> enters calibration (N_cal == 1).
      final pB = _plan(id: 'm_matched', title: 'Matched Trip', createdMs: t1);
      await missionRepo.saveMission(pB);
      final resB = ForecastEngine.run(
        runId: 'run_matched',
        currentSnapshot: host.snapshot,
        capabilities: caps,
        missionPlan: pB,
        calibration: container
            .read(batteryCenterControllerProvider)
            .calibration!,
        trailingSamples: const [],
      );
      await forecastRepo.saveForecastRun(
        resB.toForecastRun(createdAtEpochMs: t1),
      );

      final t2 = t1 + 16 * 60000;
      host.snapshot = _liveSnap(
        id: 's_end_b',
        epochMs: t2,
        elapsedMs: 100000 + 32 * 60000,
        soc: 69,
        chargeCounterUah: 3060000,
      );
      await ctrl.refreshNow(reprobeCapabilities: false);

      expect(
        container
            .read(batteryCenterControllerProvider)
            .calibration
            ?.sampleCountN,
        0,
      );
      await ctrl.confirmRunActivityAdherence(
        runId: 'run_matched',
        adherence: ActivityAdherence.matchedPlan,
      );
      final runB = await forecastRepo.getForecastRun('run_matched');
      expect(runB?.activityAdherence, ActivityAdherence.matchedPlan);
      expect(
        container
            .read(batteryCenterControllerProvider)
            .calibration
            ?.sampleCountN,
        1,
      );
    },
  );

  testWidgets(
    'Stage 01 UI contracts: compact replay banner, neutral starter plan, empty Plan/Improve, plain-language copy & Settings labels',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final db = await WinSqliteDatabase.openInMemory();
      addTearDown(() async => db.close());
      SharedPreferences.setMockInitialValues({
        'stayon.has_completed_first_run_check': true,
      });
      final prefStore = SharedPrefsStayOnStore(SharedPreferences.getInstance);
      final nowMs = DateTime.now().millisecondsSinceEpoch;
      final caps = _caps(probedAtMs: nowMs - 60000);
      final host = _Stage01FakeHost(
        capabilities: caps,
        snapshot: _liveSnap(
          id: 's_ui',
          epochMs: nowMs,
          elapsedMs: 120000,
          soc: 70,
          chargeCounterUah: 3150000,
        ),
      );
      addTearDown(host.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            telemetryPortProvider.overrideWithValue(host),
            safeActionPortProvider.overrideWithValue(host),
            lifecyclePortProvider.overrideWithValue(host),
            evidenceExportPortProvider.overrideWithValue(host),
            preferencesStoreProvider.overrideWithValue(prefStore),
            stayOnDatabaseProvider.overrideWith((_) async => db),
            deviceCapabilityRepoProvider.overrideWith(
              (_) async => SqliteDeviceCapabilityRepository(db),
            ),
            batterySampleRepoProvider.overrideWith(
              (_) async => SqliteBatterySampleRepository(db),
            ),
            calibrationRepoProvider.overrideWith(
              (_) async => SqliteCalibrationRepository(db),
            ),
            missionRepoProvider.overrideWith(
              (_) async => SqliteMissionRepository(db),
            ),
            forecastRepoProvider.overrideWith(
              (_) async => SqliteForecastRepository(db),
            ),
            recommendationRepoProvider.overrideWith(
              (_) async => SqliteRecommendationRepository(db),
            ),
            localDataAdminRepoProvider.overrideWith(
              (_) async => SqliteLocalDataAdminRepository(db, prefStore),
            ),
          ],
          child: const StayOnApp(),
        ),
      );
      await tester.pumpAndSettle();

      final container = ProviderScope.containerOf(
        tester.element(find.byType(NavigationBar)),
      );

      // 1. Starter plan is neutral Everyday plan (editable), NOT intense 90m Nav+Cam+4K.
      final initialPlan = container
          .read(missionTwinControllerProvider)
          .activeDraft;
      expect(initialPlan.title, 'Everyday plan (editable)');
      expect(initialPlan.presetCode, 'STARTER_NEUTRAL');
      expect(initialPlan.horizonMin, 60);

      // 2. Empty /plan/forecast shows "Run a plan first" cleanly (no "Forecast result" / "No forecast result yet").
      container.read(appRouterProvider).go('/plan/forecast');
      await tester.pumpAndSettle();
      expect(find.text('Run a plan first'), findsOneWidget);
      expect(find.text('Forecast result'), findsNothing);
      expect(find.text('No forecast result yet'), findsNothing);

      // 3. Empty Improve shows compact 1-line banner with Stay On Saver & Open Android Settings visible right below.
      await tester.tap(find.text('Improve'));
      await tester.pumpAndSettle();
      expect(
        find.text(
          'Run a forecast on Plan first to unlock custom activity tradeoffs.',
        ),
        findsOneWidget,
      );
      expect(find.text('No forecast result yet'), findsNothing);
      expect(find.text('This app only'), findsOneWidget);

      // 4. History stays uncluttered without duplicating Settings switches or raw codes;
      //    Settings holds Reduced Motion cleanly without raw DIRECT_SELF_CONTROL codes.
      await tester.tap(find.text('History'));
      await tester.pumpAndSettle();
      expect(find.text('Technical details & data'), findsOneWidget);
      expect(find.textContaining('DIRECT_SELF_CONTROL'), findsNothing);
      await tester.tap(find.byTooltip('Settings'));
      await tester.pumpAndSettle();
      final reducedMotion = find.text('Reduced motion');
      await tester.ensureVisible(reducedMotion);
      await tester.pumpAndSettle();
      expect(find.textContaining('DIRECT_SELF_CONTROL'), findsNothing);
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();

      // 5. Today -> Device details has accurate 'Open Battery Saver settings' label (not 'Inspect Android Battery Settings').
      await tester.tap(find.text('Today'));
      await tester.pumpAndSettle();
      final deviceDetails = find.text('Device details');
      await tester.ensureVisible(deviceDetails);
      await tester.tap(deviceDetails);
      await tester.pumpAndSettle();
      final saverBtn = find.text('Open Battery Saver settings');
      await tester.ensureVisible(saverBtn);
      expect(saverBtn, findsOneWidget);
      expect(find.text('Inspect Android Battery Settings'), findsNothing);

      // 6. Replay banner is compact above Hero card ('Demo trace active' + 'Return to live phone'),
      // and scenario forecast uses plain-language explanation without 'Twin Base' jargon.
      final demoToggle = find.text('Sample scenario (Demo)');
      await tester.ensureVisible(demoToggle);
      await tester.tap(demoToggle);
      await tester.pumpAndSettle();
      final replayBtn = find.text('Replay Scenario (Simulated)');
      await tester.ensureVisible(replayBtn);
      await tester.tap(replayBtn);
      await tester.pumpAndSettle();

      expect(find.text('Demo trace active'), findsOneWidget);
      expect(find.text('Return to live phone'), findsWidgets);
      expect(find.text('38%'), findsOneWidget);

      final quickForecast = find.text('Quick forecast: 90m Nav + Cam + 4K');
      await tester.ensureVisible(quickForecast);
      await tester.tap(quickForecast);
      await tester.pumpAndSettle();

      expect(find.text('Forecast result'), findsOneWidget);
      expect(find.textContaining('Twin Base'), findsNothing);
      expect(find.textContaining('Conventional baseline'), findsNothing);
      expect(find.text('Return to live phone'), findsNothing);

      // Navigate back to Today and return to live phone cleanly.
      await tester.tap(find.text('Today'));
      await tester.pumpAndSettle();
      final returnLiveBtn = find.text('Return to live phone').first;
      await tester.ensureVisible(returnLiveBtn);
      await tester.tap(returnLiveBtn);
      await tester.pumpAndSettle();
      expect(find.text('70%'), findsOneWidget);
      expect(find.text('Demo trace active'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
}
