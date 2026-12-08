import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stay_on/data/db/stay_on_sql_executor.dart';
import 'package:stay_on/data/preferences/stay_on_preferences.dart';
import 'package:stay_on/data/repositories/sqlite_battery_sample_repository.dart';
import 'package:stay_on/data/repositories/sqlite_calibration_repository.dart';
import 'package:stay_on/data/repositories/sqlite_device_capability_repository.dart';
import 'package:stay_on/data/repositories/sqlite_forecast_repository.dart';
import 'package:stay_on/data/repositories/sqlite_learned_routine_repository.dart';
import 'package:stay_on/data/repositories/sqlite_local_data_admin_repository.dart';
import 'package:stay_on/data/repositories/sqlite_mission_repository.dart';
import 'package:stay_on/data/repositories/sqlite_recommendation_repository.dart';
import 'package:stay_on/domain/alerts/alert_models.dart';
import 'package:stay_on/domain/forecast/forecast_engine.dart';
import 'package:stay_on/domain/models/calibration_profile.dart';
import 'package:stay_on/domain/models/device_capability_profile.dart';
import 'package:stay_on/domain/models/mission_plan.dart';
import 'package:stay_on/domain/models/provenance.dart';
import 'package:stay_on/domain/models/telemetry_snapshot.dart';
import 'package:stay_on/domain/policy/policy_engine.dart';
import 'package:stay_on/domain/ports/evidence_export_port.dart';
import 'package:stay_on/domain/ports/notification_port.dart';
import 'package:stay_on/domain/ports/safe_action_port.dart';
import 'package:stay_on/domain/ports/telemetry_port.dart';
import 'package:stay_on/domain/replay/deterministic_replay_provider.dart';
import 'package:stay_on/features/evidence/presentation/evidence_summary_provider.dart';
import 'package:stay_on/features/mission/presentation/mission_twin_controller.dart';
import 'package:stay_on/features/shell/application/app_services_provider.dart';
import 'package:stay_on/features/telemetry/presentation/battery_center_controller.dart';
import 'package:stay_on/features/what_if/presentation/what_if_controller.dart';

import '../support/win_sqlite_executor.dart';

class _CountingSqlDatabase implements StayOnSqlDatabase {
  _CountingSqlDatabase(this._inner);

  final StayOnSqlDatabase _inner;
  int rawQueries = 0;
  int rawInserts = 0;
  int rawUpdates = 0;
  int rawDeletes = 0;
  int calSaves = 0;
  int sampleReads = 0;
  int forecastQueries = 0;

  void resetCounts() {
    rawQueries = 0;
    rawInserts = 0;
    rawUpdates = 0;
    rawDeletes = 0;
    calSaves = 0;
    sampleReads = 0;
    forecastQueries = 0;
  }

  @override
  Future<void> execute(String sql, [List<Object?> arguments = const []]) =>
      _inner.execute(sql, arguments);

  @override
  Future<int> rawDelete(String sql, [List<Object?> arguments = const []]) {
    rawDeletes++;
    return _inner.rawDelete(sql, arguments);
  }

  @override
  Future<int> rawInsert(String sql, [List<Object?> arguments = const []]) {
    rawInserts++;
    if (sql.contains('calibration_profiles')) calSaves++;
    return _inner.rawInsert(sql, arguments);
  }

  @override
  Future<List<Map<String, Object?>>> rawQuery(
    String sql, [
    List<Object?> arguments = const [],
  ]) {
    rawQueries++;
    if (sql.contains('battery_samples')) sampleReads++;
    if (sql.contains('forecast_runs')) forecastQueries++;
    return _inner.rawQuery(sql, arguments);
  }

  @override
  Future<int> rawUpdate(String sql, [List<Object?> arguments = const []]) {
    rawUpdates++;
    return _inner.rawUpdate(sql, arguments);
  }

  @override
  Future<T> runInTransaction<T>(
    Future<T> Function(StayOnSqlExecutor txn) action, {
    bool immediate = false,
  }) => _inner.runInTransaction(action, immediate: immediate);

  @override
  Future<int> getUserVersion() => _inner.getUserVersion();

  @override
  Future<void> close() => _inner.close();
}

class _PerfFakeHost
    implements
        TelemetryPort,
        SafeActionPort,
        LifecyclePort,
        EvidenceExportPort,
        NotificationPort {
  _PerfFakeHost({required this.capabilities, required this.snapshot});

  final DeviceCapabilityProfile capabilities;
  TelemetrySnapshot snapshot;
  final _telemetryStream = StreamController<TelemetrySnapshot>.broadcast();
  final _tapStream = StreamController<NotificationTapEvent>.broadcast();

  void pushTick(int nowMs) {
    snapshot = TelemetrySnapshot.fromRawPlatform(
      snapshotId: 'snap_$nowMs',
      sourceType: TelemetrySource.liveDevice,
      capturedAtEpochMs: nowMs,
      elapsedRealtimeMs: nowMs,
      freshnessState: FreshnessState.fresh,
      rawCapacityPct: snapshot.socPct.value,
      chargeState: ChargeState.discharging,
      plugSource: PlugSource.unplugged,
      rawVoltageMv: 3860,
      rawTemperatureC: 31.0,
      isOsPowerSaveMode: false,
      networkTransport: NetTransport.wifi,
    );
    _telemetryStream.add(snapshot);
  }

  void dispose() {
    _telemetryStream.close();
    _tapStream.close();
  }

  @override
  Future<DeviceCapabilityProfile> probeCapabilities() async => capabilities;

  @override
  Future<TelemetrySnapshot> getSnapshot({
    DeviceCapabilityProfile? capabilities,
  }) async => snapshot;

  @override
  Stream<TelemetrySnapshot> observeChanges() => _telemetryStream.stream;

  @override
  Future<bool> canResolveSettingsIntent(SettingsTarget target) async => true;

  @override
  Future<ActionExecutionResult> openSettingsScreen(
    SettingsTarget target,
  ) async =>
      const ActionExecutionResult(status: ActionExecutionStatus.settingsOpened);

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
  Future<ActionExecutionResult> setOwnLocationPriority({
    required bool enabledBalanced,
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
    fileName: 'ok.json',
    message: 'ok',
  );

  @override
  Future<NotificationPlatformStatus> getStatus() async =>
      NotificationPlatformStatus.unavailableHost;

  @override
  Future<NotificationPlatformStatus> requestPermission() async =>
      NotificationPlatformStatus.unavailableHost;

  @override
  Future<bool> showAlertNotification(AlertNotificationRequest request) async =>
      false;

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
  Stream<NotificationTapEvent> observeTapEvents() => _tapStream.stream;

  @override
  Future<void> syncBackgroundAlertConfig(Map<String, Object?> config) async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'Stage 06 performance audit: measure ForecastEngine, PolicyEngine, and 1-minute tick fanout',
    () async {
      final rawDb = await WinSqliteDatabase.openInMemory();
      final db = _CountingSqlDatabase(rawDb);
      SharedPreferences.setMockInitialValues({});
      final baseMs = DateTime.now().millisecondsSinceEpoch;
      final caps = DeviceCapabilityProfile.unprobed(
        coarseDeviceKey: 'Pixel_Bench_API35',
        probedAtEpochMs: baseMs,
      );
      final snap = TelemetrySnapshot.fromRawPlatform(
        snapshotId: 'bench_0',
        sourceType: TelemetrySource.liveDevice,
        capturedAtEpochMs: baseMs,
        elapsedRealtimeMs: 60000,
        freshnessState: FreshnessState.fresh,
        rawCapacityPct: 72,
        chargeState: ChargeState.discharging,
        plugSource: PlugSource.unplugged,
        rawVoltageMv: 3860,
        rawTemperatureC: 31.0,
        isOsPowerSaveMode: false,
        networkTransport: NetTransport.wifi,
      );
      final cal = CalibrationProfile.initial(
        coarseDeviceKey: caps.coarseDeviceKey,
        updatedAtEpochMs: baseMs,
      );

      // 1. Measure 90m forecast and 24h (1440m) multi-segment forecast + PolicyEngine.
      final plan90 = DeterministicReplayProvider.loadFixture(
        ReplayScenarioId.navCamera4k90m,
      ).missionPlan;
      final plan24h = MissionPlan(
        missionId: 'm_24h',
        title: '24h Marathon',
        isPreset: false,
        horizonMin: 1440,
        reserveSocPct: 15,
        createdAtEpochMs: baseMs,
        updatedAtEpochMs: baseMs,
        segments: [
          for (int i = 0; i < 6; i++)
            MissionSegment(
              segmentId: 'seg_$i',
              missionId: 'm_24h',
              seqOrder: i,
              taskType: i.isEven
                  ? MissionTaskType.streaming
                  : MissionTaskType.navigation,
              durationMin: 180,
              priority: i == 0
                  ? SegmentPriority.critical
                  : SegmentPriority.normal,
              brightnessTier: BrightnessTier.high,
              networkSignalTier: NetworkSignalTier.fiveGGood,
              cameraTier: i == 0 ? CameraTier.video4k : CameraTier.none,
              thermalAssumption: ThermalAssumption.warmOutdoor,
            ),
        ],
      );

      final sw90 = Stopwatch()..start();
      final res90 = ForecastEngine.run(
        runId: 'r90',
        currentSnapshot: snap,
        capabilities: caps,
        missionPlan: plan90,
        calibration: cal,
        trailingSamples: [snap],
      );
      sw90.stop();

      final sw24 = Stopwatch()..start();
      ForecastEngine.run(
        runId: 'r24h',
        currentSnapshot: snap,
        capabilities: caps,
        missionPlan: plan24h,
        calibration: cal,
        trailingSamples: [snap],
      );
      sw24.stop();

      final swPolicy = Stopwatch()..start();
      PolicyEngine.evaluate(
        originalPlan: plan90,
        originalForecast: res90,
        startSnapshot: snap,
        capabilities: caps,
        calibration: cal,
        trailingSamples: [snap],
        isStayOnSaverOn: false,
      );
      swPolicy.stop();

      // 2. Measure 6 unchanged 10s foreground telemetry ticks (1 minute on Today).
      final host = _PerfFakeHost(capabilities: caps, snapshot: snap);
      final store = SharedPrefsStayOnStore(SharedPreferences.getInstance);
      final container = ProviderContainer(
        overrides: [
          telemetryPortProvider.overrideWithValue(host),
          safeActionPortProvider.overrideWithValue(host),
          lifecyclePortProvider.overrideWithValue(host),
          evidenceExportPortProvider.overrideWithValue(host),
          notificationPortProvider.overrideWithValue(host),
          stayOnDatabaseProvider.overrideWith((ref) async => db),
          batterySampleRepoProvider.overrideWith(
            (ref) async => SqliteBatterySampleRepository(db),
          ),
          calibrationRepoProvider.overrideWith(
            (ref) async => SqliteCalibrationRepository(db),
          ),
          deviceCapabilityRepoProvider.overrideWith(
            (ref) async => SqliteDeviceCapabilityRepository(db),
          ),
          missionRepoProvider.overrideWith(
            (ref) async => SqliteMissionRepository(db),
          ),
          forecastRepoProvider.overrideWith(
            (ref) async => SqliteForecastRepository(db),
          ),
          recommendationRepoProvider.overrideWith(
            (ref) async => SqliteRecommendationRepository(db),
          ),
          localDataAdminRepoProvider.overrideWith(
            (ref) async => SqliteLocalDataAdminRepository(db, store),
          ),
          learnedRoutineRepoProvider.overrideWith(
            (ref) async => SqliteLearnedRoutineRepository(db),
          ),
          preferencesStoreProvider.overrideWithValue(store),
        ],
      );

      // Activate core providers and run a Plan forecast to simulate an active session.
      container.read(batteryCenterControllerProvider);
      await Future<void>.delayed(const Duration(milliseconds: 80));
      container
          .read(missionTwinControllerProvider.notifier)
          .selectPreset(ReplayScenarioId.navCamera4k90m);
      container.read(missionTwinControllerProvider.notifier).runForecast();
      int whatIfRebuilds = 0;
      int evidenceRebuilds = 0;
      container.listen(whatIfControllerProvider, (_, _) => whatIfRebuilds++);
      container.listen(evidenceSummaryProvider, (_, _) => evidenceRebuilds++);
      await container.read(evidenceSummaryProvider.future);

      db.resetCounts();
      whatIfRebuilds = 0;
      evidenceRebuilds = 0;

      for (int i = 1; i <= 6; i++) {
        host.pushTick(baseMs + i * 10000);
        await Future<void>.delayed(const Duration(milliseconds: 25));
      }

      // ignore: avoid_print
      print(
        'PERF_AUDIT forecast90ms=${sw90.elapsedMicroseconds / 1000.0} '
        'forecast24hMs=${sw24.elapsedMicroseconds / 1000.0} '
        'policyMs=${swPolicy.elapsedMicroseconds / 1000.0} '
        '1minTickSqlReads=${db.rawQueries} calSaves=${db.calSaves} '
        'forecastQueries=${db.forecastQueries} whatIfRebuilds=$whatIfRebuilds '
        'evidenceRebuilds=$evidenceRebuilds',
      );

      expect(sw90.elapsedMilliseconds, lessThan(250));
      expect(sw24.elapsedMilliseconds, lessThan(100));
      expect(db.calSaves, 0);
      expect(db.forecastQueries, 0);
      expect(db.rawQueries, lessThanOrEqualTo(12));
      expect(whatIfRebuilds, 0);
      expect(evidenceRebuilds, 0);

      // Verify a real SOC change still wakes WhatIfController immediately.
      host.snapshot = TelemetrySnapshot.fromRawPlatform(
        snapshotId: 'snap_drop',
        sourceType: TelemetrySource.liveDevice,
        capturedAtEpochMs: baseMs + 70000,
        elapsedRealtimeMs: baseMs + 70000,
        freshnessState: FreshnessState.fresh,
        rawCapacityPct: 70,
        chargeState: ChargeState.discharging,
        plugSource: PlugSource.unplugged,
        rawVoltageMv: 3840,
        rawTemperatureC: 31.2,
        isOsPowerSaveMode: false,
        networkTransport: NetTransport.wifi,
      );
      host.pushTick(baseMs + 70000);
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(whatIfRebuilds, greaterThanOrEqualTo(1));
      expect(evidenceRebuilds, 0);

      // 3. Measure bounded 30-day retention query + prune on long sample history.
      final sampleRepo = SqliteBatterySampleRepository(db);
      final swHistory = Stopwatch()..start();
      await db.runInTransaction((txn) async {
        final txnRepo = SqliteBatterySampleRepository(_TxnSqlWrapper(txn));
        for (int i = 0; i < 200; i++) {
          final ts = baseMs - (35 - (i % 35)) * 86400000 - i * 1000;
          await txnRepo.insertSample(
            TelemetrySnapshot.fromRawPlatform(
              snapshotId: 'hist_$i',
              sourceType: TelemetrySource.liveDevice,
              capturedAtEpochMs: ts,
              elapsedRealtimeMs: 10000 + i * 1000,
              freshnessState: FreshnessState.fresh,
              rawCapacityPct: 50 + (i % 40),
              chargeState: ChargeState.discharging,
              plugSource: PlugSource.unplugged,
              networkTransport: NetTransport.wifi,
            ),
          );
        }
      });
      final boundedList = await sampleRepo.getSamplesBySource(
        TelemetrySource.liveDevice,
        limit: 200,
      );
      final pruned = await sampleRepo.pruneExpiredSamples(
        cutoffEpochMs: baseMs - 30 * 86400000,
      );
      swHistory.stop();

      expect(boundedList.length, lessThanOrEqualTo(200));
      expect(pruned, greaterThan(0));
      expect(swHistory.elapsedMilliseconds, lessThan(2000));

      container.dispose();
      host.dispose();
      await rawDb.close();
    },
  );
}

class _TxnSqlWrapper implements StayOnSqlDatabase {
  _TxnSqlWrapper(this._txn);

  final StayOnSqlExecutor _txn;

  @override
  Future<void> execute(String sql, [List<Object?> arguments = const []]) =>
      _txn.execute(sql, arguments);

  @override
  Future<int> rawDelete(String sql, [List<Object?> arguments = const []]) =>
      _txn.rawDelete(sql, arguments);

  @override
  Future<int> rawInsert(String sql, [List<Object?> arguments = const []]) =>
      _txn.rawInsert(sql, arguments);

  @override
  Future<List<Map<String, Object?>>> rawQuery(
    String sql, [
    List<Object?> arguments = const [],
  ]) => _txn.rawQuery(sql, arguments);

  @override
  Future<int> rawUpdate(String sql, [List<Object?> arguments = const []]) =>
      _txn.rawUpdate(sql, arguments);

  @override
  Future<T> runInTransaction<T>(
    Future<T> Function(StayOnSqlExecutor txn) action, {
    bool immediate = false,
  }) => action(_txn);

  @override
  Future<int> getUserVersion() async => 3;

  @override
  Future<void> close() async {}
}
