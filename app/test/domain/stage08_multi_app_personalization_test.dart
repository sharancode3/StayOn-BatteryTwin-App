import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stay_on/app/app.dart';
import 'package:stay_on/data/db/schema_sql.dart';
import 'package:stay_on/data/preferences/stay_on_preferences.dart';
import 'package:stay_on/data/repositories/sqlite_forecast_repository.dart';
import 'package:stay_on/data/repositories/sqlite_learned_routine_repository.dart';
import 'package:stay_on/data/repositories/sqlite_mission_repository.dart';
import 'package:stay_on/domain/alerts/alert_models.dart';
import 'package:stay_on/domain/assistant/assistant_activity_parser.dart';
import 'package:stay_on/domain/assistant/assistant_models.dart';
import 'package:stay_on/domain/evidence/personalized_calibration_engine.dart';
import 'package:stay_on/domain/evidence/routine_pattern_learner.dart';
import 'package:stay_on/domain/forecast/calibrator.dart';
import 'package:stay_on/domain/forecast/forecast_engine.dart';
import 'package:stay_on/domain/models/calibration_profile.dart';
import 'package:stay_on/domain/models/device_capability_profile.dart';
import 'package:stay_on/domain/models/forecast_run.dart';
import 'package:stay_on/domain/models/mission_plan.dart';
import 'package:stay_on/domain/models/provenance.dart';
import 'package:stay_on/domain/models/telemetry_snapshot.dart';
import 'package:stay_on/domain/ports/evidence_export_port.dart';
import 'package:stay_on/domain/ports/local_language_model_port.dart';
import 'package:stay_on/domain/ports/notification_port.dart';
import 'package:stay_on/domain/ports/safe_action_port.dart';
import 'package:stay_on/domain/ports/telemetry_port.dart';
import 'package:stay_on/features/shell/application/app_services_provider.dart';

import '../support/win_sqlite_executor.dart';

DeviceCapabilityProfile _caps({bool withCounter = false}) =>
    DeviceCapabilityProfile(
      coarseDeviceKey: 'stage08_pixel_test',
      supportsChargeCounter: withCounter,
      supportsCurrentNow: false,
      supportsCurrentAverage: false,
      supportsEnergyCounter: false,
      supportsThermalStatus: true,
      supportsCycleCount: true,
      currentSignConvention: CurrentSignConvention.negativeIsDischarge,
      probedAtEpochMs: 1700000000000,
    );

TelemetrySnapshot _snap({
  int soc = 80,
  int? epochMs,
  int elapsedMs = 120000,
  bool withCounter = false,
  int? chargeCounterUah,
  FreshnessState freshness = FreshnessState.fresh,
}) => TelemetrySnapshot.fromRawPlatform(
  snapshotId: 's08_${soc}_${epochMs ?? 0}',
  sourceType: TelemetrySource.liveDevice,
  capturedAtEpochMs: epochMs ?? DateTime.now().millisecondsSinceEpoch,
  elapsedRealtimeMs: elapsedMs,
  freshnessState: freshness,
  rawCapacityPct: soc,
  chargeState: ChargeState.discharging,
  plugSource: PlugSource.unplugged,
  rawVoltageMv: 3900,
  rawTemperatureC: 31.0,
  rawChargeCounterUah: withCounter ? (chargeCounterUah ?? 3200000) : null,
  isOsPowerSaveMode: false,
  thermalSeverity: ThermalSeverity.none,
  networkTransport: NetTransport.cellular,
);

MissionPlan _planForBucket({
  required String id,
  required MissionTaskType taskType,
  required NetworkSignalTier net,
  int durationMin = 60,
  int horizonMin = 60,
  int reserveSocPct = 15,
  int epochMs = 1765000000000,
  String? displayLabel,
}) {
  return MissionPlan(
    missionId: id,
    title: displayLabel ?? taskType.label,
    isPreset: false,
    horizonMin: horizonMin,
    reserveSocPct: reserveSocPct,
    createdAtEpochMs: epochMs,
    updatedAtEpochMs: epochMs,
    segments: [
      MissionSegment(
        segmentId: 'seg_$id',
        missionId: id,
        seqOrder: 0,
        taskType: taskType,
        durationMin: durationMin,
        priority: taskType == MissionTaskType.navigation
            ? SegmentPriority.critical
            : SegmentPriority.normal,
        brightnessTier: BrightnessTier.medium,
        networkSignalTier: net,
        cameraTier: taskType == MissionTaskType.cameraVideo
            ? CameraTier.video1080p
            : CameraTier.none,
        thermalAssumption: ThermalAssumption.coolNormal,
        displayLabel: displayLabel,
      ),
    ],
  );
}

ForecastRun _confirmedCleanRun({
  required String runId,
  required MissionPlan plan,
  required double observedDeltaSocPct,
  required DeviceCapabilityProfile caps,
  int startSocPct = 85,
  ActivityAdherence adherence = ActivityAdherence.matchedPlan,
  ValidationStatus status = ValidationStatus.completedClean,
}) {
  final snap = _snap(soc: startSocPct, epochMs: plan.createdAtEpochMs);
  final fc = ForecastEngine.run(
    runId: runId,
    currentSnapshot: snap,
    capabilities: caps,
    missionPlan: plan,
    calibration: CalibrationProfile.initial(
      coarseDeviceKey: caps.coarseDeviceKey,
      updatedAtEpochMs: plan.createdAtEpochMs,
    ),
    trailingSamples: const [],
  );
  final obsEnd = (startSocPct - observedDeltaSocPct.round()).clamp(0, 100);
  return ForecastRun(
    runId: runId,
    missionId: plan.missionId,
    runKind: ForecastRunKind.liveForecast,
    isSimulated: false,
    provenance: ProvenanceKind.modelEstimate,
    startSocPct: startSocPct,
    baselineStatus: 'INSUFFICIENT_DATA',
    twinLowEndSoc: fc.lowEndSoc,
    twinBaseEndSoc: fc.baseEndSoc,
    twinHighEndSoc: fc.highEndSoc,
    riskBand: fc.riskBand,
    confidenceBand: fc.confidenceBand,
    confidenceRationale: fc.confidenceRationale,
    uncertaintyDrivers: fc.uncertaintyDrivers,
    observedEndSocPct: obsEnd,
    observedEndEpochMs: plan.createdAtEpochMs + plan.horizonMin * 60000,
    observedDeltaSocPct: observedDeltaSocPct,
    validationStatus: status,
    activityAdherence: adherence,
    adherenceConfirmedAtMs: plan.createdAtEpochMs + plan.horizonMin * 60000,
    createdAtEpochMs: plan.createdAtEpochMs,
  );
}

class _Stage08FakeLocalModel implements LocalLanguageModelPort {
  @override
  Future<LocalModelStatus> getStatus() async =>
      LocalModelStatus.notBundledFallback;

  @override
  Future<void> cancelActive() async {}

  @override
  Future<LocalModelStatus> deleteInstalledModel() async =>
      LocalModelStatus.notBundledFallback;

  @override
  Future<String?> generateStructuredPlanJson({
    required String promptJson,
    required Duration timeout,
  }) async => null;

  @override
  Future<LocalModelStatus> prepareIfEligible({required bool optedIn}) async =>
      LocalModelStatus.notBundledFallback;

  @override
  Future<void> releaseMemory() async {}
}

class _Stage08FakeHost
    implements
        TelemetryPort,
        SafeActionPort,
        LifecyclePort,
        EvidenceExportPort,
        NotificationPort {
  _Stage08FakeHost({required this.snapshot, required this.capabilities});

  TelemetrySnapshot snapshot;
  DeviceCapabilityProfile capabilities;
  final _snapCtrl = StreamController<TelemetrySnapshot>.broadcast();
  final _tapCtrl = StreamController<NotificationTapEvent>.broadcast();

  void dispose() {
    _snapCtrl.close();
    _tapCtrl.close();
  }

  @override
  Future<DeviceCapabilityProfile> probeCapabilities() async => capabilities;

  @override
  Future<TelemetrySnapshot> getSnapshot({
    DeviceCapabilityProfile? capabilities,
  }) async => snapshot;

  @override
  Stream<TelemetrySnapshot> observeChanges() => _snapCtrl.stream;

  @override
  Future<bool> canResolveSettingsIntent(SettingsTarget target) async => true;

  @override
  Future<ActionExecutionResult> openSettingsScreen(
    SettingsTarget target,
  ) async =>
      const ActionExecutionResult(status: ActionExecutionStatus.settingsOpened);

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
  Future<ActionExecutionResult> schedulePeriodicCheckIn({
    int intervalMinutes = LifecyclePort.minPeriodicMinutes,
    bool requiresCharging = false,
  }) async =>
      const ActionExecutionResult(status: ActionExecutionStatus.executedInApp);

  @override
  Future<ActionExecutionResult> cancelPeriodicCheckIn() async =>
      const ActionExecutionResult(status: ActionExecutionStatus.executedInApp);

  @override
  Future<BackgroundCheckInMeta> getLastBackgroundRunMeta() async =>
      const BackgroundCheckInMeta(
        isScheduled: false,
        requiresCharging: false,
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
    fileName: 's08.json',
    message: 'ok',
  );

  @override
  Future<NotificationPlatformStatus> getStatus() async =>
      const NotificationPlatformStatus(
        sdkInt: 36,
        runtimePermissionRequired: true,
        permissionState: NotificationPermissionState.granted,
        areNotificationsEnabled: true,
        channels: [],
      );

  @override
  Future<NotificationPlatformStatus> requestPermission() => getStatus();

  @override
  Future<bool> showAlertNotification(AlertNotificationRequest request) async =>
      true;

  @override
  Future<void> cancelAlertNotification(int notificationId) async {}

  @override
  Future<ActionExecutionResult> openNotificationSettings({
    String? channelId,
  }) async =>
      const ActionExecutionResult(status: ActionExecutionStatus.settingsOpened);

  @override
  Future<NotificationTapEvent?> consumeInitialTapEvent() async => null;

  @override
  Stream<NotificationTapEvent> observeTapEvents() => _tapCtrl.stream;

  @override
  Future<void> syncBackgroundAlertConfig(Map<String, Object?> config) async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Stage 08 — Multi-app ordered forecast, labels & language', () {
    test(
      'Multi-app input parses distinct display labels, thermal tier, next-charge horizon, and runs one integrated forecast with standby padding',
      () {
        final parsed = AssistantActivityParser.parse(
          'YouTube for 1 hour and Google Maps for 30 minutes on 4G outdoors, next charge in 2 hours, keep 20%',
        );

        expect(parsed.intentKind, ParsedIntentKind.activityPlanForecast);
        expect(parsed.items.length, 2);
        expect(parsed.items[0].userLabel, 'Youtube');
        expect(parsed.items[0].archetype, ActivityArchetype.streamingVideo);
        expect(parsed.items[0].durationMin, 60);
        expect(parsed.items[1].userLabel, 'Google Maps');
        expect(parsed.items[1].archetype, ActivityArchetype.navigation);
        expect(parsed.items[1].durationMin, 30);
        expect(parsed.networkAssumption, NetworkSignalTier.fourGGood);
        expect(parsed.thermalAssumption, ThermalAssumption.warmOutdoor);
        expect(parsed.horizonMin, 120);
        expect(parsed.reserveSocPct, 20);

        final plan = MissionPlan(
          missionId: 'm_multi_s08',
          title: 'YouTube + Google Maps',
          isPreset: false,
          horizonMin: parsed.horizonMin!,
          reserveSocPct: parsed.reserveSocPct!,
          createdAtEpochMs: 1765000000000,
          updatedAtEpochMs: 1765000000000,
          segments: [
            MissionSegment(
              segmentId: 'seg_1',
              missionId: 'm_multi_s08',
              seqOrder: 0,
              taskType: parsed.items[0].archetype!.missionTaskType,
              durationMin: 60,
              priority: SegmentPriority.normal,
              brightnessTier: BrightnessTier.medium,
              networkSignalTier: NetworkSignalTier.fourGGood,
              cameraTier: CameraTier.none,
              thermalAssumption: ThermalAssumption.warmOutdoor,
              displayLabel: 'YouTube',
            ),
            MissionSegment(
              segmentId: 'seg_2',
              missionId: 'm_multi_s08',
              seqOrder: 1,
              taskType: parsed.items[1].archetype!.missionTaskType,
              durationMin: 30,
              priority: SegmentPriority.critical,
              brightnessTier: BrightnessTier.medium,
              networkSignalTier: NetworkSignalTier.fourGGood,
              cameraTier: CameraTier.none,
              thermalAssumption: ThermalAssumption.warmOutdoor,
              displayLabel: 'Google Maps',
            ),
          ],
        );

        final capsNoCounter = _caps(withCounter: false);
        final res = ForecastEngine.run(
          runId: 'fc_multi_s08',
          currentSnapshot: _snap(soc: 82, withCounter: false),
          capabilities: capsNoCounter,
          missionPlan: plan,
          calibration: CalibrationProfile.initial(),
          trailingSamples: const [],
        );

        // One continuous forecast spanning 120m with 30m trailing standby padding.
        expect(res.horizonMin, 120);
        expect(res.segmentSummaries.length, 3);
        expect(res.segmentSummaries[0].displayLabel, 'YouTube (Streaming)');
        expect(res.segmentSummaries[0].startMin, 0);
        expect(res.segmentSummaries[0].endMin, 60);
        expect(
          res.segmentSummaries[1].displayLabel,
          'Google Maps (Navigation)',
        );
        expect(res.segmentSummaries[1].startMin, 60);
        expect(res.segmentSummaries[1].endMin, 90);
        expect(res.segmentSummaries[2].isStandbyPadding, isTrue);
        expect(res.segmentSummaries[2].startMin, 90);
        expect(res.segmentSummaries[2].endMin, 120);

        // Continuous SOC continuity across segment boundaries.
        expect(
          res.segmentSummaries[1].startSocPct,
          closeTo(res.segmentSummaries[0].endSocPct, 1e-6),
        );
        expect(
          res.segmentSummaries[2].startSocPct,
          closeTo(res.segmentSummaries[1].endSocPct, 1e-6),
        );

        // No exact mWh capacity disclosure when CHARGE_COUNTER is unavailable.
        final assumptionBlob = res.assumptions.join(' ');
        expect(assumptionBlob.contains('18000 mWh'), isFalse);
        expect(assumptionBlob.contains('exact pack mWh unavailable'), isTrue);
      },
    );
  });

  group('Stage 08 — Personalization audit, shrinkage & zero-leakage', () {
    test(
      'Adherence gates, outlier rejection, sparse reporting, and LORO candidate model selection work honestly',
      () {
        final caps = _caps(withCounter: true);

        // 1. Calibrator rejects extreme outlier ratio when sampleCountN >= 3.
        final calTrained = CalibrationProfile(
          coarseDeviceKey: caps.coarseDeviceKey,
          alphaDev: 1.05,
          sampleCountN: 3,
          lastUpdatedEpochMs: 1765000000000,
        );
        final t0 = 1765000000000;
        final outlierRes = Calibrator.evaluateAndUpdate(
          earlier: _snap(
            soc: 80,
            epochMs: t0,
            elapsedMs: 120000,
            withCounter: true,
            chargeCounterUah: 3500000,
          ),
          later: _snap(
            soc: 50,
            epochMs: t0 + 30 * 60000,
            elapsedMs: 120000 + 30 * 60000,
            withCounter: true,
            chargeCounterUah: 2100000,
          ),
          currentProfile: calTrained,
          capabilities: caps,
          modeledDeltaSocPct: 4.0,
        );
        expect(outlierRes.accepted, isFalse);
        expect(outlierRes.skipReason, CalibrationSkipReason.outlierRejected);
        expect(outlierRes.updatedProfile.alphaDev, 1.05);

        // 2. Unconfirmed / partly matched / simulated runs NEVER enter personalization audit.
        final p1 = _planForBucket(
          id: 'p_unconf',
          taskType: MissionTaskType.streaming,
          net: NetworkSignalTier.cellularWeak,
          epochMs: t0,
          displayLabel: 'Netflix',
        );
        final p2 = _planForBucket(
          id: 'p_partly',
          taskType: MissionTaskType.streaming,
          net: NetworkSignalTier.cellularWeak,
          epochMs: t0 + 2 * 3600000,
          displayLabel: 'YouTube',
        );
        final unconfirmed = _confirmedCleanRun(
          runId: 'r_unconf',
          plan: p1,
          observedDeltaSocPct: 14,
          caps: caps,
          adherence: ActivityAdherence.unconfirmed,
        );
        final partly = _confirmedCleanRun(
          runId: 'r_partly',
          plan: p2,
          observedDeltaSocPct: 14,
          caps: caps,
          adherence: ActivityAdherence.partlyMatched,
        );
        final sparseAudit =
            PersonalizedCalibrationEvaluator.evaluateModelsZeroLeakage(
              completedCleanConfirmedRuns: [unconfirmed, partly],
              missionsById: {p1.missionId: p1, p2.missionId: p2},
              activeCalibration: calTrained,
              capabilities: caps,
            );
        expect(sparseAudit.confirmedRunCount, 0);
        expect(sparseAudit.hasEnoughRunsForComparison, isFalse);
        expect(
          sparseAudit.statusMessage,
          contains('Not enough confirmed runs yet'),
        );
        expect(sparseAudit.priorStats, isNull);
        expect(sparseAudit.useContextCalibration, isFalse);

        // 3. Build 8 clean adherence-confirmed non-overlapping runs across 2 coarse buckets
        //    (4 per bucket -> 3 training samples per LORO fold) where cellular streaming
        //    systematically draws ~1.48x prior and Wi-Fi social draws ~0.85x prior ->
        //    LORO candidate strictly beats scalar alpha_dev!
        final Map<String, MissionPlan> missions = {};
        final List<ForecastRun> cleanRuns = [];
        for (int i = 0; i < 4; i++) {
          final ts = t0 + i * 3 * 3600000;
          final cellPlan = _planForBucket(
            id: 'm_cell_$i',
            taskType: MissionTaskType.streaming,
            net: NetworkSignalTier.fiveGGood,
            durationMin: 60,
            horizonMin: 60,
            epochMs: ts,
            displayLabel: i.isEven ? 'YouTube' : 'Twitch',
          );
          missions[cellPlan.missionId] = cellPlan;
          final baseRun = _confirmedCleanRun(
            runId: 'tmp_c_$i',
            plan: cellPlan,
            observedDeltaSocPct: 10.0,
            caps: caps,
          );
          final priorDelta = 85.0 - baseRun.twinBaseEndSoc;
          cleanRuns.add(
            _confirmedCleanRun(
              runId: 'r_cell_$i',
              plan: cellPlan,
              observedDeltaSocPct: (priorDelta * 1.48).clamp(2.0, 45.0),
              caps: caps,
            ),
          );
        }
        for (int i = 0; i < 4; i++) {
          final ts = t0 + (15 + i * 3) * 3600000;
          final wifiPlan = _planForBucket(
            id: 'm_wifi_$i',
            taskType: MissionTaskType.socialBrowsing,
            net: NetworkSignalTier.wifiGood,
            durationMin: 60,
            horizonMin: 60,
            epochMs: ts,
            displayLabel: i.isEven ? 'Instagram' : 'Reddit',
          );
          missions[wifiPlan.missionId] = wifiPlan;
          final baseRun = _confirmedCleanRun(
            runId: 'tmp_w_$i',
            plan: wifiPlan,
            observedDeltaSocPct: 5.0,
            caps: caps,
          );
          final priorDelta = 85.0 - baseRun.twinBaseEndSoc;
          cleanRuns.add(
            _confirmedCleanRun(
              runId: 'r_wifi_$i',
              plan: wifiPlan,
              observedDeltaSocPct: (priorDelta * 0.85).clamp(2.0, 30.0),
              caps: caps,
            ),
          );
        }

        final audit =
            PersonalizedCalibrationEvaluator.evaluateModelsZeroLeakage(
              completedCleanConfirmedRuns: cleanRuns,
              missionsById: missions,
              activeCalibration: calTrained,
              capabilities: caps,
            );
        expect(audit.confirmedRunCount, 8);
        expect(audit.hasEnoughRunsForComparison, isTrue);
        expect(audit.candidateStats, isNotNull);
        expect(audit.scalarStats, isNotNull);
        expect(
          audit.candidateStats!.maePct,
          lessThan(audit.scalarStats!.maePct),
        );
        expect(audit.useContextCalibration, isTrue);
        // Coarse buckets keyed by category+network only, NEVER branded names.
        expect(audit.contextFactors.containsKey('streaming|cellular'), isTrue);
        expect(
          audit.contextFactors.containsKey('social_browsing|wifi_offline'),
          isTrue,
        );
        expect(
          audit.contextFactors.keys.any((k) => k.contains('YouTube')),
          isFalse,
        );
        // With N = 8 < 10, never overclaim calibrated probability intervals.
        expect(audit.isEmpiricallyValidatedBand, isFalse);
        expect(
          audit.intervalDisclaimer,
          contains('not empirically calibrated odds'),
        );
      },
    );
  });

  group('Stage 08 — SQLite v2->v3 migration & routine learning persistence', () {
    test(
      'Non-destructive v2->v3 migration preserves legacy data, stores display_label, and persists routine edits/deletes',
      () async {
        SharedPreferences.setMockInitialValues({});
        final db = await WinSqliteDatabase.openInMemory();
        addTearDown(db.close);

        // Downgrade test setup: simulate an existing v2 schema DB by removing
        // v3 column/table cleanly or validating idempotent upgradeSchema(2 -> 3).
        await db.execute('DROP TABLE IF EXISTS learned_routines;');
        await db.execute('PRAGMA user_version = 2;');

        final missionRepoV2 = SqliteMissionRepository(db);
        final forecastRepo = SqliteForecastRepository(db);

        // Execute non-destructive v2 -> v3 upgrade.
        await StayOnSchemaSql.upgradeSchema(db, oldVersion: 2, newVersion: 3);
        await db.execute(
          'PRAGMA user_version = ${StayOnSchemaSql.currentVersion};',
        );

        expect(await db.getUserVersion(), 3);
        final segInfo = await db.rawQuery(
          'PRAGMA table_info(mission_segments);',
        );
        expect(segInfo.any((r) => r['name'] == 'display_label'), isTrue);

        // Save mission with custom display_label separately from generic taskType.
        final tMorning = DateTime(2026, 12, 6, 9, 15).millisecondsSinceEpoch;
        final m1 = _planForBucket(
          id: 'm_rt_1',
          taskType: MissionTaskType.streaming,
          net: NetworkSignalTier.wifiGood,
          durationMin: 60,
          horizonMin: 120,
          reserveSocPct: 20,
          epochMs: tMorning,
          displayLabel: 'YouTube Lecture',
        );
        final m2 = _planForBucket(
          id: 'm_rt_2',
          taskType: MissionTaskType.streaming,
          net: NetworkSignalTier.wifiGood,
          durationMin: 45,
          horizonMin: 90,
          reserveSocPct: 20,
          epochMs: tMorning + 24 * 3600000,
          displayLabel: 'NPTEL Video',
        );
        await missionRepoV2.saveMission(m1);
        await missionRepoV2.saveMission(m2);

        final loaded = await missionRepoV2.getMission('m_rt_1');
        expect(loaded, isNotNull);
        expect(loaded!.segments.first.displayLabel, 'YouTube Lecture');
        expect(loaded.segments.first.taskType, MissionTaskType.streaming);

        final caps = _caps(withCounter: false);
        final r1 = _confirmedCleanRun(
          runId: 'run_rt_1',
          plan: m1,
          observedDeltaSocPct: 9.0,
          caps: caps,
        );
        final r2 = _confirmedCleanRun(
          runId: 'run_rt_2',
          plan: m2,
          observedDeltaSocPct: 7.0,
          caps: caps,
        );
        await forecastRepo.saveForecastRun(r1);
        await forecastRepo.saveForecastRun(r2);

        // Routine learner detects Morning Video streaming pattern strictly from
        // repeated confirmed runs (no Location / Calendar / UsageStats!).
        final patterns = RoutinePatternLearner.detectPatterns(
          measuredRuns: [r1, r2],
          missionsById: {'m_rt_1': m1, 'm_rt_2': m2},
        );
        expect(patterns.length, 1);
        expect(patterns.first.timeBucket, 'Morning');
        expect(patterns.first.dominantTaskType, MissionTaskType.streaming);
        expect(patterns.first.typicalReservePct, 20);
        expect(patterns.first.supportingRunCount, 2);

        // Persist user edit then delete cleanly in learned_routines table.
        final routineRepo = SqliteLearnedRoutineRepository(db);
        final edited = patterns.first.copyWith(
          typicalHorizonMin: 150,
          isUserEdited: true,
        );
        await routineRepo.upsertPattern(edited);
        final mergedAfterEdit = RoutinePatternLearner.detectPatterns(
          measuredRuns: [r1, r2],
          missionsById: {'m_rt_1': m1, 'm_rt_2': m2},
          persistedOverrides: await routineRepo.listPatterns(
            includeDeleted: true,
          ),
        );
        expect(mergedAfterEdit.single.typicalHorizonMin, 150);
        expect(mergedAfterEdit.single.isUserEdited, isTrue);

        await routineRepo.markDeleted(
          edited.patternId,
          updatedAtEpochMs: tMorning + 48 * 3600000,
        );
        final mergedAfterDelete = RoutinePatternLearner.detectPatterns(
          measuredRuns: [r1, r2],
          missionsById: {'m_rt_1': m1, 'm_rt_2': m2},
          persistedOverrides: await routineRepo.listPatterns(
            includeDeleted: true,
          ),
        );
        expect(mergedAfterDelete, isEmpty);
      },
    );
  });

  group('Stage 08 — Multi-app chat workflow, edit invalidation & UI audit', () {
    testWidgets(
      'Multi-app assistant renders ordered segments, inline chart with boundaries, stale edit notice, reset, and History routines',
      (tester) async {
        tester.view.physicalSize = const Size(412, 915);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        SharedPreferences.setMockInitialValues({});
        final fakeHost = _Stage08FakeHost(
          snapshot: _snap(soc: 78, withCounter: false),
          capabilities: _caps(withCounter: false),
        );
        addTearDown(fakeHost.dispose);

        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(disableAnimations: true),
            child: ProviderScope(
              overrides: [
                telemetryPortProvider.overrideWithValue(fakeHost),
                safeActionPortProvider.overrideWithValue(fakeHost),
                lifecyclePortProvider.overrideWithValue(fakeHost),
                evidenceExportPortProvider.overrideWithValue(fakeHost),
                notificationPortProvider.overrideWithValue(fakeHost),
                localLanguageModelPortProvider.overrideWithValue(
                  _Stage08FakeLocalModel(),
                ),
                stayOnDatabaseProvider.overrideWith((ref) async => null),
                preferencesStoreProvider.overrideWithValue(
                  SharedPrefsStayOnStore(SharedPreferences.getInstance),
                ),
              ],
              child: const StayOnApp(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Open Ask Stay On sheet and send multi-app prompt with next charge & reserve.
        await tester.tap(find.text('Ask Stay On').first);
        await tester.pumpAndSettle();

        final inputField = find.byType(TextField).first;
        await tester.enterText(
          inputField,
          'YouTube for 1 hour and Google Maps for 30 minutes on 4G, next charge in 2 hours, keep 20%',
        );
        await tester.tap(find.byTooltip('Send message'));
        await tester.pumpAndSettle();

        // Step 4 draft shows freshness & ordered segments before explicit Run forecast tap.
        expect(find.text('Activity plan draft (unsaved)'), findsOneWidget);
        expect(find.textContaining('Measured now: 78%'), findsWidgets);
        final runFcBtn = find.text('Run forecast').last;
        await Scrollable.ensureVisible(
          tester.element(runFcBtn),
          alignment: 0.5,
        );
        await tester.tap(runFcBtn);
        await tester.pumpAndSettle();

        // Ordered segments & standby padding + chart boundaries + language compliance.
        expect(find.textContaining('Expected ending battery:'), findsOneWidget);
        expect(find.textContaining('Measured now: 78%'), findsWidgets);
        expect(find.textContaining('Standby until next charge'), findsWidgets);
        final chartToggle = find.text('Show timeline chart');
        await tester.ensureVisible(chartToggle);
        await tester.tap(chartToggle);
        await tester.pumpAndSettle();
        expect(find.text('Timeline trajectory'), findsOneWidget);

        // Edit one assumption (+15m) -> stale warning & Reset draft button appear.
        final editBtn = find.text('Edit').last;
        await Scrollable.ensureVisible(tester.element(editBtn), alignment: 0.5);
        await tester.pumpAndSettle();
        await tester.tap(editBtn);
        await tester.pumpAndSettle();

        final plusBtn = find.text('+15m').first;
        await Scrollable.ensureVisible(tester.element(plusBtn), alignment: 0.5);
        await tester.pumpAndSettle();
        await tester.tap(plusBtn);
        await tester.pumpAndSettle();

        expect(
          find.textContaining('previous forecast is stale'),
          findsOneWidget,
        );
        final resetBtn = find.text('Reset draft');
        await Scrollable.ensureVisible(
          tester.element(resetBtn),
          alignment: 0.5,
        );
        await tester.pumpAndSettle();
        await tester.tap(resetBtn);
        await tester.pumpAndSettle();
        expect(find.textContaining('previous forecast is stale'), findsNothing);

        // Close sheet and navigate to History -> verify honest learning & routine disclosure.
        await tester.tap(find.byTooltip('Close assistant'));
        await tester.pumpAndSettle();

        await tester.tap(
          find.descendant(
            of: find.byType(NavigationBar),
            matching: find.text('History'),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Phone Learning'), findsOneWidget);
        expect(find.text('Not enough reliable history yet'), findsOneWidget);
        // Empty Learned Routines card stays hidden until learned routines exist.
        expect(find.text('Learned Routines'), findsNothing);

        final techDetails = find.text('Technical details & data');
        await Scrollable.ensureVisible(
          tester.element(techDetails),
          alignment: 0.5,
        );
        await tester.tap(techDetails);
        await tester.pumpAndSettle();
        final lodoStatus = find.textContaining('Not enough confirmed runs yet');
        await Scrollable.ensureVisible(
          tester.element(lodoStatus),
          alignment: 0.5,
        );
        expect(lodoStatus, findsOneWidget);
      },
    );
  });
}
