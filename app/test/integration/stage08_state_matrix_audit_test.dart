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
import 'package:stay_on/domain/evidence/evidence_export_serializer.dart';
import 'package:stay_on/domain/forecast/forecast_engine.dart';
import 'package:stay_on/domain/models/calibration_profile.dart';
import 'package:stay_on/domain/models/device_capability_profile.dart';
import 'package:stay_on/domain/models/provenance.dart';
import 'package:stay_on/domain/models/provenanced_value.dart';
import 'package:stay_on/domain/models/telemetry_snapshot.dart';
import 'package:stay_on/domain/policy/what_if_models.dart';
import 'package:stay_on/domain/policy/what_if_simulator.dart';
import 'package:stay_on/domain/ports/evidence_export_port.dart';
import 'package:stay_on/domain/ports/safe_action_port.dart';
import 'package:stay_on/domain/ports/telemetry_port.dart';
import 'package:stay_on/domain/replay/deterministic_replay_provider.dart';
import 'package:stay_on/features/shell/application/app_services_provider.dart';
import 'package:stay_on/platform/android_telemetry_adapter.dart';

import '../support/win_sqlite_executor.dart';

class _Stage08AuditMockPlatform
    implements TelemetryPort, SafeActionPort, EvidenceExportPort {
  _Stage08AuditMockPlatform({
    required this.snapshot,
    required this.capabilities,
  });

  TelemetrySnapshot snapshot;
  DeviceCapabilityProfile capabilities;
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
    message: 'Saved in Stage 08 audit',
  );

  Future<void> dispose() => _controller.close();
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test(
    'End-to-end trace preserves units, time, and provenance across Kotlin->Dart->SQLite->Engine->Export + meets latency budgets',
    () async {
      final db = await WinSqliteDatabase.openInMemory();
      addTearDown(() async => db.close());

      final prefs = SharedPrefsStayOnStore(SharedPreferences.getInstance);
      final capRepo = SqliteDeviceCapabilityRepository(db);
      final sampleRepo = SqliteBatterySampleRepository(db);
      final calRepo = SqliteCalibrationRepository(db);
      final missionRepo = SqliteMissionRepository(db);
      final forecastRepo = SqliteForecastRepository(db);
      final adminRepo = SqliteLocalDataAdminRepository(db, prefs);

      const nowMs = 1796472600000;
      final rawCapMap = <Object?, Object?>{
        'coarseDeviceKey': 'Audit_Pixel_API35',
        'supportsChargeCounter': true,
        'supportsCurrentNow': true,
        'supportsCurrentAverage': false,
        'supportsEnergyCounter': false,
        'supportsThermalStatus': true,
        'supportsCycleCount': true,
        'supportsBatterySaverSettingsIntent': true,
        'currentSignConvention': 'NEGATIVE_IS_DISCHARGE',
        'probedAtEpochMs': nowMs,
      };
      final rawSnapMap = <Object?, Object?>{
        'snapshotId': 'audit_live_1',
        'sourceType': 'LIVE_DEVICE',
        'capturedAtEpochMs': nowMs,
        'elapsedRealtimeMs': 600000,
        'rawCapacityPct': 44,
        'chargeState': 'discharging',
        'plugSource': 'unplugged',
        'rawVoltageMv': 3850,
        'rawTemperatureC': 36.5,
        'rawChargeCounterUah': 2450000,
        'rawCurrentNowUa': -650000,
        'rawCurrentAvgUa': null,
        'rawEnergyCounterNwh':
            null, // sentinel sanitized to null -> Unavailable
        'thermalSeverity': 'none',
        'batteryHealthCat': 'good',
        'rawCycleCount': 42,
        'isOsPowerSaveMode': false,
        'networkTransport': 'cellular',
      };

      final caps = AndroidTelemetryAdapter.parseCapabilityMap(rawCapMap);
      final snap = AndroidTelemetryAdapter.parseSnapshotMap(rawSnapMap);
      expect(snap.socPct.provenance, ProvenanceKind.measuredOsApi);
      expect(snap.socPct.unit, DomainUnits.percent);
      expect(snap.voltageMv.value, 3850);
      expect(snap.energyCounterNwh.provenance, ProvenanceKind.unavailable);

      // Measure SQLite write latency + verify round-trip fidelity
      final swDb = Stopwatch()..start();
      await capRepo.saveProfile(caps);
      await sampleRepo.insertSample(snap);
      final initialCal = CalibrationProfile.initial(
        coarseDeviceKey: caps.coarseDeviceKey,
        updatedAtEpochMs: nowMs,
      );
      await calRepo.saveProfile(initialCal);
      swDb.stop();

      final roundTripSample = await sampleRepo.getLatestSample(
        sourceType: TelemetrySource.liveDevice,
      );
      expect(roundTripSample?.socPct.value, 44);
      expect(roundTripSample?.voltageMv.value, 3850);
      expect(roundTripSample?.temperatureC.value, 36.5);
      expect(roundTripSample?.chargeCounterUah.value, 2450000);
      expect(
        roundTripSample?.energyCounterNwh.provenance,
        ProvenanceKind.unavailable,
      );

      final fixture = DeterministicReplayProvider.loadFixture(
        ReplayScenarioId.navCamera4k90m,
      );
      final swForecast = Stopwatch()..start();
      final forecast = ForecastEngine.run(
        runId: 'audit_run_live',
        currentSnapshot: roundTripSample!,
        capabilities: caps,
        missionPlan: fixture.missionPlan,
        calibration: initialCal,
        trailingSamples: const [],
      );
      swForecast.stop();
      expect(forecast.isSimulated, isFalse);
      expect(forecast.provenance, ProvenanceKind.modelEstimate);
      expect(
        forecast.computedDurationUs,
        lessThan(200000),
      ); // within <200ms TRD budget

      final swWhatIf = Stopwatch()..start();
      final scenario = WhatIfSimulator.forkAndSimulate(
        originalPlan: fixture.missionPlan,
        originalForecast: forecast,
        startSnapshot: roundTripSample,
        capabilities: caps,
        calibration: initialCal,
        trailingSamples: const [],
        config: const WhatIfScenarioConfig(stepDownVideo4kTo1080p: true),
      );
      swWhatIf.stop();
      expect(scenario.provenance, ProvenanceKind.simulated);
      expect(scenario.scenarioForecast.isSimulated, isTrue);
      expect(swWhatIf.elapsedMilliseconds, lessThan(200));

      await missionRepo.saveMission(fixture.missionPlan);
      await forecastRepo.saveForecastRun(
        forecast.toForecastRun(createdAtEpochMs: nowMs),
      );

      final exportBundle = await adminRepo.prepareSanitizedExport(
        exportedAtEpochMs: nowMs,
      );
      final json = EvidenceExportSerializer.toSanitizedJson(exportBundle);
      expect(EvidenceExportSerializer.containsForbiddenFields(json), isFalse);
      expect(json, contains('Audit_Pixel_API35'));
      expect(json, contains('"measured_run_count": 1'));
    },
  );

  testWidgets(
    'State matrix: stale banner, mission horizon validation, full battery, and reduced motion',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final db = await WinSqliteDatabase.openInMemory();
      addTearDown(() async => db.close());

      final staleSnap = TelemetrySnapshot.fromRawPlatform(
        snapshotId: 'stale_s1',
        sourceType: TelemetrySource.liveDevice,
        capturedAtEpochMs: 1796472600000 - 45 * 60 * 1000,
        elapsedRealtimeMs: 50000,
        freshnessState: FreshnessState.stale,
        rawCapacityPct: 55,
        chargeState: ChargeState.discharging,
        plugSource: PlugSource.unplugged,
        isOsPowerSaveMode: true,
        networkTransport: NetTransport.wifi,
      );
      final mock = _Stage08AuditMockPlatform(
        capabilities: DeviceCapabilityProfile.unprobed(
          coarseDeviceKey: 'Emulator_Google_sdk_gphone64_x86_64_API36',
          probedAtEpochMs: 1796472600000,
        ),
        snapshot: staleSnap,
      );
      addTearDown(mock.dispose);

      await tester.pumpWidget(
        MediaQuery(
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
        ),
      );
      await tester.pumpAndSettle();

      // Today renders Stale chip & OS Battery Saver On in Battery & Device Check.
      expect(find.text('Stale'), findsOneWidget);
      expect(find.text('On'), findsOneWidget);

      // Go to Plan and verify horizon guard when shortening below segments.
      await tester.tap(find.text('Plan next activity'));
      await tester.pumpAndSettle();

      final decHorizonBtn = find.byIcon(Icons.remove).first;
      await tester.ensureVisible(decHorizonBtn);
      await tester.tap(decHorizonBtn);
      await tester.pumpAndSettle();
      expect(find.textContaining('exceed horizon'), findsOneWidget);

      // Run forecast directly on Plan CTA since we are on Step 1.
      final runCta = find.text('See battery forecast');
      await tester.ensureVisible(runCta);
      await tester.tap(runCta);
      await tester.pumpAndSettle();
      expect(find.text('Forecast result'), findsOneWidget);
      expect(find.text('Plan forecast'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
