import 'dart:async';
import 'dart:ui';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stay_on/core/formatters/battery_formatters.dart';
import 'package:stay_on/data/preferences/stay_on_preferences.dart';
import 'package:stay_on/data/repositories/sqlite_battery_sample_repository.dart';
import 'package:stay_on/data/repositories/sqlite_calibration_repository.dart';
import 'package:stay_on/data/repositories/sqlite_device_capability_repository.dart';
import 'package:stay_on/data/repositories/sqlite_forecast_repository.dart';
import 'package:stay_on/data/repositories/sqlite_mission_repository.dart';
import 'package:stay_on/domain/evidence/evidence_evaluator.dart';
import 'package:stay_on/domain/forecast/forecast_engine.dart';
import 'package:stay_on/domain/models/calibration_profile.dart';
import 'package:stay_on/domain/models/device_capability_profile.dart';
import 'package:stay_on/domain/models/mission_plan.dart';
import 'package:stay_on/domain/models/provenance.dart';
import 'package:stay_on/domain/models/telemetry_snapshot.dart';
import 'package:stay_on/domain/ports/safe_action_port.dart';
import 'package:stay_on/domain/ports/telemetry_port.dart';
import 'package:stay_on/features/shell/application/app_services_provider.dart';
import 'package:stay_on/features/telemetry/presentation/battery_center_controller.dart';
import 'package:stay_on/platform/android_telemetry_adapter.dart';
import 'package:stay_on/platform/lifecycle_telemetry_coordinator.dart';

import '../support/win_sqlite_executor.dart';

class _Stage05FakePlatform
    implements TelemetryPort, SafeActionPort, LifecyclePort {
  _Stage05FakePlatform({required this.capabilities, required this.snapshot});

  DeviceCapabilityProfile capabilities;
  TelemetrySnapshot snapshot;
  int probeCalls = 0;
  int snapshotCalls = 0;
  bool isJobScheduled = false;
  bool? lastWorkRequiresCharging;
  List<TelemetrySnapshot> pendingBackgroundSnapshots = const [];
  final StreamController<TelemetrySnapshot> stream =
      StreamController<TelemetrySnapshot>.broadcast();

  @override
  Future<DeviceCapabilityProfile> probeCapabilities() async {
    probeCalls++;
    return capabilities;
  }

  @override
  Future<TelemetrySnapshot> getSnapshot({
    DeviceCapabilityProfile? capabilities,
  }) async {
    snapshotCalls++;
    return snapshot;
  }

  @override
  Stream<TelemetrySnapshot> observeChanges() => stream.stream;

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
    return ActionExecutionResult(
      status: isJobScheduled
          ? ActionExecutionStatus.executedInApp
          : ActionExecutionStatus.rejectedByOs,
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
        requiresCharging: lastWorkRequiresCharging ?? false,
        runCount: 0,
      );

  @override
  Future<List<TelemetrySnapshot>> drainPendingBackgroundCheckIns() async {
    final copy = List<TelemetrySnapshot>.from(pendingBackgroundSnapshots);
    pendingBackgroundSnapshots = const [];
    return copy;
  }

  Future<void> dispose() => stream.close();
}

TelemetrySnapshot _makeLive({
  required String id,
  required int epochMs,
  required int elapsedMs,
  int soc = 60,
  int? chargeCounterUah = 2800000,
  int? currentNowUa = -320000,
  bool? osPowerSave = false,
  PlugSource plug = PlugSource.unplugged,
}) {
  return TelemetrySnapshot.fromRawPlatform(
    snapshotId: id,
    sourceType: TelemetrySource.liveDevice,
    capturedAtEpochMs: epochMs,
    elapsedRealtimeMs: elapsedMs,
    freshnessState: FreshnessState.fresh,
    rawCapacityPct: soc,
    chargeState: plug == PlugSource.unplugged
        ? ChargeState.discharging
        : ChargeState.charging,
    plugSource: plug,
    rawVoltageMv: 3860,
    rawTemperatureC: 31.0,
    rawChargeCounterUah: chargeCounterUah,
    rawCurrentNowUa: currentNowUa,
    thermalSeverity: ThermalSeverity.none,
    batteryHealthCat: HealthCategory.good,
    isOsPowerSaveMode: osPowerSave,
    networkTransport: NetTransport.wifi,
  );
}

DeviceCapabilityProfile _makeCaps({required int probedAtMs}) {
  return DeviceCapabilityProfile(
    coarseDeviceKey: 'Stage05_Handset',
    supportsChargeCounter: true,
    supportsCurrentNow: true,
    supportsCurrentAverage: false,
    supportsEnergyCounter: false,
    supportsThermalStatus: true,
    supportsCycleCount: false,
    currentSignConvention: CurrentSignConvention.negativeIsDischarge,
    probedAtEpochMs: probedAtMs,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('Stage 05 — Telemetry, Calibration, Validation, and Background Truth', () {
    test(
      'Caches static capabilities across resume and timer, deduplicates duplicate timestamps, and re-probes on explicit check or expiry',
      () async {
        final prefs = SharedPrefsStayOnStore(SharedPreferences.getInstance);
        int clockMs = 1796472600000;
        final caps = DeviceCapabilityProfile(
          coarseDeviceKey: 'Pixel_Test_API35',
          supportsChargeCounter: true,
          supportsCurrentNow: true,
          supportsCurrentAverage: false,
          supportsEnergyCounter: false,
          supportsThermalStatus: true,
          supportsCycleCount: true,
          currentSignConvention: CurrentSignConvention.negativeIsDischarge,
          probedAtEpochMs: clockMs,
        );
        final fake = _Stage05FakePlatform(
          capabilities: caps,
          snapshot: _makeLive(id: 's0', epochMs: clockMs, elapsedMs: 50000),
        );

        final List<TelemetrySnapshot> observed = [];
        final coord = LifecycleTelemetryCoordinator(
          telemetryPort: fake,
          safeActionPort: fake,
          preferences: prefs,
          initialCapabilities: caps, // cached from SQLite
          clockNowMs: () => clockMs,
          onSnapshotObserved: (s, _, _) => observed.add(s),
        );

        // Start uses cached capability profile -> 0 probe calls!
        await coord.startForeground(attachObserver: false);
        expect(fake.probeCalls, 0);
        expect(observed.length, 1);

        // Duplicate broadcast snapshot with exact same epochMs + elapsedMs is deduplicated!
        fake.stream.add(
          _makeLive(id: 'dup', epochMs: clockMs, elapsedMs: 50000),
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(observed.length, 1);

        // Pause -> resume 10s later re-polls snapshot WITHOUT repeating static probe.
        coord.didChangeAppLifecycleState(AppLifecycleState.paused);
        clockMs += 10000;
        fake.snapshot = _makeLive(id: 's1', epochMs: clockMs, elapsedMs: 60000);
        coord.didChangeAppLifecycleState(AppLifecycleState.resumed);
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(fake.probeCalls, 0);
        expect(observed.length, 2);

        // Explicit user check forces capability re-probe.
        clockMs += 5000;
        fake.snapshot = _makeLive(id: 's2', epochMs: clockMs, elapsedMs: 65000);
        await coord.refreshNow(reprobeCapabilities: true);
        expect(fake.probeCalls, 1);
        expect(observed.length, 3);

        // Advance > 24h -> cache expires cleanly on next refresh without explicit force.
        clockMs += const Duration(hours: 25).inMilliseconds;
        fake.snapshot = _makeLive(id: 's3', epochMs: clockMs, elapsedMs: 75000);
        await coord.refreshNow(reprobeCapabilities: false);
        expect(fake.probeCalls, 2);

        await coord.stop(detachObserver: false);
        await fake.dispose();
      },
    );

    test(
      'End-to-end sentinel trace preserves Unavailable PowerManager, rejects sub-1mA current, and enforces unscheduled WorkManager honesty',
      () async {
        const actionsChannel = MethodChannel('dev.batterytwin/actions');
        const lifecycleChannel = MethodChannel('dev.batterytwin/lifecycle');

        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(actionsChannel, (call) async {
              if (call.method == 'updateSelfWorkConstraints') {
                return {
                  'status': 'REJECTED_BY_OS',
                  'isScheduled': false,
                  'rescheduled': false,
                  'message':
                      'No periodic background check-in job is scheduled.',
                };
              }
              return {'status': 'EXECUTED_IN_APP'};
            });
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(lifecycleChannel, (call) async {
              if (call.method == 'drainPendingCheckIns') {
                return [
                  {
                    'snapshotId': 'bg_1',
                    'sourceType': 'LIVE_DEVICE',
                    'capturedAtEpochMs':
                        DateTime.now().millisecondsSinceEpoch - 600000,
                    'elapsedRealtimeMs': 200000,
                    'rawCapacityPct': 51,
                    'chargeState': 'discharging',
                    'plugSource': 'unplugged',
                    'networkTransport': 'wifi',
                    'isOsPowerSaveMode': null,
                    'rawCurrentNowUa': 450,
                  },
                ];
              }
              return null;
            });
        addTearDown(() {
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(actionsChannel, null);
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(lifecycleChannel, null);
        });

        final adapter = AndroidTelemetryAdapter();
        final unscheduledRes = await adapter.updateSelfWorkConstraints(
          requiresCharging: true,
        );
        expect(unscheduledRes.status, ActionExecutionStatus.rejectedByOs);

        final snap = AndroidTelemetryAdapter.parseSnapshotMap({
          'snapshotId': 'trace_null_pm',
          'sourceType': 'LIVE_DEVICE',
          'capturedAtEpochMs': 1796472600000,
          'elapsedRealtimeMs': 100000,
          'rawCapacityPct': 50,
          'chargeState': 'discharging',
          'plugSource': 'unplugged',
          'rawCurrentNowUa': -400, // sub-1mA
          'isOsPowerSaveMode': null, // missing PowerManager
          'networkTransport': 'unavailable',
        });
        expect(snap.isOsPowerSaveMode.isAvailable, isFalse);
        expect(
          BatteryFormatters.formatSystemSaverState(snap.isOsPowerSaveMode),
          'Unavailable',
        );
        expect(snap.currentNowUa.isAvailable, isFalse);
        expect(
          BatteryFormatters.formatCurrentMaDisplay(snap.currentNowUa),
          'Unavailable',
        );

        final bgImported = await adapter.drainPendingBackgroundCheckIns();
        expect(bgImported.length, 1);
        expect(bgImported.first.isCalibrationEligible, isFalse);
        expect(bgImported.first.isOsPowerSaveMode.isAvailable, isFalse);
        expect(bgImported.first.currentNowUa.isAvailable, isFalse);
      },
    );

    test(
      'Cold-start restart detects stale gap while keeping new sample Fresh; passive windows NEVER create TIMED_VALIDATION runs; saved plans validate cleanly and calibrate',
      () async {
        final db = await WinSqliteDatabase.openInMemory();
        addTearDown(() async => db.close());

        final sampleRepo = SqliteBatterySampleRepository(db);
        final calRepo = SqliteCalibrationRepository(db);
        final capRepo = SqliteDeviceCapabilityRepository(db);
        final missionRepo = SqliteMissionRepository(db);
        final forecastRepo = SqliteForecastRepository(db);

        final int t0 = DateTime.now().millisecondsSinceEpoch - 60 * 60000;
        final caps = DeviceCapabilityProfile(
          coarseDeviceKey: 'Stage05_Handset',
          supportsChargeCounter: true,
          supportsCurrentNow: true,
          supportsCurrentAverage: false,
          supportsEnergyCounter: false,
          supportsThermalStatus: true,
          supportsCycleCount: false,
          currentSignConvention: CurrentSignConvention.negativeIsDischarge,
          probedAtEpochMs: t0,
        );
        await capRepo.saveProfile(caps);
        await calRepo.saveProfile(
          CalibrationProfile.initial(
            coarseDeviceKey: caps.coarseDeviceKey,
            updatedAtEpochMs: t0,
          ),
        );

        // Prior sample from 60 minutes ago before process restart.
        await sampleRepo.insertSample(
          _makeLive(
            id: 'prior_60m',
            epochMs: t0,
            elapsedMs: 100000,
            soc: 80,
            chargeCounterUah: 3500000,
          ),
        );

        // Fresh incoming reading right now after process restart (with 1 pending background check-in).
        final tNow = t0 + 60 * 60000;
        final bgSnap = _makeLive(
          id: 'bg_mid',
          epochMs: t0 + 25 * 60000,
          elapsedMs: 100000 + 25 * 60000,
          soc: 77,
          chargeCounterUah: 3400000,
        );
        final platform =
            _Stage05FakePlatform(
                capabilities: caps,
                snapshot: _makeLive(
                  id: 'now_fresh',
                  epochMs: tNow,
                  elapsedMs: 100000 + 60 * 60000,
                  soc: 74,
                  chargeCounterUah: 3300000,
                ),
              )
              ..pendingBackgroundSnapshots = [
                TelemetrySnapshot.fromRawPlatform(
                  snapshotId: bgSnap.snapshotId,
                  sourceType: TelemetrySource.liveDevice,
                  capturedAtEpochMs: bgSnap.capturedAtEpochMs,
                  elapsedRealtimeMs: bgSnap.elapsedRealtimeMs,
                  freshnessState: FreshnessState.aging,
                  rawCapacityPct: 77,
                  chargeState: ChargeState.discharging,
                  plugSource: PlugSource.unplugged,
                  rawChargeCounterUah: 3400000,
                  networkTransport: NetTransport.wifi,
                  forceCalibrationIneligible: true,
                ),
              ];
        addTearDown(platform.dispose);

        final container = ProviderContainer(
          overrides: [
            telemetryPortProvider.overrideWithValue(platform),
            safeActionPortProvider.overrideWithValue(platform),
            stayOnDatabaseProvider.overrideWith((_) async => db),
            preferencesStoreProvider.overrideWithValue(
              SharedPrefsStayOnStore(SharedPreferences.getInstance),
            ),
          ],
        );
        addTearDown(container.dispose);

        final ctrl = container.read(batteryCenterControllerProvider.notifier);
        await ctrl.initialize();
        await Future<void>.delayed(const Duration(milliseconds: 50));

        final state1 = container.read(batteryCenterControllerProvider);
        expect(state1.snapshot?.freshnessState, FreshnessState.fresh);
        expect(state1.hasHistoryGap, isTrue);
        expect(state1.calibration?.sampleCountN, 0);
        expect(state1.calibration?.alphaDev, 1.0);

        // Passive observation NEVER auto-created a fake TIMED_VALIDATION row!
        final measuredBefore = await forecastRepo.listForecastHistory(
          isSimulated: false,
        );
        expect(measuredBefore, isEmpty);

        // Imported background snapshot stored cleanly as calibration-ineligible.
        final storedSamples = await sampleRepo.getSamplesBySource(
          TelemetrySource.liveDevice,
        );
        final importedRow = storedSamples.firstWhere(
          (s) => s.snapshotId == 'bg_mid',
        );
        expect(importedRow.isCalibrationEligible, isFalse);

        // Now save a real user-planned 15m mission forecast starting at tNow (`74%`).
        final userPlan = MissionPlan(
          missionId: 'm_user_real_15m',
          title: 'Real 15m outdoor nav',
          isPreset: false,
          horizonMin: 15,
          reserveSocPct: 15,
          createdAtEpochMs: tNow,
          updatedAtEpochMs: tNow,
          segments: [
            MissionSegment(
              segmentId: 'seg_r1',
              missionId: 'm_user_real_15m',
              seqOrder: 0,
              taskType: MissionTaskType.navigation,
              durationMin: 15,
              priority: SegmentPriority.critical,
              brightnessTier: BrightnessTier.high,
              networkSignalTier: NetworkSignalTier.fourGGood,
              cameraTier: CameraTier.none,
              thermalAssumption: ThermalAssumption.coolNormal,
            ),
          ],
        );
        await missionRepo.saveMission(userPlan);
        final fRes = ForecastEngine.run(
          runId: 'real_run_1',
          currentSnapshot: state1.snapshot!,
          capabilities: caps,
          missionPlan: userPlan,
          calibration: state1.calibration!,
          trailingSamples: const [],
        );
        await forecastRepo.saveForecastRun(
          fRes.toForecastRun(createdAtEpochMs: tNow),
        );

        // Phone completes 16m unplugged cleanly -> observed outcome saved with UNCONFIRMED
        // adherence first; alpha_dev stays 0 until the user confirms Matched plan!
        final tEnd = tNow + 16 * 60000;
        platform.snapshot = _makeLive(
          id: 'end_clean',
          epochMs: tEnd,
          elapsedMs: 100000 + 76 * 60000,
          soc: 70,
          chargeCounterUah: 3120000, // 180mAh drop >= 50mAh
        );
        await ctrl.refreshNow(reprobeCapabilities: false);

        final savedObsRun = await forecastRepo.getForecastRun('real_run_1');
        expect(savedObsRun?.validationStatus, ValidationStatus.completedClean);
        expect(savedObsRun?.observedEndSocPct, 70);
        expect(savedObsRun?.observedDeltaSocPct, 4.0);
        expect(savedObsRun?.activityAdherence, ActivityAdherence.unconfirmed);

        final stateBeforeConfirm = container.read(
          batteryCenterControllerProvider,
        );
        expect(stateBeforeConfirm.calibration?.sampleCountN, 0);

        // Once the user confirms "Matched plan", workload calibration runs cleanly.
        final confirmedOk = await ctrl.confirmRunActivityAdherence(
          runId: 'real_run_1',
          adherence: ActivityAdherence.matchedPlan,
        );
        expect(confirmedOk, isTrue);

        final updatedRun = await forecastRepo.getForecastRun('real_run_1');
        expect(updatedRun?.activityAdherence, ActivityAdherence.matchedPlan);

        final state2 = container.read(batteryCenterControllerProvider);
        expect(state2.calibration?.sampleCountN, 1);

        // Simulated run injected into measured list is rejected by EvidenceEvaluator type/provenance guard.
        final fakeSim = fRes.toForecastRun(
          createdAtEpochMs: tNow,
          runKind: ForecastRunKind.deterministicReplay,
        );
        final evalMetrics = EvidenceEvaluator.compute(
          measuredRuns: [updatedRun!, fakeSim],
          simulatedRuns: [fakeSim],
          calibration: state2.calibration,
          capabilities: caps,
        );
        expect(evalMetrics.completedMeasuredCount, 1);
      },
    );

    test(
      'controller skips saved live run with SKIPPED_CHARGED when plugged in mid-window and leaves calibration untouched',
      () async {
        final db = await WinSqliteDatabase.openInMemory();
        addTearDown(() async => db.close());
        final calRepo = SqliteCalibrationRepository(db);
        final capRepo = SqliteDeviceCapabilityRepository(db);
        final missionRepo = SqliteMissionRepository(db);
        final forecastRepo = SqliteForecastRepository(db);

        SharedPreferences.setMockInitialValues({
          'stayon.has_completed_first_run_check': true,
        });
        final prefStore = SharedPrefsStayOnStore(SharedPreferences.getInstance);

        final tNow = DateTime.now().millisecondsSinceEpoch - 30 * 60000;
        final caps = _makeCaps(probedAtMs: tNow - 60000);
        await capRepo.saveProfile(caps);
        await calRepo.saveProfile(
          CalibrationProfile.initial(
            coarseDeviceKey: caps.coarseDeviceKey,
            updatedAtEpochMs: tNow - 60000,
          ),
        );

        final platform = _Stage05FakePlatform(
          capabilities: caps,
          snapshot: _makeLive(
            id: 'chg_start',
            epochMs: tNow,
            elapsedMs: 100000,
            soc: 65,
            chargeCounterUah: 3000000,
          ),
        );
        addTearDown(platform.dispose);

        final container = ProviderContainer(
          overrides: [
            stayOnDatabaseProvider.overrideWith((_) async => db),
            preferencesStoreProvider.overrideWithValue(prefStore),
            telemetryPortProvider.overrideWithValue(platform),
            safeActionPortProvider.overrideWithValue(platform),
            lifecyclePortProvider.overrideWithValue(platform),
          ],
        );
        addTearDown(container.dispose);

        final ctrl = container.read(batteryCenterControllerProvider.notifier);
        await ctrl.initialize();
        await Future<void>.delayed(const Duration(milliseconds: 50));

        final plan = MissionPlan(
          missionId: 'm_chg_skip',
          title: 'Charged mid-plan',
          isPreset: false,
          horizonMin: 15,
          reserveSocPct: 15,
          createdAtEpochMs: tNow,
          updatedAtEpochMs: tNow,
          segments: [
            MissionSegment(
              segmentId: 'seg_c1',
              missionId: 'm_chg_skip',
              seqOrder: 0,
              taskType: MissionTaskType.socialBrowsing,
              durationMin: 15,
              priority: SegmentPriority.normal,
              brightnessTier: BrightnessTier.medium,
              networkSignalTier: NetworkSignalTier.wifiGood,
              cameraTier: CameraTier.none,
              thermalAssumption: ThermalAssumption.coolNormal,
            ),
          ],
        );
        await missionRepo.saveMission(plan);
        final s0 = container.read(batteryCenterControllerProvider);
        final fRes = ForecastEngine.run(
          runId: 'run_chg_skip',
          currentSnapshot: s0.snapshot!,
          capabilities: caps,
          missionPlan: plan,
          calibration: s0.calibration!,
          trailingSamples: const [],
        );
        await forecastRepo.saveForecastRun(
          fRes.toForecastRun(createdAtEpochMs: tNow),
        );

        // User plugs in during the horizon.
        platform.snapshot = _makeLive(
          id: 'chg_mid',
          epochMs: tNow + 8 * 60000,
          elapsedMs: 100000 + 8 * 60000,
          soc: 66,
          plug: PlugSource.usb,
          chargeCounterUah: 3040000,
        );
        await ctrl.refreshNow(reprobeCapabilities: false);

        final updated = await forecastRepo.getForecastRun('run_chg_skip');
        expect(updated?.validationStatus, ValidationStatus.skippedCharged);
        final evalMetrics = EvidenceEvaluator.compute(
          measuredRuns: [updated!],
          simulatedRuns: const [],
          calibration: container
              .read(batteryCenterControllerProvider)
              .calibration,
          capabilities: caps,
        );
        expect(evalMetrics.completedMeasuredCount, 0);
        expect(evalMetrics.skippedMeasuredCount, 1);
        expect(
          container
              .read(batteryCenterControllerProvider)
              .calibration
              ?.sampleCountN,
          0,
        );
      },
    );

    test(
      'controller skips saved live run with SKIPPED_STALE on reboot break (elapsedRealtime drop) and leaves calibration untouched',
      () async {
        final db = await WinSqliteDatabase.openInMemory();
        addTearDown(() async => db.close());
        final calRepo = SqliteCalibrationRepository(db);
        final capRepo = SqliteDeviceCapabilityRepository(db);
        final missionRepo = SqliteMissionRepository(db);
        final forecastRepo = SqliteForecastRepository(db);

        SharedPreferences.setMockInitialValues({
          'stayon.has_completed_first_run_check': true,
        });
        final prefStore = SharedPrefsStayOnStore(SharedPreferences.getInstance);

        final tNow = DateTime.now().millisecondsSinceEpoch - 30 * 60000;
        final caps = _makeCaps(probedAtMs: tNow - 60000);
        await capRepo.saveProfile(caps);
        await calRepo.saveProfile(
          CalibrationProfile.initial(
            coarseDeviceKey: caps.coarseDeviceKey,
            updatedAtEpochMs: tNow - 60000,
          ),
        );

        final platform = _Stage05FakePlatform(
          capabilities: caps,
          snapshot: _makeLive(
            id: 'rbt_start',
            epochMs: tNow,
            elapsedMs: 5000000,
            soc: 65,
            chargeCounterUah: 3000000,
          ),
        );
        addTearDown(platform.dispose);

        final container = ProviderContainer(
          overrides: [
            stayOnDatabaseProvider.overrideWith((_) async => db),
            preferencesStoreProvider.overrideWithValue(prefStore),
            telemetryPortProvider.overrideWithValue(platform),
            safeActionPortProvider.overrideWithValue(platform),
            lifecyclePortProvider.overrideWithValue(platform),
          ],
        );
        addTearDown(container.dispose);

        final ctrl = container.read(batteryCenterControllerProvider.notifier);
        await ctrl.initialize();
        await Future<void>.delayed(const Duration(milliseconds: 50));

        final plan = MissionPlan(
          missionId: 'm_rbt_skip',
          title: 'Reboot mid-plan',
          isPreset: false,
          horizonMin: 15,
          reserveSocPct: 15,
          createdAtEpochMs: tNow,
          updatedAtEpochMs: tNow,
          segments: [
            MissionSegment(
              segmentId: 'seg_rbt1',
              missionId: 'm_rbt_skip',
              seqOrder: 0,
              taskType: MissionTaskType.socialBrowsing,
              durationMin: 15,
              priority: SegmentPriority.normal,
              brightnessTier: BrightnessTier.medium,
              networkSignalTier: NetworkSignalTier.wifiGood,
              cameraTier: CameraTier.none,
              thermalAssumption: ThermalAssumption.coolNormal,
            ),
          ],
        );
        await missionRepo.saveMission(plan);
        final s0 = container.read(batteryCenterControllerProvider);
        final fRes = ForecastEngine.run(
          runId: 'run_rbt_skip',
          currentSnapshot: s0.snapshot!,
          capabilities: caps,
          missionPlan: plan,
          calibration: s0.calibration!,
          trailingSamples: const [],
        );
        await forecastRepo.saveForecastRun(
          fRes.toForecastRun(createdAtEpochMs: tNow),
        );

        // Phone reboots before end of horizon: elapsedRealtimeMs drops below start.
        platform.snapshot = _makeLive(
          id: 'rbt_after',
          epochMs: tNow + 16 * 60000,
          elapsedMs: 120000, // Reboot drop!
          soc: 61,
          chargeCounterUah: 2800000,
        );
        await ctrl.refreshNow(reprobeCapabilities: false);

        final updated = await forecastRepo.getForecastRun('run_rbt_skip');
        expect(updated?.validationStatus, ValidationStatus.skippedStale);
        final evalMetrics = EvidenceEvaluator.compute(
          measuredRuns: [updated!],
          simulatedRuns: const [],
          calibration: container
              .read(batteryCenterControllerProvider)
              .calibration,
          capabilities: caps,
        );
        expect(evalMetrics.completedMeasuredCount, 0);
        expect(evalMetrics.skippedMeasuredCount, 1);
        expect(
          container
              .read(batteryCenterControllerProvider)
              .calibration
              ?.sampleCountN,
          0,
        );
      },
    );

    test(
      'Stay On Saver does not fake background job constraints when unscheduled, and updates constraints when scheduled',
      () async {
        final db = await WinSqliteDatabase.openInMemory();
        addTearDown(() async => db.close());
        SharedPreferences.setMockInitialValues({
          'stayon.has_completed_first_run_check': true,
        });
        final prefStore = SharedPrefsStayOnStore(SharedPreferences.getInstance);

        final tNow = DateTime.now().millisecondsSinceEpoch;
        final caps = _makeCaps(probedAtMs: tNow - 60000);
        final platform = _Stage05FakePlatform(
          capabilities: caps,
          snapshot: _makeLive(
            id: 'svr_1',
            epochMs: tNow,
            elapsedMs: 100000,
            soc: 70,
          ),
        );
        addTearDown(platform.dispose);

        final capRepo = SqliteDeviceCapabilityRepository(db);
        await capRepo.saveProfile(caps);

        // Case 1: unscheduled -> Saver toggle skips OS job constraint write cleanly.
        platform.isJobScheduled = false;
        final container1 = ProviderContainer(
          overrides: [
            stayOnDatabaseProvider.overrideWith((_) async => db),
            preferencesStoreProvider.overrideWithValue(prefStore),
            telemetryPortProvider.overrideWithValue(platform),
            safeActionPortProvider.overrideWithValue(platform),
            lifecyclePortProvider.overrideWithValue(platform),
          ],
        );
        addTearDown(container1.dispose);
        final ctrl1 = container1.read(batteryCenterControllerProvider.notifier);
        await ctrl1.initialize();
        await Future<void>.delayed(const Duration(milliseconds: 50));

        await ctrl1.setStayOnSaverEnabled(true);
        expect(platform.lastWorkRequiresCharging, isNull);
        expect(
          container1
              .read(batteryCenterControllerProvider)
              .isBackgroundCheckInScheduled,
          isFalse,
        );

        // Case 2: explicitly scheduled -> constraint write runs against JobScheduler.
        platform.isJobScheduled = true;
        final container2 = ProviderContainer(
          overrides: [
            stayOnDatabaseProvider.overrideWith((_) async => db),
            preferencesStoreProvider.overrideWithValue(prefStore),
            telemetryPortProvider.overrideWithValue(platform),
            safeActionPortProvider.overrideWithValue(platform),
            lifecyclePortProvider.overrideWithValue(platform),
          ],
        );
        addTearDown(container2.dispose);
        final ctrl2 = container2.read(batteryCenterControllerProvider.notifier);
        await ctrl2.initialize();
        await Future<void>.delayed(const Duration(milliseconds: 50));

        await ctrl2.setStayOnSaverEnabled(false);
        expect(platform.lastWorkRequiresCharging, isFalse);
        await ctrl2.setStayOnSaverEnabled(true);
        expect(platform.lastWorkRequiresCharging, isTrue);
        expect(
          container2
              .read(batteryCenterControllerProvider)
              .isBackgroundCheckInScheduled,
          isTrue,
        );
      },
    );
  });
}
