import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stay_on/data/db/schema_sql.dart';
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
import 'package:stay_on/domain/models/recommendation_decision.dart';
import 'package:stay_on/domain/models/telemetry_snapshot.dart';

import '../support/win_sqlite_executor.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late WinSqliteDatabase db;
  late SqliteDeviceCapabilityRepository capRepo;
  late SqliteBatterySampleRepository sampleRepo;
  late SqliteCalibrationRepository calRepo;
  late SqliteMissionRepository missionRepo;
  late SqliteForecastRepository forecastRepo;
  late SqliteRecommendationRepository recRepo;
  late SharedPrefsStayOnStore prefsStore;
  late SqliteLocalDataAdminRepository adminRepo;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = await WinSqliteDatabase.openInMemory();
    capRepo = SqliteDeviceCapabilityRepository(db);
    sampleRepo = SqliteBatterySampleRepository(db);
    calRepo = SqliteCalibrationRepository(db);
    missionRepo = SqliteMissionRepository(db);
    forecastRepo = SqliteForecastRepository(db);
    recRepo = SqliteRecommendationRepository(db);
    prefsStore = SharedPrefsStayOnStore(SharedPreferences.getInstance);
    adminRepo = SqliteLocalDataAdminRepository(db, prefsStore);
  });

  tearDown(() async {
    await db.close();
  });

  test('Creates all 7 canonical tables and version pragma accurately', () async {
    expect(await db.getUserVersion(), StayOnSchemaSql.currentVersion);

    final tableRows = await db.rawQuery(
      "SELECT name FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%' ORDER BY name ASC;",
    );
    final names = tableRows.map((r) => r['name'] as String).toList();
    expect(names, unorderedEquals(StayOnSchemaSql.canonicalTables));
  });

  test(
    'Enforces SQLite CHECK and FK constraints isolating replay & simulated rows',
    () async {
      await expectLater(
        db.rawInsert('''
INSERT INTO battery_samples (
  sample_id, captured_at_epoch_ms, elapsed_realtime_ms,
  source_type, provenance_default, freshness_state,
  soc_pct, charge_state, plug_source,
  thermal_severity, battery_health_cat, is_os_power_save,
  network_transport, is_calibration_eligible
) VALUES (
  'bad_replay', 1000, 1000,
  'REPLAY_SCENARIO', 'simulated', 'fresh',
  50, 'discharging', 'unplugged',
  'none', 'good', 0,
  'wifi', 1
);
'''),
        throwsA(isA<SqliteException>()),
      );

      final replay = TelemetrySnapshot.fromRawPlatform(
        snapshotId: 's_replay_1',
        sourceType: TelemetrySource.replayScenario,
        capturedAtEpochMs: 1700000000000,
        elapsedRealtimeMs: 0,
        freshnessState: FreshnessState.fresh,
        rawCapacityPct: 38,
        chargeState: ChargeState.discharging,
        plugSource: PlugSource.unplugged,
        isOsPowerSaveMode: false,
        networkTransport: NetTransport.cellular,
      );
      expect(await sampleRepo.insertSample(replay), isTrue);

      final eligible = await sampleRepo.getCalibrationEligibleSamples(
        sinceEpochMs: 0,
      );
      expect(eligible, isEmpty);

      await expectLater(
        calRepo.saveProfile(
          CalibrationProfile(
            coarseDeviceKey: 'Pixel_API35',
            lastCleanSampleId: 's_replay_1',
            lastUpdatedEpochMs: 1700000000000,
          ),
        ),
        throwsStateError,
      );
    },
  );

  test(
    'Rate-caps <10s unchanged samples and slices trailing unplugged window cleanly',
    () async {
      const t0 = 1700000000000;
      final s1 = TelemetrySnapshot.fromRawPlatform(
        snapshotId: 's1',
        sourceType: TelemetrySource.liveDevice,
        capturedAtEpochMs: t0,
        elapsedRealtimeMs: 100000,
        freshnessState: FreshnessState.fresh,
        rawCapacityPct: 70,
        chargeState: ChargeState.discharging,
        plugSource: PlugSource.unplugged,
        isOsPowerSaveMode: false,
        networkTransport: NetTransport.wifi,
      );
      final sTooFast = TelemetrySnapshot.fromRawPlatform(
        snapshotId: 's_fast',
        sourceType: TelemetrySource.liveDevice,
        capturedAtEpochMs: t0 + 3000,
        elapsedRealtimeMs: 103000,
        freshnessState: FreshnessState.fresh,
        rawCapacityPct: 70,
        chargeState: ChargeState.discharging,
        plugSource: PlugSource.unplugged,
        isOsPowerSaveMode: false,
        networkTransport: NetTransport.wifi,
      );
      final sCharging = TelemetrySnapshot.fromRawPlatform(
        snapshotId: 's_chg',
        sourceType: TelemetrySource.liveDevice,
        capturedAtEpochMs: t0 + 120000,
        elapsedRealtimeMs: 220000,
        freshnessState: FreshnessState.fresh,
        rawCapacityPct: 71,
        chargeState: ChargeState.charging,
        plugSource: PlugSource.ac,
        isOsPowerSaveMode: false,
        networkTransport: NetTransport.wifi,
      );
      final sPost1 = TelemetrySnapshot.fromRawPlatform(
        snapshotId: 's_post1',
        sourceType: TelemetrySource.liveDevice,
        capturedAtEpochMs: t0 + 300000,
        elapsedRealtimeMs: 400000,
        freshnessState: FreshnessState.fresh,
        rawCapacityPct: 71,
        chargeState: ChargeState.discharging,
        plugSource: PlugSource.unplugged,
        isOsPowerSaveMode: false,
        networkTransport: NetTransport.cellular,
      );
      final sPost2 = TelemetrySnapshot.fromRawPlatform(
        snapshotId: 's_post2',
        sourceType: TelemetrySource.liveDevice,
        capturedAtEpochMs: t0 + 900000,
        elapsedRealtimeMs: 1000000,
        freshnessState: FreshnessState.fresh,
        rawCapacityPct: 68,
        chargeState: ChargeState.discharging,
        plugSource: PlugSource.unplugged,
        isOsPowerSaveMode: false,
        networkTransport: NetTransport.cellular,
      );

      expect(await sampleRepo.insertSample(s1), isTrue);
      expect(await sampleRepo.insertSample(sTooFast), isFalse);
      expect(await sampleRepo.insertSample(sCharging), isTrue);
      expect(await sampleRepo.insertSample(sPost1), isTrue);
      expect(await sampleRepo.insertSample(sPost2), isTrue);

      final trailing = await sampleRepo.getTrailingLiveUnpluggedWindow(
        sinceEpochMs: t0,
        untilEpochMs: t0 + 1000000,
      );
      expect(trailing.map((e) => e.snapshotId).toList(), [
        's_post1',
        's_post2',
      ]);
    },
  );

  test(
    'Preserves ordered segments, retention prune, export, and atomic clear-all',
    () async {
      const now = 1796472600000;
      const oldTs = now - (35 * 24 * 60 * 60 * 1000);

      await capRepo.saveProfile(
        DeviceCapabilityProfile(
          coarseDeviceKey: 'Pixel_Mock_API35',
          supportsChargeCounter: true,
          supportsCurrentNow: true,
          supportsCurrentAverage: false,
          supportsEnergyCounter: false,
          supportsThermalStatus: true,
          supportsCycleCount: false,
          currentSignConvention: CurrentSignConvention.negativeIsDischarge,
          probedAtEpochMs: now,
        ),
      );

      final oldUnlinked = TelemetrySnapshot.fromRawPlatform(
        snapshotId: 's_old_unlinked',
        sourceType: TelemetrySource.liveDevice,
        capturedAtEpochMs: oldTs,
        elapsedRealtimeMs: 1000,
        freshnessState: FreshnessState.fresh,
        rawCapacityPct: 80,
        chargeState: ChargeState.discharging,
        plugSource: PlugSource.unplugged,
        isOsPowerSaveMode: false,
        networkTransport: NetTransport.wifi,
      );
      final oldProtected = TelemetrySnapshot.fromRawPlatform(
        snapshotId: 's_old_protected',
        sourceType: TelemetrySource.liveDevice,
        capturedAtEpochMs: oldTs + 20000,
        elapsedRealtimeMs: 21000,
        freshnessState: FreshnessState.fresh,
        rawCapacityPct: 79,
        chargeState: ChargeState.discharging,
        plugSource: PlugSource.unplugged,
        isOsPowerSaveMode: false,
        networkTransport: NetTransport.wifi,
      );
      await sampleRepo.insertSample(oldUnlinked);
      await sampleRepo.insertSample(oldProtected);

      final mission = MissionPlan(
        missionId: 'm_nav_90',
        title: '90-min Nav + Video',
        isPreset: true,
        presetCode: 'NAV_CAM_90',
        horizonMin: 90,
        reserveSocPct: 15,
        createdAtEpochMs: now - 1000,
        updatedAtEpochMs: now - 1000,
        segments: [
          MissionSegment(
            segmentId: 'seg_0',
            missionId: 'm_nav_90',
            seqOrder: 0,
            taskType: MissionTaskType.navigation,
            durationMin: 45,
            priority: SegmentPriority.critical,
            brightnessTier: BrightnessTier.high,
            networkSignalTier: NetworkSignalTier.fiveGGood,
            cameraTier: CameraTier.none,
            thermalAssumption: ThermalAssumption.warmOutdoor,
          ),
          MissionSegment(
            segmentId: 'seg_1',
            missionId: 'm_nav_90',
            seqOrder: 1,
            taskType: MissionTaskType.cameraVideo,
            durationMin: 45,
            priority: SegmentPriority.normal,
            brightnessTier: BrightnessTier.medium,
            networkSignalTier: NetworkSignalTier.wifiGood,
            cameraTier: CameraTier.video1080p,
            thermalAssumption: ThermalAssumption.coolNormal,
          ),
        ],
      );
      await missionRepo.saveMission(mission);

      final loadedMission = await missionRepo.getMission('m_nav_90');
      expect(loadedMission, isNotNull);
      expect(loadedMission!.segments.map((s) => s.segmentId).toList(), [
        'seg_0',
        'seg_1',
      ]);

      final timedRun = ForecastRun(
        runId: 'r_timed',
        missionId: 'm_nav_90',
        runKind: ForecastRunKind.timedValidation,
        isSimulated: false,
        provenance: ProvenanceKind.modelEstimate,
        startSampleId: 's_old_protected',
        startSocPct: 79,
        baselineEndSocPct: 68.0,
        baselineRatePctPerHr: 7.3,
        baselineStatus: 'VALID',
        twinLowEndSoc: 52.0,
        twinBaseEndSoc: 57.0,
        twinHighEndSoc: 62.0,
        riskBand: RiskBand.comfortable,
        confidenceBand: ConfidenceBand.medium,
        confidenceRationale: '1 calibration window',
        uncertaintyDrivers: const [
          UncertaintyDriverEntry(
            code: 'MOD_NET',
            label: 'Active 5G uplink variance',
            impactLevel: 'medium',
          ),
        ],
        validationStatus: ValidationStatus.pending,
        createdAtEpochMs: oldTs + 20000,
      );
      final simRun = ForecastRun(
        runId: 'r_sim',
        missionId: 'm_nav_90',
        runKind: ForecastRunKind.deterministicReplay,
        isSimulated: true,
        provenance: ProvenanceKind.simulated,
        startSocPct: 38,
        baselineStatus: 'VALID_REPLAY',
        twinLowEndSoc: 3.0,
        twinBaseEndSoc: 8.0,
        twinHighEndSoc: 13.0,
        riskBand: RiskBand.atRisk,
        confidenceBand: ConfidenceBand.low,
        confidenceRationale: 'Simulated replay',
        uncertaintyDrivers: const [],
        validationStatus: ValidationStatus.simulatedOnly,
        createdAtEpochMs: now,
      );
      await forecastRepo.saveForecastRun(timedRun);
      await forecastRepo.saveForecastRun(simRun);

      await expectLater(
        forecastRepo.recordObservedValidation(
          runId: 'r_sim',
          observedEndSocPct: 12,
          observedEndEpochMs: now + 1000,
          observedDeltaSocPct: 26.0,
          validationStatus: ValidationStatus.completedClean,
        ),
        throwsStateError,
      );

      await forecastRepo.recordObservedValidation(
        runId: 'r_timed',
        observedEndSocPct: 58,
        observedEndEpochMs: now,
        observedDeltaSocPct: 21.0,
        validationStatus: ValidationStatus.completedClean,
      );
      final evalRuns = await forecastRepo.listMeasuredEvaluations();
      expect(evalRuns.map((r) => r.runId).toList(), ['r_timed']);

      await recRepo.saveDecision(
        RecommendationDecision(
          decisionId: 'd_1',
          forecastRunId: 'r_sim',
          actionCode: 'DROP_4K_TO_1080P',
          actionTier: ActionTier.simulatedUserPlan,
          provenance: ProvenanceKind.simulated,
          tradeoffSummary: 'Lower video sharpness',
          benefitDirection: 'Substantial reduction in modeled capture draw',
          deltaBaseSocSimulated: 6.2,
          simulatedRiskBand: RiskBand.tightMargin,
          decisionStatus: DecisionStatus.proposed,
        ),
      );

      final deletedCount = await adminRepo.runRetentionPrune(nowEpochMs: now);
      expect(deletedCount, 1);
      final remainingSamples = await sampleRepo.getSamplesBySource(
        TelemetrySource.liveDevice,
      );
      expect(remainingSamples.map((s) => s.snapshotId).toList(), [
        's_old_protected',
      ]);

      await calRepo.saveProfile(
        CalibrationProfile(
          coarseDeviceKey: 'Pixel_Mock_API35',
          alphaDev: 1.22,
          sampleCountN: 6,
          lastCleanSampleId: 's_old_protected',
          lastUpdatedEpochMs: now,
        ),
      );
      await prefsStore.setSelfSaverEnabled(true);
      await prefsStore.setActiveTelemetrySource(TelemetrySource.replayScenario);

      final exportBundle = await adminRepo.prepareSanitizedExport(
        exportedAtEpochMs: now,
        includeSimulated: false,
      );
      expect(exportBundle.forecastRuns.map((r) => r.runId).toList(), [
        'r_timed',
      ]);

      await adminRepo.clearAllLocalData(
        coarseDeviceKey: 'Pixel_Mock_API35',
        nowEpochMs: now + 5000,
      );

      expect(await sampleRepo.getLatestSample(), isNull);
      expect(await missionRepo.listActiveMissions(), isEmpty);
      expect(await forecastRepo.listForecastHistory(), isEmpty);
      expect(await recRepo.listDecisionsForRun('r_sim'), isEmpty);
      expect(await capRepo.getProfile(), isNull);

      final resetCal = await calRepo.getProfile();
      expect(resetCal, isNotNull);
      expect(resetCal!.alphaDev, 1.0);
      expect(resetCal.sampleCountN, 0);
      expect(resetCal.lastCleanSampleId, isNull);

      expect(await prefsStore.getSelfSaverEnabled(), isFalse);
      expect(
        await prefsStore.getActiveTelemetrySource(),
        TelemetrySource.liveDevice,
      );
    },
  );

  test(
    'Protects against destructive downgrade and enforces FK cascade delete',
    () async {
      await expectLater(
        StayOnSchemaSql.upgradeSchema(db, oldVersion: 2, newVersion: 1),
        throwsStateError,
      );

      const now = 1796472600000;
      final mission = MissionPlan(
        missionId: 'm_cascade',
        title: 'Cascade Check',
        isPreset: false,
        horizonMin: 30,
        createdAtEpochMs: now,
        updatedAtEpochMs: now,
        segments: [
          MissionSegment(
            segmentId: 'seg_c1',
            missionId: 'm_cascade',
            seqOrder: 0,
            taskType: MissionTaskType.standby,
            durationMin: 30,
            priority: SegmentPriority.normal,
            brightnessTier: BrightnessTier.low,
            networkSignalTier: NetworkSignalTier.offline,
            cameraTier: CameraTier.none,
            thermalAssumption: ThermalAssumption.coolNormal,
          ),
        ],
      );
      await missionRepo.saveMission(mission);
      await forecastRepo.saveForecastRun(
        ForecastRun(
          runId: 'r_cascade',
          missionId: 'm_cascade',
          runKind: ForecastRunKind.liveForecast,
          isSimulated: false,
          provenance: ProvenanceKind.modelEstimate,
          startSocPct: 50,
          baselineStatus: 'INSUFFICIENT_DATA',
          twinLowEndSoc: 44.0,
          twinBaseEndSoc: 46.0,
          twinHighEndSoc: 48.0,
          riskBand: RiskBand.comfortable,
          confidenceBand: ConfidenceBand.uncalibrated,
          confidenceRationale: 'Cold start',
          uncertaintyDrivers: const [],
          validationStatus: ValidationStatus.pending,
          createdAtEpochMs: now,
        ),
      );
      await recRepo.saveDecision(
        RecommendationDecision(
          decisionId: 'd_cascade',
          forecastRunId: 'r_cascade',
          actionCode: 'SELF_SAVER_ON',
          actionTier: ActionTier.directSelfControl,
          provenance: ProvenanceKind.measuredOsApi,
          tradeoffSummary: 'Polls 60s',
          benefitDirection: 'Lower self overhead',
          decisionStatus: DecisionStatus.appliedInApp,
        ),
      );

      await missionRepo.hardDeleteMission('m_cascade');

      final segRows = await db.rawQuery(
        'SELECT * FROM mission_segments WHERE mission_id = ?;',
        ['m_cascade'],
      );
      expect(segRows, isEmpty);
      expect(await forecastRepo.getForecastRun('r_cascade'), isNull);
      expect(await recRepo.listDecisionsForRun('r_cascade'), isEmpty);
    },
  );
}
